--!strict
-- HUD: checkpoint progress, run timer, coins, store buttons, toasts.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local stateEvent = remotes:WaitForChild("State") :: RemoteEvent
local toastEvent = remotes:WaitForChild("Toast") :: RemoteEvent
local shopFunction = remotes:WaitForChild("Shop") :: RemoteFunction
local Cosmetics = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Cosmetics"))

local gui = Instance.new("ScreenGui")
gui.Name = "SkywardHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(inst: GuiObject, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = inst
end

local function textLabel(parent: Instance, size: UDim2, pos: UDim2, textSize: number): TextLabel
	local t = Instance.new("TextLabel")
	t.Size = size
	t.Position = pos
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBold
	t.TextSize = textSize
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextStrokeTransparency = 0.5
	t.Parent = parent
	return t
end

-- Top bar
local top = Instance.new("Frame")
top.Size = UDim2.new(0, 360, 0, 64)
top.Position = UDim2.new(0.5, -180, 0, 8)
top.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
top.BackgroundTransparency = 0.25
top.Parent = gui
corner(top, 14)

local stageText = textLabel(top, UDim2.new(1, -20, 0, 26), UDim2.fromOffset(10, 4), 22)
stageText.Text = "Checkpoint 0"
local bar = Instance.new("Frame")
bar.Size = UDim2.new(1, -20, 0, 8)
bar.Position = UDim2.fromOffset(10, 34)
bar.BackgroundColor3 = Color3.fromRGB(60, 60, 80)
bar.Parent = top
corner(bar, 4)
local fill = Instance.new("Frame")
fill.Size = UDim2.fromScale(0, 1)
fill.BackgroundColor3 = Color3.fromRGB(120, 230, 140)
fill.Parent = bar
corner(fill, 4)
local timerText = textLabel(top, UDim2.new(1, -20, 0, 16), UDim2.fromOffset(10, 44), 14)
timerText.TextColor3 = Color3.fromRGB(200, 200, 220)

-- Coins (left)
local coinsText = textLabel(gui, UDim2.fromOffset(200, 36), UDim2.new(0, 12, 0, 80), 24)
coinsText.TextXAlignment = Enum.TextXAlignment.Left
coinsText.TextColor3 = Color3.fromRGB(255, 220, 90)

-- Store buttons (right)
local store = Instance.new("Frame")
-- Sized by its buttons, and centred on the right edge whatever the count.
store.Size = UDim2.fromOffset(170, 0)
store.AutomaticSize = Enum.AutomaticSize.Y
store.AnchorPoint = Vector2.new(1, 0.5)
store.Position = UDim2.new(1, -12, 0.5, 0)
store.BackgroundTransparency = 1
store.Parent = gui
local layout = Instance.new("UIListLayout")
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Padding = UDim.new(0, 8)
layout.Parent = store

local function storeButton(text: string, color: Color3, onClick: () -> ()): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 44)
	b.BackgroundColor3 = color
	b.Font = Enum.Font.GothamBlack
	b.TextSize = 18
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = text
	b.Visible = false
	b.Parent = store
	corner(b, 10)
	b.Activated:Connect(onClick)
	return b
end

local state: any = nil
local showToast: (string) -> () = function() end -- assigned below, once the toast label exists
local skipButton = storeButton("Skip checkpoint", Color3.fromRGB(80, 140, 255), function()
	if state and state.products.SkipCheckpoint ~= 0 then
		MarketplaceService:PromptProductPurchase(player, state.products.SkipCheckpoint)
	end
end)
local coinButton = storeButton("Coin pack", Color3.fromRGB(240, 170, 40), function()
	if state and state.products.CoinPack ~= 0 then
		MarketplaceService:PromptProductPurchase(player, state.products.CoinPack)
	end
end)
local doubleButton = storeButton("2x Coins", Color3.fromRGB(200, 80, 220), function()
	if state and state.passes.DoubleCoins ~= 0 then
		MarketplaceService:PromptGamePassPurchase(player, state.passes.DoubleCoins)
	end
end)

-- Trail shop panel
local RARITY_COLORS: { [string]: Color3 } = {
	Common = Color3.fromRGB(170, 170, 180),
	Rare = Color3.fromRGB(90, 160, 255),
	Epic = Color3.fromRGB(190, 100, 255),
	Legendary = Color3.fromRGB(255, 190, 60),
	Streak = Color3.fromRGB(255, 90, 130),
}

