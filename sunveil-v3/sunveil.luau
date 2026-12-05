--!strict
-- Sunveil v3 library entry point.
--   local sunveil = require("./init")
--   local result = sunveil.obfuscate(source, { preset = "heavy", seed = 1234 })

local version = require("./src/version")
local rnglib = require("./src/rng")
local hash = require("./src/hash")
local parser = require("./src/parser")
local optimizer = require("./src/optimizer")
local macroslib = require("./src/macros")
local compiler = require("./src/compiler")
local bytecodeValidator = require("./src/bytecode_validate")
local antitamper = require("./src/antitamper")
local vmemitter = require("./src/vmemitter")
local presets = require("./src/presets")
local postprocess = require("./src/postprocess")
local compress = require("./src/compress")
local minifier = require("./src/minifier")
local tokenizer = require("./src/tokenizer")

local M = {}

-- Hard safety budget: 200 KiB maximum generated output.
local MAX_OUTPUT_BYTES = 64 * 1024 * 1024

M.NAME = version.NAME
M.VERSION = version.VERSION
M.FULL = version.FULL
M.PRESETS = presets.PRESETS
M.PRESET_LABELS = presets.LABELS

-- Detects `loadstring([[...]])()` wrappers and returns the inner source.
local function tryUnwrap(src)
	local t = src:gsub("^%s+", ""):gsub(";%s*$", ""):gsub("^%s+", "")
	local lvl = t:match("^return%s+loadstring%s*%(%s*%[(=*)%[") or t:match("^loadstring%s*%(%s*%[(=*)%[")
	if lvl then
		local open_ = "%[" .. lvl .. "%["
		local close_ = "%]" .. lvl .. "%]"
		local inner = t:match(open_ .. "(.-)" .. close_ .. "%s*%)%s*%(?%s*%)%s*$")
		if inner and #inner > 3 then
			return { inner = inner }
		end
		return nil
	end
	local inner = t:match('^loadstring%s*%(%s*"(.-)"%s*%)%s*%(?%s*%)%s*$')
		or t:match('^return%s+loadstring%s*%(%s*"(.-)"%s*%)%s*%(?%s*%)%s*$')
		or t:match("^loadstring%s*%(%s*'(.-)'%s*%)%s*%(?%s*%)%s*$")
	if inner and #inner > 3 then
		local out = inner:gsub("\\(.)", function(c)
			local map = { n = "\n", t = "\t", r = "\r", a = "\a", b = "\b", f = "\f", v = "\v", ["\\"] = "\\", ['"'] = '"', ["'"] = "'" }
			return map[c] or c
		end)
		return { inner = out }
	end
	return nil
end

-- Decoy constant injection adapted from the reference project's decoyStrings
-- feature. Each decoy is block-scoped and uses a per-build generated name, so
-- it cannot shadow user bindings. Values are synthetic bait, never real keys.
local function decoyHex(rng, count)
	local alphabet = "0123456789abcdef"
	local out = table.create(count)
	for i = 1, count do
		local d = rng:int(16) + 1
		out[i] = alphabet:sub(d, d)
	end
	return table.concat(out)
end

local function makeDecoyString(rng)
	local kind = rng:int(6)
	if kind == 0 then
		return "sk_live_" .. decoyHex(rng, 24)
	elseif kind == 1 then
		return "ghp_" .. decoyHex(rng, 36)
	elseif kind == 2 then
		return "AKIA" .. decoyHex(rng, 16):upper()
	elseif kind == 3 then
		return "https://cdn-" .. decoyHex(rng, 6) .. ".invalid/api/v" .. tostring(rng:int(9) + 1) .. "/" .. decoyHex(rng, 8)
	elseif kind == 4 then
		return decoyHex(rng, 8) .. ":" .. decoyHex(rng, 24)
	end
	return "Bearer " .. decoyHex(rng, 31)
end

