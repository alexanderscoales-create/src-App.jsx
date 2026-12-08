--!strict
-- Skyward Seed: a new procedurally generated tower every day (UTC). Same tower on
-- every server, so players compare runs on a daily speed leaderboard.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Course = require(Shared.Course)
local Cosmetics = require(Shared.Cosmetics)

local CourseBuilder = require(script.Parent.CourseBuilder)
local PlayerData = require(script.Parent.PlayerData)
local Purchases = require(script.Parent.Purchases)

local TEMPLATE = {
	Coins = 0,
	Summits = 0,
	BestStage = 0,
	LastSummitDay = -1,
	Streak = 0,
	OwnedTrails = {},
	EquippedTrail = "",
	Purchases = {},
}

local data = PlayerData.new(Config.DataStoreName, TEMPLATE)

-- Remotes (server -> client state only; the client never tells us its stage)
local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
local stateEvent = Instance.new("RemoteEvent")
stateEvent.Name = "State"
stateEvent.Parent = remotes
local toastEvent = Instance.new("RemoteEvent")
toastEvent.Name = "Toast"
toastEvent.Parent = remotes
local shopFunction = Instance.new("RemoteFunction")
shopFunction.Name = "Shop"
shopFunction.Parent = remotes
remotes.Parent = ReplicatedStorage

-- Course for today
local day = Course.dailySeed(os.time())
local platforms = Course.generate(day, Config.StageCount, Config.CheckpointEvery, Config.StartPosition)
local built = CourseBuilder.build(platforms, Config.StageCount)
ReplicatedStorage:SetAttribute("Day", day)
ReplicatedStorage:SetAttribute("StageCount", Config.StageCount)

-- Per-session run state
type Run = { checkpoint: number, startedAt: number, assisted: boolean, lastCheckpointAt: number }
local runs: { [Player]: Run } = {}

local function coinMultiplier(player: Player): number
	return if Purchases.ownsPass(player, Config.GamePasses.DoubleCoins) then 2 else 1
end

local function pushState(player: Player)
	local profile = data:get(player)
	local run = runs[player]
	if not profile or not run then
		return
	end
	stateEvent:FireClient(player, {
		checkpoint = run.checkpoint,
		coins = profile.Coins,
		summits = profile.Summits,
		startedAt = run.startedAt,
		assisted = run.assisted,
		day = day,
		streak = profile.Streak,
		owned = profile.OwnedTrails,
		equipped = profile.EquippedTrail,
		featured = Cosmetics.featured(day),
		products = Config.DevProducts,
		passes = Config.GamePasses,
	})
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		(ls:FindFirstChild("Stage") :: IntValue).Value = run.checkpoint;
		(ls:FindFirstChild("Coins") :: IntValue).Value = profile.Coins
	end
end

