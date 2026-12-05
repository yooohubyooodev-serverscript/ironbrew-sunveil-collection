--!strict
-- Register-based bytecode compiler.
-- This is a heavily repaired port of the v2.4 RC compiler. Fixes over v2.4:
--  * K-constant space split: numbers at 0x400000|idx, strings at 0x600000|idx
--    (v2.4 used one flag for both -> constant collisions)
--  * main proto index tracked explicitly (v2.4 ran proto 0 which is the first
--    closure whenever the program has functions)
--  * CLOSURE no longer copies captured values into scratch registers;
--    the runtime builds live upvalue cells instead (fixes self-recursive
--    local functions and mutable upvalues)
--  * per-iteration boxing for locals declared inside loop bodies (real Lua
--    closure-over-loop-variable semantics)
--  * full multiple-return discipline: last-arg / last-exp calls and varargs
--    expand (f(g()), return f(), return ..., local t = {f()}, for-in explists)
--  * bare `return` returns zero values; multret returns keep a valid base
--  * `..` compiles to CONCAT in binary expressions (was missing entirely)
--  * IfExp emits the end-jump after every clause (v2.4 fell through into the
--    otherwise branch)
--  * ForNum `continue` jumps to the increment, not the body start
--  * ForIn explists evaluate to (iterator, state, control) with want=3
--  * FunctionStat: method names honored, implicit self parameter added,
--    local targets written through registers instead of always SETGLOBAL
--  * opcode value collisions resolved deterministically (v2.4 hung forever)

local hash = require("./hash")
local m32 = hash.m32

local M = {}

local CONST_FLAG = 0x400000
local STR_FLAG = 0x200000 -- string constants live at CONST_FLAG|STR_FLAG|idx

M.CONST_FLAG = CONST_FLAG
M.STR_FLAG = STR_FLAG

local R_OPS = {
	"NOP", "LOADK", "LOADNIL", "LOADBOOL", "MOVE", "GETGLOBAL", "SETGLOBAL",
	"GETUPVAL", "SETUPVAL", "GETTABLE", "SETTABLE", "GETFIELD", "SETFIELD",
	"NEWTABLE", "SETLIST", "SELF", "CALL", "CALLM", "TAILCALL", "RETURN",
	"JMP", "JMPF", "JMPT", "CONCAT", "CLOSURE", "VARARG", "NOT", "NEG", "LEN",
	"ADD", "SUB", "MUL", "DIV", "MOD", "POW", "IDIV", "EQ", "NEQ", "LT", "LE",
	"GT", "GE", "BAND", "BOR", "BXOR", "SHL", "SHR", "EVALFN",
}
local function toBase36(n: number): string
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

