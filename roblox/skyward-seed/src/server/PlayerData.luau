--!strict
-- Small, careful DataStore wrapper:
--  * UpdateAsync everywhere (no blind SetAsync overwrites)
--  * soft session lock so two servers don't fight over one player's data
--  * retries with backoff, autosave, save on leave and on shutdown
--  * reconciles new template fields into old saves

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local PlayerData = {}
PlayerData.__index = PlayerData

type Store = {
	store: DataStore?,
	template: { [string]: any },
	profiles: { [Player]: { [string]: any } },
	saving: { [Player]: boolean }, -- a save is in flight
	releasing: { [Player]: boolean }, -- leaving: autosave must not start
	releasingIds: { [number]: boolean }, -- UserIds whose leave-save is still in flight
	loaded: BindableEvent,
}

local LOCK_STALE_SECONDS = 150 -- a lock older than this is from a crashed server
local MAX_RETRIES = 5

local function deepCopy<T>(value: T): T
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in value :: any do
		out[deepCopy(k)] = deepCopy(v)
	end
	return out :: any
end
PlayerData.deepCopy = deepCopy

local function reconcile(data: { [string]: any }, template: { [string]: any })
	for k, v in template do
		if data[k] == nil then
			data[k] = deepCopy(v)
		elseif type(v) == "table" and type(data[k]) == "table" and next(v) ~= nil and #v == 0 then
			reconcile(data[k], v)
		end
	end
end

local function withRetries<T>(label: string, fn: () -> T): (boolean, T?)
	local delaySeconds = 1
	for attempt = 1, MAX_RETRIES do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		warn(`[PlayerData] {label} failed (attempt {attempt}): {result}`)
		task.wait(delaySeconds)
		delaySeconds = math.min(delaySeconds * 2, 8)
	end
	return false, nil
end

function PlayerData.new(storeName: string, template: { [string]: any })
	local ok, store = pcall(function()
		return DataStoreService:GetDataStore(storeName)
	end)
	if not ok then
		-- Happens in Studio when "Enable Studio Access to API Services" is off.
		warn("[PlayerData] DataStores unavailable; progress will not save this session.")
	end
	local self: Store = {
		store = if ok then store else nil,
		template = template,
		profiles = {},
		saving = {},
		releasing = {},
		releasingIds = {},
		loaded = Instance.new("BindableEvent"),
	}
	return setmetatable(self, PlayerData)
end

local function key(player: Player): string
	return `u_{player.UserId}`
end

function PlayerData.load(self: Store, player: Player): { [string]: any }?
	-- Rejoined this same server before their leave-save landed? Wait for it, or we'd
	-- read an older autosave (lost progress, daily rewards paid twice).
	local waited = 0
	while self.releasingIds[player.UserId] and waited < 30 do
		task.wait(0.2)
		waited += 0.2
	end
	local data: { [string]: any }? = nil
	local store = self.store
	if store then
		local jobId = if RunService:IsStudio() then "studio" else game.JobId
		for _ = 1, 6 do
			local blocked = false
			local ok = withRetries("load", function()
				store:UpdateAsync(key(player), function(old: any)
					old = if type(old) == "table" then old else {}
					local lock = old._lock
					if lock and lock.job ~= jobId and os.time() - (lock.t or 0) < LOCK_STALE_SECONDS then
						blocked = true
						return nil -- cancel the write, another server owns it
					end
					old._lock = { job = jobId, t = os.time() }
					data = old
					return old
				end)
				return true
			end)
			if not ok then
				player:Kick("Could not load your data. Please rejoin in a minute.")
				return nil
			end
			if not blocked then
				break
			end
			data = nil
			task.wait(5) -- the other server is still saving; give it a moment
		end
		if data == nil then
			-- Lock never released (crashed server mid-save). Take over.
			withRetries("force-load", function()
				store:UpdateAsync(key(player), function(old: any)
					old = if type(old) == "table" then old else {}
					old._lock = { job = jobId, t = os.time() }
					data = old
					return old
				end)
				return true
			end)
		end
	end

	if not player:IsDescendantOf(Players) then
		-- Left while loading: give the lock back so their next join isn't delayed.
		local s = self.store
		if s and data then
			local jobId = if RunService:IsStudio() then "studio" else game.JobId
			pcall(function()
				s:UpdateAsync(key(player), function(old: any)
					if type(old) == "table" and old._lock and old._lock.job == jobId then
						old._lock = nil
						return old
					end
					return nil
				end)
			end)
		end
		return nil
	end
	local profile: { [string]: any } = data or {}
	profile._lock = nil
	reconcile(profile, self.template)
	self.profiles[player] = profile
	self.loaded:Fire(player, profile)
	return profile
end

function PlayerData.get(self: Store, player: Player): { [string]: any }?
	return self.profiles[player]
end

-- Returns true if the save reached the DataStore.
function PlayerData.save(self: Store, player: Player, release: boolean?): boolean
	local profile = self.profiles[player]
	local store = self.store
	if not profile or not store then
		return store == nil -- nothing to save in Studio-without-API counts as success
	end
	-- One save at a time per player, so an older snapshot can never land after a newer one.
	local waited = 0
	while self.saving[player] and waited < 30 do
		task.wait(0.1)
		waited += 0.1
	end
	self.saving[player] = true
	local jobId = if RunService:IsStudio() then "studio" else game.JobId
	-- If the player left (or is leaving) while this save waited, never re-take the lock.
	local releaseLock = release or self.releasing[player] or self.profiles[player] == nil
	local snapshot = deepCopy(profile)
	snapshot._lock = if releaseLock then nil else { job = jobId, t = os.time() }
	local cancelled = false
	local ok = withRetries("save", function()
		cancelled = false
		store:UpdateAsync(key(player), function(old: any)
			-- UpdateAsync may call this more than once: decide afresh every time.
			cancelled = type(old) == "table" and old._lock ~= nil and old._lock.job ~= jobId
			if cancelled then
				-- Someone else took the lock (we were considered crashed). Don't clobber.
				return nil
			end
			return snapshot
		end)
		return true
	end)
	self.saving[player] = nil
	-- A cancelled write did not save anything: report failure so purchases aren't granted.
	return ok and not cancelled
end

function PlayerData.release(self: Store, player: Player)
	if self.profiles[player] then
		self.releasing[player] = true
		self.releasingIds[player.UserId] = true
		self:save(player, true) -- waits for any in-flight autosave first
		self.profiles[player] = nil
		self.releasing[player] = nil
		self.releasingIds[player.UserId] = nil
	end
end

function PlayerData.startAutosave(self: Store, seconds: number)
	task.spawn(function()
		while true do
			task.wait(seconds)
			for player in self.profiles do
				if not self.saving[player] and not self.releasing[player] then
					task.spawn(self.save, self, player)
				end
			end
		end
	end)
	game:BindToClose(function()
		local pending = 0
		for player in self.profiles do
			pending += 1
			task.spawn(function()
				self.releasing[player] = true
				self:save(player, true)
				pending -= 1
			end)
		end
		local deadline = os.clock() + 25
		while pending > 0 and os.clock() < deadline do
			task.wait(0.2)
		end
	end)
end

return PlayerData
