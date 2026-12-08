--!strict
-- Glow Garden: a cosy idle game. Grow six glowing pods on your own plot, fill
-- your lantern, upgrade, then Bloom (rebirth) for a permanent multiplier.
-- Every action goes through server-side ProximityPrompts, so there are no
-- client->server remotes to exploit.

local DataStoreService = game:GetService("DataStoreService")
local Debris = game:GetService("Debris")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Economy = require(Shared.Economy)
local Charms = require(Shared.Charms)

local PlayerData = require(script.Parent.PlayerData)
local Purchases = require(script.Parent.Purchases)

local TEMPLATE = {
	Glow = Economy.baseCost(1), -- exactly enough to unlock the first pod (0 would softlock: no pods, no income)
	Stored = 0, -- in the lantern, not yet collected
	Pods = { 0, 0, 0, 0, 0, 0 },
	Charms = {}, -- [charmId] = true; survives Bloom
	StarterPackBought = false,
	QuestIndex = 1, -- next starter quest (see QUESTS); past the end = all done
	QuestCollected = false,
	QuestStarfall = false,
	LastGiftDay = -1, -- days since epoch (UTC) of the last daily gift
	GiftStreak = 0,
	Mutations = {}, -- [tostring(podIndex)] = "Starlit" | "Radiant" | "Celestial"; survives Bloom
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
local buyCharmFunction = Instance.new("RemoteFunction")
buyCharmFunction.Name = "BuyCharm"
buyCharmFunction.Parent = remotes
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
	facing: CFrame,
	owner: Player?,
	pods: { BasePart },
	podPrompts: { ProximityPrompt },
	podLabels: { TextLabel },
	lantern: BasePart,
	lanternPrompt: ProximityPrompt,
	lanternLabel: TextLabel,
	treePrompt: ProximityPrompt,
	waterPrompt: ProximityPrompt,
	sign: TextLabel,
}

-- Defined with the leaderboard further down; used when a player leaves.
local submitScore: (Player) -> ()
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
		facing = facing,
		owner = nil,
		pods = pods,
		podPrompts = podPrompts,
		podLabels = podLabels,
		lantern = lantern,
		lanternPrompt = prompt(lantern, "Collect", "Lantern"),
		lanternLabel = lanternLabel,
		treePrompt = prompt(tree, "Bloom", "Bloom Tree"),
		waterPrompt = prompt(part({
			Name = "WateringCan",
			Size = Vector3.new(2, 2, 3),
			CFrame = facing * CFrame.new(7, 1.5, -18),
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(90, 170, 200),
			Parent = model,
		}), "Water this garden", "Watering can"),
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

-- Watering: a visitor waters someone else's garden and both get a temporary boost.
local wateredUntil: { [Player]: number } = {}
local lastWatered: { [Player]: number } = {}

local function boost(player: Player): number
	local pass = if Purchases.ownsPass(player, Config.GamePasses.DoubleGlow) then 2 else 1
	local water = if (wateredUntil[player] or 0) > os.clock() then Config.WaterBoost else 1
	return pass * water
end

