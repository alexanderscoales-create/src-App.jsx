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
local buyCharmFunction = remotes:WaitForChild("BuyCharm") :: RemoteFunction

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

-- Starter quest card, under the main panel
local questCard = Instance.new("Frame")
questCard.Size = UDim2.fromOffset(280, 58)
questCard.Position = UDim2.fromOffset(12, 248)
questCard.BackgroundColor3 = Color3.fromRGB(60, 44, 18)
questCard.BackgroundTransparency = 0.1
questCard.Visible = false
questCard.Parent = gui
corner(questCard, 12)
local questTitle = label(questCard, UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 6), 12, Color3.fromRGB(255, 200, 110))
local questText = label(questCard, UDim2.new(1, -24, 0, 32), UDim2.fromOffset(12, 22), 14)
questText.TextWrapped = true
questText.TextYAlignment = Enum.TextYAlignment.Top

local store = Instance.new("Frame")
-- Sized by its buttons (up to seven), and centred on the right edge whatever the count.
store.Size = UDim2.fromOffset(170, 0)
store.AutomaticSize = Enum.AutomaticSize.Y
store.AnchorPoint = Vector2.new(1, 0.5)
store.Position = UDim2.new(1, -12, 0.5, 0)
store.BackgroundTransparency = 1
store.Parent = gui
local list = Instance.new("UIListLayout")
list.SortOrder = Enum.SortOrder.LayoutOrder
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

local summonButton = storeButton("Summon Starfall", Color3.fromRGB(120, 80, 220), function()
	if state and state.products.SummonStarfall ~= 0 then
		MarketplaceService:PromptProductPurchase(player, state.products.SummonStarfall)
	end
end)
summonButton.LayoutOrder = -1

local starterButton = storeButton("Starter Pack", Color3.fromRGB(230, 90, 90), function()
	if state and state.products.StarterPack ~= 0 and not state.starterPackBought then
		MarketplaceService:PromptProductPurchase(player, state.products.StarterPack)
	end
end)
starterButton.LayoutOrder = -3

local restockButton = storeButton("Restock cart", Color3.fromRGB(200, 120, 60), function()
	if state and state.products.RestockCart ~= 0 then
		MarketplaceService:PromptProductPurchase(player, state.products.RestockCart)
	end
end)

-- Charm Cart panel
local RARITY: { [string]: Color3 } = {
	Common = Color3.fromRGB(180, 180, 190),
	Rare = Color3.fromRGB(90, 160, 255),
	Epic = Color3.fromRGB(190, 100, 255),
	Legendary = Color3.fromRGB(255, 190, 60),
}
local cartPanel = Instance.new("Frame")
cartPanel.Size = UDim2.fromOffset(400, 330)
cartPanel.Position = UDim2.new(0.5, -200, 0.5, -165)
cartPanel.BackgroundColor3 = Color3.fromRGB(22, 22, 34)
cartPanel.Visible = false
cartPanel.Parent = gui
corner(cartPanel, 16)
local cartTitle = label(cartPanel, UDim2.new(1, -70, 0, 32), UDim2.fromOffset(16, 10), 22)
local cartSub = label(cartPanel, UDim2.new(1, -32, 0, 16), UDim2.fromOffset(16, 42), 13, Color3.fromRGB(190, 190, 210))
local closeCart = Instance.new("TextButton")
closeCart.Size = UDim2.fromOffset(34, 34)
closeCart.Position = UDim2.new(1, -44, 0, 10)
closeCart.Text = "X"
closeCart.Font = Enum.Font.GothamBlack
closeCart.TextSize = 16
closeCart.TextColor3 = Color3.new(1, 1, 1)
closeCart.BackgroundColor3 = Color3.fromRGB(60, 60, 80)
closeCart.Parent = cartPanel
corner(closeCart, 8)
closeCart.Activated:Connect(function()
	cartPanel.Visible = false
end)
local cartList = Instance.new("Frame")
cartList.Size = UDim2.new(1, -24, 1, -72)
cartList.Position = UDim2.fromOffset(12, 66)
cartList.BackgroundTransparency = 1
cartList.Parent = cartPanel
local cartLayout = Instance.new("UIListLayout")
cartLayout.SortOrder = Enum.SortOrder.LayoutOrder
cartLayout.Padding = UDim.new(0, 6)
cartLayout.Parent = cartList

local showMessage: (string) -> () = function() end

local cartKey = "\0" -- sentinel: never equals a real key (even an empty cart)
local cartButtons: { [string]: { button: TextButton, price: number } } = {}

