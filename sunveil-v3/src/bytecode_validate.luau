--!strict
-- Sunveil-native bytecode verifier, adapted from the validation discipline
-- documented in upstream archive's bcvalidate module. This validates Sunveil's
-- five-word register bytecode; it intentionally does not import the other
-- project's incompatible prototype schema.
local M = {}
local CONST_FLAG = 0x400000
local STR_FLAG = 0x200000
local function integer(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge and v % 1 == 0
end
local function fail(protoIndex, ip, why)
    error(("bytecode validation failed: proto %d instruction %d: %s"):format(protoIndex, ip, why), 0)
end
local function checkConstant(compiled, value, protoIndex, ip, allowString, allowNumber)
    if not integer(value) then fail(protoIndex, ip, "constant operand is not an integer") end
    if value >= CONST_FLAG + STR_FLAG then
        if not allowString then fail(protoIndex, ip, "unexpected string-constant operand") end
        local idx = value - CONST_FLAG - STR_FLAG
        if idx < 0 or idx >= #compiled.strings then fail(protoIndex, ip, "string constant index out of range") end
    elseif value >= CONST_FLAG then
        if not allowNumber then fail(protoIndex, ip, "unexpected numeric-constant operand") end
        local idx = value - CONST_FLAG
        if idx < 0 or idx >= #compiled.numbers then fail(protoIndex, ip, "numeric constant index out of range") end
    else
        fail(protoIndex, ip, "constant operand lacks a recognized tag")
    end
end
function M.validate(compiled)
    if type(compiled) ~= "table" or type(compiled.protos) ~= "table" then error("bytecode validation failed: missing prototypes", 0) end
    if type(compiled.opV) ~= "table" or type(compiled.canonToName) ~= "table" then error("bytecode validation failed: missing opcode map", 0) end
    if type(compiled.strings) ~= "table" or type(compiled.numbers) ~= "table" then error("bytecode validation failed: missing constant pools", 0) end
    local known = {}
    for value, name in pairs(compiled.canonToName) do
        if integer(value) and type(name) == "string" then known[value] = name end
    end
    local opV = compiled.opV
    for pi, p in ipairs(compiled.protos) do
        if type(p) ~= "table" or type(p.code) ~= "table" then error(("bytecode validation failed: proto %d has no code array"):format(pi), 0) end
        if #p.code % 5 ~= 0 then error(("bytecode validation failed: proto %d code length is not a multiple of five"):format(pi), 0) end
        local n = #p.code / 5
        if not integer(p.maxSlot) or p.maxSlot < 0 then error(("bytecode validation failed: proto %d has invalid maxSlot"):format(pi), 0) end
        for ip = 0, n - 1 do
            local at = ip * 5 + 1
            local op, a, b, c, extra = p.code[at], p.code[at+1], p.code[at+2], p.code[at+3], p.code[at+4]
            local words = {op, a, b, c, extra}
            for wi, v in ipairs(words) do if not integer(v) then fail(pi, ip, ("word %d is not a finite integer"):format(wi)) end end
            local name = known[op]
            if not name or name:sub(1,1) == "Z" then fail(pi, ip, "unknown or reserved decoy opcode emitted as live code") end
            if name == "JMP" then
                if b < 0 or b >= n then fail(pi, ip, "jump target out of range") end
            elseif name == "JMPF" or name == "JMPT" then
                if c < 0 or c >= n then fail(pi, ip, "conditional jump target out of range") end
            elseif name == "LOADK" then
                checkConstant(compiled, b, pi, ip, true, true)
            elseif name == "GETGLOBAL" or name == "SETGLOBAL" then
                checkConstant(compiled, b, pi, ip, true, false)
            elseif name == "GETFIELD" then
                checkConstant(compiled, c, pi, ip, true, false)
            elseif name == "SETFIELD" then
                checkConstant(compiled, b, pi, ip, true, false)
            elseif name == "CLOSURE" then
                if b < 1 or b > #compiled.protos then fail(pi, ip, "closure prototype index out of range") end
            end
        end
        for _, r in ipairs(p.boxedRegs or {}) do
            if not integer(r) or r < 0 or r >= p.maxSlot then error(("bytecode validation failed: proto %d has invalid boxed register"):format(pi), 0) end
        end
        for _, u in ipairs(p.upvals or {}) do
            if type(u) ~= "table" or (u.from ~= 0 and u.from ~= 1) or not integer(u.index) or u.index < 0 then error(("bytecode validation failed: proto %d has malformed upvalue descriptor"):format(pi), 0) end
        end
    end
    if not integer(compiled.mainIdx) or compiled.mainIdx < 1 or compiled.mainIdx > #compiled.protos then error("bytecode validation failed: main prototype index out of range", 0) end
    return true
end
return M
