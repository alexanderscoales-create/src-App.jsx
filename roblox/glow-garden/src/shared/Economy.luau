--!strict
-- Pure economy maths (no Roblox APIs) so balance can be unit tested and tuned
-- in one place. Tuned by simulation: a greedy player reaches the first Bloom in
-- ~48 min of active play, then ~77, ~140 and ~285 min (offline growth shortens this).

local Economy = {}

Economy.POD_COUNT = 6
Economy.COST_GROWTH = 1.15
Economy.MILESTONE_EVERY = 25 -- each 25 levels doubles a pod's output
Economy.STORAGE_SECONDS = 600 -- the lantern holds 10 minutes of glow
Economy.OFFLINE_RATE = 0.5
Economy.OFFLINE_CAP_SECONDS = 2 * 60 * 60

-- Base output per second of pod i at level 1.
function Economy.baseRate(i: number): number
	return 0.5 * 4 ^ (i - 1)
end

-- Base price of pod i (also its unlock price).
function Economy.baseCost(i: number): number
	return 10 * 12 ^ (i - 1)
end

-- Price to go from `level` to `level + 1`. Level 0 -> 1 is the unlock.
function Economy.upgradeCost(i: number, level: number): number
	return math.floor(Economy.baseCost(i) * Economy.COST_GROWTH ^ level)
end

function Economy.podRate(i: number, level: number): number
	if level <= 0 then
		return 0
	end
	local milestones = math.floor(level / Economy.MILESTONE_EVERY)
	return Economy.baseRate(i) * level * 2 ^ milestones
end

-- Mutations: rare permanent upgrades a pod can roll during a Starfall event.
-- They survive Bloom, so they're a collection that keeps its value.
Economy.MUTATIONS = { "Starlit", "Radiant", "Celestial" }
Economy.MUTATION_MULT = { Starlit = 1.5, Radiant = 2, Celestial = 3 } :: { [string]: number }
Economy.MUTATION_CHANCE_PER_SECOND = 0.002 -- per unlocked pod while a Starfall is active (~21% per pod per 2-min event)
Economy.STARFALL_BOOST = 2

function Economy.mutationMultiplier(name: string?): number
	return if name then Economy.MUTATION_MULT[name] or 1 else 1
end

-- The next tier after `name` (nil -> Starlit -> Radiant -> Celestial -> Celestial).
function Economy.nextMutation(name: string?): string
	if not name then
		return Economy.MUTATIONS[1]
	end
	local i = table.find(Economy.MUTATIONS, name) or 0
	return Economy.MUTATIONS[math.min(i + 1, #Economy.MUTATIONS)]
end

-- Daily gift: why players come back tomorrow (Roblox now ranks on 28-day retention).
-- Day 1 = 5 minutes of current production, growing to 35 minutes on a 7-day streak.
Economy.GIFT_MINUTES_PER_STREAK_DAY = 5
Economy.GIFT_MAX_STREAK = 7
Economy.GIFT_MINIMUM = 50

function Economy.nextGiftStreak(lastDay: number, streak: number, today: number): number
	if lastDay == today then
		return streak
	elseif lastDay == today - 1 then
		return math.min(streak + 1, Economy.GIFT_MAX_STREAK)
	end
	return 1
end

function Economy.giftAmount(ratePerSecond: number, streak: number): number
	local minutes = Economy.GIFT_MINUTES_PER_STREAK_DAY * math.clamp(streak, 1, Economy.GIFT_MAX_STREAK)
	return math.max(Economy.GIFT_MINIMUM * streak, math.floor(ratePerSecond * minutes * 60))
end

function Economy.bloomMultiplier(blooms: number): number
	return 1 + 0.5 * blooms
end

-- Glow earned since the last bloom required to bloom again.
function Economy.bloomThreshold(blooms: number): number
	return 1000000 * 8 ^ blooms
end

function Economy.totalRate(levels: { number }, blooms: number, boost: number, mutations: { [string]: string }?): number
	local sum = 0
	for i, level in levels do
		local m = if mutations then mutations[tostring(i)] else nil
		sum += Economy.podRate(i, level) * Economy.mutationMultiplier(m)
	end
	return sum * Economy.bloomMultiplier(blooms) * boost
end

function Economy.offlineEarnings(rate: number, secondsAway: number): number
	local s = math.clamp(secondsAway, 0, Economy.OFFLINE_CAP_SECONDS)
	return math.floor(rate * s * Economy.OFFLINE_RATE)
end

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

function Economy.format(n: number): string
	if n ~= n then
		return "0"
	end
	local negative = n < 0
	n = math.abs(n)
	local tier = 1
	while n >= 1000 and tier < #SUFFIXES do
		n /= 1000
		tier += 1
	end
	local text
	if tier == 1 then
		text = tostring(math.floor(n))
	elseif n >= 100 then
		text = string.format("%d%s", math.floor(n), SUFFIXES[tier])
	else
		text = string.format("%.1f%s", math.floor(n * 10) / 10, SUFFIXES[tier])
	end
	return if negative then "-" .. text else text
end

return Economy