local function renderCart()
	if not state or not cartPanel.Visible then
		return
	end
	cartTitle.Text = "Charm Cart"
	cartSub.Text = `Your charms: {state.charmCount} · +{math.floor((state.charmMultiplier - 1) * 100 + 0.5)}% glow forever`
	-- Rebuilding rows every second would eat clicks (press on one button, release on
	-- its replacement), so rebuild only when the stock or ownership changes.
	local parts = {}
	for _, item in state.cart.items do
		table.insert(parts, `{item.id}:{if item.owned then 1 else 0}`)
	end
	local key = table.concat(parts, ",")
	if key == cartKey then
		for _, item in state.cart.items do
			local entry = cartButtons[item.id]
			if entry and not item.owned then
				entry.button.Text = `✦ {Economy.format(item.price)}`
				entry.button.BackgroundColor3 = if state.glow >= item.price then Color3.fromRGB(60, 170, 120) else Color3.fromRGB(70, 80, 75)
			end
		end
		return
	end
	cartKey = key
	table.clear(cartButtons)
	for _, child in cartList:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	for i, item in state.cart.items do
		local row = Instance.new("Frame")
		row.LayoutOrder = i
		row.Size = UDim2.new(1, 0, 0, 56)
		row.BackgroundColor3 = Color3.fromRGB(34, 34, 50)
		row.Parent = cartList
		corner(row, 10)
		local stroke = Instance.new("UIStroke")
		stroke.Color = RARITY[item.rarity] or Color3.new(1, 1, 1)
		stroke.Thickness = if item.rarity == "Legendary" then 2 else 1
		stroke.Parent = row
		local n = label(row, UDim2.new(1, -150, 0, 22), UDim2.fromOffset(12, 6), 17)
		n.Text = item.name
		local r = label(row, UDim2.new(1, -150, 0, 18), UDim2.fromOffset(12, 30), 13, RARITY[item.rarity])
		r.Text = `{item.rarity} · +{math.floor(item.bonus * 100)}% glow`
		local b = Instance.new("TextButton")
		b.Size = UDim2.fromOffset(120, 38)
		b.Position = UDim2.new(1, -130, 0, 9)
		b.Font = Enum.Font.GothamBlack
		b.TextSize = 15
		b.TextColor3 = Color3.new(1, 1, 1)
		b.Parent = row
		corner(b, 8)
		if item.owned then
			b.Text = "Owned"
			b.BackgroundColor3 = Color3.fromRGB(60, 110, 80)
			b.AutoButtonColor = false
		else
			b.Text = `✦ {Economy.format(item.price)}`
			b.BackgroundColor3 = if state.glow >= item.price then Color3.fromRGB(60, 170, 120) else Color3.fromRGB(70, 80, 75)
			cartButtons[item.id] = { button = b, price = item.price }
			local id = item.id
			b.Activated:Connect(function()
				local ok, success, message = pcall(function()
					return buyCharmFunction:InvokeServer(id)
				end)
				if ok and type(message) == "string" then
					showMessage(message)
				end
				local _ = success
			end)
		end
	end
end

local cartButton = storeButton("Charm Cart", Color3.fromRGB(150, 110, 60), function()
	cartPanel.Visible = not cartPanel.Visible
	cartKey = "\0" -- force a fresh build when opened
	renderCart()
end)
cartButton.LayoutOrder = -2
cartButton.Visible = true

-- Starfall banner (top centre)
local banner = Instance.new("TextLabel")
banner.Size = UDim2.fromOffset(420, 40)
banner.Position = UDim2.new(0.5, -210, 0, 8)
banner.BackgroundColor3 = Color3.fromRGB(90, 60, 170)
banner.BackgroundTransparency = 0.15
banner.Font = Enum.Font.GothamBlack
banner.TextSize = 18
banner.TextColor3 = Color3.new(1, 1, 1)
banner.Visible = false
banner.Parent = gui
corner(banner, 12)
local starfallEndsAt = 0
task.spawn(function()
	while true do
		task.wait(0.5)
		local left = math.max(0, math.floor(starfallEndsAt - os.clock()))
		banner.Visible = left > 0
		if left > 0 then
			banner.Text = `★ STARFALL x2 glow · pods may mutate · {left}s`
		end
	end
end)

local toast = label(gui, UDim2.new(0, 600, 0, 44), UDim2.new(0.5, -300, 0.2, 0), 26)
toast.TextXAlignment = Enum.TextXAlignment.Center
toast.TextTransparency = 1
toast.TextStrokeTransparency = 1
local toastToken = 0
showMessage = function(message: string)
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
end
toastEvent.OnClientEvent:Connect(showMessage)

stateEvent.OnClientEvent:Connect(function(s)
	state = s
	starfallEndsAt = os.clock() + (s.starfallEndsIn or 0)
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
	summonButton.Visible = s.products.SummonStarfall ~= 0 and s.canBuyRandom
	restockButton.Visible = s.products.RestockCart ~= 0 and s.canBuyRandom
	starterButton.Visible = s.products.StarterPack ~= 0 and not s.starterPackBought
	questCard.Visible = s.quest ~= nil
	if s.quest then
		questTitle.Text = `Quest {s.quest.step} of {s.quest.total}  ·  reward {Economy.format(s.quest.reward)} glow`
		questText.Text = s.quest.text
	end
	local left = math.floor(s.cart.restockIn)
	cartButton.Text = string.format("Charm Cart %d:%02d", left // 60, left % 60)
	renderCart()
end)
