--!strict
-- HUD: wallet, lantern fill, production rate, bloom progress, store, toasts.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy"))

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local stateEvent = remotes:WaitForChild("State") :: RemoteEvent
local toastEvent = remotes:WaitForChild("Toast") :: RemoteEvent

local gui = Instance.new("ScreenGui")
gui.Name = "GlowHud"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(inst: GuiObject, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = inst
end

local function label(parent: Instance, size: UDim2, pos: UDim2, textSize: number, color: Color3?): TextLabel
	local t = Instance.new("TextLabel")
	t.Size = size
	t.Position = pos
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBold
	t.TextSize = textSize
	t.TextColor3 = color or Color3.new(1, 1, 1)
	t.TextStrokeTransparency = 0.6
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.Parent = parent
	return t
end

local function meter(parent: Instance, pos: UDim2, color: Color3): Frame
	local track = Instance.new("Frame")
	track.Size = UDim2.new(1, -24, 0, 10)
	track.Position = pos
	track.BackgroundColor3 = Color3.fromRGB(50, 50, 70)
	track.Parent = parent
	corner(track, 5)
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = color
	fill.Parent = track
	corner(fill, 5)
	return fill
end

local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(280, 170)
panel.Position = UDim2.fromOffset(12, 70)
panel.BackgroundColor3 = Color3.fromRGB(18, 20, 32)
panel.BackgroundTransparency = 0.2
panel.Parent = gui
corner(panel, 14)

local glowText = label(panel, UDim2.new(1, -24, 0, 34), UDim2.fromOffset(12, 8), 30, Color3.fromRGB(170, 255, 200))
local rateText = label(panel, UDim2.new(1, -24, 0, 18), UDim2.fromOffset(12, 42), 16, Color3.fromRGB(200, 210, 230))
local lanternText = label(panel, UDim2.new(1, -24, 0, 18), UDim2.fromOffset(12, 68), 15)
local lanternFill = meter(panel, UDim2.fromOffset(12, 90), Color3.fromRGB(255, 225, 140))
local bloomText = label(panel, UDim2.new(1, -24, 0, 18), UDim2.fromOffset(12, 112), 15)
local bloomFill = meter(panel, UDim2.fromOffset(12, 134), Color3.fromRGB(255, 150, 220))
local hint = label(panel, UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 148), 12, Color3.fromRGB(150, 150, 170))
hint.Text = "Walk up to pods and press E to grow them"

local store = Instance.new("Frame")
store.Size = UDim2.fromOffset(170, 150)
store.Position = UDim2.new(1, -182, 0.5, -75)
store.BackgroundTransparency = 1
store.Parent = gui
local list = Instance.new("UIListLayout")
list.Padding = UDim.new(0, 8)
list.Parent = store

local state: any = nil

local function storeButton(text: string, color: Color3, onClick: () -> ()): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 42)
	b.BackgroundColor3 = color
	b.Font = Enum.Font.GothamBlack
	b.TextSize = 17
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = text
	b.Visible = false
	b.Parent = store
	corner(b, 10)
	b.Activated:Connect(onClick)
	return b
end

local packButton = storeButton("Glow pack", Color3.fromRGB(60, 170, 120), function()
	if state and state.products.GlowPack ~= 0 then
		MarketplaceService:PromptProductPurchase(player, state.products.GlowPack)
	end
end)
local autoButton = storeButton("Auto-collect", Color3.fromRGB(90, 130, 240), function()
	if state and state.passes.AutoCollect ~= 0 then
		MarketplaceService:PromptGamePassPurchase(player, state.passes.AutoCollect)
	end
end)
local doubleButton = storeButton("2x Glow", Color3.fromRGB(200, 90, 210), function()
	if state and state.passes.DoubleGlow ~= 0 then
		MarketplaceService:PromptGamePassPurchase(player, state.passes.DoubleGlow)
	end
end)

local toast = label(gui, UDim2.new(0, 600, 0, 44), UDim2.new(0.5, -300, 0.2, 0), 26)
toast.TextXAlignment = Enum.TextXAlignment.Center
toast.TextTransparency = 1
toast.TextStrokeTransparency = 1
local toastToken = 0
toastEvent.OnClientEvent:Connect(function(message: string)
	toastToken += 1
	local mine = toastToken
	toast.Text = message
	toast.TextTransparency = 0
	toast.TextStrokeTransparency = 0.4
	task.delay(2.5, function()
		if mine == toastToken then
			TweenService:Create(toast, TweenInfo.new(0.5), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
	end)
end)

stateEvent.OnClientEvent:Connect(function(s)
	state = s
	glowText.Text = `✦ {Economy.format(s.glow)}`
	rateText.Text = `{Economy.format(s.rate)} glow / sec  ·  Blooms {s.blooms} (x{Economy.bloomMultiplier(s.blooms)})`
	lanternText.Text = `Lantern {Economy.format(s.stored)} / {Economy.format(s.capacity)}`
	lanternFill.Size = UDim2.fromScale(math.clamp(s.stored / math.max(s.capacity, 1), 0, 1), 1)
	local bloomPct = math.clamp(s.earnedThisBloom / s.bloomThreshold, 0, 1)
	bloomText.Text = if bloomPct >= 1 then "Bloom ready! Visit your tree" else `Bloom {math.floor(bloomPct * 100)}%`
	bloomFill.Size = UDim2.fromScale(bloomPct, 1)
	packButton.Visible = s.products.GlowPack ~= 0
	autoButton.Visible = s.passes.AutoCollect ~= 0
	doubleButton.Visible = s.passes.DoubleGlow ~= 0
end)