local ALL_R_OPS = {}
do
	for _, op in ipairs(R_OPS) do
		ALL_R_OPS[#ALL_R_OPS + 1] = op
	end
	for i = 0, 155 do
		-- decoy opcodes so handler tables can't be read off by position
		ALL_R_OPS[#ALL_R_OPS + 1] = "Z" .. toBase36(i)
	end
end

local BIN_OP_MAP = {
	["+"] = "ADD", ["-"] = "SUB", ["*"] = "MUL", ["/"] = "DIV", ["%"] = "MOD",
	["^"] = "POW", [".."] = "CONCAT", ["//"] = "IDIV",
	["=="] = "EQ", ["~="] = "NEQ", ["<"] = "LT", ["<="] = "LE", [">"] = "GT", [">="] = "GE",
	["&"] = "BAND", ["|"] = "BOR", ["~"] = "BXOR", ["<<"] = "SHL", [">>"] = "SHR",
}

local RC = {}
RC.__index = RC

function M.new(rng, macros, source)
	local self = setmetatable({}, RC)
	self.rng = rng
	self.seed = rng.seed % 4294967296
	self.strings = {}
	self.numbers = {}
	self.protos = {}
	self.strIdx = {}
	self.numIdx = {}
	self.opV = {}
	self.canonToName = {}
	self.macros = macros or {}
	self.source = source or ""
	-- deterministic opcode assignment with collision resolution
	local seen = {}
	for i, name in ipairs(ALL_R_OPS) do
		local v, attempts = 0, 0
		repeat
			v = m32(self.seed, i - 1 + attempts * 611, 0x11) % 16777216
			if v == 0 then
				v = i + 999
			end
			attempts += 1
		until not seen[v]
		seen[v] = true
		self.opV[name] = v
		self.canonToName[v] = name
	end
	return self
end

function RC:istr(s)
	local i = self.strIdx[s]
	if i then
		return i
	end
	i = #self.strings
	self.strings[#self.strings + 1] = s
	self.strIdx[s] = i
	return i
end

function RC:inum(n)
	if n == 0 and 1 / n < 0 then
		n = 0 -- normalize -0
	end
	local i = self.numIdx[n]
	if i then
		return i
	end
	i = #self.numbers
	self.numbers[#self.numbers + 1] = n
	self.numIdx[n] = i
	return i
end

function RC:K_str(s)
	return CONST_FLAG + STR_FLAG + self:istr(s)
end

function RC:K_num(n)
	return CONST_FLAG + self:inum(n)
end

function M.isStrK(v)
	return v >= CONST_FLAG + STR_FLAG
end

function M.isNumK(v)
	return v >= CONST_FLAG and v < CONST_FLAG + STR_FLAG
end

function RC:compile(chunk)
	local main = self:cf({ params = {}, vararg = true, body = chunk.body, parent = nil })
	local mainIdx = #self.protos + 1
	table.insert(self.protos, main)
	return {
		protos = self.protos,
		strings = self.strings,
		numbers = self.numbers,
		seed = self.seed,
		opV = self.opV,
		canonToName = self.canonToName,
		mainIdx = mainIdx,
	}
end

-- Compiles one function body into a proto.
function RC:cf(b)
	local self_ = self
	local code = {}
	local regTop, maxSlot = 0, 0

	local function alloc()
		local r = regTop
		regTop += 1
		if regTop > maxSlot then
			maxSlot = regTop
		end
		return r
	end

	local function freeTo(n)
		if n < regTop then
			regTop = n
		end
	end

	local function emit(op, a, bb, c)
		code[#code + 1] = self_.opV[op]
		code[#code + 1] = a or 0
		code[#code + 1] = bb or 0
		code[#code + 1] = c or 0
		code[#code + 1] = 0
		return (#code - 5) / 5 -- 0-based instruction index
	end

	local function here()
		return #code / 5
	end

	local function patch(at, slot, tgt)
		code[at * 5 + slot + 1] = tgt
	end

	-- scopes: { map = {name -> reg}, isLoopBody = bool }
	local scopes = { { map = {}, isLoopBody = false } }
	local upvals = {}
	local upvalMap = {}
	local boxedRegs = {}
	local parentCtx = b.parent
	local loopStack = {}

	local function pscope(isLoopBody)
		scopes[#scopes + 1] = { map = {}, isLoopBody = isLoopBody or false }
	end

	local function oscope()
		scopes[#scopes] = nil
	end

	local function decl(n)
		local sc = scopes[#scopes]
		local existing = sc.map[n]
		if existing then
			return existing
		end
		local r = alloc()
		sc.map[n] = r
		if sc.isLoopBody then
			boxedRegs[r] = true
		end
		return r
	end

	local function find(n)
		for i = #scopes, 1, -1 do
			local r = scopes[i].map[n]
			if r then
				return r
			end
		end
		return -1
	end

	-- Captures `n` as an upvalue of the frame being compiled, forcing
	-- intermediate ancestor frames to capture it too so the runtime cell
	-- chain resolves frame-by-frame (v2.4 produced descriptors pointing at
	-- non-immediate frames, which broke level-2+ captures).
	local function cap(n)
		if upvalMap[n] then
			return upvalMap[n]
		end
		if not parentCtx then
			return -1
		end
		-- walk the parent chain until n is visible (as local or upval)
		local chain = {}
		local ctx = parentCtx
		local foundLocal, foundIdx, found = false, -1, false
		while ctx do
			local l = ctx.find(n)
			if l >= 0 then
				foundLocal, foundIdx, found = true, l, true
				break
			end
			local u = ctx.upvalMap[n]
			if u then
				foundIdx, found = u, true
				break
			end
			chain[#chain + 1] = ctx
			ctx = ctx.parent
		end
		if not found then
			return -1
		end
		-- register captures from the deepest chained frame down to the parent
		local childIdx
		for i = #chain, 1, -1 do
			local c = chain[i]
			local eFrom, eIdx
			if i == #chain then
				eFrom = foundLocal and "local" or "upval"
				eIdx = foundIdx
			else
				eFrom = "upval"
				eIdx = childIdx
			end
			local ii = #c.upvals
			c.upvals[ii + 1] = { from = eFrom, index = eIdx, name = n }
			c.upvalMap[n] = ii
			childIdx = ii
		end
		local i2 = #upvals
		if #chain == 0 then
			upvals[i2 + 1] = { from = foundLocal and "local" or "upval", index = foundIdx, name = n }
		else
			upvals[i2 + 1] = { from = "upval", index = childIdx, name = n }
		end
		upvalMap[n] = i2
		return i2
	end

	local ctx = { find = find, upvalMap = upvalMap, upvals = upvals, parent = parentCtx }

	local function curLoop()
		return loopStack[#loopStack]
	end

	local function pLoop(l)
		loopStack[#loopStack + 1] = l
	end

	local function oLoop()
		loopStack[#loopStack] = nil
	end

	for _, p in ipairs(b.params) do
		decl(p)
	end

	local ex -- forward
	local st -- forward

	-- Emits a call (plain or method) with the callee placed at `base`.
	-- want == 0: multret (results extend to top); want > 0: fixed count.
	-- Supports last-argument expansion (trailing Call or Vararg).
	local function compileCallAt(cn, base, want)
		local argc = #cn.args
		local argBase
		if cn.method then
			local objR = alloc()
			ex(cn.callee, objR)
			emit("SELF", base, objR, self_:K_str(cn.method))
			argBase = base + 2
		else
			ex(cn.callee, base)
			argBase = base + 1
		end
		while regTop < argBase do
			alloc()
		end
		local last = cn.args[argc]
		if argc > 0 and last and (last.type == "Call" or last.type == "Vararg") then
			for i = 1, argc - 1 do
				local t = alloc()
				ex(cn.args[i], t)
			end
			local pos = argBase + (argc - 1)
			while regTop <= pos do
				alloc()
			end
			if last.type == "Call" then
				compileCallAt(last, pos, 0)
			else
				emit("VARARG", pos, 0)
			end
			if cn.method then
				emit("CALLM", base, 0, want)
			else
				emit("CALL", base, 0, want)
			end
		else
			for i = 1, argc do
				local t = alloc()
				ex(cn.args[i], t)
			end
			if cn.method then
				emit("CALLM", base, argc, want)
			else
				emit("CALL", base, argc, want)
			end
		end
	end

	-- Evaluates an expression list so that `want` consecutive registers
	-- starting at the returned base hold the first `want` values.
	-- The last expression expands when it is a Call or Vararg.
	local function compileExprList(exps, want)
		local rbase = alloc()
		while regTop <= rbase do
			alloc()
		end
		local m = #exps
		local last = exps[m]
		if m == 0 then
			for i = 1, want do
				local t = rbase + i - 1
				while regTop <= t do
					alloc()
				end
				emit("LOADNIL", t)
			end
			return rbase
		end
		if last.type == "Call" then
			for i = 1, m - 1 do
				local t = rbase + i - 1
				while regTop <= t do
					alloc()
				end
				ex(exps[i], t)
			end
			local w = math.max(1, want - (m - 1))
			local callPos = rbase + m - 1
			while regTop <= callPos do
				alloc()
			end
			compileCallAt(last, callPos, w)
			while regTop < rbase + want do
				alloc()
			end
			return rbase
		end
		if last.type == "Vararg" then
			for i = 1, m - 1 do
				local t = rbase + i - 1
				while regTop <= t do
					alloc()
				end
				ex(exps[i], t)
			end
			local pos = rbase + m - 1
			while regTop <= pos do
				alloc()
			end
			emit("VARARG", pos, 0)
			while regTop < rbase + want do
				alloc()
			end
			return rbase
		end
		local cnt = math.max(m, want)
		for i = 1, cnt do
			local t = rbase + i - 1
			while regTop <= t do
				alloc()
			end
			if i <= m then
				ex(exps[i], t)
			else
				emit("LOADNIL", t)
			end
		end
		return rbase
	end

	local function compileFunctionBody(params, vararg, body, noCff)
		local sub = self_:cf({
			params = params,
			vararg = vararg,
			body = body,
			parent = ctx,
		})
		if noCff then
			sub.noCff = true
		end
		local idx = #self_.protos + 1
		table.insert(self_.protos, sub)
		return idx
	end

	function ex(node, dest)
		if dest == nil then
			dest = alloc()
		end
		local t = node.type
		if t == "Nil" then
			emit("LOADNIL", dest)
		elseif t == "Boolean" then
			emit("LOADBOOL", dest, node.value and 1 or 0)
		elseif t == "Number" then
			emit("LOADK", dest, self_:K_num(node.value))
		elseif t == "String" then
			emit("LOADK", dest, self_:K_str(node.value))
		elseif t == "Vararg" then
			emit("VARARG", dest, 1)
		elseif t == "Name" then
			local slot = find(node.name)
			if slot >= 0 then
				if dest ~= slot then
					emit("MOVE", dest, slot)
				end
			else
				local uv = upvalMap[node.name]
				if uv then
					emit("GETUPVAL", dest, uv)
				else
					local cc = cap(node.name)
					if cc >= 0 then
						emit("GETUPVAL", dest, cc)
					else
						emit("GETGLOBAL", dest, self_:K_str(node.name))
					end
				end
			end
		elseif t == "Paren" then
			ex(node.exp, dest)
		elseif t == "Unary" then
			ex(node.arg, dest)
			if node.op == "-" then
				emit("NEG", dest, dest)
			elseif node.op == "not" then
				emit("NOT", dest, dest)
			elseif node.op == "#" then
				emit("LEN", dest, dest)
			end
		elseif t == "Binary" then
			if node.op == "and" then
				ex(node.left, dest)
				local j = emit("JMPF", dest, 0)
				ex(node.right, dest)
				patch(j, 2, here())
			elseif node.op == "or" then
				ex(node.left, dest)
				local j = emit("JMPT", dest, 0)
				ex(node.right, dest)
				patch(j, 2, here())
			else
				local l = alloc()
				ex(node.left, l)
				local r = alloc()
				ex(node.right, r)
				emit(BIN_OP_MAP[node.op] or "NOP", dest, l, r)
				if dest + 1 <= l then
					freeTo(dest + 1)
				end
			end
		elseif t == "Table" then
			emit("NEWTABLE", dest)
			local lf, rf, xf = {}, {}, {}
			for _, f in ipairs(node.fields) do
				if f.kind == "list" then
					lf[#lf + 1] = f
				elseif f.kind == "rec" then
					rf[#rf + 1] = f
				else
					xf[#xf + 1] = f
				end
			end
			if #lf > 0 then
				local bs = alloc()
				local lastv = lf[#lf].value
				local expands = lastv.type == "Call" or lastv.type == "Vararg"
				local fixed = expands and (#lf - 1) or #lf
				for i = 1, fixed do
					local pos = bs + i - 1
					while regTop <= pos do
						alloc()
					end
					ex(lf[i].value, pos)
				end
				if expands then
					local pos = bs + #lf - 1
					while regTop <= pos do
						alloc()
					end
					if lastv.type == "Call" then
						compileCallAt(lastv, pos, 0)
					else
						emit("VARARG", pos, 0)
					end
					emit("SETLIST", dest, bs, 0) -- count extends to top
				else
					emit("SETLIST", dest, bs, #lf)
				end
				freeTo(bs)
			end
			for _, f in ipairs(rf) do
				local v = alloc()
				ex(f.value, v)
				emit("SETFIELD", dest, self_:K_str(f.name), v)
				freeTo(v)
			end
			for _, f in ipairs(xf) do
				local k = alloc()
				ex(f.key, k)
				local v = alloc()
				ex(f.value, v)
				emit("SETTABLE", dest, k, v)
				freeTo(k)
			end
		elseif t == "Function" then
			local idx = compileFunctionBody(node.body.params, node.body.vararg, node.body.body, false, false)
			emit("CLOSURE", dest, idx, 0)
		elseif t == "Index" then
			local o = alloc()
			ex(node.object, o)
			local k = alloc()
			ex(node.key, k)
			emit("GETTABLE", dest, o, k)
			if dest + 1 <= o then
				freeTo(dest + 1)
			end
		elseif t == "Member" then
			local o = alloc()
			ex(node.object, o)
			emit("GETFIELD", dest, o, self_:K_str(node.name))
			if dest + 1 <= o then
				freeTo(dest + 1)
			end
		elseif t == "Call" then
			local base = alloc()
			compileCallAt(node, base, 1)
			if dest ~= base then
				emit("MOVE", dest, base)
			end
			if dest + 1 <= base then
				freeTo(dest + 1)
			end
		elseif t == "IfExp" then
			local ends = {}
			for i, c in ipairs(node.clauses) do
				local tt = alloc()
				ex(c.test, tt)
				local jf = emit("JMPF", tt, 0)
				ex(c.value, dest)
				freeTo(tt)
				local je = emit("JMP", 0) -- always close the clause (v2.4 bug fix)
				ends[#ends + 1] = je
				patch(jf, 2, here())
			end
			ex(node.otherwise, dest)
			for _, je in ipairs(ends) do
				patch(je, 1, here())
			end
		else
			emit("LOADNIL", dest)
		end
		return dest
	end

	local function bl(ss)
		for _, s in ipairs(ss) do
			st(s)
		end
	end

	local function compileTargetAssign(vv, valueReg)
		if vv.type == "Name" then
			local slot = find(vv.name)
			if slot >= 0 then
				emit("MOVE", slot, valueReg)
			else
				local uv = upvalMap[vv.name]
				if uv == nil then
					uv = cap(vv.name)
				end
				if uv >= 0 then
					emit("SETUPVAL", valueReg, uv)
				else
					emit("SETGLOBAL", valueReg, self_:K_str(vv.name))
				end
			end
		elseif vv.type == "Member" then
			local o = alloc()
			ex(vv.object, o)
			emit("SETFIELD", o, self_:K_str(vv.name), valueReg)
			freeTo(o)
		elseif vv.type == "Index" then
			local o = alloc()
			ex(vv.object, o)
			local k = alloc()
			ex(vv.key, k)
			emit("SETTABLE", o, k, valueReg)
			freeTo(o)
		end
	end

	function st(s)
		local t = s.type
		if t == "Local" then
			local nNames = #s.names
			local m = s.exps and #s.exps or 0
			if m == 0 then
				for _, name in ipairs(s.names) do
					local slot = decl(name)
					emit("LOADNIL", slot)
				end
				return
			end
			local results = compileExprList(s.exps, nNames)
			-- keep result registers alive while decl'ing slots (overlap fix)
			while regTop < results + nNames do
				alloc()
			end
			local slots = {}
			for _, name in ipairs(s.names) do
				slots[#slots + 1] = decl(name)
			end
			for i = 1, nNames do
				if slots[i] ~= results + i - 1 then
					emit("MOVE", slots[i], results + i - 1)
				end
			end
		elseif t == "LocalFunction" then
			local mode = self_.macros[s.line]
			local slot = decl(s.name) -- before sub compile: self-reference works
			local idx = compileFunctionBody(s.body.params, s.body.vararg, s.body.body, mode == "nocff")
			if mode == "omit" then
				emit("EVALFN", slot)
			else
				emit("CLOSURE", slot, idx, 0)
			end
		elseif t == "FunctionStat" then
			local mode = self_.macros[s.line]
			local parts = s.name.parts
			local method = s.name.method
			local params = s.body.params
			if method then
				params = table.clone(params)
				table.insert(params, 1, "self")
			end
			local idx = compileFunctionBody(params, s.body.vararg, s.body.body, mode == "nocff")
			if #parts == 1 and not method then
				local slot = find(parts[1])
				local r = alloc()
				if mode == "omit" then
					emit("EVALFN", r)
				else
					emit("CLOSURE", r, idx, 0)
				end
				if slot >= 0 then
					emit("MOVE", slot, r)
				else
					emit("SETGLOBAL", r, self_:K_str(parts[1]))
				end
				freeTo(r)
			else
				local r = alloc()
				local slot0 = find(parts[1])
				if slot0 >= 0 then
					emit("MOVE", r, slot0)
				else
					emit("GETGLOBAL", r, self_:K_str(parts[1]))
				end
				for i = 2, #parts - 1 do
					local v = alloc()
					emit("GETFIELD", v, r, self_:K_str(parts[i]))
					emit("MOVE", r, v)
					freeTo(v)
				end
				local fr = alloc()
				if mode == "omit" then
					emit("EVALFN", fr)
				else
					emit("CLOSURE", fr, idx, 0)
				end
				emit("SETFIELD", r, self_:K_str(method or parts[#parts]), fr)
				freeTo(r)
			end
		elseif t == "Assignment" then
			local nVars = #s.vars
			local m = s.exps and #s.exps or 0
			if nVars == 1 and s.compound then
				local vv = s.vars[1]
				local op = BIN_OP_MAP[s.compound] or "NOP"
				if vv.type == "Name" then
					local slot = find(vv.name)
					local uv = -1
					if slot < 0 then
						uv = upvalMap[vv.name]
						if uv == nil then
							uv = cap(vv.name)
						end
					end
					local target = alloc()
					if slot >= 0 then
						emit("MOVE", target, slot)
					elseif uv >= 0 then
						emit("GETUPVAL", target, uv)
					else
						emit("GETGLOBAL", target, self_:K_str(vv.name))
					end
					local r = alloc()
					ex(s.exps[1], r)
					local res = alloc()
					emit(op, res, target, r)
					if slot >= 0 then
						emit("MOVE", slot, res)
					elseif uv >= 0 then
						emit("SETUPVAL", res, uv)
					else
						emit("SETGLOBAL", res, self_:K_str(vv.name))
					end
					freeTo(target)
				elseif vv.type == "Member" then
					local o = alloc()
					ex(vv.object, o)
					local cur = alloc()
					emit("GETFIELD", cur, o, self_:K_str(vv.name))
					local r = alloc()
					ex(s.exps[1], r)
					local res = alloc()
					emit(op, res, cur, r)
					emit("SETFIELD", o, self_:K_str(vv.name), res)
					freeTo(o)
				elseif vv.type == "Index" then
					local o = alloc()
					ex(vv.object, o)
					local k = alloc()
					ex(vv.key, k)
					local cur = alloc()
					emit("GETTABLE", cur, o, k)
					local r = alloc()
					ex(s.exps[1], r)
					local res = alloc()
					emit(op, res, cur, r)
					emit("SETTABLE", o, k, res)
					freeTo(o)
				end
				return
			end
			local results
			if m == 0 then
				results = alloc()
				emit("LOADNIL", results)
				for i = 2, nVars do
					local r = alloc()
					emit("LOADNIL", r)
				end
			else
				results = compileExprList(s.exps, nVars)
			end
			while regTop < results + nVars do
				alloc()
			end
			for i = 1, nVars do
				local vv = s.vars[i]
				if vv then
					compileTargetAssign(vv, results + i - 1)
				end
			end
			freeTo(results)
		elseif t == "CallStat" then
			local base = alloc()
			compileCallAt(s.call, base, 0)
			freeTo(base)
		elseif t == "Do" then
			pscope(false)
			bl(s.body)
			oscope()
		elseif t == "Return" then
			if not s.exps or #s.exps == 0 then
				emit("RETURN", 0, 0) -- (0,0) means "no values"
				return
			end
			local mm = #s.exps
			local last = s.exps[mm]
			local rbase = alloc()
			if rbase == 0 then
				rbase = alloc() -- reserve reg 0 so (0,0) stays unique
			end
			if last.type == "Call" or last.type == "Vararg" then
				for i = 1, mm - 1 do
					local tt = rbase + i - 1
					while regTop <= tt do
						alloc()
					end
					ex(s.exps[i], tt)
				end
				local pos = rbase + mm - 1
				while regTop <= pos do
					alloc()
				end
				if last.type == "Call" then
					compileCallAt(last, pos, 0)
				else
					emit("VARARG", pos, 0)
				end
				emit("RETURN", rbase, 0)
			else
				for i = 1, mm do
					local tt = rbase + i - 1
					while regTop <= tt do
						alloc()
					end
					ex(s.exps[i], tt)
				end
				emit("RETURN", rbase, mm)
			end
		elseif t == "If" then
			local ends = {}
			for i, c in ipairs(s.clauses) do
				local tt = alloc()
				ex(c.test, tt)
				local jf = emit("JMPF", tt, 0)
				freeTo(tt)
				pscope(false)
				bl(c.body)
				oscope()
				if i < #s.clauses or s.otherwise then
					local je = emit("JMP", 0)
					ends[#ends + 1] = je
				end
				patch(jf, 2, here())
			end
			if s.otherwise then
				pscope(false)
				bl(s.otherwise)
				oscope()
			end
			for _, je in ipairs(ends) do
				patch(je, 1, here())
			end
		elseif t == "While" then
			local start = here()
			local tt = alloc()
			ex(s.cond, tt)
			local jf = emit("JMPF", tt, 0)
			freeTo(tt)
			local loop = { breaks = {}, continues = {}, continueTarget = start }
			pLoop(loop)
			pscope(true) -- body scope: fresh locals per iteration
			bl(s.body)
			oscope()
			oLoop()
			emit("JMP", start)
			local endP = here()
			patch(jf, 2, endP)
			for _, j in ipairs(loop.breaks) do
				patch(j, 1, endP)
			end
			for _, j in ipairs(loop.continues) do
				patch(j, 1, loop.continueTarget)
			end
		elseif t == "Repeat" then
			local start = here()
			pscope(true) -- repeat scope covers body + until cond
			local loop = { breaks = {}, continues = {}, continueTarget = 0 }
			pLoop(loop)
			bl(s.body)
			loop.continueTarget = here()
			local tt = alloc()
			ex(s.cond, tt)
			oLoop()
			local jf = emit("JMPF", tt, 0)
			freeTo(tt)
			patch(jf, 2, start)
			local endP = here()
			oscope()
			for _, j in ipairs(loop.breaks) do
				patch(j, 1, endP)
			end
			for _, j in ipairs(loop.continues) do
				patch(j, 1, loop.continueTarget)
			end
		elseif t == "ForNum" then
			pscope(true)
			local idxR = decl(s.name)
			local limR = alloc()
			local stpR = alloc()
			ex(s.start, idxR)
			ex(s.last, limR)
			if s.step then
				ex(s.step, stpR)
			else
				emit("LOADK", stpR, self_:K_num(1))
			end
			-- the initializer expressions free their temps, which can drop
			-- regTop below stpR; re-reserve the loop control registers so a
			-- later alloc (e.g. the zero register) cannot collide with them
			while regTop <= stpR do
				alloc()
			end
			local loopStart = here()
			local loop = { breaks = {}, continues = {}, continueTarget = 0 }
			local zeroR = alloc()
			emit("LOADK", zeroR, self_:K_num(0))
			local t0 = alloc()
			emit("GT", t0, stpR, zeroR)
			local jf0 = emit("JMPF", t0, 0)
			local c1 = alloc()
			emit("LE", c1, idxR, limR)
			local jf1 = emit("JMPF", c1, 0)
			local jCont = emit("JMP", 0)
			patch(jf0, 2, here())
			local c2 = alloc()
			emit("GE", c2, idxR, limR)
			local jf2 = emit("JMPF", c2, 0)
			patch(jCont, 1, here())
			pLoop(loop)
			bl(s.body)
			oLoop()
			-- continue jumps to the increment (v2.4 pointed at body start -> infinite loop)
			loop.continueTarget = here()
			local t1 = alloc()
			emit("ADD", t1, idxR, stpR)
			emit("MOVE", idxR, t1)
			emit("JMP", loopStart)
			local endP = here()
			patch(jf1, 2, endP)
			patch(jf2, 2, endP)
			for _, j in ipairs(loop.breaks) do
				patch(j, 1, endP)
			end
			for _, j in ipairs(loop.continues) do
				patch(j, 1, loop.continueTarget)
			end
			oscope()
		elseif t == "ForIn" then
			pscope(true)
			-- explist evaluates to exactly (iterator, state, control)
			local itR = compileExprList(s.exps, 3)
			local stR = itR + 1
			local ctR = itR + 2
			local loopStart = here()
			local loop = { breaks = {}, continues = {}, continueTarget = 0 }
			local rb = alloc()
			emit("MOVE", rb, itR)
			local ra1 = alloc()
			emit("MOVE", ra1, stR)
			local ra2 = alloc()
			emit("MOVE", ra2, ctR)
			local want = math.max(2, #s.names)
			emit("CALL", rb, 2, want)
			local keySlot = s.names[1] and decl(s.names[1]) or -1
			local valSlot = s.names[2] and decl(s.names[2]) or -1
			if valSlot >= 0 then
				emit("MOVE", valSlot, rb + 1)
			end
			if keySlot >= 0 then
				emit("MOVE", keySlot, rb)
			end
			local tt = alloc()
			if keySlot >= 0 then
				emit("MOVE", tt, keySlot)
			else
				emit("LOADNIL", tt)
			end
			local jEnd = emit("JMPF", tt, 0)
			if keySlot >= 0 then
				emit("MOVE", ctR, keySlot)
			end
			loop.continueTarget = loopStart
			pLoop(loop)
			bl(s.body)
			oLoop()
			emit("JMP", loopStart)
			local endP = here()
			patch(jEnd, 2, endP)
			for _, j in ipairs(loop.breaks) do
				patch(j, 1, endP)
			end
			for _, j in ipairs(loop.continues) do
				patch(j, 1, loop.continueTarget)
			end
			oscope()
		elseif t == "Break" then
			local l = curLoop()
			if l then
				local j = emit("JMP", 0)
				l.breaks[#l.breaks + 1] = j
			end
		elseif t == "Continue" then
			local l = curLoop()
			if l then
				local j = emit("JMP", 0)
				l.continues[#l.continues + 1] = j
			end
		end
	end

	bl(b.body)
	emit("RETURN", 0, 0)

	local upvalDescs = {}
	local upvalNames = {}
	for i, u in ipairs(upvals) do
		upvalDescs[i] = { from = u.from == "local" and 1 or 0, index = u.index }
		upvalNames[i] = u.name
	end
	local boxedList = {}
	for r in pairs(boxedRegs) do
		boxedList[#boxedList + 1] = r
	end
	table.sort(boxedList)

	return {
		code = code,
		numParams = #b.params,
		isVararg = b.vararg and 1 or 0,
		maxSlot = maxSlot,
		upvals = upvalDescs,
		upvalNames = upvalNames,
		boxedRegs = boxedList,
	}
end

M.RC = RC
M.R_OPS = R_OPS
M.ALL_R_OPS = ALL_R_OPS

return M
