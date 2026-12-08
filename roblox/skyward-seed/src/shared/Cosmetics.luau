--!strict
-- Trails: the coin sink. Pure data + deterministic daily rotation (no Roblox
-- APIs except Color3 values, which the server/client both have).
--
-- Why this earns: coins only matter if they buy something people can show off.
-- "Always" trails give a steady goal; "limited" trails appear in the shop for one
-- UTC day at a time, so players check in daily and buy coin packs when the trail
-- they want is in rotation. Streak trails can't be bought at all: pure status.

local Rng = require(script.Parent.Rng)

export type Rarity = "Common" | "Rare" | "Epic" | "Legendary" | "Streak"

export type Trail = {
	id: string,
	name: string,
	price: number, -- coins; 0 = not purchasable
	rarity: Rarity,
	colors: { Color3 },
	limited: boolean, -- only sold on days it's featured
	streakRequired: number?, -- unlocked free at this summit streak
}

local Cosmetics = {}

Cosmetics.FEATURED_PER_DAY = 2

Cosmetics.Trails = {
	{ id = "ember", name = "Ember", price = 150, rarity = "Common", colors = { Color3.fromRGB(255, 120, 40), Color3.fromRGB(255, 210, 80) }, limited = false },
	{ id = "mint", name = "Mint Breeze", price = 150, rarity = "Common", colors = { Color3.fromRGB(120, 255, 190), Color3.fromRGB(200, 255, 240) }, limited = false },
	{ id = "dusk", name = "Dusk", price = 400, rarity = "Rare", colors = { Color3.fromRGB(255, 150, 90), Color3.fromRGB(120, 90, 255) }, limited = false },
	{ id = "frost", name = "Frostbite", price = 400, rarity = "Rare", colors = { Color3.fromRGB(180, 230, 255), Color3.fromRGB(255, 255, 255) }, limited = false },
	{ id = "aurora", name = "Aurora", price = 1200, rarity = "Epic", colors = { Color3.fromRGB(80, 255, 160), Color3.fromRGB(90, 140, 255), Color3.fromRGB(220, 110, 255) }, limited = true },
	{ id = "solar", name = "Solar Flare", price = 1200, rarity = "Epic", colors = { Color3.fromRGB(255, 240, 120), Color3.fromRGB(255, 90, 40) }, limited = true },
	{ id = "void", name = "Voidwalker", price = 1500, rarity = "Epic", colors = { Color3.fromRGB(30, 0, 60), Color3.fromRGB(170, 60, 255) }, limited = true },
	{ id = "sakura", name = "Sakura Drift", price = 1500, rarity = "Epic", colors = { Color3.fromRGB(255, 180, 220), Color3.fromRGB(255, 240, 250) }, limited = true },
	{ id = "prism", name = "Prism", price = 3500, rarity = "Legendary", colors = { Color3.fromRGB(255, 80, 80), Color3.fromRGB(255, 220, 60), Color3.fromRGB(80, 255, 120), Color3.fromRGB(80, 160, 255), Color3.fromRGB(200, 90, 255) }, limited = true },
	{ id = "comet", name = "Comet Tail", price = 3500, rarity = "Legendary", colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(120, 200, 255), Color3.fromRGB(20, 30, 80) }, limited = true },
	{ id = "streak3", name = "Three-Peat", price = 0, rarity = "Streak", colors = { Color3.fromRGB(255, 215, 80), Color3.fromRGB(255, 255, 255) }, limited = false, streakRequired = 3 },
	{ id = "streak7", name = "Week Warrior", price = 0, rarity = "Streak", colors = { Color3.fromRGB(255, 60, 120), Color3.fromRGB(255, 215, 80) }, limited = false, streakRequired = 7 },
	{ id = "streak30", name = "Skyborn", price = 0, rarity = "Streak", colors = { Color3.fromRGB(150, 230, 255), Color3.fromRGB(255, 215, 80), Color3.fromRGB(255, 255, 255) }, limited = false, streakRequired = 30 },
} :: { Trail }

function Cosmetics.get(id: string): Trail?
	for _, t in Cosmetics.Trails do
		if t.id == id then
			return t
		end
	end
	return nil
end

-- The limited trails on sale today. Same answer on every server.
function Cosmetics.featured(day: number): { string }
	local pool: { string } = {}
	for _, t in Cosmetics.Trails do
		if t.limited then
			table.insert(pool, t.id)
		end
	end
	local rng = Rng.new(day * 7919 + 17)
	local picks: { string } = {}
	for _ = 1, math.min(Cosmetics.FEATURED_PER_DAY, #pool) do
		local i = rng:int(1, #pool)
		table.insert(picks, table.remove(pool, i) :: string)
	end
	return picks
end

-- Can this trail be bought today?
function Cosmetics.onSale(trail: Trail, day: number): boolean
	if trail.price <= 0 then
		return false
	end
	if not trail.limited then
		return true
	end
	return table.find(Cosmetics.featured(day), trail.id) ~= nil
end

-- New streak after summiting on `day`, given the last summit day and streak.
function Cosmetics.nextStreak(lastDay: number, streak: number, day: number): number
	if lastDay == day then
		return streak
	elseif lastDay == day - 1 then
		return streak + 1
	end
	return 1
end

return Cosmetics
