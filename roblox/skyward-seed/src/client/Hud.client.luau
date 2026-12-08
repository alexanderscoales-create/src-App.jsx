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
store.Size = UDim2.fromOffset(170, 160)
store.Position = UDim2.new(1, -182, 0.5, -80)
store.BackgroundTransparency = 1
store.Parent = gui
local layout = Instance.new("UIListLayout")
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

-- Toasts
local toast = textLabel(gui, UDim2.new(0, 520, 0, 50), UDim2.new(0.5, -260, 0.22, 0), 28)
toast.TextTransparency = 1
toast.TextStrokeTransparency = 1
toastEvent.OnClientEvent:Connect(function(message: string)
	toast.Text = message
	toast.TextTransparency = 0
	toast.TextStrokeTransparency = 0.4
	task.delay(3, function()
		TweenService:Create(toast, TweenInfo.new(0.6), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	end)
end)

local stageCount = ReplicatedStorage:GetAttribute("StageCount") or 100

stateEvent.OnClientEvent:Connect(function(newState)
	local prevCheckpoint = state and state.checkpoint or 0
	state = newState
	stageText.Text = `Checkpoint {newState.checkpoint} / {stageCount}`
	TweenService:Create(fill, TweenInfo.new(0.35), { Size = UDim2.fromScale(newState.checkpoint / stageCount, 1) }):Play()
	coinsText.Text = `● {newState.coins}`
	skipButton.Visible = newState.products.SkipCheckpoint ~= 0
	coinButton.Visible = newState.products.CoinPack ~= 0
	doubleButton.Visible = newState.passes.DoubleCoins ~= 0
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
