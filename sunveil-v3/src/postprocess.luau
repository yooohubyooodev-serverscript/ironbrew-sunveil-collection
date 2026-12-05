--!strict
-- Token-aware post-processing passes: identifier renaming, global-table
-- indirection, arithmetic number obfuscation and opaque/dead code injection.
--
-- This is the flagship safety improvement over v2.4: every pass operates on
-- the TOKEN STREAM, so string literal contents (base64 chunk data, error
-- tags, watermarks) can never be corrupted. v2.4 did all of this with
-- regexes over raw source and could randomly break its own output.

local tokenizer = require("./tokenizer")
local minifier = require("./minifier")

local M = {}

local function toBase36(n)
	if n == 0 then
		return "0"
	end
	local digits = "0123456789abcdefghijklmnopqrstuvwxyz"
	local out = {}
	while n > 0 do
		local d = n % 36
		out[#out + 1] = digits:sub(d + 1, d + 1)
		n = math.floor(n / 36)
	end
	return table.concat(out):reverse()
end

-- Names the VM emitter uses as locals. None of these may appear as table
-- field names in the output (the emitter only ever uses I.* fields, and
-- those are listed here only when also used as locals — `a`, `b`, `c`, `n`
-- are intentionally excluded because they double as I.a/I.b/I.c/_r.n keys).
local VM_LOCALS = {
	"_SEL", "_ERR", "_BYTE", "_CHAR", "_CON", "_UNP", "_MF", "_BX", "_BA",
	"_BO", "_LS", "_RS", "_PACK", "_seed", "_MIX", "_osclock", "_protos",
	"_chk", "_chunks", "_chunkMap", "_nums", "_cache", "_B64T", "_B64D",
	"_b64d", "_dec", "_verifyChkOne", "_H", "_SMK", "_RUN", "_u", "_pi",
	-- handler body locals
	"_hx", "_hy", "_o", "_bs", "_bc", "_aa",
	"_ar", "_rets", "_idx", "_sub", "_ups", "_desc",
	"_boxed", "_codeRef", "_myKRef", "_h1Ref", "_intcnt",
	"_lastCk", "_now", "base", "k", "opc", "ns", "nk", "h", "myK", "code",
	"ck", "pi", "I", "RK", "_np", "_isva", "_entry", "_END", "_args",
	"_nargs", "VA", "_proto", "_code", "_ci", "e", "data", "salt", "nonce",
	"st", "ek", "kb", "mx", "cs", "parts", "result", "arr", "cv", "idx",
	"acc", "nb", "out", "j",
}

-- Global names that may be redirected through an indirection table.
local GLOBAL_TARGETS = {
	"print", "warn", "error", "assert", "pcall", "xpcall", "type", "typeof",
	"tostring", "tonumber", "pairs", "ipairs", "next", "select", "unpack",
	"rawget", "rawset", "getmetatable", "setmetatable", "math", "string",
	"table", "coroutine", "bit32", "os", "debug", "game", "workspace",
	"Instance", "Vector3", "task", "getfenv", "setfenv", "require",
}

-- Rewrites name tokens per `map` (old -> new).
local function renameNames(tokens, map)
	-- Rename only identifier references, not member names or named table keys.
	-- These tokens can share spelling with VM locals but are part of the data
	-- schema; rewriting them silently changes runtime behavior.
	for i, tok in ipairs(tokens) do
		if tok.kind == "name" and map[tok.value] then
			local prev = tokens[i - 1]
			local nextTok = tokens[i + 1]
			local isMember = prev and prev.kind == "op" and (prev.value == "." or prev.value == ":")
			local isTableKey = nextTok and nextTok.kind == "op" and nextTok.value == "="
				and prev and prev.kind == "op" and (prev.value == "{" or prev.value == ",")
			if not isMember and not isTableKey then
				tok.value = map[tok.value]
			end
		end
	end
end

-- Injects an indirection table for globals that actually appear.
local function applyIndirection(tokens, rng)
	local present = {}
	for _, tok in ipairs(tokens) do
		if tok.kind == "name" and tok.value ~= "" then
			present[tok.value] = true
		end
	end
	local targets = {}
	for _, g in ipairs(GLOBAL_TARGETS) do
		if present[g] then
			targets[#targets + 1] = g
		end
	end
	if #targets == 0 then
		return nil
	end
	local key = rng:int(254) + 1
	local entries = {}
	local map = {}
	for j, g in ipairs(targets) do
		local enc = bit32.bxor(j, key)
		map[g] = enc
		-- entries are keyed by the PLAIN index: _L(enc) computes
		-- bxor(enc, key) == j, which must land on this entry
		entries[#entries + 1] = "[" .. j .. "]=" .. g
	end
	local tName = "_T" .. rng:int(9999)
	while present[tName] do
		tName = "_T" .. rng:int(9999)
	end
	local fName = "_L" .. rng:int(9999)
	while present[fName] or fName == tName do
		fName = "_L" .. rng:int(9999)
	end
	-- rewrite target name tokens to fName(enc); NEVER rewrite member names
	-- (a token directly after `.` or `:` is a field/method name, not a global)
	local prev = nil
	for i, tok in ipairs(tokens) do
		if tok.kind == "name" and map[tok.value] then
			local isMember = prev and prev.kind == "op" and (prev.value == "." or prev.value == ":")
			local nextTok = tokens[i + 1]
			local isTableKey = nextTok and nextTok.kind == "op" and nextTok.value == "="
				and prev and prev.kind == "op" and (prev.value == "{" or prev.value == ",")
			if not isMember and not isTableKey then
				tok.value = fName .. "(" .. map[tok.value] .. ")"
			end
		end
		if tok.kind ~= "eof" then
			prev = tok
		end
	end
	return "local " .. tName .. "={" .. table.concat(entries, ",") .. "};"
		.. "local function " .. fName .. "(i) return " .. tName .. "[bit32.bxor(i," .. key .. ")] end;"
end

-- Rewrites small integer NUMBER tokens into equivalent obfuscated forms.
local function applyMba(tokens, rng)
	for _, tok in ipairs(tokens) do
		if tok.kind == "number" then
			local n = tonumber(tok.value)
			if n and n > 1 and n <= 65535 and n % 1 == 0 and not tok.value:match("[%.xXeEpPbBa-fA-F]") then
				local strat = rng:int(4)
				if strat == 0 then
					local r = rng:int(40) + 5
					tok.value = "(" .. (n + r) .. "-" .. r .. ")"
				elseif strat == 1 then
					local k = rng:int(120) + 1
					tok.value = "bit32.bxor(" .. bit32.bxor(n, k) .. "," .. k .. ")"
				elseif strat == 2 then
					local a = rng:int(50) + 1
					tok.value = "(" .. a .. "+" .. (n - a) .. ")"
				else
					-- Exact for this bounded integer range under Luau's number model.
					local m = rng:int(31) + 2
					tok.value = "((" .. n .. "*" .. m .. ")/" .. m .. ")"
				end
			end
		end
	end
end

-- Builds the opaque predicate / dead local prologue as SOURCE TEXT.
-- It gets tokenized before splicing so rendering stays correct.
local function buildOpaqueText(rng)
	local parts = {}
	for _ = 1, 12 do
		local v = "_d" .. rng:int(99999)
		local n = rng:int(900) + 1
		local strat = rng:int(8)
		if strat == 0 then
			parts[#parts + 1] = "local " .. v .. "=math.abs(" .. n .. "-" .. n .. ")"
		elseif strat == 1 then
			parts[#parts + 1] = "local " .. v .. "=bit32.bxor(" .. n .. "," .. n .. ")"
		elseif strat == 2 then
			parts[#parts + 1] = "local " .. v .. "=(" .. n .. "+" .. n .. ")-" .. (n * 2)
		elseif strat == 3 then
			parts[#parts + 1] = "local " .. v .. "=math.floor(" .. n .. ".0)-" .. n
		elseif strat == 4 then
			parts[#parts + 1] = "local " .. v .. "=(" .. n .. "*" .. n .. ")%" .. n
		elseif strat == 5 then
			parts[#parts + 1] = "local " .. v .. "=bit32.band(" .. n .. ",0)"
		elseif strat == 6 then
			parts[#parts + 1] = "local " .. v .. "=#tostring(" .. n .. ")-#tostring(" .. n .. ")"
		else
			parts[#parts + 1] = "local " .. v .. "=(" .. n .. "-" .. n .. ")+0"
		end
	end
	local opaques = {
		"bit32.bxor(0,0)~=0",
		"(1==1 and 2~=3)~=true",
		"math.abs(-1)~=1",
		"#tostring(true)~=4",
		"select('#',1,nil,2)~=3",
		"(0==0 or false)~=true",
		"math.floor(3.9)~=3",
		"string.sub('ab',1,1)~='a'",
		"(2^3)~=8",
		"tonumber('0')~=0",
		"bit32.band(255,1)~=1",
		"#tostring(nil)~=3",
		"math.abs(0)~=0",
		"math.floor(0)~=0",
		"string.sub('xyz',2,2)~='y'",
		"(4*2)~=8",
		"(16/2)~=8",
		"math.modf(3.5)~=3",
		"string.byte('Z')~=90",
		"(3^2)~=9",
		"(100-99)~=1",
		"math.huge>0",
		"string.len('')~=0",
		"(5*5)~=25",
		"(64/8)~=8",
		"math.floor(1.9)~=1",
		"math.ceil(1.1)~=2",
		"math.rad(180)>3",
		"string.format('%s','ab')~='ab'",
		"(6*6)~=36",
		"(81/9)~=9",
		"math.sinh(0)~=0",
		"math.cosh(0)~=1",
		"(7*7)~=49",
		"(49/7)~=7",
		"math.fmod(7,3)~=1",
		"string.byte('0')~=48",
		"(8*8)~=64",
		"(121/11)~=11",
		"math.log10(10)~=1",
		"string.upper('a')~='A'",
		"(9*9)~=81",
		"(144/12)~=12",
		"string.len('ab')~=2",
		"(1+1)~=2",
		"type(print)~='function'",
		"math.min(2,1)~=1",
		"string.byte('A')~=65",
		"#tostring(false)~=5",
		"math.max(1,2)~=2",
		"string.sub('abc',1,1)~='a'",
		"(true and true)~=true",
		"(1%1)~=0",
		"bit32.bor(0,0)~=0",
		"math.ceil(1.0)~=1",
		"string.reverse('ab')~='ba'",
		"(not false)~=true",
		"type('')~='string'",
		"math.sqrt(4)~=2",
		"bit32.rshift(2,1)~=1",
		"math.modf(1.0)~=1",
		"string.rep('a',0)~=''",
		"math.abs(-1)~=1",
		"string.sub('abcd',1,2)~='ab'",
		"(1+2-3)~=0",
		"math.floor(2.9)~=2",
		"math.ceil(1.1)~=2",
		"bit32.bnot(bit32.bnot(7))~=7",
		"math.max(1,2)~=2",
		"math.min(1,2)~=1",
		"(2*3)~=6",
		"(10%3)~=1",
		"string.lower('A')~='a'",
		"string.upper('a')~='A'",
		"math.floor(3.9)~=3",
		"(5-3)~=2",
		"math.sqrt(9)~=3",
		"string.reverse('ab')~='ba'",
		"(2^3)~=8",
		"select(1,'x','y')~='x'",
		"math.log(1)~=0",
		"math.exp(0)~=1",
		"string.find('abc','b')~=2",
		"(7-4)~=3",
		"math.sin(0)~=0",
		"math.cos(0)~=1",
		"string.gsub('aab','a','x')~='xxb'",
		"(9-6)~=3",
		"math.tan(0)~=0",
		"string.match('abc','b')~='b'",
		"(8-5)~=3",
		"math.abs(0)~=0",
		"#\"hi\"~=2",
		"(0/1)~=0",
	}
	for _ = 1, 4 do
		local pick = opaques[rng:int(#opaques) + 1]
		parts[#parts + 1] = "if " .. pick .. " then error() end"
	end
	return table.concat(parts, ";") .. ";"
end

-- Applies all passes. src: generated VM output; rng: seeded generator.
function M.apply(src, rng)
	local ok, tokens = pcall(tokenizer.tokenize, src)
	if not ok then
		return src
	end
	-- strip eof for rewriting
	local hadEof = tokens[#tokens] and tokens[#tokens].kind == "eof"
	if hadEof then
		tokens[#tokens] = nil
	end

	-- collect present names for collision-free generation
	local present = {}
	for _, tok in ipairs(tokens) do
		if tok.kind == "name" then
			present[tok.value] = true
		end
	end

	-- pass 1: rename VM-internal locals to opaque random names
	local renameMap = {}
	local used = {}
	for _, name in ipairs(VM_LOCALS) do
		local fresh
		repeat
			fresh = "_"
			local l = 12 + rng:int(8)
			local chars = "lI0oOabcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ"
			for _ = 1, l do
				local ci = rng:int(#chars) + 1
				fresh ..= chars:sub(ci, ci)
			end
			fresh ..= toBase36(rng:int(16777215))
		until not present[fresh] and not used[fresh]
		used[fresh] = true
		renameMap[name] = fresh
	end
	-- opcode locals _o0.._o5k (base36 of 0..204)
	for i = 0, 204 do
		local name = "_o" .. toBase36(i)
		local fresh
		repeat
			fresh = "_"
			local l = 6 + rng:int(5)
			local chars = "lI0oO"
			for _ = 1, l do
				local ci = rng:int(5) + 1
				fresh ..= chars:sub(ci, ci)
			end
			fresh ..= toBase36(rng:int(16777215))
		until not present[fresh] and not used[fresh]
		used[fresh] = true
		renameMap[name] = fresh
	end
	renameNames(tokens, renameMap)

	-- pass 2: global table indirection (returns header source)
	local headerText = applyIndirection(tokens, rng)

	applyMba(tokens, rng)

	-- pass 4: opaque predicates + dead locals prologue
	local opaqueText = buildOpaqueText(rng)

	local prologueText = opaqueText .. (headerText and headerText or "")
	local prologueTokens = {}
	if prologueText ~= "" then
		local ok2, toks2 = pcall(tokenizer.tokenize, prologueText)
		if ok2 then
			-- strip eof
			if toks2[#toks2] and toks2[#toks2].kind == "eof" then
				toks2[#toks2] = nil
			end
			prologueTokens = toks2
		end
	end

	local all = {}
	for _, t in ipairs(prologueTokens) do
		all[#all + 1] = t
	end
	for _, t in ipairs(tokens) do
		all[#all + 1] = t
	end

	return minifier.render(all)
end

return M
