--!strict
-- AST optimizer: constant folding, dead-code elimination after
-- return/break/continue, compile-time branch pruning.

local M = {}

local function foldNum(op, a, b)
	if op == "+" then return a + b end
	if op == "-" then return a - b end
	if op == "*" then return a * b end
	if op == "/" then
		if b == 0 then return nil end
		return a / b
	end
	if op == "//" then
		if b == 0 then return nil end
		return math.floor(a / b)
	end
	if op == "%" then
		if b == 0 then return nil end
		return a % b
	end
	if op == "^" then
		local v = a ^ b
		if v ~= v or v == math.huge or v == -math.huge then return nil end
		return v
	end
	if op == "==" then return a == b end
	if op == "~=" then return a ~= b end
	if op == "<" then return a < b end
	if op == "<=" then return a <= b end
	if op == ">" then return a > b end
	if op == ">=" then return a >= b end
	return nil
end

local optExpr, optStmts

function optExpr(e)
	if not e or type(e) ~= "table" then
		return e
	end
	if e.type == "Binary" then
		e.left = optExpr(e.left)
		e.right = optExpr(e.right)
		if e.left and e.right then
			if e.left.type == "Number" and e.right.type == "Number" then
				local v = foldNum(e.op, e.left.value, e.right.value)
				if v == true or v == false then
					return { type = "Boolean", value = v }
				end
				if type(v) == "number" then
					return { type = "Number", value = v }
				end
			end
			if e.op == ".." and e.left.type == "String" and e.right.type == "String" then
				return { type = "String", value = e.left.value .. e.right.value }
			end
			if e.op == "==" and e.left.type == "String" and e.right.type == "String" then
				return { type = "Boolean", value = e.left.value == e.right.value }
			end
			if e.op == "~=" and e.left.type == "String" and e.right.type == "String" then
				return { type = "Boolean", value = e.left.value ~= e.right.value }
			end
			if e.op == "==" and e.left.type == "Boolean" and e.right.type == "Boolean" then
				return { type = "Boolean", value = e.left.value == e.right.value }
			end
		end
		if e.op == "and" then
			if e.left.type == "Boolean" then
				return e.left.value and e.right or { type = "Boolean", value = false }
			end
			if e.left.type == "Nil" then
				return { type = "Nil" }
			end
			if e.right.type == "Boolean" and e.right.value then
				return e.left
			end
		end
		if e.op == "or" then
			if e.left.type == "Boolean" then
				return e.left.value and { type = "Boolean", value = true } or e.right
			end
			if e.left.type == "Nil" then
				return e.right
			end
			if e.right.type == "Boolean" and not e.right.value then
				return e.left
			end
		end
		return e
	end
	if e.type == "Unary" then
		e.arg = optExpr(e.arg)
		if e.arg.type == "Number" then
			if e.op == "-" then
				return { type = "Number", value = -e.arg.value }
			end
			if e.op == "not" then
				-- Lua truthiness: every number (including 0 and NaN) is truthy
				return { type = "Boolean", value = false }
			end
		end
		if e.arg.type == "Boolean" and e.op == "not" then
			return { type = "Boolean", value = not e.arg.value }
		end
		return e
	end
	local keys = { "left", "right", "arg", "exp", "object", "key", "callee" }
	for _, k in ipairs(keys) do
		if e[k] then
			e[k] = optExpr(e[k])
		end
	end
	if e.type == "Call" and e.args then
		for i, a in ipairs(e.args) do
			e.args[i] = optExpr(a)
		end
	end
	if e.type == "Table" and e.fields then
		for _, f in ipairs(e.fields) do
			f.value = optExpr(f.value)
			if f.key then
				f.key = optExpr(f.key)
			end
		end
	end
	if e.type == "Function" then
		e.body.body = optStmts(e.body.body)
	end
	if e.type == "IfExp" then
		for _, c in ipairs(e.clauses) do
			c.test = optExpr(c.test)
			c.value = optExpr(c.value)
		end
		e.otherwise = optExpr(e.otherwise)
	end
	if e.type == "Paren" then
		local inner = optExpr(e.exp)
		if inner.type == "Number" or inner.type == "Boolean" or inner.type == "String" or inner.type == "Nil" then
			return inner
		end
		e.exp = inner
	end
	return e
end
M.optExpr = optExpr

local function optStmt(s)
	if not s then
		return s
	end
	local t = s.type
	if t == "Local" then
		if s.exps then
			for i, x in ipairs(s.exps) do
				s.exps[i] = optExpr(x)
			end
		end
	elseif t == "LocalFunction" or t == "FunctionStat" then
		s.body.body = optStmts(s.body.body)
	elseif t == "Assignment" then
		if s.exps then
			for i, x in ipairs(s.exps) do
				s.exps[i] = optExpr(x)
			end
		end
		if s.vars then
			for i, x in ipairs(s.vars) do
				s.vars[i] = optExpr(x)
			end
		end
	elseif t == "CallStat" then
		s.call = optExpr(s.call)
	elseif t == "Do" then
		s.body = optStmts(s.body)
	elseif t == "Return" then
		if s.exps then
			for i, x in ipairs(s.exps) do
				s.exps[i] = optExpr(x)
			end
		end
	elseif t == "If" then
		for _, c in ipairs(s.clauses) do
			c.test = optExpr(c.test)
			c.body = optStmts(c.body)
		end
		if s.otherwise then
			s.otherwise = optStmts(s.otherwise)
		end
		local clauses2 = {}
		local taken = nil
		for _, c in ipairs(s.clauses) do
			if c.test.type == "Boolean" then
				if c.test.value == true then
					taken = c.body
					break
				end
				-- false clause: drop
			elseif c.test.type ~= "Nil" then
				clauses2[#clauses2 + 1] = c
			end
		end
		if taken then
			return { type = "Do", body = taken }
		end
		if #clauses2 == 0 then
			return { type = "Do", body = s.otherwise or {} }
		end
		s.clauses = clauses2
		if s.otherwise and #s.otherwise == 0 then
			s.otherwise = nil
		end
	elseif t == "While" then
		s.cond = optExpr(s.cond)
		s.body = optStmts(s.body)
		if (s.cond.type == "Boolean" and s.cond.value == false) or s.cond.type == "Nil" then
			return { type = "Do", body = {} }
		end
	elseif t == "Repeat" then
		s.body = optStmts(s.body)
		s.cond = optExpr(s.cond)
	elseif t == "ForNum" then
		s.start = optExpr(s.start)
		s.last = optExpr(s.last)
		if s.step then
			s.step = optExpr(s.step)
		end
		s.body = optStmts(s.body)
	elseif t == "ForIn" then
		for i, x in ipairs(s.exps) do
			s.exps[i] = optExpr(x)
		end
		s.body = optStmts(s.body)
	end
	return s
end
M.optStmt = optStmt

function optStmts(ss)
	local out = {}
	local terminated = false
	for _, s in ipairs(ss) do
		if not terminated then
			local o = optStmt(s)
			if o then
				out[#out + 1] = o
				if o.type == "Return" or o.type == "Break" or o.type == "Continue" then
					terminated = true
				end
			end
		end
	end
	return out
end
M.optStmts = optStmts

function M.optimize(ast)
	ast.body = optStmts(ast.body)
	return ast
end

return M
