--!strict
-- Integer hash helpers shared by the opcode table, the instruction
-- encryption and the string keystream. m32 is byte-compatible with the
-- original engine (verified against captured reference vectors).

local M = {}

local MOD32 = 4294967296

local band = bit32.band
local bxor = bit32.bxor

-- The mixing hash used everywhere: cheap, avalanche-y, invertible-ish.
-- m32(a, b, c) -> 32-bit unsigned integer.
function M.m32(a: number, b: number, c: number): number
	a = a % MOD32
	-- (b + c) << 7, wrapped to 32 bits before the xor
	local sh = (b + c) * 128 % MOD32
	a = bxor(a, sh)
	a = bxor(a, math.floor(a / 8192)) -- a >>> 13
	a = bxor(a, (a * 131072) % MOD32) -- a << 17
	return (a + 0x9E3779B1) % MOD32
end

-- Length of a string in bytes (the Luau `#` operator, made explicit for
-- call sites that used to call the JS TextEncoder length).
function M.byteLen(s: string): number
	return #s
end

-- Formats a number so that tonumber(result) == n exactly.
-- Uses %.14g when it round-trips, %.17g otherwise.
function M.fmtNumber(n: number): string
	if n ~= n then
		return "(0/0)"
	end
	if n == math.huge then
		return "(1/0)"
	end
	if n == -math.huge then
		return "(-1/0)"
	end
	if n % 1 == 0 and math.abs(n) < 1e15 then
		return string.format("%d", n)
	end
	local short = string.format("%.14g", n)
	if tonumber(short) == n then
		return short
	end
	return string.format("%.17g", n)
end

-- Hashes an arbitrary seed string into a 32-bit integer (deterministic).
function M.hashSeed(text: string): number
	local h = 0
	for i = 1, #text do
		h = (h * 31 + string.byte(text, i)) % MOD32
	end
	return h
end

return M