local shopPanel = Instance.new("Frame")
shopPanel.Size = UDim2.fromOffset(420, 430)
shopPanel.Position = UDim2.new(0.5, -210, 0.5, -215)
shopPanel.BackgroundColor3 = Color3.fromRGB(22, 22, 34)
shopPanel.Visible = false
shopPanel.Parent = gui
corner(shopPanel, 16)
local shopTitle = textLabel(shopPanel, UDim2.new(1, -60, 0, 40), UDim2.fromOffset(16, 8), 24)
shopTitle.TextXAlignment = Enum.TextXAlignment.Left
shopTitle.Text = "Trails"
local closeButton = Instance.new("TextButton")
closeButton.Size = UDim2.fromOffset(36, 36)
closeButton.Position = UDim2.new(1, -46, 0, 10)
closeButton.Text = "X"
closeButton.Font = Enum.Font.GothamBlack
closeButton.TextSize = 18
closeButton.TextColor3 = Color3.new(1, 1, 1)
closeButton.BackgroundColor3 = Color3.fromRGB(60, 60, 80)
closeButton.Parent = shopPanel
corner(closeButton, 8)
closeButton.Activated:Connect(function()
	shopPanel.Visible = false
end)
local shopSub = textLabel(shopPanel, UDim2.new(1, -32, 0, 18), UDim2.fromOffset(16, 46), 14)
shopSub.TextXAlignment = Enum.TextXAlignment.Left
shopSub.TextColor3 = Color3.fromRGB(200, 200, 220)
local scroller = Instance.new("ScrollingFrame")
scroller.Size = UDim2.new(1, -24, 1, -80)
scroller.Position = UDim2.fromOffset(12, 70)
scroller.BackgroundTransparency = 1
scroller.ScrollBarThickness = 6
scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroller.CanvasSize = UDim2.new()
scroller.Parent = shopPanel
local rows = Instance.new("UIListLayout")
rows.SortOrder = Enum.SortOrder.LayoutOrder
rows.Padding = UDim.new(0, 6)
rows.Parent = scroller

local renderShop: () -> () = function() end

