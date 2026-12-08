--!strict
-- Deterministic xorshift32 generator. Pure Luau (no Roblox APIs), so every
-- server builds the identical course for the same seed and it can be unit
-- tested outside Studio.

local Rng = {}
Rng.__index = Rng

export type Rng = typeof(setmetatable({} :: { state: number }, Rng))

function Rng.new(seed: number): Rng
	local s = bit32.band(math.floor(seed), 0xFFFFFFFF)
	if s == 0 then
		s = 0x9E3779B9
	end
	local self = setmetatable({ state = s }, Rng)
	-- Warm up so nearby seeds diverge quickly.
	for _ = 1, 8 do
		self:nextU32()
	end
	return self
end

function Rng.nextU32(self: Rng): number
	local x = self.state
	x = bit32.bxor(x, bit32.lshift(x, 13))
	x = bit32.bxor(x, bit32.rshift(x, 17))
	x = bit32.bxor(x, bit32.lshift(x, 5))
	self.state = x
	return x
end

-- Float in [0, 1).
function Rng.nextFloat(self: Rng): number
	return self:nextU32() / 4294967296
end

function Rng.range(self: Rng, lo: number, hi: number): number
	return lo + (hi - lo) * self:nextFloat()
end

-- Integer in [lo, hi] inclusive.
function Rng.int(self: Rng, lo: number, hi: number): number
	return lo + (self:nextU32() % (hi - lo + 1))
end

function Rng.chance(self: Rng, p: number): boolean
	return self:nextFloat() < p
end

return Rng