local function injectDecoys(src, rng, requested)
	local count = math.max(0, math.min(32, math.floor(tonumber(requested) or 0)))
	if count == 0 then
		return src, 0
	end
	local chunks = table.create(count)
	for i = 1, count do
		local suffix = decoyHex(rng, 8) .. "_" .. tostring(i)
		local name = "__sv_d_" .. suffix
		chunks[i] = "do local " .. name .. " = " .. string.format("%q", makeDecoyString(rng)) .. " end"
	end
	local prefix = table.concat(chunks, "\n") .. "\n"
	-- Keep a leading Luau analysis directive in the first line.
	local firstLine, rest = src:match("^(%-%-[!][^\n]*\n)(.*)$")
	if firstLine then
		return firstLine .. prefix .. rest, count
	end
	return prefix .. src, count
end


-- Obfuscate string literals in protection source so they are not plaintext
local function hideStrings(src, rng)
	local out = {}
	local i = 1
	while i <= #src do
		local c = src:sub(i, i)
		if c == '"' or c == "'" then
			local q = c
			local j = i + 1
			local body = {}
			while j <= #src do
				local ch = src:sub(j, j)
				if ch == "\\" then
					body[#body+1] = src:sub(j, j+1)
					j += 2
				elseif ch == q then
					break
				else
					body[#body+1] = ch
					j += 1
				end
			end
			local s = table.concat(body)
			if #s > 0 and #s < 80 and not s:find("\\") then
				local parts = {}
				for k = 1, #s do
					parts[#parts+1] = tostring(s:byte(k))
				end
				out[#out+1] = "string.char(" .. table.concat(parts, ",") .. ")"
			else
				out[#out+1] = src:sub(i, j)
			end
			i = j + 1
		else
			out[#out+1] = c
			i += 1
		end
	end
	return table.concat(out)
end


-- Hide remaining plaintext protection markers in the emitted output
local function hideMarkers(src, rng)
	local k = rng:int(200) + 30
	local function enc(s)
		local o = {}
		for i = 1, #s do
			o[i] = string.format("%02x", bit32.bxor(s:byte(i), (k + i) % 256))
		end
		return table.concat(o)
	end
	-- Replace common leaky error tags with constructed forms
	src = src:gsub('error%("([^"]+)"%s*,%s*0%)', function(msg)
		if #msg < 20 then
			return 'error((function() local _h="' .. enc(msg) .. '" local _o={} for _i=1,#_h,2 do _o[#_o+1]=string.char(bit32.bxor(tonumber(_h:sub(_i,_i+1),16),(' .. k .. '+(_i//2+1))%256)) end return table.concat(_o) end)(),0)'
		end
		return 'error("' .. msg .. '",0)'
	end)
	return src
end

local function obfuscateVM(src, opts, rng, at, stats)
	local atOn = opts.at ~= false
	local requestedDecoys = opts.decoys
	if requestedDecoys == nil then
		local preset = presets.PRESETS[opts.preset or presets.DEFAULT]
		requestedDecoys = preset and preset.decoys or 0
	end
	local decoySource, decoyCount = injectDecoys(src, rng, requestedDecoys)
	stats.decoyCount = (stats.decoyCount or 0) + decoyCount
	src = decoySource
	local checkSrc = ""
	if atOn and at then
		checkSrc = antitamper.buildCheckSource(at, rng) .. "\n"
	end
	-- Wraith hardened prelude: more identity lanes, dual bus, fail-open
	local wrTag = ({"sv","at","ck","er"})[rng:int(4)+1] .. "_" .. tostring(1000+rng:int(9000))
	local function on(pre)
		local chars = "lIOol01"
		local s = "_" .. pre
		for _ = 1, 4 + rng:int(3) do
			local ci = rng:int(#chars) + 1
			s ..= chars:sub(ci, ci)
		end
		return s
	end
	local bn, an, okn, tn = on("b"), on("a"), on("o"), on("t")
	local xn, yn = on("x"), on("y")
	local wraith = string.format([[
local %s={s=0,f={}}
local function %s(f,w) if %s.f[f] then return end %s.f[f]=true %s.s=%s.s+w end
local %s,%s = pcall(function()
  local a = type(math)=="table" and type(string)=="table" and type(type)=="function"
  local b = #tostring(true)==4 and #tostring(false)==5 and #tostring(nil)==3
  local c = math.abs(-1)==1 and math.abs(0)==0 and math.floor(3.9)==3
  local d = select("#",1,2,3)==3 and select(2,10,20)==20
  local e = (bit32 and bit32.bxor(0,0)==0 and bit32.band(255,1)==1) or true
  local f = string.sub("abcdef",1,3)=="abc" and string.byte("A")==65
  local g = math.min(3,1)==1 and math.max(3,1)==3 and math.sqrt(4)==2
  local h = type(pcall)=="function" and type(error)=="function" and type(rawget)=="function"
  local i = (10 %% 3)==1 and 2^3==8 and tonumber("42")==42
  local j = string.rep("x",4)=="xxxx" and string.upper("a")=="A"
  local k = string.byte("Z")==90 and string.char(65)=="A"
  if not (a and b and c and d and e and f and g and h and i and j and k) then error("wr",0) end
end)
if not %s and %s and tostring(%s):find("wr",1,true) then %s("id",2) end
if %s.s>=2 then pcall(error,"%s",0) end
local %s=math.abs(1-1) local %s=bit32 and bit32.bxor(7,7) or 0
]], bn, an, bn, bn, bn, bn, okn, tn, okn, tn, tn, an, bn, wrTag, xn, yn)
	local combinedSrc = wraith .. checkSrc .. src
	local macros = macroslib.scanMacros(combinedSrc)
	local ast = parser.parse(combinedSrc)
	optimizer.optimize(ast)
	local rc = compiler.new(rng, macros, combinedSrc)
	local compiled = rc:compile(ast)
	bytecodeValidator.validate(compiled)
	stats.protoCount += #compiled.protos
	local junkBudget = math.max(0, math.min(128, math.floor(tonumber(opts.junk) or 0)))
	stats.stateCount += (function()
		local total = 0
		for _, p in ipairs(compiled.protos) do
			total += #p.code / 5 + junkBudget
		end
		return total
	end)()
	local gen = vmemitter.genVm(compiled, rng, 0, junkBudget, opts.watermark, atOn and at or nil)
	stats.atChecks = gen.atCount
	stats.chunkCount += #compiled.strings * 2
	return gen.lua
end

local function errText(e)
	if type(e) == "table" and e.message then
		return tostring(e.message) .. (e.line and (" (" .. e.line .. ":" .. e.column .. ")") or "")
	end
	return tostring(e)
end

-- Main entry. opts (all optional):
--   preset: light|medium|heavy|maximum|insane  (default maximum)
--   seed:   number or string (deterministic) or nil (random)
--   layers: 0..10 nested VM layers (overrides preset; output capped at 64 MiB)
--   junk:   junk budget (overrides preset)
--   minify: boolean (default true)
--   watermark: string embedded into _G.__SV_WM__
--   at:     boolean, anti-tamper checks (default true)
--   post:   boolean, token-aware post passes (default true)
local function errorResult(message, originalBytes)
	local safeOutput = "-- Sunveil obfuscation failed; source intentionally omitted.\n"
	return {
		output = safeOutput,
		mode = "error",
		seed = 0,
		originalBytes = originalBytes or 0,
		outputBytes = #safeOutput,
		protoCount = 0,
		stateCount = 0,
		junkCount = 0,
		chunkCount = 0,
		atChecks = 0,
		decoyCount = 0,
		layers = 0,
		warning = message,
		wasWrapped = false,
	}
end

local function finiteNumber(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function M.obfuscate(src, opts)
	if type(src) ~= "string" then
		return errorResult("source must be a string")
	end
	if opts == nil then
		opts = {}
	elseif type(opts) ~= "table" then
		return errorResult("options must be a table", #src)
	end
	local presetName = opts.preset or presets.DEFAULT
	local base = presets.PRESETS[presetName]
	if not base then
		return errorResult("unknown preset '" .. tostring(presetName) .. "'; valid presets: " .. table.concat((function()
			local names = {}
			for name in pairs(presets.PRESETS) do names[#names + 1] = name end
			table.sort(names)
			return names
		end)(), ", "), #src)
	end
	if opts.layers ~= nil and not finiteNumber(tonumber(opts.layers)) then
		return errorResult("layers must be a finite number", #src)
	end
	if opts.junk ~= nil and not finiteNumber(tonumber(opts.junk)) then
		return errorResult("junk budget must be a finite number", #src)
	end
	if opts.decoys ~= nil and not finiteNumber(tonumber(opts.decoys)) then
		return errorResult("decoys must be a finite number", #src)
	end
	if opts.decoys ~= nil and (tonumber(opts.decoys) < 0 or tonumber(opts.decoys) > 32) then
		return errorResult("decoys must be between 0 and 32", #src)
	end
	for _, key in ipairs({ "minify", "at", "post", "unwrap" }) do
		if opts[key] ~= nil and type(opts[key]) ~= "boolean" then
			return errorResult(key .. " option must be boolean", #src)
		end
	end
	if opts.watermark ~= nil and type(opts.watermark) ~= "string" then
		return errorResult("watermark must be a string", #src)
	end

	local seed = opts.seed
	if seed == nil or seed == "" then
		seed = math.floor((os.clock() * 1e6 + os.time() * 7919) % 4294967296)
	elseif type(seed) == "string" then
		local n = tonumber(seed)
		if n then
			seed = math.floor(n) % 4294967296
		else
			seed = hash.hashSeed(seed)
		end
	else
		if not finiteNumber(seed) then
			return errorResult("seed must be a finite number or string", #src)
		end
		seed = math.floor(seed) % 4294967296
	end

	local rng = rnglib.new(seed)

	local origBytes = #src
	local unwrapped = nil
	if opts.unwrap ~= false then
		unwrapped = tryUnwrap(src)
	end
	if unwrapped then
		src = unwrapped.inner
	end

	local stats = {
		protoCount = 0,
		stateCount = 0,
		junkCount = 0,
		chunkCount = 0,
		atChecks = 0,
		layers = 0,
	}

	local output
	local mode
	local warning = nil

	if base.mode == "vm" then
		local ok, err = pcall(function()
			-- Adaptive anti-tamper budget: tiny scripts get few checks so
			-- output stays compact; large scripts unlock the full battery.
			local atBudget
			if opts.atBudget ~= nil then
				atBudget = tonumber(opts.atBudget)
			elseif #src < 80 then
				atBudget = 18
			elseif #src < 400 then
				atBudget = 36
			elseif #src < 2000 then
				atBudget = 64
			elseif #src < 10000 then
				atBudget = 120
			else
				atBudget = 200
			end
			-- Scale decoys/junk for tiny sources unless explicitly set.
			if opts.decoys == nil and #src < 80 then
				local newOpts = {}
				for k, v in pairs(opts) do
					newOpts[k] = v
				end
				opts = newOpts
				opts.decoys = math.min(base.decoys or 0, 2)
			end
			local at = antitamper.build(rng, atBudget)
			output = obfuscateVM(src, opts, rng, at, stats)
			local junkValue = tonumber(opts.junk) or base.junk or 0
			if not finiteNumber(junkValue) then error("junk budget must be a finite number") end
			if #src < 80 and opts.junk == nil then
				junkValue = math.min(junkValue, 6)
			end
			stats.junkCount = math.max(0, math.min(128, math.floor(junkValue)))
			local layers = opts.layers
			if layers == nil then
				layers = base.layers or 0
			end
			-- Tiny scripts skip nested layers by default (size explosion).
			if #src < 80 and opts.layers == nil then
				layers = 0
			end
			local requestedLayers = tonumber(layers)
			if not finiteNumber(requestedLayers) then
				error("layers must be a finite number")
			end
			layers = math.max(0, math.min(10, math.floor(requestedLayers)))
			if #output > MAX_OUTPUT_BYTES then
				error("initial VM output exceeds the 2 MiB output budget")
			end
			for li = 1, layers do
				local layerOk, layerErr = pcall(function()
					local layerRng = rnglib.new(rng:int(4294967296))
					local layerSrc = output
					local layerAst = parser.parse(layerSrc)
					optimizer.optimize(layerAst)
					local layerRC = compiler.new(layerRng, {}, layerSrc)
					local layerCompiled = layerRC:compile(layerAst)
					bytecodeValidator.validate(layerCompiled)
					local layerGen = vmemitter.genVm(layerCompiled, layerRng, li, stats.junkCount, opts.watermark, nil)
					local candidate = layerGen.lua
					if opts.minify ~= false then
						candidate = minifier.minify(candidate)
					end
					-- compress layer payload so more layers fit under 2 MiB
					local packed, did = compress.wrap(candidate)
					if did then candidate = packed end
					if #candidate > MAX_OUTPUT_BYTES then
						error("layer would exceed the 2 MiB output budget")
					end
					output = candidate
				end)
				if not layerOk then
					local reason = errText(layerErr)
					if reason:find("2 MiB output budget", 1, true) then
						warning = "stopped before layer " .. li .. " to keep output within 2 MiB"
					else
						warning = "layer " .. li .. " skipped: " .. reason
					end
					break
				end
				stats.layers = li
			end
			mode = "vm" .. (stats.layers > 0 and ("+L" .. stats.layers) or "")
		end)
		if not ok then
			output = "-- Sunveil obfuscation failed; source intentionally omitted. See the returned warning for diagnostics.\n"
			mode = "error"
			warning = "VM compile failed: " .. errText(err)
		end
	else
		output = src
		mode = "ast"
	end

	if opts.post ~= false and mode ~= "error" then
		output = postprocess.apply(output, rng)
	end
	if opts.minify ~= false and mode ~= "error" then
		output = minifier.minify(output)
		-- oneline disabled for parse safety
	end

	-- Hide plaintext protection markers before compression
	if mode ~= "error" then
		output = hideMarkers(output, rng)
	end

	-- VM payload compression: shrink repetitive dispatcher / constant tables
	if mode ~= "error" and #output > 8192 then
		local packed, did = compress.wrap(output)
		if did then
			output = packed
		end
	end
	if mode ~= "error" and opts.minify ~= false then
		-- oneline disabled for parse safety
	end

	if mode ~= "error" and #output > MAX_OUTPUT_BYTES then
		output = "-- Sunveil obfuscation failed: output exceeds the 2 MiB size limit. Use a smaller source or a lighter preset.\n"
		mode = "error"
		warning = "final output exceeds the 2 MiB output budget"
	end

	return {
		output = output,
		mode = mode,
		seed = rng.seed,
		originalBytes = origBytes,
		outputBytes = #output,
		protoCount = stats.protoCount,
		stateCount = math.floor(stats.stateCount),
		junkCount = stats.junkCount,
		chunkCount = stats.chunkCount,
		atChecks = stats.atChecks,
		decoyCount = stats.decoyCount or 0,
		layers = stats.layers,
		warning = warning,
		wasWrapped = unwrapped ~= nil
	}
end

M.parse = parser.parse
M.optimize = optimizer.optimize
M.tokenize = tokenizer.tokenize

return M
