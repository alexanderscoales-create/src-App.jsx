--!strict
-- Glow Garden: a cosy idle game. Grow six glowing pods on your own plot, fill
-- your lantern, upgrade, then Bloom (rebirth) for a permanent multiplier.
-- Every action goes through server-side ProximityPrompts, so there are no
-- client->server remotes to exploit.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Economy = require(Shared.Economy)

local PlayerData = require(script.Parent.PlayerData)
local Purchases = require(script.Parent.Purchases)

local TEMPLATE = {
	Glow = 0,
	Stored = 0, -- in the lantern, not yet collected
	Pods = { 0, 0, 0, 0, 0, 0 },
	Blooms = 0,
	EarnedThisBloom = 0,
	LifetimeGlow = 0,
	LastSeen = 0,
	Purchases = {},
}

local data = PlayerData.new(Config.DataStoreName, TEMPLATE)

local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
local stateEvent = Instance.new("RemoteEvent")
stateEvent.Name = "State"
stateEvent.Parent = remotes
local toastEvent = Instance.new("RemoteEvent")
toastEvent.Name = "Toast"
toastEvent.Parent = remotes
remotes.Parent = ReplicatedStorage

local POD_COLORS = {
	Color3.fromRGB(120, 255, 170),
	Color3.fromRGB(110, 210, 255),
	Color3.fromRGB(190, 140, 255),
	Color3.fromRGB(255, 140, 210),
	Color3.fromRGB(255, 200, 100),
	Color3.fromRGB(255, 255, 255),
}
local POD_NAMES = { "Moss Bulb", "Dew Lily", "Dusk Fern", "Petal Lamp", "Sun Seed", "Star Bloom" }

type Plot = {
	index: number,
	model: Model,
	owner: Player?,
	pods: { BasePart },
	podPrompts: { ProximityPrompt },
	podLabels: { TextLabel },
	lantern: BasePart,
	lanternPrompt: ProximityPrompt,
	lanternLabel: TextLabel,
	treePrompt: ProximityPrompt,
	sign: TextLabel,
}

local plots: { Plot } = {}
-- Set once refreshPlot/pushState exist (they are defined after the plots are built).
local refreshPlotLater: (Plot, Player) -> () = function() end
local plotOf: { [Player]: Plot } = {}

local function billboard(parent: BasePart, offsetY: number, size: number): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(200, size)
	gui.StudsOffset = Vector3.new(0, offsetY, 0)
	gui.MaxDistance = 80
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBold
	t.TextScaled = true
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextStrokeTransparency = 0.4
	t.Parent = gui
	gui.Parent = parent
	return t
end

local function prompt(parent: BasePart, action: string, object: string): ProximityPrompt
	local p = Instance.new("ProximityPrompt")
	p.ActionText = action
	p.ObjectText = object
	p.HoldDuration = 0
	p.MaxActivationDistance = 10
	p.RequiresLineOfSight = false
	p.Parent = parent
	return p
end

