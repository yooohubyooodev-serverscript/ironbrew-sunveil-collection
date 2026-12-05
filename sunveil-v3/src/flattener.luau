--!strict
-- Control-flow flattener: splits linear code into basic blocks, shuffles
-- them, links them with explicit next-state operands and inserts junk
-- instructions between blocks.
-- Fixes over v2.4: junk instructions write to a scratch register above
-- maxSlot (v2.4 clobbered register 0, which usually holds a live local).

local M = {}

local function finiteInteger(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge and v % 1 == 0
end

-- Fail closed if a transformation ever emits a malformed state table. This
-- catches broken jump remaps before they become confusing runtime failures.
local function validateFlat(flat, endState, opV)
	local n = #flat
	local validOps = {}
	for _, op in pairs(opV) do
		if finiteInteger(op) then validOps[op] = true end
	end
	local function validTarget(t)
		return finiteInteger(t) and (t == endState or (t >= 0 and t < n))
	end
	for i, inst in ipairs(flat) do
		if type(inst) ~= "table" or #inst ~= 5 then
			error("flattener: malformed instruction at state " .. tostring(i - 1))
		end
		for w = 1, 5 do
			if not finiteInteger(inst[w]) then
				error("flattener: non-integer instruction word at state " .. tostring(i - 1))
			end
		end
		if not validOps[inst[1]] then
			error("flattener: unknown opcode at state " .. tostring(i - 1))
		end
		if not validTarget(inst[5]) then
			error("flattener: invalid fallthrough target at state " .. tostring(i - 1))
		end
		if inst[1] == opV.JMP and not validTarget(inst[2]) then
			error("flattener: invalid jump target at state " .. tostring(i - 1))
		elseif (inst[1] == opV.JMPF or inst[1] == opV.JMPT) and not validTarget(inst[3]) then
			error("flattener: invalid conditional target at state " .. tostring(i - 1))
		end
	end
	return flat
end

function M.flatten(proto, rng, opV, junkBudget)
	if type(proto) ~= "table" or type(proto.code) ~= "table" then
		error("flattener: expected proto with code array")
	end
	if type(junkBudget) ~= "number" or junkBudget ~= junkBudget or junkBudget == math.huge or junkBudget == -math.huge then
		junkBudget = 0
	end
	junkBudget = math.max(0, math.min(128, math.floor(junkBudget)))
	if #proto.code % 5 ~= 0 then
		error("flattener: bytecode length must be a multiple of five")
	end
	if proto.noCff then
		local code = proto.code
		local n = #code / 5
		local END
		repeat
			END = 0xFFFF00 + rng:int(255)
		until END >= n + 8
		local flat = {}
		for i = 0, n - 1 do
			local op = code[i * 5 + 1]
			local a = code[i * 5 + 2]
			local b = code[i * 5 + 3]
			local c = code[i * 5 + 4]
			local next_ = (i + 1 < n) and (i + 1) or END
			flat[#flat + 1] = { op, a, b, c, next_ }
		end
		validateFlat(flat, END, opV)
		return {
			code = proto.code, numParams = proto.numParams, isVararg = proto.isVararg,
			maxSlot = proto.maxSlot, upvals = proto.upvals, upvalNames = proto.upvalNames,
			boxedRegs = proto.boxedRegs, flat = flat, entry = 0, end_ = END, junk = 0,
		}
	end

	local code = proto.code
	local n = #code / 5
	local total = n + junkBudget

	local END
	repeat
		END = 0xFFFF00 + rng:int(255)
	until END >= total + 8

	if n == 0 then
		local emptyFlat = { { opV.NOP, END, 0, 0, END } }
		validateFlat(emptyFlat, END, opV)
		return {
			code = proto.code, numParams = proto.numParams, isVararg = proto.isVararg,
			maxSlot = proto.maxSlot, upvals = proto.upvals, upvalNames = proto.upvalNames,
			boxedRegs = proto.boxedRegs, flat = emptyFlat,
			entry = 0, end_ = END, junk = 0,
		}
	end

	-- basic block leaders: jump targets and post-jump / post-return lines
	local leaders = { [0] = true }
	local leaderList = { 0 }
	local function addLeader(x)
		if x < n and not leaders[x] then
			leaders[x] = true
			leaderList[#leaderList + 1] = x
		end
	end
	for i = 0, n - 1 do
		local op = code[i * 5 + 1]
		if op == opV.JMP then
			addLeader(code[i * 5 + 2])
			if i + 1 < n then
				addLeader(i + 1)
			end
		elseif op == opV.JMPF or op == opV.JMPT then
			addLeader(code[i * 5 + 3])
			if i + 1 < n then
				addLeader(i + 1)
			end
		elseif op == opV.RETURN then
			if i + 1 < n then
				addLeader(i + 1)
			end
		end
	end
	table.sort(leaderList)
	local blocks = {}
	for bi, start in ipairs(leaderList) do
		local end_ = (bi < #leaderList) and leaderList[bi + 1] or n
		if end_ > start then
			blocks[#blocks + 1] = { start = start, end_ = end_ }
		end
	end

	-- shuffle block order
	for si = #blocks, 2, -1 do
		local ji = rng:int(si) + 1
		blocks[si], blocks[ji] = blocks[ji], blocks[si]
	end

	local pcMap = {}
	for pi = 0, n - 1 do
		pcMap[pi] = -1
	end
	local junkPerGap = (#blocks > 0) and math.floor(junkBudget / #blocks) or 0

	local cursor = 0
	local blockFlat = {}
	for bi, b in ipairs(blocks) do
		local flatStart = cursor
		for ii = b.start, b.end_ - 1 do
			pcMap[ii] = cursor
			cursor += 1
		end
		local junkHere = (bi < #blocks) and junkPerGap or (junkBudget - junkPerGap * (#blocks - 1))
		blockFlat[#blockFlat + 1] = {
			flatStart = flatStart,
			junkHere = junkHere,
			firstLinear = b.start,
			lastLinear = b.end_ - 1,
		}
		cursor += junkHere
	end

	local flatLen = cursor
	local flat = {}
	-- Junk writes only to private scratch registers above every compiler-owned
	-- slot. The two-register palette permits varied decoy instruction shapes
	-- without touching locals, upvalues, return state, or branch operands.
	local js = (proto.maxSlot or 0) + 1
	local js2 = js + 1
	for _, bf in ipairs(blockFlat) do
		local junkStart = bf.flatStart + (bf.lastLinear - bf.firstLinear + 1)
		for kk = 0, bf.junkHere - 1 do
			local ni = junkStart + kk
			local nextJ = (ni + 1 < flatLen) and (ni + 1) or END
			local jkind = rng:int(14)
			if jkind == 0 then
				flat[ni + 1] = { opV.NOP, nextJ, 0, 0, nextJ }
			elseif jkind == 1 then
				flat[ni + 1] = { opV.LOADK, js, 0x400000 + rng:int(1000), 0, nextJ }
			elseif jkind == 2 then
				flat[ni + 1] = { opV.MOVE, js, js, 0, nextJ }
			elseif jkind == 3 then
				flat[ni + 1] = { opV.LOADNIL, js, 0, 0, nextJ }
			elseif jkind == 4 then
				flat[ni + 1] = { opV.LOADBOOL, js, rng:int(2), 0, nextJ }
			elseif jkind == 5 then
				flat[ni + 1] = { opV.LOADK, js2, 0x400000 + rng:int(1000), 0, nextJ }
			elseif jkind == 6 then
				flat[ni + 1] = { opV.MOVE, js, js2, 0, nextJ }
			elseif jkind == 7 then
				flat[ni + 1] = { opV.LOADBOOL, js2, rng:int(2), 0, nextJ }
			elseif jkind == 8 then
				flat[ni + 1] = { opV.LOADNIL, js2, 0, 0, nextJ }
			elseif jkind == 9 then
				flat[ni + 1] = { opV.ADD, js, 0x400000 + rng:int(50), 0x400000 + rng:int(50), nextJ }
			elseif jkind == 10 then
				flat[ni + 1] = { opV.BXOR, js2, 0x400000 + rng:int(50), 0x400000 + rng:int(50), nextJ }
			elseif jkind == 11 then
				flat[ni + 1] = { opV.NOT, js, js, 0, nextJ }
			elseif jkind == 12 then
				flat[ni + 1] = { opV.LEN, js2, js, 0, nextJ }
			else
				flat[ni + 1] = { opV.MOVE, js2, js, 0, nextJ }
			end
		end
	end

	for ii = 0, n - 1 do
		local op = code[ii * 5 + 1]
		local a = code[ii * 5 + 2]
		local b = code[ii * 5 + 3]
		local c = code[ii * 5 + 4]
		local ni = pcMap[ii]
		local nextPC = ii + 1
		local nextState = (nextPC < n) and pcMap[nextPC] or END
		if op == opV.JMP then
			local tgt = (a < n) and pcMap[a] or END
			flat[ni + 1] = { op, tgt, 0, 0, nextState }
		elseif op == opV.JMPF or op == opV.JMPT then
			local tgt = (b < n) and pcMap[b] or END
			flat[ni + 1] = { op, a, tgt, c, nextState }
		else
			flat[ni + 1] = { op, a, b, c, nextState }
		end
	end

	validateFlat(flat, END, opV)
	return {
		code = proto.code,
		numParams = proto.numParams,
		isVararg = proto.isVararg,
		maxSlot = proto.maxSlot,
		upvals = proto.upvals,
		upvalNames = proto.upvalNames,
		boxedRegs = proto.boxedRegs,
		flat = flat,
		entry = pcMap[0],
		end_ = END,
		junk = junkBudget,
	}
end

return M
