--!strict
-- Run with Lune: lune run tests/bytecode_validate.luau
local validator = require("../src/bytecode_validate")
local function assertFails(label, compiled)
    local ok = pcall(function() validator.validate(compiled) end)
    assert(not ok, label .. " should be rejected")
end
local function fixture(code)
    return {
        protos = {{ code = code, maxSlot = 1, upvals = {}, boxedRegs = {} }},
        strings = {"hello"}, numbers = {42}, seed = 1,
        opV = { NOP = 11, LOADK = 12, JMP = 13, RETURN = 14 },
        canonToName = { [11] = "NOP", [12] = "LOADK", [13] = "JMP", [14] = "RETURN" },
        mainIdx = 1,
    }
end
assert(validator.validate(fixture({14, 0, 0, 0, 0})) == true, "valid return should pass")
assert(validator.validate(fixture({12, 0, 0x400000, 0, 0, 14, 0, 0, 0, 0})) == true, "valid constant and return should pass")
assertFails("bad instruction framing", fixture({14, 0, 0, 0}))
assertFails("bad jump target", fixture({13, 2, 0, 0, 0, 14, 0, 0, 0, 0}))
assertFails("bad constant index", fixture({12, 0, 0x400005, 0, 0, 14, 0, 0, 0, 0}))
print("bytecode_validate: source-level test cases passed")