local function shopRow(trail: any, order: number)
	local s = state
	local owned = s.owned[trail.id] == true
	local equipped = s.equipped == trail.id
	local featured = table.find(s.featured, trail.id) ~= nil
	local row = Instance.new("Frame")
	row.LayoutOrder = order
	row.Size = UDim2.new(1, -8, 0, 54)
	row.BackgroundColor3 = Color3.fromRGB(34, 34, 50)
	row.Parent = scroller
	corner(row, 10)
	local swatch = Instance.new("Frame")
	swatch.Size = UDim2.fromOffset(38, 38)
	swatch.Position = UDim2.fromOffset(8, 8)
	swatch.BackgroundColor3 = Color3.new(1, 1, 1)
	swatch.Parent = row
	corner(swatch, 19)
	local grad = Instance.new("UIGradient")
	local kps = {}
	for i, c in trail.colors do
		table.insert(kps, ColorSequenceKeypoint.new((i - 1) / math.max(#trail.colors - 1, 1), c))
	end
	if #kps == 1 then
		table.insert(kps, ColorSequenceKeypoint.new(1, trail.colors[1]))
	end
	grad.Color = ColorSequence.new(kps)
	grad.Parent = swatch
	local name = textLabel(row, UDim2.new(1, -190, 0, 22), UDim2.fromOffset(56, 6), 17)
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.Text = trail.name
	local tag = textLabel(row, UDim2.new(1, -190, 0, 16), UDim2.fromOffset(56, 30), 13)
	tag.TextXAlignment = Enum.TextXAlignment.Left
	tag.TextColor3 = RARITY_COLORS[trail.rarity] or Color3.new(1, 1, 1)
	if trail.streakRequired then
		tag.Text = `{trail.rarity} · {trail.streakRequired}-day streak`
	elseif trail.limited then
		tag.Text = if featured then `{trail.rarity} · LIMITED: today only` else `{trail.rarity} · not in today's shop`
	else
		tag.Text = trail.rarity
	end
	local button = Instance.new("TextButton")
	button.Size = UDim2.fromOffset(110, 36)
	button.Position = UDim2.new(1, -120, 0, 9)
	button.Font = Enum.Font.GothamBlack
	button.TextSize = 15
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Parent = row
	corner(button, 8)
	if equipped then
		button.Text = "Unequip"
		button.BackgroundColor3 = Color3.fromRGB(90, 90, 110)
	elseif owned then
		button.Text = "Equip"
		button.BackgroundColor3 = Color3.fromRGB(70, 170, 110)
	elseif Cosmetics.onSale(trail, s.day) then
		button.Text = `● {trail.price}`
		button.BackgroundColor3 = if s.coins >= trail.price then Color3.fromRGB(240, 170, 40) else Color3.fromRGB(110, 90, 50)
	else
		button.Text = "Locked"
		button.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
		button.AutoButtonColor = false
	end
	button.Activated:Connect(function()
		local action, id
		if equipped then
			action, id = "equip", ""
		elseif owned then
			action, id = "equip", trail.id
		elseif Cosmetics.onSale(trail, s.day) then
			action, id = "buy", trail.id
		else
			return
		end
		local ok, okResult, message = pcall(function()
			return shopFunction:InvokeServer(action, id)
		end)
		if ok and not okResult and type(message) == "string" then
			showToast(message)
		end
	end)
end

renderShop = function()
	if not state or not shopPanel.Visible then
		return
	end
	for _, child in scroller:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	shopSub.Text = `Streak: {state.streak} day(s)  ·  Limited trails change every day`
	-- Featured first, then owned, then the rest by price.
	local list = table.clone(Cosmetics.Trails)
	local function rank(t: any): number
		if table.find(state.featured, t.id) and not state.owned[t.id] then
			return 0
		end
		if state.owned[t.id] then
			return 1
		end
		return 2
	end
	table.sort(list, function(a, b)
		local ra, rb = rank(a), rank(b)
		if ra ~= rb then
			return ra < rb
		end
		return a.price < b.price
	end)
	for i, trail in list do
		shopRow(trail, i)
	end
end

local trailsButton = storeButton("Trails", Color3.fromRGB(70, 170, 110), function()
	shopPanel.Visible = not shopPanel.Visible
	renderShop()
end)
trailsButton.LayoutOrder = -1

-- Toasts
local toast = textLabel(gui, UDim2.new(0, 520, 0, 50), UDim2.new(0.5, -260, 0.22, 0), 28)
toast.TextTransparency = 1
toast.TextStrokeTransparency = 1
showToast = function(message: string)
	toast.Text = message
	toast.TextTransparency = 0
	toast.TextStrokeTransparency = 0.4
	task.delay(3, function()
		TweenService:Create(toast, TweenInfo.new(0.6), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	end)
end
toastEvent.OnClientEvent:Connect(showToast)

local stageCount = ReplicatedStorage:GetAttribute("StageCount") or 100

stateEvent.OnClientEvent:Connect(function(newState)
	local prevCheckpoint = state and state.checkpoint or 0
	state = newState
	stageText.Text = `Checkpoint {newState.checkpoint} / {stageCount}`
	TweenService:Create(fill, TweenInfo.new(0.35), { Size = UDim2.fromScale(newState.checkpoint / stageCount, 1) }):Play()
	coinsText.Text = `● {newState.coins}`
	-- Hide the skip in the last section, where there is no checkpoint left to skip to.
	skipButton.Visible = newState.products.SkipCheckpoint ~= 0 and newState.checkpoint < stageCount - 10
	coinButton.Visible = newState.products.CoinPack ~= 0
	doubleButton.Visible = newState.passes.DoubleCoins ~= 0
	trailsButton.Visible = true
	renderShop()
	if newState.checkpoint > prevCheckpoint and newState.checkpoint < stageCount then
		toast.Text = `Checkpoint {newState.checkpoint}!`
		toast.TextTransparency = 0
		toast.TextStrokeTransparency = 0.4
		task.delay(1.2, function()
			TweenService:Create(toast, TweenInfo.new(0.5), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end)
	end
end)

-- Run timer. Uses the server's start time so it matches the leaderboard.
RunService.Heartbeat:Connect(function()
	if not state then
		timerText.Text = "Loading..."
		return
	end
	local elapsed = math.max(0, workspace:GetServerTimeNow() - state.startedAt)
	local m = math.floor(elapsed / 60)
	local s = math.floor(elapsed % 60)
	local suffix = if state.assisted then "  (assisted, unranked)" else ""
	timerText.Text = string.format("Day %d  ·  %02d:%02d%s", state.day, m, s, suffix)
end)
