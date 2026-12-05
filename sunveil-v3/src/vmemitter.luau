--!strict
-- VM runtime emitter: turns compiled protos into a self-contained,
-- encrypted, self-re-encrypting register VM in Lua/Luau source form.
--
-- Crypto design (repaired from v2.4):
--   * instructions: each flat state's 5 words are XORed with a per-state
--     rolling key (m32 chain on first visit, then MIX(k, state, proto));
--     decode and re-encode use bit32.bxor (v2.4 emitted `^`, the POWER
--     operator, and encrypted with per-word keys the VM never derived)
--   * constants: string chunks are split randomly, XOR-encrypted with an
--     m32 keystream mixed with per-chunk salt/nonce, base64 embedded, and
--     wiped after first decode (v2.4's string pipeline could not decode
--     its own output at all)
--   * numbers: emitted as bit32.bxor obfuscations, with negatives negated
--     outside bit32 so they stay negative (v2.4 turned -3 into 4294967293)

local hash = require("./hash")
local base64 = require("./base64")
local flattener = require("./flattener")

local m32 = hash.m32
local fmtNumber = hash.fmtNumber

local M = {}

local bxor = bit32.bxor

-- splits a string into 2-4 random chunks
local function splitString(s, rng)
	local n = 2 + rng:int(3)
	local chunks = {}
	local i = 1 -- 1-based
	for c = 1, n - 1 do
		local remain = #s - (i - 1) - (n - c)
		if remain <= 1 then
			break
		end
		local take = 1 + rng:int(math.min(remain, math.max(1, math.floor(#s / n) + 2)))
		chunks[#chunks + 1] = s:sub(i, i + take - 1)
		i += take
	end
	chunks[#chunks + 1] = s:sub(i)
	local out = {}
	for _, c in ipairs(chunks) do
		if #c > 0 then
			out[#out + 1] = c
		end
	end
	return out
end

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

-- XOR-keystream encrypts one chunk (must mirror the runtime decoder exactly)
local function encChunk(bytes, seed, salt, nonce)
	local st = bxor(bxor(seed % 4294967296, salt), nonce)
	local ek = bxor(seed % 4294967296, 0xA5A5)
	local mix = bxor(salt * 13 + 0x3C6E, nonce * 7)
	local enc = {}
	for j = 1, #bytes do
		st = m32(st, j, 0x7F)
		local kb = st % 256
		local mx = (j * salt + nonce + mix) % 256
		enc[j] = bxor(bxor(bytes[j], kb), bxor(mx, ek % 256))
		ek = m32(ek, j + 2, 0x5A)
		mix = bxor(mix, (j * 17 + salt) % 256)
	end
	return enc
end

local function quoteLuaString(s)
	local out = { '"' }
	for i = 1, #s do
		local ch = s:sub(i, i)
		local b = string.byte(ch)
		if ch == "\\" then
			out[#out + 1] = "\\\\"
		elseif ch == '"' then
			out[#out + 1] = '\\"'
		elseif ch == "\n" then
			out[#out + 1] = "\\n"
		elseif ch == "\r" then
			out[#out + 1] = "\\r"
		elseif ch == "\t" then
			out[#out + 1] = "\\t"
		elseif b == 0 then
			out[#out + 1] = "\\0"
		elseif b < 32 then
			out[#out + 1] = "\\" .. tostring(b)
		else
			out[#out + 1] = ch
		end
	end
	out[#out + 1] = '"'
	return table.concat(out)
end
M.quoteLuaString = quoteLuaString

-- Generates the full obfuscated runtime.
-- compiled: result of RC:compile()
-- rng: shared seeded generator
-- layer: nesting depth (0 = first pass)
-- junkBudget: junk instructions per proto
-- watermark: optional string stored in _G.__SV_WM__
-- at: anti-tamper package (or nil)
function M.genVm(compiled, rng, layer, junkBudget, watermark, at)
	local protos = compiled.protos
	local strings = compiled.strings
	local numbers = compiled.numbers
	local seed = compiled.seed % 4294967296
	-- Domain-separated stage keys: this is obfuscation key separation, not a
	-- substitute for a cryptographic secret. Each payload family uses a distinct
	-- derivation so code, string-vault, and integrity streams are not identical.
	local codeSeed = m32(seed, (layer or 0) + 1, 0x434F4445)
	local stringSeed = m32(seed, (layer or 0) + 1, 0x53545231)
	local integritySeed = m32(seed, (layer or 0) + 1, 0x494E5431)
	local opV = compiled.opV -- use the compiler's table directly (v2.4 re-derived it differently per layer -> mismatch)
	local mainIdx = compiled.mainIdx
	local AT_ERR = at and at.err or "sv"

	local flatProtos = {}
	for _, p in ipairs(protos) do
		flatProtos[#flatProtos + 1] = flattener.flatten(p, rng, opV, junkBudget)
	end

	-- encrypt flat code: one rolling key per state
	local checksums = {}
	local encProtos = {}
	for pIdx, p in ipairs(flatProtos) do
		local enc = {}
		local nInst = #p.flat
		for i = 1, nInst do
			local inst = p.flat[i]
			local chain = m32(codeSeed, pIdx, i - 1)
			for w = 1, 5 do
				enc[(i - 1) * 5 + w] = bxor(inst[w], chain)
			end
		end
		local ck = bxor(0xDEADBEEF, integritySeed)
		for i = 1, #enc do
			ck = (ck * 31 + enc[i] + (i - 1)) % 4294967296
		end
		-- Bind frame/control metadata as well as encrypted words. This catches
		-- edits to arity, vararg mode, slot bounds, and entry/exit states.
		local orig = protos[pIdx]
		local flat = flatProtos[pIdx]
		local meta = { orig.numParams, orig.isVararg, orig.maxSlot, flat.entry, flat.end_ }
		for mi, value in ipairs(meta) do
			ck = (ck * 31 + value + #enc + mi) % 4294967296
		end
		checksums[#checksums + 1] = ck
		encProtos[#encProtos + 1] = enc
	end

	-- string chunks: split, encrypt, base64
	local strChunkDefs = {}
	local strIdxToChunks = {}
	for si, s in ipairs(strings) do
		local chunks = splitString(s, rng)
		local idxs = {}
		for _, c in ipairs(chunks) do
			local salt = rng:int(65535) + 1
			local nonce = rng:int(65536)
			local bytes = { string.byte(c, 1, #c) }
			local enc = encChunk(bytes, stringSeed, salt, nonce)
			strChunkDefs[#strChunkDefs + 1] = { base64.encode(enc), salt, nonce, #bytes }
			idxs[#idxs + 1] = #strChunkDefs
		end
		strIdxToChunks[si] = idxs
	end
	-- decoy chunks
	for _ = 1, 8 do
		local len = 4 + rng:int(12)
		local enc = {}
		for j = 1, len do
			enc[j] = rng:int(256)
		end
		strChunkDefs[#strChunkDefs + 1] = { base64.encode(enc), rng:int(65535) + 1, rng:int(65536), len }
	end

	-- random internal names
	local used = {}
	local function nm(pre)
		local s
		repeat
			s = "_" .. pre
			local l = 6 + rng:int(5)
			local chars = "lI0oO"
			for _ = 1, l do
				local ci = rng:int(5) + 1
				s ..= chars:sub(ci, ci)
			end
			s ..= toBase36(rng:int(16777215))
		until not used[s]
		used[s] = true
		return s
	end
	local getg = nm("G")
	local setg = nm("E")
	local env0 = nm("Z")

	local function opN(i)
		return "_o" .. toBase36(i - 1)
	end
	-- opDefs: recover the compiler's ALL_R_OPS ordering (48 real ops, then
	-- decoys Z0..Z155 in base36) so handler tables can be emitted positionally
	local canon = compiled.canonToName
	local opDefs = {}
	local nameList = {}
	-- recover the original ordering: real ops in R_OPS order
	local R_ORDER = {
		"NOP", "LOADK", "LOADNIL", "LOADBOOL", "MOVE", "GETGLOBAL", "SETGLOBAL",
		"GETUPVAL", "SETUPVAL", "GETTABLE", "SETTABLE", "GETFIELD", "SETFIELD",
		"NEWTABLE", "SETLIST", "SELF", "CALL", "CALLM", "TAILCALL", "RETURN",
		"JMP", "JMPF", "JMPT", "CONCAT", "CLOSURE", "VARARG", "NOT", "NEG", "LEN",
		"ADD", "SUB", "MUL", "DIV", "MOD", "POW", "IDIV", "EQ", "NEQ", "LT", "LE",
		"GT", "GE", "BAND", "BOR", "BXOR", "SHL", "SHR", "EVALFN",
	}
	for i, name in ipairs(R_ORDER) do
		nameList[i] = name
	end
	local zi = 49
	while true do
		local nmz = "Z" .. toBase36(zi - 49)
		if opV[nmz] == nil then
			break
		end
		nameList[zi] = nmz
		zi += 1
	end
	for i, name in ipairs(nameList) do
		opDefs[#opDefs + 1] = "local " .. opN(i) .. "=" .. tostring(opV[name])
	end

	-- proto table
	local protoTab = {}
	for idx, enc in ipairs(encProtos) do
		local p = flatProtos[idx]
		local orig = protos[idx]
		local ups = {}
		for _, u in ipairs(orig.upvals) do
			ups[#ups + 1] = "{" .. u.from .. "," .. u.index .. "}"
		end
		local boxed = {}
		for _, r in ipairs(orig.boxedRegs or {}) do
			boxed[#boxed + 1] = tostring(r)
		end
		protoTab[#protoTab + 1] = "{" .. orig.numParams .. "," .. orig.isVararg .. "," .. orig.maxSlot .. ","
			.. p.entry .. "," .. p.end_ .. ",{" .. table.concat(enc, ",") .. "},{" .. table.concat(ups, ",") .. "},{" .. table.concat(boxed, ",") .. "}}"
	end

	local strTab = {}
	for _, e in ipairs(strChunkDefs) do
		strTab[#strTab + 1] = "{" .. quoteLuaString(e[1]) .. "," .. e[2] .. "," .. e[3] .. "," .. e[4] .. "}"
	end
	local chunkIdxTab = {}
	for _, arr in ipairs(strIdxToChunks) do
		local t = {}
		for _, v in ipairs(arr) do
			t[#t + 1] = tostring(v)
		end
		chunkIdxTab[#chunkIdxTab + 1] = "{" .. table.concat(t, ",") .. "}"
	end

	local numTab = {}
	for _, n in ipairs(numbers) do
		if n ~= n then
			numTab[#numTab + 1] = "(0/0)"
		elseif n == math.huge then
			numTab[#numTab + 1] = "(1/0)"
		elseif n == -math.huge then
			numTab[#numTab + 1] = "(-1/0)"
		elseif n % 1 == 0 and math.abs(n) < 0x7FFFFFFE then
			local a = rng:int(100) + 1
			local x = rng:int(65535)
			if n >= 0 then
				numTab[#numTab + 1] = "(bit32.bxor(" .. (n + a) .. "-" .. a .. "," .. x .. "," .. x .. "))"
			else
				numTab[#numTab + 1] = "(-bit32.bxor(" .. (-n + a) .. "-" .. a .. "," .. x .. "," .. x .. "))"
			end
		else
			numTab[#numTab + 1] = "(" .. fmtNumber(n) .. ")"
		end
	end

	-- opcode handlers
	local handlerDefs = {}
	local function emitOp(i, bodies)
		if type(bodies) == "string" then
			bodies = { bodies }
		end
		local chosen = bodies[rng:int(#bodies) + 1]
		handlerDefs[#handlerDefs + 1] = "_H[" .. opN(i) .. "]=function(I,RK) " .. chosen .. " end"
	end
	local function emitOpByName(name, bodies)
		for i, nm in ipairs(nameList) do
			if nm == name then
				emitOp(i, bodies)
				return
			end
		end
		error("unknown op " .. name)
	end

	emitOpByName("NOP", "")
	emitOpByName("LOADK", {
	"I.loc[I.a]=RK(I.b)",
	"local _hx=RK(I.b) I.loc[I.a]=_hx",
	"I.loc[I.a]=(RK(I.b))"
})
	emitOpByName("LOADNIL", {
	"I.loc[I.a]=nil",
	"local _hx=nil I.loc[I.a]=_hx",
	"I.loc[I.a]=(nil)"
})
	emitOpByName("LOADBOOL", {
	"I.loc[I.a]=(I.b~=0)",
	"local _hx=(I.b~=0) I.loc[I.a]=_hx",
	"I.loc[I.a]=not (I.b==0)"
})
	emitOpByName("MOVE", {
	"if I.a~=I.b then I.loc[I.a]=I.loc[I.b] end",
	"if I.a~=I.b then local _hx=I.loc[I.b] I.loc[I.a]=_hx end",
	"local _da,_db=I.a,I.b if _da~=_db then I.loc[_da]=I.loc[_db] end"
})
	emitOpByName("GETGLOBAL", "I.loc[I.a]=" .. getg .. "(_dec(I.b))")
	emitOpByName("SETGLOBAL", setg .. "(_dec(I.b),I.loc[I.a])")
	emitOpByName("GETUPVAL", "local _c=I.U[I.b+1] I.loc[I.a]=_c[1][_c[2]]")
	emitOpByName("SETUPVAL", "local _c=I.U[I.b+1] _c[1][_c[2]]=I.loc[I.a]")
	emitOpByName("GETTABLE", {
	"I.loc[I.a]=I.loc[I.b][RK(I.c)]",
	"local _t=I.loc[I.b] I.loc[I.a]=_t[RK(I.c)]",
	"local _k=RK(I.c) I.loc[I.a]=I.loc[I.b][_k]"
})
	emitOpByName("SETTABLE", {
	"I.loc[I.a][RK(I.b)]=RK(I.c)",
	"local _t=I.loc[I.a] _t[RK(I.b)]=RK(I.c)",
	"local _k=RK(I.b) I.loc[I.a][_k]=RK(I.c)"
})
	emitOpByName("GETFIELD", {
	"I.loc[I.a]=I.loc[I.b][_dec(I.c)]",
	"local _k=_dec(I.c) I.loc[I.a]=I.loc[I.b][_k]",
	"local _t=I.loc[I.b] I.loc[I.a]=_t[_dec(I.c)]"
})
	emitOpByName("SETFIELD", {
	"I.loc[I.a][_dec(I.b)]=RK(I.c)",
	"local _k=_dec(I.b) I.loc[I.a][_k]=RK(I.c)",
	"local _v=RK(I.c) I.loc[I.a][_dec(I.b)]=_v"
})
	emitOpByName("NEWTABLE", "I.loc[I.a]={}")
	emitOpByName("SETLIST", "local _bs=I.b local _bc=I.c local _l=I.loc local _aa=I.a if _bc==0 then _bc=I.top-_bs+1 if _bc<0 then _bc=0 end end for _i=1,_bc do _l[_aa][_i]=_l[_bs+_i-1] end")
	emitOpByName("SELF", "local _o=I.loc[I.b] local _k=_dec(I.c) I.loc[I.a+1]=_o I.loc[I.a]=_o[_k]")
	emitOpByName("CALL", "local _a,_b,_c=I.a,I.b,I.c or 0 local _l=I.loc local _f=_l[_a] local _ar={} if _b==0 or _b==nil then _b=I.top-_a if _b==nil or _b<0 then _b=0 end end for _i=1,_b do _ar[_i]=_l[_a+_i] end local _r=_PACK(_f(_UNP(_ar,1,_b))) if _c==0 then I.top=_a-1+(_r.n or 0) for _i=1,(_r.n or 0) do _l[_a+_i-1]=_r[_i] end else for _i=1,_c do _l[_a+_i-1]=_r[_i] end end")
	emitOpByName("CALLM", "local _a,_b,_c=I.a,I.b,I.c local _l=I.loc local _f=_l[_a] local _ar={} if _b==0 then _b=I.top-_a-1 if _b<0 then _b=0 end end for _i=1,_b do _ar[_i]=_l[_a+_i+1] end local _r=_PACK(_f(_l[_a+1],_UNP(_ar,1,_b))) if _c==0 then I.top=_a-1+_r.n for _i=1,_r.n do _l[_a+_i-1]=_r[_i] end else for _i=1,_c do _l[_a+_i-1]=_r[_i] end end")
	emitOpByName("TAILCALL", "local _a,_b=I.a,I.b local _l=I.loc local _f=_l[_a] local _ar={} if _b==0 then _b=I.top-_a if _b<0 then _b=0 end end for _i=1,_b do _ar[_i]=_l[_a+_i] end I.done=true I.rets=_PACK(_f(_UNP(_ar,1,_b)))")
	emitOpByName("RETURN", "local _a,_b=I.a,I.b local _l=I.loc local _rets={n=0} if _b==0 then if _a~=0 then local _n=I.top-_a+1 if _n<0 then _n=0 end for _i=1,_n do _rets[_i]=_l[_a+_i-1] end _rets.n=_n end else for _i=1,_b do _rets[_i]=_l[_a+_i-1] end _rets.n=_b end I.done=true I.rets=_rets")
	emitOpByName("JMP", {
	"I.jumpTo=I.a I.jump=true",
	"local _t=I.a I.jumpTo=_t I.jump=true",
	"I.jump=true I.jumpTo=I.a"
})
	emitOpByName("JMPF", {
	"if not I.loc[I.a] then I.jumpTo=I.b I.jump=true end",
	"if I.loc[I.a]==false or I.loc[I.a]==nil then I.jumpTo=I.b I.jump=true end",
	"local _v=I.loc[I.a] if not _v then I.jumpTo=I.b I.jump=true end"
})
	emitOpByName("JMPT", {
	"if I.loc[I.a] then I.jumpTo=I.b I.jump=true end",
	"if not (I.loc[I.a]==false or I.loc[I.a]==nil) then I.jumpTo=I.b I.jump=true end",
	"local _v=I.loc[I.a] if _v then I.jumpTo=I.b I.jump=true end"
})
	emitOpByName("CONCAT", "local _n=I.c-I.b+1 if _n<0 then _n=0 end local _t={} for _i=1,_n do _t[_i]=RK(I.b+_i-1) end I.loc[I.a]=_CON(_t)")
	emitOpByName("CLOSURE", "local _idx=I.b local _sub=_protos[_idx] local _ups={} local _desc=_sub[7] local _boxed=I.boxed local _bs=nil if _boxed then _bs={} for _i=1,#_boxed do _bs[_boxed[_i]+1]=true end end for _i=1,#_desc do local _d=_desc[_i] if _d[1]==1 then if _bs and _bs[_d[2]+1] then local _t={} _t[_d[2]]=I.loc[_d[2]] _ups[_i]={_t,_d[2]} else _ups[_i]={I.loc,_d[2]} end else _ups[_i]=I.U[_d[2]+1] end end I.loc[I.a]=function(...) return _RUN(_idx,_ups,...) end")
	emitOpByName("VARARG", "local _n=I.b if _n==0 then _n=I.VAn end local _v=I.VA or {} for _i=1,_n do I.loc[I.a+_i-1]=_v[_i] end if I.b==0 then I.top=I.a-1+_n end")
	emitOpByName("NOT", {
	"I.loc[I.a]=not I.loc[I.b]",
	"local _v=I.loc[I.b] I.loc[I.a]=not _v",
	"I.loc[I.a]=(not I.loc[I.b])"
})
	emitOpByName("NEG", "I.loc[I.a]=-I.loc[I.b]")
	emitOpByName("LEN", "I.loc[I.a]=#I.loc[I.b]")
	emitOpByName("ADD", {
	"I.loc[I.a]=RK(I.b)+RK(I.c)",
	"I.loc[I.a]=RK(I.c)+RK(I.b)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_hx+_hy",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=(_hx+_hy)-(0*(_hx-_hy))",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=(_hx+_hy)+0"
})
	emitOpByName("SUB", {
	"I.loc[I.a]=RK(I.b)-RK(I.c)",
	"local _hx=RK(I.b) I.loc[I.a]=_hx-RK(I.c)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_hx-_hy",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_hx+(-_hy)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=(_hx-_hy)+0"
})
	emitOpByName("MUL", {
	"I.loc[I.a]=RK(I.b)*RK(I.c)",
	"I.loc[I.a]=RK(I.c)*RK(I.b)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_hx*_hy",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=(_hx*_hy)+0",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=(_hx*_hy)-(0*(_hx+_hy))"
})
	emitOpByName("DIV", {
	"I.loc[I.a]=RK(I.b)/RK(I.c)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_hx/_hy",
	"local _hx=RK(I.b) I.loc[I.a]=_hx/RK(I.c)"
})
	emitOpByName("MOD", {
	"I.loc[I.a]=RK(I.b)%RK(I.c)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_hx%_hy",
	"local _hx=RK(I.b) I.loc[I.a]=_hx%RK(I.c)"
})
	emitOpByName("POW", {
	"I.loc[I.a]=RK(I.b)^RK(I.c)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_hx^_hy",
	"local _hx=RK(I.b) I.loc[I.a]=_hx^RK(I.c)"
})
	emitOpByName("IDIV", { "I.loc[I.a]=_MF(RK(I.b)/RK(I.c))", "local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_MF(_hx/_hy)" })
	emitOpByName("EQ", {
	"I.loc[I.a]=(RK(I.b)==RK(I.c))",
	"I.loc[I.a]=(RK(I.c)==RK(I.b))",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=(_hx==_hy)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=not (_hx~=_hy)"
})
	emitOpByName("NEQ", {
	"I.loc[I.a]=(RK(I.b)~=RK(I.c))",
	"I.loc[I.a]=(RK(I.c)~=RK(I.b))",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=(_hx~=_hy)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=not (_hx==_hy)"
})
	emitOpByName("LT", {
	"I.loc[I.a]=(RK(I.b)<RK(I.c))",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=(_hx<_hy)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=not (_hx>=_hy)"
})
	emitOpByName("LE", {
	"I.loc[I.a]=(RK(I.b)<=RK(I.c))",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=(_hx<=_hy)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=not (_hx>_hy)"
})
	emitOpByName("GT", {
	"I.loc[I.a]=(RK(I.b)>RK(I.c))",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=(_hx>_hy)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=not (_hx<=_hy)"
})
	emitOpByName("GE", {
	"I.loc[I.a]=(RK(I.b)>=RK(I.c))",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=(_hx>=_hy)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=not (_hx<_hy)"
})
	emitOpByName("BAND", {
	"I.loc[I.a]=_BA(RK(I.b),RK(I.c))",
	"I.loc[I.a]=_BA(RK(I.c),RK(I.b))",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_BA(_hx,_hy)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_BA(_BA(_hx,_hy),0xFFFFFFFF)"
})
	emitOpByName("BOR", {
	"I.loc[I.a]=_BO(RK(I.b),RK(I.c))",
	"I.loc[I.a]=_BO(RK(I.c),RK(I.b))",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_BO(_hx,_hy)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_BO(_BO(_hx,_hy),0)"
})
	emitOpByName("BXOR", {
	"I.loc[I.a]=_BX(RK(I.b),RK(I.c))",
	"I.loc[I.a]=_BX(RK(I.c),RK(I.b))",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_BX(_hx,_hy)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_BX(_BX(_hx,_hy),0)"
})
	emitOpByName("SHL", {
	"I.loc[I.a]=_LS(RK(I.b),RK(I.c))",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_LS(_hx,_hy)",
	"local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_LS(_LS(_hx,_hy),0)"
})
	emitOpByName("SHR", { "I.loc[I.a]=_RS(RK(I.b),RK(I.c))", "local _hx=RK(I.b) local _hy=RK(I.c) I.loc[I.a]=_RS(_hx,_hy)" })
	emitOpByName("EVALFN", '_ERR("' .. AT_ERR .. ':omit-off",0)')
	-- decoy handlers
	for zi2 = 49, #nameList do
		emitOp(zi2, "")
	end

	local handlerSrc = table.concat(handlerDefs, "\n")

	local wmCode = watermark and ('if _G then pcall(function() _G["__SV_WM__"]=' .. quoteLuaString(watermark) .. " end) end") or ""

	local parts = {}
	local function W(s)
		parts[#parts + 1] = s
	end

	W("return(function(...)\n")
	W("local _SEL=select local _ERR=error local _BYTE=string.byte local _CHAR=string.char local _CON=table.concat local _UNP=table.unpack or unpack local _MF=math.floor local _BX=bit32.bxor local _BA=bit32.band local _BO=bit32.bor local _LS=bit32.lshift local _RS=bit32.rshift\n")
	W('local function _PACK(...) return {n=_SEL("#",...),...} end\n')
	if wmCode ~= "" then
		W(wmCode .. "\n")
	end
	W("local " .. env0 .. "=(getfenv and getfenv(0))or _G or {}\n")
	W("local " .. getg .. "=function(n) local v=" .. env0 .. "[n] if v~=nil then return v end if _G then v=_G[n] if v~=nil then return v end end return nil end\n")
	W("local " .. setg .. "=function(n,v) " .. env0 .. "[n]=v end\n")
	W("local _seedC=" .. tostring(codeSeed) .. " local _seedS=" .. tostring(stringSeed) .. " local _seedI=" .. tostring(integritySeed) .. "\n")
	W("local function _MIX(a,b,c) a=_BA(_BX(a,_LS(_BA(b+c,0xFFFFFFFF),7)),0xFFFFFFFF) a=_BA(_BX(a,_RS(a,13)),0xFFFFFFFF) a=_BA(_BX(a,_LS(a,17)),0xFFFFFFFF) return _BA(a+0x9E3779B1,0xFFFFFFFF) end\n")
	W('local _osclock=rawget(_G,"os") and rawget(rawget(_G,"os"),"clock") or nil\n')
	W(table.concat(opDefs, "\n") .. "\n")
	W("local _protos={" .. table.concat(protoTab, ",") .. "}\n")
	W("local _chk={" .. table.concat(checksums, ",") .. "}\n")
	W("local _chunks={" .. table.concat(strTab, ",") .. "}\n")
	W("local _chunkMap={" .. table.concat(chunkIdxTab, ",") .. "}\n")
	W("local _nums={" .. table.concat(numTab, ",") .. "}\n")
	W("local _cache={}\n")
	-- base64 decode table + decoder
	W('local _B64T="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"\n')
	W("local _B64D={}\n")
	W("for _i=1,#_B64T do _B64D[_BYTE(_B64T,_i)]=_i-1 end\n")
	W("local function _b64d(s)\n")
	W("  local out={} local acc=0 local nb=0\n")
	W("  for _i=1,#s do\n")
	W("    local v=_B64D[_BYTE(s,_i)]\n")
	W("    if v then\n")
	W("      acc=acc*64+v nb=nb+6\n")
	W("      if nb>=8 then nb=nb-8 out[#out+1]=_MF(acc/2^nb)%256 acc=acc%2^nb end\n")
	W("    end\n")
	W("  end\n")
	W("  return out\n")
	W("end\n")
	-- string constant decoder (mirrors encChunk)
	W("local _dec=function(v)\n")
	W("  local idx=v-0x600000\n")
	W("  local cv=_cache[idx] if cv~=nil then return cv end\n")
	W("  local arr=_chunkMap[idx+1]\n")
	W('  if not arr then _cache[idx]="" return "" end\n')
	W("  local parts={}\n")
	W("  for _ci=1,#arr do\n")
	W("    local e=_chunks[arr[_ci]]\n")
	W("    local data=_b64d(e[1])\n")
	W("    local salt=e[2] local nonce=e[3] local n=e[4]\n")
	W("    if n>#data then n=#data end\n")
	W("    local st=_BX(_seedS,salt,nonce)\n")
	W("    local ek=_BX(_seedS,42405)\n")
	W("    local mix=_BX(salt*13+0x3C6E,nonce*7)\n")
	W("    local cs={}\n")
	W("    for j=1,n do\n")
	W("      st=_MIX(st,j,0x7F)\n")
	W("      local kb=st%256\n")
	W("      local mx=(j*salt+nonce+mix)%256\n")
	W("      cs[j]=_CHAR(_BA(_BX(_BX(data[j],kb),_BX(mx,ek%256)),255))\n")
	W("      ek=_MIX(ek,j+2,0x5A)\n")
	W("      mix=_BX(mix,(j*17+salt)%256)\n")
	W("    end\n")
	W("    parts[_ci]=_CON(cs)\n")
	W('    _chunks[arr[_ci]][1]=""\n')
	W("  end\n")
	W("  local result=_CON(parts)\n")
	W("  _cache[idx]=result\n")
	W("  return result\n")
	W("end\n")
	-- integrity verification (runs once at load)
	W("local function _verifyChkOne(pi) local p=_protos[pi] local code=p[6] local ck=_BX(0xDEADBEEF,_seedI) for i=1,#code do ck=(ck*31+code[i]+(i-1))%4294967296 end local meta={p[1],p[2],p[3],p[4],p[5]} for mi,v in ipairs(meta) do ck=(ck*31+v+#code+mi)%4294967296 end if ck~=_chk[pi] then _ERR(\"" .. AT_ERR .. "\",0) end end\n")
	-- Tiny build-randomized startup integrity micro-VM. This is a compact check
	-- interpreter, not a port of upstream archive's full Tier-1/Tier-3 engines.
	local microIds, microUsed = {}, {}
	for _, key in ipairs({ "verify", "chunks", "counts", "halt" }) do
		local id
		repeat id = rng:int(1948) + 100 until not microUsed[id]
		microUsed[id] = true
		microIds[key] = id
	end
	local microChecks = { microIds.verify, microIds.chunks, microIds.counts }
	for i = #microChecks, 2, -1 do
		local j = rng:int(i) + 1
		microChecks[i], microChecks[j] = microChecks[j], microChecks[i]
	end
	local microProgram = {}
	for _, op in ipairs(microChecks) do microProgram[#microProgram + 1] = "{" .. op .. ",0}" end
	microProgram[#microProgram + 1] = "{" .. microIds.halt .. ",0}"
	W("local _micro={" .. table.concat(microProgram, ",") .. "} local _mp=1 while _mp<=#_micro do local _mi=_micro[_mp] local _mo=_mi[1] if _mo==" .. microIds.verify .. " then for _pi=1,#_protos do _verifyChkOne(_pi) end elseif _mo==" .. microIds.chunks .. " then for _ci=1,#_chunks do local _e=_chunks[_ci] if type(_e)~=\"table\" or type(_e[1])~=\"string\" or type(_e[2])~=\"number\" or type(_e[3])~=\"number\" or type(_e[4])~=\"number\" or _e[4]<0 then _ERR(\"" .. AT_ERR .. "\",0) end end for _si=1,#_chunkMap do local _a=_chunkMap[_si] if type(_a)~=\"table\" then _ERR(\"" .. AT_ERR .. "\",0) end for _j=1,#_a do if _a[_j]<1 or _a[_j]>#_chunks or _a[_j]%1~=0 then _ERR(\"" .. AT_ERR .. "\",0) end end end elseif _mo==" .. microIds.counts .. " then if #_protos~=" .. #protos .. " or #_chunkMap~=" .. #strings .. " or #_chunks~=" .. #strChunkDefs .. " then _ERR(\"" .. AT_ERR .. "\",0) end elseif _mo==" .. microIds.halt .. " then break else _ERR(\"" .. AT_ERR .. "\",0) end _mp=_mp+1 end\n")
	W("local _H={}\nlocal _SMK={}\nlocal _RUN\n")
	W(handlerSrc .. "\n")
	W("_RUN=function(protoIdx,upvals,...)\n")
	W("local _proto=_protos[protoIdx]\n")
	W("local _code=_proto[6]\n")
	W("local _np=_proto[1]\n")
	W("local _isva=_proto[2]==1\n")
	W("local _entry=_proto[4]\n")
	W("local _END=_proto[5]\n")
	W("local I={state=_entry,loc={},U=upvals,top=0,VA=nil,VAn=0,jumpTo=0,jump=false,a=0,b=0,c=0,done=false,rets=nil,boxed=_protos[protoIdx][8]}\n")
	W("local _args={...}\n")
	W('local _nargs=_SEL("#",...)\n')
	W("for i=1,_np do I.loc[i-1]=_args[i] end\n")
	W("if _isva then local VA={} local VN=0 for i=_np+1,_nargs do VN=VN+1 VA[VN]=_args[i] end I.VA=VA I.VAn=VN end\n")
	W("local function RK(v) if v>=0x600000 then return _dec(v) elseif v>=0x400000 then return _nums[v-0x400000+1] else return I.loc[v] end end\n")
	W("local myK=_SMK[protoIdx]\n")
	W("if not myK then myK={} _SMK[protoIdx]=myK end\n")
	W("local _codeRef=_code\nlocal _myKRef=myK\nlocal _h1Ref=_H[1]\nlocal _hLenRef=#_H\n")
	W("local _intcnt=0 local _lastCk=_osclock and _osclock() or 0\n")
	W("while I.state~=_END do\n")
	W("_intcnt=_intcnt+1\n")
	W("if _intcnt>=8192 then\n")
	W("_intcnt=0\n")
	W('if _code~=_codeRef then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if _SMK[protoIdx]~=_myKRef then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if _H[1]~=_h1Ref then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if #_H~=_hLenRef then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_H[1])~="function" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_code)~="table" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_H)~="table" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(myK)~="table" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_H)~="table" or type(_H[1])~="function" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('local _hc=#_H if _hc<1 then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_H[_hc])~="function" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_H[math.max(1,_hc//2)])~="function" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_H[math.max(1,_hc//4)])~="function" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if _hc<8 then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_H)~="table" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_protos[1])~="table" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_H[1])~="function" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if #_H~=_hc then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_H[_hc])~="function" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_protos[#_protos])~="table" then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if type(_protos)~="table" or #_protos<1 then _ERR("' .. AT_ERR .. '",0) end\n')
	W('if _osclock then local _now=_osclock() if _now-_lastCk>5 then _ERR("' .. AT_ERR .. '",0) end _lastCk=_now end\n')
	W("end\n")
	W("local base=I.state*5\n")
	W("local k=myK[I.state+1]\n")
	W("if k==nil then k=_MIX(_seedC,protoIdx,I.state) myK[I.state+1]=k end\n")
	W("local opc=_BX(_code[base+1],k)\n")
	W("local a=_BX(_code[base+2],k)\n")
	W("local b=_BX(_code[base+3],k)\n")
	W("local c=_BX(_code[base+4],k)\n")
	W("local ns=_BX(_code[base+5],k)\n")
	W("local nk=_MIX(k,I.state+1,protoIdx)\n")
	W("_code[base+1]=_BX(opc,nk)\n")
	W("_code[base+2]=_BX(a,nk)\n")
	W("_code[base+3]=_BX(b,nk)\n")
	W("_code[base+4]=_BX(c,nk)\n")
	W("_code[base+5]=_BX(ns,nk)\n")
	W("myK[I.state+1]=nk\n")
	W("I.a=a; I.b=b; I.c=c; I.jump=false; I.jumpTo=ns\n")
	W("local h=_H[opc]\n")
	W('if not h then _ERR("' .. AT_ERR .. '",0) end\n')
	W("h(I,RK)\n")
	W("if I.done then return _UNP(I.rets,1,I.rets.n) end\n")
	W("I.state = I.jump and I.jumpTo or ns\n")
	W("end\nend\nlocal _u={}\n")
	W("return _RUN(" .. tostring(mainIdx) .. ",_u,...)\n")
	W("end)(...)\n")

	return {
		lua = table.concat(parts),
		atCount = at and #at.checks or 0,
	}
end

return M
