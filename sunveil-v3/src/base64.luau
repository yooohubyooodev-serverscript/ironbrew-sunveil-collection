--!strict
-- Base64 encoder (standard alphabet, proper '=' padding) and decoder.
-- The encoder is used when embedding encrypted string chunks; the decoder
-- lives inside the generated runtime.

local M = {}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

-- decode table: byte value -> 6-bit value
local DECODE = {}
for i = 1, #ALPHABET do
	DECODE[string.byte(ALPHABET, i)] = i - 1
end

-- bytes: array of byte values (0..255)
function M.encode(bytes: { number }): string
	local out = {}
	local n = #bytes
	local i = 1
	while i <= n do
		local a = bytes[i]
		local b = bytes[i + 1]
		local c = bytes[i + 2]
		local hasB = i + 1 <= n
		local hasC = i + 2 <= n
		local v = a * 65536 + (hasB and b or 0) * 256 + (hasC and c or 0)
		local q = #out
		out[q + 1] = string.sub(ALPHABET, math.floor(v / 262144) % 64 + 1, math.floor(v / 262144) % 64 + 1)
		out[q + 2] = string.sub(ALPHABET, math.floor(v / 4096) % 64 + 1, math.floor(v / 4096) % 64 + 1)
		out[q + 3] = hasB and string.sub(ALPHABET, math.floor(v / 64) % 64 + 1, math.floor(v / 64) % 64 + 1) or "="
		out[q + 4] = hasC and string.sub(ALPHABET, v % 64 + 1, v % 64 + 1) or "="
		i += 3
	end
	return table.concat(out)
end

-- s: base64 string; returns array of byte values. Invalid characters
-- (including '=') are skipped, exactly like the runtime decoder does.
function M.decode(s: string): { number }
	local out = {}
	local acc = 0
	local nb = 0
	for i = 1, #s do
		local v = DECODE[string.byte(s, i)]
		if v then
			acc = acc * 64 + v
			nb += 6
			if nb >= 8 then
				nb -= 8
				out[#out + 1] = math.floor(acc / 2 ^ nb) % 256
				acc = acc % 2 ^ nb
			end
		end
	end
	return out
end

return M
