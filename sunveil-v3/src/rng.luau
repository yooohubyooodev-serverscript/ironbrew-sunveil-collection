--!strict
-- Seeded pseudo-random generator (mulberry32), byte-compatible with the
-- original v2.4 engine so seeds reproduce the same number streams.
--
-- All arithmetic is kept in the unsigned 32-bit domain via % 2^32 so the
-- generator never depends on platform integer behaviour.

local M = {}

local MOD32 = 4294967296 -- 2^32
local MAGIC = 0x6d2b79f5

local band = bit32.band
local bor = bit32.bor
local bxor = bit32.bxor
local rshift = bit32.rshift

-- 32-bit signed-safe multiply (Math.imul equivalent).
-- Splits factors into 16-bit halves; doubles are exact up to 2^53.
local function imul32(a: number, b: number): number
	local al = a % 65536
	local ah = (a - al) / 65536
	local bl = b % 65536
	local bh = (b - bl) / 65536
	local ll = al * bl
	local mid = al * bh + ah * bl
	local mid16 = mid % 65536
	return (mid16 * 65536 + ll) % MOD32
end

M.imul32 = imul32

local Rand = {}
Rand.__index = Rand

-- Creates a generator from a 32-bit seed. Seed 0 is remapped the same way
-- the original engine did (0 becomes the golden-ratio constant).
function M.new(seed: number?)
	local s = seed
	if s == nil then
		-- fall back to a time-based seed
		s = math.floor((os.clock() * 1e6) % MOD32)
	end
	s = math.floor(s) % MOD32
	local self = setmetatable({}, Rand)
	self.seed = s
	self.s = s
	if self.s == 0 then
		self.s = 0x9e3779b9
	end
	return self
end

-- Returns the next float in [0, 1).
function Rand:next(): number
	self.s = (self.s + MAGIC) % MOD32
	local t = self.s
	t = imul32(bxor(t, rshift(t, 15)), bor(t, 1))
	t = bxor(t, (t + imul32(bxor(t, rshift(t, 7)), bor(t, 61))) % MOD32)
	return bxor(t, rshift(t, 14)) / MOD32
end

-- Returns a random integer in [0, n).
function Rand:int(n: number): number
	return math.floor(self:next() * n)
end

M.Rand = Rand

return M
