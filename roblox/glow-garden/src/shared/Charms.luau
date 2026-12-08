--!strict
-- Charms: the collection layer, sold from a shared Charm Cart that restocks
-- every few minutes with a random selection.
--
-- How it earns: the cart is the reason to check in again (scarcity + timing) and
--   the "Restock now" developer product refreshes it for the whole server.
-- Why players pay: a Legendary shows up in ~1 of 8 restocks (~42% have an Epic); everyone in
--   the server sees the same stock at the same time, so rare restocks are events.
-- What they get: a fixed, known item bought with glow (never Robux directly), a
--   permanent production bonus that survives Bloom, and a visible collection count.

export type Rarity = "Common" | "Rare" | "Epic" | "Legendary"

export type Charm = {
	id: string,
	name: string,
	rarity: Rarity,
	bonus: number, -- +bonus to production multiplier (0.05 = +5%)
	month: number?, -- seasonal: only stocks in this month (1-12), then never until next year
}

local Charms = {}

Charms.SLOTS = 4
Charms.RESTOCK_SECONDS = 5 * 60

Charms.List = {
	{ id = "firefly", name = "Firefly Jar", rarity = "Common", bonus = 0.03 },
	{ id = "pebble", name = "Glow Pebble", rarity = "Common", bonus = 0.03 },
	{ id = "acorn", name = "Lantern Acorn", rarity = "Common", bonus = 0.03 },
	{ id = "chime", name = "Wind Chime", rarity = "Common", bonus = 0.03 },
	{ id = "moth", name = "Moon Moth", rarity = "Rare", bonus = 0.07 },
	{ id = "dew", name = "Dew Bell", rarity = "Rare", bonus = 0.07 },
	{ id = "fern", name = "Silver Fern", rarity = "Rare", bonus = 0.07 },
	{ id = "owl", name = "Night Owl", rarity = "Epic", bonus = 0.15 },
	{ id = "koi", name = "Star Koi", rarity = "Epic", bonus = 0.15 },
	{ id = "crown", name = "Aurora Crown", rarity = "Legendary", bonus = 0.35 },
	{ id = "phoenix", name = "Ember Phoenix", rarity = "Legendary", bonus = 0.35 },
	-- Winter (December only)
	{ id = "frostlantern", name = "Frost Lantern", rarity = "Rare", bonus = 0.07, month = 12 },
	{ id = "snowglobe", name = "Snowglobe Garden", rarity = "Epic", bonus = 0.15, month = 12 },
	{ id = "winterstar", name = "Winter Star", rarity = "Legendary", bonus = 0.35, month = 12 },
} :: { Charm }

Charms.STARTER_CHARM = "moth" -- the guaranteed Rare in the Starter Pack (fallback: "dew")

-- Chance weights per slot roll.
Charms.WEIGHTS = { Common = 60, Rare = 28, Epic = 10, Legendary = 2.5 } :: { [string]: number }

-- Price = this many seconds of the buyer's current production (with a floor),
-- so the cart stays relevant from the first minute to the tenth Bloom.
Charms.PRICE_SECONDS = { Common = 4 * 60, Rare = 15 * 60, Epic = 45 * 60, Legendary = 3 * 60 * 60 } :: { [string]: number }
Charms.PRICE_FLOOR = { Common = 100, Rare = 600, Epic = 3000, Legendary = 20000 } :: { [string]: number }

function Charms.get(id: string): Charm?
	for _, c in Charms.List do
		if c.id == id then
			return c
		end
	end
	return nil
end

function Charms.price(charm: Charm, ratePerSecond: number): number
	return math.max(Charms.PRICE_FLOOR[charm.rarity], math.floor(ratePerSecond * Charms.PRICE_SECONDS[charm.rarity]))
end

-- Total production multiplier from owned charms ({ [id] = true }).
function Charms.multiplier(owned: { [string]: boolean }): number
	local m = 1
	for _, c in Charms.List do
		if owned[c.id] then
			m += c.bonus
		end
	end
	return m
end

function Charms.ownedCount(owned: { [string]: boolean }): number
	local n = 0
	for _, c in Charms.List do
		if owned[c.id] then
			n += 1
		end
	end
	return n
end

-- Charms that can stock this month (non-seasonal + this month's seasonal ones).
function Charms.available(month: number): { Charm }
	local pool: { Charm } = {}
	for _, c in Charms.List do
		if c.month == nil or c.month == month then
			table.insert(pool, c)
		end
	end
	return pool
end

-- Roll a new stock: `slots` distinct charms by rarity weight. `random` returns [0,1).
function Charms.rollStock(random: () -> number, month: number, slots: number?): { string }
	local pool = Charms.available(month)
	local picks: { string } = {}
	for _ = 1, math.min(slots or Charms.SLOTS, #pool) do
		local total = 0
		for _, c in pool do
			total += Charms.WEIGHTS[c.rarity] / Charms.countOfRarity(c.rarity, month)
		end
		local r = random() * total
		for i, c in pool do
			r -= Charms.WEIGHTS[c.rarity] / Charms.countOfRarity(c.rarity, month)
			if r <= 0 or i == #pool then
				table.insert(picks, c.id)
				table.remove(pool, i)
				break
			end
		end
	end
	return picks
end

-- Weights are per rarity, shared between that rarity's charms.
function Charms.countOfRarity(rarity: string, month: number): number
	local n = 0
	for _, c in Charms.available(month) do
		if c.rarity == rarity then
			n += 1
		end
	end
	return n
end

return Charms