-- Trails: two attachments on the root part + a Trail between them.
local function applyTrail(player: Player)
	local profile = data:get(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not profile or not root then
		return
	end
	local old = root:FindFirstChild("SkyTrail")
	if old then
		old:Destroy()
	end
	local trail = Cosmetics.get(profile.EquippedTrail)
	if not trail then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "SkyTrail"
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0.9, 0)
	a0.Parent = root
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.9, 0)
	a1.Parent = root
	local t = Instance.new("Trail")
	t.Attachment0 = a0
	t.Attachment1 = a1
	t.Lifetime = 0.6
	t.LightEmission = 0.6
	t.FaceCamera = true
	local keypoints = {}
	for i, c in trail.colors do
		table.insert(keypoints, ColorSequenceKeypoint.new((i - 1) / math.max(#trail.colors - 1, 1), c))
	end
	if #keypoints == 1 then
		table.insert(keypoints, ColorSequenceKeypoint.new(1, trail.colors[1]))
	end
	t.Color = ColorSequence.new(keypoints)
	t.Transparency = NumberSequence.new(0.1, 1)
	t.Parent = folder
	-- Keep the attachments with the folder so one Destroy removes everything.
	a0.Name = "SkyTrailA0"
	a1.Name = "SkyTrailA1"
	folder.Parent = root
	folder.Destroying:Connect(function()
		a0:Destroy()
		a1:Destroy()
	end)
end

local function sendToCheckpoint(player: Player)
	local run = runs[player]
	local character = player.Character
	if not run or not character then
		return
	end
	local part = built.parts[run.checkpoint]
	if part then
		character:PivotTo(CFrame.new(part.Position + Vector3.new(0, 4, 0)))
	end
end

local function startRun(player: Player)
	runs[player] = { checkpoint = 0, startedAt = os.time(), assisted = false, lastCheckpointAt = os.clock() }
	sendToCheckpoint(player)
	pushState(player)
end

-- Daily speed leaderboard
local board: OrderedDataStore? = nil
pcall(function()
	board = DataStoreService:GetOrderedDataStore(Config.LeaderboardPrefix .. tostring(day))
end)

local function submitTime(player: Player, seconds: number)
	local store = board
	if not store then
		return
	end
	pcall(function()
		store:UpdateAsync(tostring(player.UserId), function(old: number?)
			if old and old <= seconds then
				return nil
			end
			return seconds
		end)
	end)
end

local function onSummit(player: Player)
	local profile = data:get(player)
	local run = runs[player]
	if not profile or not run then
		return
	end
	local seconds = os.time() - run.startedAt
	local mult = coinMultiplier(player)
	local reward = Config.SummitCoins
	if profile.LastSummitDay ~= day then
		reward += Config.DailyFirstSummitBonus
		profile.Streak = Cosmetics.nextStreak(profile.LastSummitDay, profile.Streak, day)
		profile.LastSummitDay = day
		for _, t in Cosmetics.Trails do
			if t.streakRequired and profile.Streak >= t.streakRequired and not profile.OwnedTrails[t.id] then
				profile.OwnedTrails[t.id] = true
				toastEvent:FireClient(player, `{profile.Streak}-day streak! Unlocked the {t.name} trail`)
			end
		end
	end
	profile.Coins += reward * mult
	profile.Summits += 1
	profile.BestStage = math.max(profile.BestStage, Config.StageCount)
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		(ls:FindFirstChild("Summits") :: IntValue).Value = profile.Summits
	end
	if not run.assisted then
		task.spawn(submitTime, player, seconds)
		toastEvent:FireClient(player, `Summit in {seconds}s! +{reward * mult} coins`)
	else
		toastEvent:FireClient(player, `Summit! +{reward * mult} coins (skips used, not ranked)`)
	end
	task.wait(3)
	if player.Parent then
		startRun(player)
	end
end

-- Stage detection: server-side Touched on checkpoint/summit parts only.
local touchDebounce: { [Player]: number } = {}
for index, part in built.parts do
	local kind = part:GetAttribute("Kind")
	if kind == "checkpoint" or kind == "summit" then
		part.Touched:Connect(function(hit)
			local character = hit.Parent
			local player = character and Players:GetPlayerFromCharacter(character)
			if not player then
				return
			end
			local run = runs[player]
			local profile = data:get(player)
			if not run or not profile or index <= run.checkpoint then
				return
			end
			-- Anti-skip: you can only advance one checkpoint at a time.
			if index > run.checkpoint + Config.CheckpointEvery then
				return
			end
			local now = os.clock()
			if (touchDebounce[player] or 0) > now - 0.3 then
				return
			end
			touchDebounce[player] = now
			-- Anti-teleport: 10 platforms can't be climbed faster than this. A skip
			-- (which sets lastCheckpointAt) also counts as arriving at that checkpoint.
			if now - run.lastCheckpointAt < Config.MinSecondsPerCheckpoint then
				return
			end
			run.lastCheckpointAt = now

			if kind == "summit" then
				run.checkpoint = index
				task.spawn(onSummit, player)
				return
			end
			run.checkpoint = index
			profile.Coins += Config.CoinsPerCheckpoint * coinMultiplier(player)
			profile.BestStage = math.max(profile.BestStage, index)
			pushState(player)
		end)
	end
end

-- Fall recovery: no deaths, just a quick return to your checkpoint.
task.spawn(function()
	while true do
		task.wait(0.4)
		for player, run in runs do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local part = built.parts[run.checkpoint]
			if root and part and root.Position.Y < part.Position.Y - Config.FallDistance then
				sendToCheckpoint(player)
			end
		end
	end
end)

-- Shop: buy / equip trails. Validate everything; the client only asks.
local shopCooldown: { [Player]: number } = {}
shopFunction.OnServerInvoke = function(player: Player, action: unknown, id: unknown): (boolean, string)
	local now = os.clock()
	if (shopCooldown[player] or 0) > now - 0.25 then
		return false, "Slow down"
	end
	shopCooldown[player] = now
	if type(action) ~= "string" or type(id) ~= "string" or #id > 32 then
		return false, "Bad request"
	end
	local profile = data:get(player)
	if not profile then
		return false, "Still loading"
	end
	if action == "equip" then
		if id ~= "" and not profile.OwnedTrails[id] then
			return false, "You don't own that"
		end
		profile.EquippedTrail = id
		applyTrail(player)
		pushState(player)
		return true, "Equipped"
	elseif action == "buy" then
		local trail = Cosmetics.get(id)
		if not trail then
			return false, "Unknown trail"
		end
		if profile.OwnedTrails[id] then
			return false, "Already owned"
		end
		if not Cosmetics.onSale(trail, day) then
			return false, "Not in the shop today"
		end
		if profile.Coins < trail.price then
			return false, `Need {trail.price - profile.Coins} more coins`
		end
		profile.Coins -= trail.price
		profile.OwnedTrails[id] = true
		profile.EquippedTrail = id
		applyTrail(player)
		pushState(player)
		return true, `Bought {trail.name}!`
	end
	return false, "Bad request"
end

-- Purchases
local handlers: { [number]: Purchases.Handler } = {}
if Config.DevProducts.SkipCheckpoint ~= 0 then
	handlers[Config.DevProducts.SkipCheckpoint] = function(player, _profile)
		local run = runs[player]
		if not run then
			return false
		end
		local nextCp = math.min(run.checkpoint + Config.CheckpointEvery, Config.StageCount - 1)
		nextCp = Course.checkpointFor(nextCp, Config.CheckpointEvery)
		if nextCp <= run.checkpoint then
			-- No checkpoint left to skip to (last section or summit). Refusing would make
			-- Roblox retry the receipt forever, so give coins instead of nothing.
			_profile.Coins += Config.SkipFallbackCoins
			return function()
				toastEvent:FireClient(player, `No checkpoint left to skip to: +{Config.SkipFallbackCoins} coins instead`)
				pushState(player)
			end
		end
		return function()
			run.checkpoint = math.max(run.checkpoint, nextCp)
			run.assisted = true
			run.lastCheckpointAt = os.clock()
			sendToCheckpoint(player)
			pushState(player)
		end
	end
end
if Config.DevProducts.CoinPack ~= 0 then
	handlers[Config.DevProducts.CoinPack] = function(player, profile)
		profile.Coins += Config.CoinPackAmount
		return function()
			pushState(player)
		end
	end
end
Purchases.init(data, handlers, function(player)
	toastEvent:FireClient(player, "Thanks! Double coins is active.")
end)

-- Player lifecycle
local function onPlayerAdded(player: Player)
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	for _, name in { "Stage", "Coins", "Summits" } do
		local v = Instance.new("IntValue")
		v.Name = name
		v.Parent = ls
	end
	ls.Parent = player

	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("HumanoidRootPart")
		task.defer(sendToCheckpoint, player)
		task.defer(applyTrail, player)
	end)

	local profile = data:load(player)
	if not profile then
		return
	end
	(ls:FindFirstChild("Summits") :: IntValue).Value = profile.Summits
	-- A missed day breaks the streak (shown as 0 until the next summit).
	if profile.LastSummitDay < day - 1 then
		profile.Streak = 0
	end
	startRun(player)
	applyTrail(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in Players:GetPlayers() do
	task.spawn(onPlayerAdded, p)
end

Players.PlayerRemoving:Connect(function(player)
	runs[player] = nil
	touchDebounce[player] = nil
	shopCooldown[player] = nil
	data:release(player)
end)

data:startAutosave(Config.AutosaveSeconds)

-- Leaderboard board near the start
local function buildBoard(): TextLabel
	local start = built.parts[0]
	local boardPart = Instance.new("Part")
	boardPart.Name = "SpeedBoard"
	boardPart.Anchored = true
	boardPart.Size = Vector3.new(14, 10, 1)
	boardPart.CFrame = CFrame.new(start.Position + Vector3.new(0, 6, -10))
	boardPart.Material = Enum.Material.SmoothPlastic
	boardPart.Color = Color3.fromRGB(25, 25, 35)
	boardPart.Parent = built.model
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.CanvasSize = Vector2.new(700, 500)
	gui.Parent = boardPart
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.TextColor3 = Color3.new(1, 1, 1)
	text.Font = Enum.Font.GothamBold
	text.TextSize = 30
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.Text = "Today's fastest summits\n(loading...)"
	text.Parent = gui
	return text
end

local boardText = buildBoard()

-- "In the shop today" billboard beside the start: the daily limited trails, plus a
-- countdown to the next rotation. Scarcity people can see is what makes them come back.
do
	local start = built.parts[0]
	local sign = Instance.new("Part")
	sign.Name = "TodaysTrails"
	sign.Anchored = true
	sign.Size = Vector3.new(12, 7, 1)
	sign.CFrame = CFrame.new(start.Position + Vector3.new(-14, 5, -6)) * CFrame.Angles(0, math.rad(35), 0)
	sign.Material = Enum.Material.SmoothPlastic
	sign.Color = Color3.fromRGB(35, 20, 45)
	sign.Parent = built.model
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.CanvasSize = Vector2.new(600, 350)
	gui.LightInfluence = 0
	gui.Parent = sign
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.TextColor3 = Color3.fromRGB(255, 225, 140)
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.Parent = gui
	local names = {}
	for _, id in Cosmetics.featured(day) do
		local t = Cosmetics.get(id)
		if t then
			table.insert(names, `{t.name} ({t.rarity})`)
		end
	end
	task.spawn(function()
		while sign.Parent do
			local left = math.max(0, (day + 1) * 86400 - os.time())
			text.Text = `LIMITED TRAILS TODAY\n{table.concat(names, "\n")}\nGone in {left // 3600}h {(left % 3600) // 60}m`
			task.wait(30)
		end
	end)
end
local nameCache: { [number]: string } = {}
task.spawn(function()
	while true do
		local store = board
		if store then
			local ok, pages = pcall(function()
				return store:GetSortedAsync(true, 10)
			end)
			if ok and pages then
				local lines = { "Today's fastest summits" }
				for rank, entry in pages:GetCurrentPage() do
					local userId = tonumber(entry.key) or 0
					local name = nameCache[userId]
					if not name then
						local okName, result = pcall(Players.GetNameFromUserIdAsync, Players, userId)
						name = if okName then result else "?"
						nameCache[userId] = name
					end
					table.insert(lines, `{rank}. {name}  {entry.value}s`)
				end
				if #lines == 1 then
					table.insert(lines, "No summits yet. Be first!")
				end
				boardText.Text = table.concat(lines, "\n")
			end
		end
		task.wait(60)
	end
end)

-- At UTC midnight, tell players a new tower exists. New servers build it; this
-- one keeps yesterday's so nobody is yanked mid-run.
task.spawn(function()
	while true do
		task.wait(30)
		local today = Course.dailySeed(os.time())
		if today ~= day then
			toastEvent:FireAllClients("A new tower has grown! Rejoin to climb today's seed.")
			break
		end
	end
end)