local function part(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do
		(p :: any)[k] = v
	end
	return p
end

-- Build all plots once at startup.
for i = 1, Config.MaxPlots do
	local angle = (i - 1) / Config.MaxPlots * math.pi * 2
	local center = Vector3.new(math.cos(angle) * Config.PlotRadius, 0.5, math.sin(angle) * Config.PlotRadius)
	local facing = CFrame.lookAt(center, Vector3.new(0, 0.5, 0))

	local model = Instance.new("Model")
	model.Name = `Plot{i}`

	local base = part({
		Name = "Base",
		Size = Vector3.new(44, 1, 44),
		CFrame = facing,
		Material = Enum.Material.Grass,
		Color = Color3.fromRGB(60, 90, 70),
		Parent = model,
	})
	local sign = billboard(base, 12, 50)
	sign.Text = "Free plot: walk in to claim"

	local claim = part({
		Name = "ClaimPad",
		Size = Vector3.new(8, 0.4, 8),
		CFrame = facing * CFrame.new(0, 0.7, -16),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(255, 240, 160),
		Parent = model,
	})

	local pods: { BasePart } = {}
	local podPrompts: { ProximityPrompt } = {}
	local podLabels: { TextLabel } = {}
	for podIndex = 1, Economy.POD_COUNT do
		local col = (podIndex - 1) % 3
		local row = math.floor((podIndex - 1) / 3)
		local pod = part({
			Name = `Pod{podIndex}`,
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(3, 3, 3),
			CFrame = facing * CFrame.new((col - 1) * 11, 2, row * 11 - 2),
			Material = Enum.Material.Glass,
			Color = Color3.fromRGB(70, 70, 80),
			Transparency = 0.4,
			Parent = model,
		})
		local light = Instance.new("PointLight")
		light.Color = POD_COLORS[podIndex]
		light.Range = 0
		light.Parent = pod
		table.insert(pods, pod)
		table.insert(podPrompts, prompt(pod, "Unlock", POD_NAMES[podIndex]))
		table.insert(podLabels, billboard(pod, 4, 46))
	end

	local lantern = part({
		Name = "Lantern",
		Size = Vector3.new(4, 7, 4),
		CFrame = facing * CFrame.new(-16, 4, 16),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(255, 230, 150),
		Transparency = 0.3,
		Parent = model,
	})
	local lanternLabel = billboard(lantern, 6, 50)

	local tree = part({
		Name = "BloomTree",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(10, 3, 3),
		CFrame = facing * CFrame.new(16, 5, 16) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Wood,
		Color = Color3.fromRGB(120, 80, 60),
		Parent = model,
	})
	local canopy = part({
		Name = "Canopy",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(9, 9, 9),
		CFrame = facing * CFrame.new(16, 12, 16),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(255, 160, 220),
		Transparency = 0.2,
		Parent = model,
	})
	local _ = canopy

	model.Parent = Workspace

	local plot: Plot = {
		index = i,
		model = model,
		owner = nil,
		pods = pods,
		podPrompts = podPrompts,
		podLabels = podLabels,
		lantern = lantern,
		lanternPrompt = prompt(lantern, "Collect", "Lantern"),
		lanternLabel = lanternLabel,
		treePrompt = prompt(tree, "Bloom", "Bloom Tree"),
		sign = sign,
	}
	table.insert(plots, plot)

	claim.Touched:Connect(function(hit)
		local character = hit.Parent
		local player = character and Players:GetPlayerFromCharacter(character)
		if player and plot.owner == nil and plotOf[player] == nil and data:get(player) then
			plot.owner = player
			plotOf[player] = plot
			sign.Text = `{player.DisplayName}'s Garden`
			toastEvent:FireClient(player, "This garden is yours! Unlock your first pod.")
			refreshPlotLater(plot, player)
		end
	end)
end

local function boost(player: Player): number
	return if Purchases.ownsPass(player, Config.GamePasses.DoubleGlow) then 2 else 1
end

local function rateOf(player: Player, profile: { [string]: any }): number
	return Economy.totalRate(profile.Pods, profile.Blooms, boost(player))
end

local function capacity(player: Player, profile: { [string]: any }): number
	return math.max(50, rateOf(player, profile) * Economy.STORAGE_SECONDS)
end

local function refreshPlot(plot: Plot)
	local player = plot.owner
	local profile = player and data:get(player)
	for podIndex, pod in plot.pods do
		local level = if profile then profile.Pods[podIndex] else 0
		local light = pod:FindFirstChildOfClass("PointLight") :: PointLight
		local p = plot.podPrompts[podIndex]
		if level > 0 then
			pod.Color = POD_COLORS[podIndex]
			pod.Material = Enum.Material.Neon
			pod.Transparency = 0.1
			local s = 3 + math.min(level, 100) * 0.06
			pod.Size = Vector3.new(s, s, s)
			light.Range = 8 + math.min(level, 60) * 0.2
			p.ActionText = `Upgrade ({Economy.format(Economy.upgradeCost(podIndex, level))})`
			plot.podLabels[podIndex].Text = `{POD_NAMES[podIndex]} Lv {level}\n+{Economy.format(Economy.podRate(podIndex, level))}/s`
		else
			pod.Color = Color3.fromRGB(70, 70, 80)
			pod.Material = Enum.Material.Glass
			pod.Transparency = 0.4
			pod.Size = Vector3.new(3, 3, 3)
			light.Range = 0
			p.ActionText = `Unlock ({Economy.format(Economy.upgradeCost(podIndex, 0))})`
			plot.podLabels[podIndex].Text = POD_NAMES[podIndex]
		end
		p.Enabled = profile ~= nil
	end
	plot.lanternPrompt.Enabled = profile ~= nil
	plot.treePrompt.Enabled = profile ~= nil
	if player and profile then
		local threshold = Economy.bloomThreshold(profile.Blooms)
		plot.treePrompt.ActionText = if profile.EarnedThisBloom >= threshold
			then `Bloom! (x{Economy.bloomMultiplier(profile.Blooms + 1)})`
			else `Bloom at {Economy.format(threshold)}`
	else
		plot.lanternLabel.Text = ""
	end
end

local function pushState(player: Player)
	local profile = data:get(player)
	if not profile then
		return
	end
	stateEvent:FireClient(player, {
		glow = profile.Glow,
		stored = profile.Stored,
		capacity = capacity(player, profile),
		rate = rateOf(player, profile),
		blooms = profile.Blooms,
		earnedThisBloom = profile.EarnedThisBloom,
		bloomThreshold = Economy.bloomThreshold(profile.Blooms),
		hasPlot = plotOf[player] ~= nil,
		products = Config.DevProducts,
		passes = Config.GamePasses,
	})
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		(ls:FindFirstChild("Glow") :: StringValue).Value = Economy.format(profile.Glow);
		(ls:FindFirstChild("Blooms") :: IntValue).Value = profile.Blooms
	end
end

local function addGlow(profile: { [string]: any }, amount: number)
	profile.Glow += amount
	profile.EarnedThisBloom += amount
	profile.LifetimeGlow += amount
end

local function ownerOf(plot: Plot, player: Player): { [string]: any }?
	if plot.owner ~= player then
		return nil
	end
	return data:get(player)
end

refreshPlotLater = function(plot: Plot, player: Player)
	refreshPlot(plot)
	pushState(player)
end

-- Wire prompts (server-side: Triggered gives us the real player)
for _, plot in plots do
	for podIndex, p in plot.podPrompts do
		p.Triggered:Connect(function(player)
			local profile = ownerOf(plot, player)
			if not profile then
				toastEvent:FireClient(player, "That's someone else's garden.")
				return
			end
			local level = profile.Pods[podIndex]
			local cost = Economy.upgradeCost(podIndex, level)
			if profile.Glow < cost then
				toastEvent:FireClient(player, `Need {Economy.format(cost - profile.Glow)} more glow`)
				return
			end
			profile.Glow -= cost
			profile.Pods[podIndex] = level + 1
			refreshPlot(plot)
			pushState(player)
		end)
	end

	plot.lanternPrompt.Triggered:Connect(function(player)
		local profile = ownerOf(plot, player)
		if not profile or profile.Stored < 1 then
			return
		end
		local amount = math.floor(profile.Stored)
		profile.Stored -= amount
		addGlow(profile, amount)
		toastEvent:FireClient(player, `+{Economy.format(amount)} glow`)
		refreshPlot(plot)
		pushState(player)
	end)

	plot.treePrompt.Triggered:Connect(function(player)
		local profile = ownerOf(plot, player)
		if not profile then
			return
		end
		local threshold = Economy.bloomThreshold(profile.Blooms)
		if profile.EarnedThisBloom < threshold then
			toastEvent:FireClient(player, `Earn {Economy.format(threshold - profile.EarnedThisBloom)} more glow to Bloom`)
			return
		end
		profile.Blooms += 1
		profile.Glow = 0
		profile.Stored = 0
		profile.EarnedThisBloom = 0
		profile.Pods = { 0, 0, 0, 0, 0, 0 }
		toastEvent:FireClient(player, `Your garden Bloomed! Permanent x{Economy.bloomMultiplier(profile.Blooms)} glow`)
		refreshPlot(plot)
		pushState(player)
	end)
end

-- Production tick
task.spawn(function()
	while true do
		task.wait(Config.TickSeconds)
		for player, plot in plotOf do
			local profile = data:get(player)
			if profile then
				profile.LastSeen = os.time()
				local produced = rateOf(player, profile) * Config.TickSeconds
				if Purchases.ownsPass(player, Config.GamePasses.AutoCollect) then
					addGlow(profile, produced + profile.Stored)
					profile.Stored = 0
				else
					profile.Stored = math.min(profile.Stored + produced, capacity(player, profile))
				end
				local cap = capacity(player, profile)
				plot.lanternLabel.Text = `{Economy.format(profile.Stored)} / {Economy.format(cap)}`
				plot.lantern.Transparency = 0.6 - 0.5 * math.clamp(profile.Stored / cap, 0, 1)
				pushState(player)
			end
		end
	end
end)

-- Purchases
local handlers: { [number]: Purchases.Handler } = {}
if Config.DevProducts.GlowPack ~= 0 then
	handlers[Config.DevProducts.GlowPack] = function(player, profile)
		local amount = math.max(Config.GlowPackMinimum, math.floor(rateOf(player, profile) * Config.GlowPackMinutes * 60))
		addGlow(profile, amount)
		return function()
			toastEvent:FireClient(player, `+{Economy.format(amount)} glow. Thank you!`)
			pushState(player)
		end
	end
end
Purchases.init(data, handlers, function(player)
	toastEvent:FireClient(player, "Pass activated. Thank you!")
	pushState(player)
end)

-- Lifecycle
local function onPlayerAdded(player: Player)
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	local glow = Instance.new("StringValue")
	glow.Name = "Glow"
	glow.Parent = ls
	local blooms = Instance.new("IntValue")
	blooms.Name = "Blooms"
	blooms.Parent = ls
	ls.Parent = player

	local profile = data:load(player)
	if not profile then
		return
	end

	if profile.LastSeen > 0 then
		local away = os.time() - profile.LastSeen
		local earned = Economy.offlineEarnings(Economy.totalRate(profile.Pods, profile.Blooms, 1), away)
		if earned > 0 then
			addGlow(profile, earned)
			task.delay(4, function()
				toastEvent:FireClient(player, `Welcome back! Your garden grew {Economy.format(earned)} glow while you were away.`)
			end)
		end
	end
	profile.LastSeen = os.time()

	-- Auto-assign a free plot; the claim pads are for anyone who arrives when one frees up.
	for _, plot in plots do
		if plot.owner == nil then
			plot.owner = player
			plotOf[player] = plot
			plot.sign.Text = `{player.DisplayName}'s Garden`
			break
		end
	end
	local plot = plotOf[player]
	if plot then
		refreshPlot(plot)
		local function moveToPlot(character: Model)
			character:WaitForChild("HumanoidRootPart")
			task.defer(function()
				character:PivotTo(plot.model:GetPivot() * CFrame.new(0, 5, -16))
			end)
		end
		player.CharacterAdded:Connect(moveToPlot)
		if player.Character then
			moveToPlot(player.Character)
		end
	else
		toastEvent:FireClient(player, "All gardens are taken. Stand on a glowing pad when one frees up.")
	end
	pushState(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in Players:GetPlayers() do
	task.spawn(onPlayerAdded, p)
end

Players.PlayerRemoving:Connect(function(player)
	local profile = data:get(player)
	if profile then
		profile.LastSeen = os.time()
	end
	local plot = plotOf[player]
	if plot then
		plot.owner = nil
		plotOf[player] = nil
		plot.sign.Text = "Free plot: walk in to claim"
		refreshPlot(plot)
	end
	data:release(player)
end)

data:startAutosave(Config.AutosaveSeconds)
