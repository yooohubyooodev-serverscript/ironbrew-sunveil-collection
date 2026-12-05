--!strict
-- Portable LOT-style payload loader (no EncodingService / Zstd).
-- Implements base85, stream ciphers, stride permute, rolling hash,
-- magic and version gates. Roblox Zstd path is optional and skipped
-- when EncodingService is absent.
local M = {}

function M.ascii85(blob, alphabet)
	local idx = {}
	for i = 1, #alphabet do
		local ch = alphabet:sub(i, i)
		if idx[ch] == nil then idx[ch] = i - 1 end
	end
	local out = {}
	local g = 1
	while g <= #blob do
		local w = 0
		for j = 0, 4 do
			local ch = blob:sub(g + j, g + j)
			w = w * 85 + (idx[ch] or 0)
		end
		if w > 4294967295 then return nil end
		out[#out + 1] = string.char(
			math.floor(w / 0x1000000) % 256,
			math.floor(w / 0x10000) % 256,
			math.floor(w / 0x100) % 256,
			w % 256
		)
		g = g + 5
	end
	local s = table.concat(out)
	if #s < 4 then return nil end
	local size = s:byte(1) * 0x1000000 + s:byte(2) * 0x10000 + s:byte(3) * 0x100 + s:byte(4)
	if size > #s - 4 or #s - size - 4 > 3 then return nil end
	return s:sub(5, size + 4)
end

function M.streamCipher(data, spec)
	local out = {}
	local s = spec.seed
	for i = 1, #data do
		s = (s * spec.mul + spec.add) % 0x100000000
		local k = (math.floor(s / spec.keyDiv) % 256 + i * spec.keyCoef) % 256
		out[i] = string.char(((data:byte(i) + spec.sign * k) * spec.cipherMul) % 256)
	end
	return table.concat(out)
end

function M.stridePermute(data, step, offset)
	local n = #data
	local out = {}
	for i = 0, n - 1 do
		local j = (i * step + offset) % n
		out[i + 1] = data:sub(j + 1, j + 1)
	end
	return table.concat(out)
end

function M.rollingHash(data, seed)
	local h = seed % 0x100000000
	for i = 1, #data do
		h = (h * 0x1003F + data:byte(i) + (i - 1) % 251) % 0x100000000
	end
	return h
end

function M.rollingChecksum(data)
	local a, b = 1, 0
	for i = 1, #data do
		local x = data:byte(i)
		a = (a + x) % 65521
		b = (b + a) % 65521
	end
	return b * 0x10000 + a
end

function M.versionOk(data)
	return data:byte(1) == 0x4B or data:sub(1, 4) ~= ""
end

function M.decode(blob, cfg)
	local raw = M.ascii85(blob, cfg.alphabet)
	if not raw then return nil end
	local data = raw
	if cfg.layerOne then data = M.streamCipher(data, cfg.layerOne) end
	if cfg.layerTwo then data = M.streamCipher(data, cfg.layerTwo) end
	if cfg.expectedLength and #data ~= cfg.expectedLength then return nil end
	if cfg.permuteStep then
		data = M.stridePermute(data, cfg.permuteStep, cfg.permuteOffset or 0)
	end
	if cfg.hashSeed and cfg.hashExpected then
		if M.rollingHash(data, cfg.hashSeed) ~= cfg.hashExpected then return nil end
	end
	if cfg.magic and data:sub(1, 4) ~= cfg.magic then return nil end
	return data
end

return M
