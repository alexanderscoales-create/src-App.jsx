--!strict
-- Idempotent developer-product handling + cached game-pass ownership.
-- Rule: only return PurchaseGranted after the grant is saved. Roblox retries
-- NotProcessedYet receipts later, and the recorded PurchaseId stops double grants.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local Purchases = {}

-- handler(player, profile) mutates the profile and may return a function to run
-- after the save succeeds (e.g. a teleport). Return false to refuse right now.
export type Handler = (Player, { [string]: any }) -> ((() -> ()) | boolean)?

local HISTORY_LIMIT = 100

local passCache: { [Player]: { [number]: boolean } } = {}

function Purchases.ownsPass(player: Player, passId: number): boolean
	if passId == 0 then
		return false
	end
	local cache = passCache[player]
	if not cache then
		cache = {}
		passCache[player] = cache
	end
	if cache[passId] == nil then
		local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, passId)
		if not ok then
			return false -- don't cache failures; try again next time
		end
		cache[passId] = owns
	end
	return cache[passId] == true
end

function Purchases.init(playerData: any, handlers: { [number]: Handler }, onPassBought: ((Player, number) -> ())?)
	MarketplaceService.ProcessReceipt = function(receipt)
		local player = Players:GetPlayerByUserId(receipt.PlayerId)
		local profile = player and playerData:get(player)
		if not player or not profile then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		profile.Purchases = profile.Purchases or {}
		if table.find(profile.Purchases, receipt.PurchaseId) then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end

		local handler = handlers[receipt.ProductId]
		if not handler then
			warn(`[Purchases] No handler for product {receipt.ProductId}`)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		local backup = playerData.deepCopy(profile)
		local ok, after = pcall(handler, player, profile)
		if not ok or after == false then
			if not ok then
				warn(`[Purchases] handler error: {after}`)
			end
			for k in profile do
				profile[k] = nil
			end
			for k, v in backup do
				profile[k] = v
			end
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		table.insert(profile.Purchases, receipt.PurchaseId)
		while #profile.Purchases > HISTORY_LIMIT do
			table.remove(profile.Purchases, 1)
		end

		if not playerData:save(player) then
			for k in profile do
				profile[k] = nil
			end
			for k, v in backup do
				profile[k] = v
			end
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		if type(after) == "function" then
			task.spawn(after)
		end
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		if purchased then
			passCache[player] = passCache[player] or {}
			passCache[player][passId] = true
			if onPassBought then
				onPassBought(player, passId)
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		passCache[player] = nil
	end)
end

return Purchases