-- Starfall: server-wide event. Natural every few minutes, or summoned by a purchase.
local starfallEndsAt = 0
-- First Starfall comes ~4 minutes after the server starts (new players should see the
-- game's best moment early), then every StarfallEverySeconds after each one ends.
local lastStarfallEnded = os.clock() - math.max(0, Config.StarfallEverySeconds - Config.FirstStarfallSeconds)

local function starfallActive(): boolean
	return os.clock() < starfallEndsAt
end

local function rateOf(player: Player, profile: { [string]: any }): number
	local event = if starfallActive() then Economy.STARFALL_BOOST else 1
	return Economy.totalRate(profile.Pods, profile.Blooms, boost(player), profile.Mutations) * event * Charms.multiplier(profile.Charms)
end

-- UK (and other) rules: paid items with random outcomes are restricted for some
-- players. Summon Starfall (random mutation rolls) and Restock (random stock) are
-- only offered to players whose policy allows it.
local randomAllowed: { [Player]: boolean } = {}
local function canBuyRandom(player: Player): boolean
	local cached = randomAllowed[player]
	if cached ~= nil then
		return cached
	end
	local ok, info = pcall(PolicyService.GetPolicyInfoForPlayerAsync, PolicyService, player)
	-- Fail closed: if we can't tell, don't offer it.
	local allowed = ok and type(info) == "table" and info.ArePaidRandomItemsRestricted == false
	randomAllowed[player] = allowed
	return allowed
end

-- Lantern size uses the rate *without* the Starfall boost; otherwise capacity
-- would halve when an event ends and clip glow players already earned.
local function capacity(player: Player, profile: { [string]: any }): number
	local base = Economy.totalRate(profile.Pods, profile.Blooms, boost(player), profile.Mutations) * Charms.multiplier(profile.Charms)
	return math.max(50, base * Economy.STORAGE_SECONDS, profile.Stored)
end

local function refreshPlot(plot: Plot)
	local player = plot.owner
	local profile = player and data:get(player)
	for podIndex, pod in plot.pods do
		local level = if profile then profile.Pods[podIndex] else 0
		local light = pod:FindFirstChildOfClass("PointLight") :: PointLight
		local p = plot.podPrompts[podIndex]
		local mutation = if profile then profile.Mutations[tostring(podIndex)] else nil
		local sparkle = pod:FindFirstChild("MutationSparkle") :: ParticleEmitter?
		if mutation and level > 0 then
			if not sparkle then
				local e = Instance.new("ParticleEmitter")
				e.Name = "MutationSparkle"
				e.Rate = 8
				e.Lifetime = NumberRange.new(0.8, 1.4)
				e.Speed = NumberRange.new(1, 3)
				e.LightEmission = 1
				e.Parent = pod
				sparkle = e
			end
			local tint = if mutation == "Celestial" then Color3.fromRGB(255, 240, 150) elseif mutation == "Radiant" then Color3.fromRGB(255, 150, 240) else Color3.fromRGB(170, 220, 255)
			;(sparkle :: ParticleEmitter).Color = ColorSequence.new(tint)
		elseif sparkle then
			sparkle:Destroy()
		end
		if level > 0 then
			pod.Color = POD_COLORS[podIndex]
			pod.Material = Enum.Material.Neon
			pod.Transparency = 0.1
			local s = 3 + math.min(level, 100) * 0.06
			pod.Size = Vector3.new(s, s, s)
			light.Range = 8 + math.min(level, 60) * 0.2
			p.ActionText = `Upgrade ({Economy.format(Economy.upgradeCost(podIndex, level))})`
			local prefix = if mutation then `{mutation} ` else ""
			local podRate = Economy.podRate(podIndex, level) * Economy.mutationMultiplier(mutation)
			plot.podLabels[podIndex].Text = `{prefix}{POD_NAMES[podIndex]} Lv {level}\n+{Economy.format(podRate)}/s`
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

-- Charm Cart: shared stock for the whole server, restocked on a timer.
local cartStock: { string } = {}
local cartRestockAt = 0
local rng = Random.new()

local function cartStateFor(player: Player, profile: { [string]: any })
	local items = {}
	local rate = math.max(Economy.totalRate(profile.Pods, profile.Blooms, 1, profile.Mutations), 0.5)
	for _, id in cartStock do
		local charm = Charms.get(id)
		if charm then
			table.insert(items, {
				id = id,
				name = charm.name,
				rarity = charm.rarity,
				bonus = charm.bonus,
				price = Charms.price(charm, rate),
				owned = profile.Charms[id] == true,
			})
		end
	end
	return { items = items, restockIn = math.max(0, cartRestockAt - os.clock()) }
end

-- Starter quests: a goal and a reward for each of the first few minutes, so new
-- players learn every feature and never sit waiting with nothing to aim for.
type Quest = { text: string, reward: number, done: ({ [string]: any }) -> boolean }
local QUESTS: { Quest } = {
	{ text = "Unlock your first pod: walk up to it and press E", reward = 25, done = function(p)
		return p.Pods[1] >= 1
	end },
	{ text = "Collect the glow from your Lantern", reward = 40, done = function(p)
		return p.QuestCollected
	end },
	{ text = "Grow your Moss Bulb to level 5", reward = 120, done = function(p)
		return p.Pods[1] >= 5
	end },
	{ text = "Unlock the Dew Lily (second pod)", reward = 300, done = function(p)
		return p.Pods[2] >= 1
	end },
	{ text = "Buy a charm from the Charm Cart in the middle", reward = 500, done = function(p)
		return Charms.ownedCount(p.Charms) >= 1
	end },
	{ text = "Be in your garden during a Starfall", reward = 1000, done = function(p)
		return p.QuestStarfall
	end },
	{ text = "Bloom your garden at the Bloom Tree", reward = 1500, done = function(p) -- below the Epic charm floor (3,000), so it can't skip progression
		return p.Blooms >= 1
	end },
}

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
		starfallEndsIn = math.max(0, starfallEndsAt - os.clock()),
		canBuyRandom = canBuyRandom(player),
		charmsOwned = profile.Charms,
		charmCount = Charms.ownedCount(profile.Charms),
		charmMultiplier = Charms.multiplier(profile.Charms),
		cart = cartStateFor(player, profile),
		starterPackBought = profile.StarterPackBought,
		quest = if QUESTS[profile.QuestIndex]
			then { text = QUESTS[profile.QuestIndex].text, reward = QUESTS[profile.QuestIndex].reward, step = profile.QuestIndex, total = #QUESTS }
			else nil,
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

local function updateSign(plot: Plot)
	local player = plot.owner
	local profile = player and data:get(player)
	if not player or not profile then
		return
	end
	local mutations = 0
	for _ in profile.Mutations do
		mutations += 1
	end
	plot.sign.Text = `{player.DisplayName}'s Garden\n✦ {Charms.ownedCount(profile.Charms)}/{#Charms.List} charms · ★ {mutations} mutations · Bloom {profile.Blooms}`
end

-- Never leave a player with no pods and too little glow to unlock one (softlock),
-- e.g. old saves from before the starting-glow fix, or charms bought first.
local function ensureNotStuck(profile: { [string]: any })
	for _, level in profile.Pods do
		if level > 0 then
			return
		end
	end
	if profile.Glow < Economy.baseCost(1) and profile.Stored < 1 then
		profile.Glow = Economy.baseCost(1)
	end
end

local function checkQuests(player: Player, profile: { [string]: any })
	local quest = QUESTS[profile.QuestIndex]
	-- One quest per check, so each reward gets its own message.
	if quest and quest.done(profile) then
		profile.QuestIndex += 1
		addGlow(profile, quest.reward)
		toastEvent:FireClient(player, `Quest done! +{Economy.format(quest.reward)} glow`)
	end
end

local function ownerOf(plot: Plot, player: Player): { [string]: any }?
	if plot.owner ~= player then
		return nil
	end
	return data:get(player)
end

refreshPlotLater = function(plot: Plot, player: Player)
	refreshPlot(plot)
	updateSign(plot)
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
		if not profile then
			return
		end
		if profile.Stored < 1 then
			toastEvent:FireClient(player, "Your lantern is still filling. Try again in a moment.")
			return
		end
		local amount = math.floor(profile.Stored)
		profile.Stored -= amount
		addGlow(profile, amount)
		profile.QuestCollected = true
		toastEvent:FireClient(player, `+{Economy.format(amount)} glow`)
		refreshPlot(plot)
		pushState(player)
	end)

	plot.waterPrompt.Triggered:Connect(function(player)
		local owner = plot.owner
		if not owner or not data:get(player) or not data:get(owner) then
			return
		end
		if owner == player then
			toastEvent:FireClient(player, "Water a friend's garden: you both get +10% glow for 5 minutes")
			return
		end
		local now = os.clock()
		local wait = Config.WaterCooldownSeconds - (now - (lastWatered[player] or -math.huge))
		if wait > 0 then
			toastEvent:FireClient(player, `Your watering can refills in {math.ceil(wait / 60)} min`)
			return
		end
		lastWatered[player] = now
		for _, p in { player, owner } do
			-- Extends on repeat watering, capped at 3 boosts' worth (30 minutes max).
			wateredUntil[p] = math.min(math.max(wateredUntil[p] or 0, now) + Config.WaterBoostSeconds, now + 3 * Config.WaterBoostSeconds)
		end
		toastEvent:FireClient(player, `You watered {owner.DisplayName}'s garden: +10% glow for you both!`)
		toastEvent:FireClient(owner, `{player.DisplayName} watered your garden: +10% glow for you both!`)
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
		profile.Glow = Economy.baseCost(1) -- seed glow so the reset garden can restart
		profile.Stored = 0
		profile.EarnedThisBloom = 0
		profile.Pods = { 0, 0, 0, 0, 0, 0 }
		toastEvent:FireClient(player, `Your garden Bloomed! Permanent x{Economy.bloomMultiplier(profile.Blooms)} glow`)
		refreshPlot(plot)
		updateSign(plot)
		pushState(player)
	end)
end

local ORIGINAL_AMBIENT = Lighting.Ambient
local ORIGINAL_OUTDOOR = Lighting.OutdoorAmbient

local function startStarfall(seconds: number, summonedBy: string?)
	local now = os.clock()
	starfallEndsAt = math.max(starfallEndsAt, now) + seconds
	Lighting.Ambient = Color3.fromRGB(110, 80, 170)
	Lighting.OutdoorAmbient = Color3.fromRGB(120, 90, 190)
	local message = if summonedBy
		then `{summonedBy} summoned a STARFALL! x{Economy.STARFALL_BOOST} glow for everyone, and pods may mutate!`
		else `A STARFALL has begun! x{Economy.STARFALL_BOOST} glow, and pods may mutate!`
	toastEvent:FireAllClients(message)
end

-- Falling-star visuals + end-of-event cleanup + natural cadence.
task.spawn(function()
	local wasActive = false
	while true do
		task.wait(0.25)
		local active = starfallActive()
		if active then
			wasActive = true
			local angle = math.random() * math.pi * 2
			local radius = math.random() * (Config.PlotRadius + 30)
			local star = Instance.new("Part")
			star.Anchored = false
			star.CanCollide = false
			star.CanQuery = false
			star.CanTouch = false
			star.Shape = Enum.PartType.Ball
			star.Size = Vector3.new(0.8, 0.8, 0.8)
			star.Material = Enum.Material.Neon
			star.Color = Color3.fromRGB(255, 240, 200)
			star.Position = Vector3.new(math.cos(angle) * radius, 140, math.sin(angle) * radius)
			star.AssemblyLinearVelocity = Vector3.new(math.random(-20, 20), -60, math.random(-20, 20))
			star.Parent = Workspace
			Debris:AddItem(star, 3)
		elseif wasActive then
			wasActive = false
			lastStarfallEnded = os.clock()
			Lighting.Ambient = ORIGINAL_AMBIENT
			Lighting.OutdoorAmbient = ORIGINAL_OUTDOOR
			toastEvent:FireAllClients("The Starfall has faded. Next one soon...")
		elseif os.clock() - lastStarfallEnded >= Config.StarfallEverySeconds and #Players:GetPlayers() > 0 then
			startStarfall(Config.StarfallDurationSeconds, nil)
		end
	end
end)

-- Cart: build the stall in the middle of the map.
local cartPart = part({
	Name = "CharmCart",
	Size = Vector3.new(10, 6, 6),
	CFrame = CFrame.new(0, 3.5, 0),
	Material = Enum.Material.Wood,
	Color = Color3.fromRGB(150, 100, 70),
	Parent = Workspace,
})
local cartLabel = billboard(cartPart, 6, 70)

local function restockCart(byName: string?)
	local month = (os.date("!*t") :: any).month
	cartStock = Charms.rollStock(function()
		return rng:NextNumber()
	end, month)
	cartRestockAt = os.clock() + Charms.RESTOCK_SECONDS
	local best = "Common"
	local order = { Common = 1, Rare = 2, Epic = 3, Legendary = 4 }
	local names = {}
	for _, id in cartStock do
		local c = Charms.get(id)
		if c then
			table.insert(names, c.name)
			if order[c.rarity] > order[best] then
				best = c.rarity
			end
		end
	end
	if byName then
		toastEvent:FireAllClients(`{byName} restocked the Charm Cart for everyone!`)
	elseif best == "Legendary" or best == "Epic" then
		toastEvent:FireAllClients(`The Charm Cart restocked with a {best} charm!`)
	end
	for _, p in Players:GetPlayers() do
		pushState(p)
	end
end
restockCart(nil)

task.spawn(function()
	while true do
		task.wait(1)
		if os.clock() >= cartRestockAt then
			restockCart(nil)
		end
		local left = math.max(0, math.floor(cartRestockAt - os.clock()))
		local names = {}
		for _, id in cartStock do
			local c = Charms.get(id)
			if c then
				table.insert(names, `{c.name} ({c.rarity})`)
			end
		end
		cartLabel.Text = `CHARM CART · restock in {string.format("%d:%02d", left // 60, left % 60)}\n{table.concat(names, " · ")}`
	end
end)

local charmCooldown: { [Player]: number } = {}
buyCharmFunction.OnServerInvoke = function(player: Player, id: unknown): (boolean, string)
	local now = os.clock()
	if (charmCooldown[player] or 0) > now - 0.3 then
		return false, "Slow down"
	end
	charmCooldown[player] = now
	if type(id) ~= "string" or #id > 32 then
		return false, "Bad request"
	end
	local profile = data:get(player)
	local charm = Charms.get(id)
	if not profile or not charm then
		return false, "Not available"
	end
	if not table.find(cartStock, id) then
		return false, "Not in the cart right now"
	end
	if profile.Charms[id] then
		return false, "You already have this charm"
	end
	local rate = math.max(Economy.totalRate(profile.Pods, profile.Blooms, 1, profile.Mutations), 0.5)
	local price = Charms.price(charm, rate)
	if profile.Glow < price then
		return false, `Need {Economy.format(price - profile.Glow)} more glow`
	end
	profile.Glow -= price
	profile.Charms[id] = true
	ensureNotStuck(profile)
	if charm.rarity == "Legendary" or charm.rarity == "Epic" then
		toastEvent:FireAllClients(`{player.DisplayName} got the {charm.rarity} {charm.name}!`)
	end
	local plot = plotOf[player]
	if plot then
		updateSign(plot)
	end
	pushState(player)
	return true, `{charm.name}: +{math.floor(charm.bonus * 100)}% glow forever`
end

-- Production tick
task.spawn(function()
	-- One player's tick. Run under pcall so an error for one player can never stop
	-- production for the whole server.
	local function tickPlayer(player: Player, plot: Plot)
		local profile = data:get(player)
		if not profile then
			return
		end
		profile.LastSeen = os.time()
		local produced = rateOf(player, profile) * Config.TickSeconds
		if starfallActive() then
			for podIndex, level in profile.Pods do
				if level > 0 and math.random() < Economy.MUTATION_CHANCE_PER_SECOND * Config.TickSeconds then
					local key = tostring(podIndex)
					local before = profile.Mutations[key]
					local after = Economy.nextMutation(before)
					if after ~= before then
						profile.Mutations[key] = after
						toastEvent:FireAllClients(`{player.DisplayName}'s {POD_NAMES[podIndex]} mutated: {after}!`)
						refreshPlot(plot)
						updateSign(plot)
					end
				end
			end
		end
		if starfallActive() then
			profile.QuestStarfall = true
		end
		if Purchases.ownsPass(player, Config.GamePasses.AutoCollect) then
			addGlow(profile, produced + profile.Stored)
			profile.Stored = 0
			profile.QuestCollected = true -- auto-collect owners never press the lantern
		else
			profile.Stored = math.min(profile.Stored + produced, capacity(player, profile))
		end
		local cap = capacity(player, profile)
		plot.lanternLabel.Text = `{Economy.format(profile.Stored)} / {Economy.format(cap)}`
		plot.lantern.Transparency = 0.6 - 0.5 * math.clamp(profile.Stored / cap, 0, 1)
		checkQuests(player, profile)
		pushState(player)
	end

	while true do
		task.wait(Config.TickSeconds)
		for player, plot in plotOf do
			local ok, err = pcall(tickPlayer, player, plot)
			if not ok then
				warn(`[GlowGarden] tick failed for {player.Name}: {err}`)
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
if Config.DevProducts.StarterPack ~= 0 then
	handlers[Config.DevProducts.StarterPack] = function(player, profile)
		-- Fixed, known contents (not a paid random item). If someone somehow buys it
		-- twice (e.g. two prompts), the second still grants the glow part.
		local amount = math.max(Config.StarterGlowMinimum, math.floor(rateOf(player, profile) * Config.StarterGlowMinutes * 60))
		addGlow(profile, amount)
		local charmId = if profile.Charms[Charms.STARTER_CHARM] then "dew" else Charms.STARTER_CHARM
		profile.Charms[charmId] = true
		profile.StarterPackBought = true
		return function()
			local charm = Charms.get(charmId)
			toastEvent:FireClient(player, `Starter Pack: +{Economy.format(amount)} glow and the {if charm then charm.name else "Rare"} charm!`)
			local plot = plotOf[player]
			if plot then
				updateSign(plot)
			end
			pushState(player)
		end
	end
end
-- Random-outcome products. The buttons are hidden for restricted players, but an
-- exploiter can still prompt the purchase, so the server checks too. Refusing a
-- receipt makes Roblox retry it forever, so a restricted buyer gets a fixed,
-- non-random Glow Pack equivalent instead.
local function glowPackInstead(player: Player, profile: { [string]: any }): () -> ()
	local amount = math.max(Config.GlowPackMinimum, math.floor(rateOf(player, profile) * Config.GlowPackMinutes * 60))
	addGlow(profile, amount)
	return function()
		toastEvent:FireClient(player, `+{Economy.format(amount)} glow`)
		pushState(player)
	end
end
if Config.DevProducts.RestockCart ~= 0 then
	handlers[Config.DevProducts.RestockCart] = function(player, profile)
		if not canBuyRandom(player) then
			return glowPackInstead(player, profile)
		end
		return function()
			restockCart(player.DisplayName)
		end
	end
end
if Config.DevProducts.SummonStarfall ~= 0 then
	handlers[Config.DevProducts.SummonStarfall] = function(player, profile)
		if not canBuyRandom(player) then
			return glowPackInstead(player, profile)
		end
		return function()
			startStarfall(Config.StarfallDurationSeconds, player.DisplayName)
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

	task.spawn(canBuyRandom, player) -- warm the policy cache off the tick loop
	local profile = data:load(player)
	if not profile then
		return
	end

	if profile.LastSeen > 0 then
		local away = os.time() - profile.LastSeen
		local earned = Economy.offlineEarnings(Economy.totalRate(profile.Pods, profile.Blooms, 1, profile.Mutations) * Charms.multiplier(profile.Charms), away)
		if earned > 0 then
			addGlow(profile, earned)
			task.delay(4, function()
				toastEvent:FireClient(player, `Welcome back! Your garden grew {Economy.format(earned)} glow while you were away.`)
			end)
		end
	end
	profile.LastSeen = os.time()
	ensureNotStuck(profile)

	-- Daily gift (once per UTC day), bigger on a streak.
	local today = math.floor(os.time() / 86400)
	if profile.LastGiftDay ~= today then
		profile.GiftStreak = Economy.nextGiftStreak(profile.LastGiftDay, profile.GiftStreak, today)
		profile.LastGiftDay = today
		local rate = Economy.totalRate(profile.Pods, profile.Blooms, 1, profile.Mutations) * Charms.multiplier(profile.Charms)
		local gift = Economy.giftAmount(rate, profile.GiftStreak)
		addGlow(profile, gift)
		local streak = profile.GiftStreak
		task.delay(7, function()
			local tail = if streak < Economy.GIFT_MAX_STREAK then ` Come back tomorrow for day {streak + 1}!` else " Max streak!"
			toastEvent:FireClient(player, `Daily gift, day {streak}: +{Economy.format(gift)} glow.{tail}`)
		end)
	end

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
		updateSign(plot)
		local function moveToPlot(character: Model)
			character:WaitForChild("HumanoidRootPart")
			task.defer(function()
				-- In front of the plot, beside the claim pad, facing the garden.
				character:PivotTo(plot.facing * CFrame.new(0, 4, -12) * CFrame.Angles(0, math.pi, 0))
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
	task.spawn(submitScore, player) -- final score before the profile is released
	randomAllowed[player] = nil
	charmCooldown[player] = nil
	wateredUntil[player] = nil
	lastWatered[player] = nil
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

-- All-time "Brightest Gardens" board: social flex, and a reason to keep blooming.
local lifetimeBoard: OrderedDataStore? = nil
pcall(function()
	lifetimeBoard = DataStoreService:GetOrderedDataStore(Config.LeaderboardName)
end)
local MAX_SCORE = 9e15 -- OrderedDataStore holds integers; cap well inside the safe range

local boardPart = part({
	Name = "BrightestGardens",
	Size = Vector3.new(16, 11, 1),
	CFrame = CFrame.new(0, 13, -14),
	Material = Enum.Material.SmoothPlastic,
	Color = Color3.fromRGB(25, 22, 40),
	Parent = Workspace,
})
local boardGui = Instance.new("SurfaceGui")
boardGui.Face = Enum.NormalId.Back
boardGui.CanvasSize = Vector2.new(800, 550)
boardGui.Parent = boardPart
local boardText = Instance.new("TextLabel")
boardText.Size = UDim2.fromScale(1, 1)
boardText.BackgroundTransparency = 1
boardText.TextColor3 = Color3.fromRGB(255, 240, 200)
boardText.Font = Enum.Font.GothamBold
boardText.TextSize = 34
boardText.TextXAlignment = Enum.TextXAlignment.Left
boardText.TextYAlignment = Enum.TextYAlignment.Top
boardText.Text = "  Brightest Gardens (all time)\n  loading..."
boardText.Parent = boardGui

boardGui.LightInfluence = 0 -- stay readable at night

-- Never lower a stored score (e.g. if a profile ever loads empty).
submitScore = function(p: Player)
	local store = lifetimeBoard
	local profile = data:get(p)
	if not store or not profile then
		return
	end
	local score = math.floor(math.min(profile.LifetimeGlow, MAX_SCORE))
	pcall(function()
		store:UpdateAsync(tostring(p.UserId), function(old: number?)
			if old and old >= score then
				return nil
			end
			return score
		end)
	end)
end

local nameCache: { [number]: string } = {}
task.spawn(function()
	while true do
		local store = lifetimeBoard
		if store then
			-- Submit everyone in this server, then read the top 10.
			for _, p in Players:GetPlayers() do
				submitScore(p)
			end
			local ok, pages = pcall(function()
				return store:GetSortedAsync(false, 10)
			end)
			if ok and pages then
				local lines = { "  Brightest Gardens (all time)" }
				for rank, entry in pages:GetCurrentPage() do
					local userId = tonumber(entry.key) or 0
					local name = nameCache[userId]
					if not name then
						local okName, result = pcall(Players.GetNameFromUserIdAsync, Players, userId)
						name = if okName then result else "?"
						if okName then
							nameCache[userId] = name -- don't cache failures (throttling)
						end
					end
					table.insert(lines, `  {rank}. {name}   ✦ {Economy.format(entry.value)}`)
				end
				if #lines == 1 then
					table.insert(lines, "  Be the first!")
				end
				boardText.Text = table.concat(lines, "\n")
			end
		end
		task.wait(90)
	end
end)
