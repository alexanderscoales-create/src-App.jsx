--!strict
-- Pure course generator: seed -> list of platform specs. No Roblox APIs so it
-- runs in unit tests. Distances are tuned for default character physics
-- (WalkSpeed 16, JumpPower 50 => ~7 stud jump height, ~13 stud running jump).

local Rng = require(script.Parent.Rng)

export type Kind = "start" | "normal" | "narrow" | "phase" | "crumble" | "bounce" | "checkpoint" | "summit"

export type Platform = {
	index: number,
	kind: Kind,
	x: number,
	y: number,
	z: number,
	sx: number,
	sy: number,
	sz: number,
	yaw: number, -- degrees, for narrow beams
	phaseOffset: number, -- seconds, for phase platforms
}

local Course = {}

Course.MAX_EDGE_GAP = 9
Course.MAX_RISE = 4.5
Course.BOUNCE_RISE = 14

-- Largest safe edge-to-edge gap when the landing is `rise` studs higher, from
-- default physics (JumpPower 50, gravity 196.2, WalkSpeed 16) with a 15% margin.
-- At rise 0 this is ~8.2 studs; at rise 4.5 it drops to ~6.6.
function Course.maxGapFor(rise: number): number
	local v, g, speed = 50, 196.2, 16
	local disc = math.max(0, v * v - 2 * g * rise)
	local airtime = (v + math.sqrt(disc)) / g
	return 0.85 * (speed * airtime + 1.5)
end

-- Days since Unix epoch, used as the daily seed. All servers agree.
function Course.dailySeed(unixTime: number): number
	return math.floor(unixTime / 86400)
end

-- 0 at the bottom, 1 at the top.
local function difficulty(i: number, count: number): number
	return math.clamp(i / count, 0, 1)
end

local function pickKind(rng: Rng.Rng, d: number, prevKind: Kind): Kind
	-- Never two hard platforms in a row early on.
	local hardChance = 0.15 + 0.5 * d
	if prevKind ~= "normal" and prevKind ~= "checkpoint" and prevKind ~= "start" and d < 0.5 then
		hardChance *= 0.4
	end
	if not rng:chance(hardChance) then
		return "normal"
	end
	local r = rng:nextFloat()
	if r < 0.3 then
		return "narrow"
	elseif r < 0.55 then
		return "phase"
	elseif r < 0.8 then
		return "crumble"
	end
	return "bounce"
end

function Course.generate(seed: number, count: number, checkpointEvery: number, start: { x: number, y: number, z: number }): { Platform }
	local rng = Rng.new(seed)
	local list: { Platform } = {}

	local heading = rng:range(0, 2 * math.pi)
	local prev: Platform = {
		index = 0,
		kind = "start",
		x = start.x,
		y = start.y,
		z = start.z,
		sx = 16,
		sy = 1,
		sz = 16,
		yaw = 0,
		phaseOffset = 0,
	}
	table.insert(list, prev)

	for i = 1, count do
		local d = difficulty(i, count)
		local kind: Kind
		if i == count then
			kind = "summit"
		elseif i % checkpointEvery == 0 then
			kind = "checkpoint"
		else
			kind = pickKind(rng, d, prev.kind)
		end

		-- Size shrinks as you climb.
		local size = 9 - 4.5 * d + rng:range(-0.5, 0.5)
		local sx, sz = size, size
		local yaw = 0
		if kind == "checkpoint" then
			sx, sz = 12, 12
		elseif kind == "summit" then
			sx, sz = 20, 20
		elseif kind == "narrow" then
			sx, sz = 2, 10 + 4 * d
		end

		-- Wander the heading so the tower spirals instead of going in a line.
		heading += rng:range(-0.9, 0.9)
		local dirX, dirZ = math.cos(heading), math.sin(heading)
		if kind == "narrow" then
			yaw = math.deg(math.atan2(dirX, dirZ))
		end

		local gap = 3 + (Course.MAX_EDGE_GAP - 3) * (0.35 + 0.65 * d) * rng:range(0.6, 1)
		local rise = rng:range(1, 2 + (Course.MAX_RISE - 2) * d)
		if prev.kind == "bounce" then
			rise = Course.BOUNCE_RISE
			gap = math.min(gap, 6)
		end
		if kind == "checkpoint" or kind == "summit" then
			gap = math.min(gap, 6)
		end
		if prev.kind ~= "bounce" then
			gap = math.min(gap, Course.maxGapFor(rise))
		end

		-- Radius approximation keeps edge-to-edge distance = gap.
		local prevReach = math.max(prev.sx, prev.sz) / 2
		local nextReach = math.max(sx, sz) / 2
		if prev.kind == "narrow" then
			prevReach = prev.sz / 2
		end
		local dist = prevReach + gap + nextReach

		local p: Platform = {
			index = i,
			kind = kind,
			x = prev.x + dirX * dist,
			y = prev.y + rise,
			z = prev.z + dirZ * dist,
			sx = sx,
			sy = 1,
			sz = sz,
			yaw = yaw,
			phaseOffset = rng:range(0, 3),
		}
		table.insert(list, p)
		prev = p
	end

	return list
end

-- Index of the checkpoint a player should respawn at for a given reached stage.
function Course.checkpointFor(stage: number, checkpointEvery: number): number
	return stage - (stage % checkpointEvery)
end

return Course
