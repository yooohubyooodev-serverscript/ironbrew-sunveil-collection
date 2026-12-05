#!/usr/bin/env lua
--[[
    Test Suite for Ultimate Obfuscator
    Run this to verify all features work correctly
--]]

local obf = require("ultimate_obfuscator")

local tests_passed = 0
local tests_failed = 0

local function test(name, func)
    io.write("Testing: " .. name .. " ... ")
    local success, err = pcall(func)
    if success then
        print("✓ PASS")
        tests_passed = tests_passed + 1
    else
        print("✗ FAIL: " .. tostring(err))
        tests_failed = tests_failed + 1
    end
end

print("╔═══════════════════════════════════════════════════════════╗")
print("║   ULTIMATE OBFUSCATOR - TEST SUITE                        ║")
print("╚═══════════════════════════════════════════════════════════╝")
print()

--[[═══════════════════════════════════════════════════════════════
    ENCRYPTION TESTS
═══════════════════════════════════════════════════════════════]]

test("Encryption - Basic string", function()
    local text = "Hello, World!"
    local pass = "password123"
    local enc = obf.encrypt(text, pass, 3)
    local dec = obf.decrypt(enc, pass, 3)
    assert(text == dec, "Decryption mismatch")
end)

test("Encryption - Empty string", function()
    local text = ""
    local pass = "password"
    local enc = obf.encrypt(text, pass, 2)
    local dec = obf.decrypt(enc, pass, 2)
    assert(text == dec, "Empty string mismatch")
end)

test("Encryption - Long string", function()
    local text = string.rep("Lorem ipsum dolor sit amet. ", 50)
    local pass = "longpass"
    local enc = obf.encrypt(text, pass, 5)
    local dec = obf.decrypt(enc, pass, 5)
    assert(text == dec, "Long string mismatch")
end)

test("Encryption - Special characters", function()
    local text = "!@#$%^&*()_+-={}[]|\\:;\"'<>,.?/~`"
    local pass = "special"
    local enc = obf.encrypt(text, pass, 3)
    local dec = obf.decrypt(enc, pass, 3)
    assert(text == dec, "Special characters mismatch")
end)

test("Encryption - Different passwords produce different output", function()
    local text = "Test"
    local enc1 = obf.encrypt(text, "pass1", 2)
    local enc2 = obf.encrypt(text, "pass2", 2)
    local same = true
    for i = 1, #enc1 do
        if enc1[i] ~= enc2[i] then
            same = false
            break
        end
    end
    assert(not same, "Different passwords should produce different output")
end)

--[[═══════════════════════════════════════════════════════════════
    COMPILER TESTS
═══════════════════════════════════════════════════════════════]]

test("Compiler - Create compiler", function()
    local c = obf.Compiler.new()
    assert(c ~= nil, "Compiler creation failed")
    assert(#c.code == 0, "Code should be empty")
    assert(#c.constants == 0, "Constants should be empty")
end)

test("Compiler - Add constant", function()
    local c = obf.Compiler.new()
    local idx1 = c:add_constant("test")
    local idx2 = c:add_constant(42)
    assert(idx1 == 0, "First constant should be index 0")
    assert(idx2 == 1, "Second constant should be index 1")
    assert(c.constants[1] == "test", "Constant mismatch")
    assert(c.constants[2] == 42, "Constant mismatch")
end)

test("Compiler - Duplicate constants", function()
    local c = obf.Compiler.new()
    local idx1 = c:add_constant("test")
    local idx2 = c:add_constant("test")
    assert(idx1 == idx2, "Duplicate constants should return same index")
    assert(#c.constants == 1, "Should only have one constant")
end)

test("Compiler - Allocate registers", function()
    local c = obf.Compiler.new()
    local r1 = c:alloc_register()
    local r2 = c:alloc_register()
    local r3 = c:alloc_register()
    assert(r1 == 0, "First register should be 0")
    assert(r2 == 1, "Second register should be 1")
    assert(r3 == 2, "Third register should be 2")
end)

test("Compiler - Emit instruction", function()
    local c = obf.Compiler.new()
    local pc = c:emit(0x01, 1, 2, 3)
    assert(pc == 1, "First PC should be 1")
    assert(#c.code == 1, "Should have one instruction")
    assert(c.code[1].op == 0x01, "Opcode mismatch")
end)

test("Compiler - Serialize bytecode", function()
    local c = obf.Compiler.new()
    c:emit(0x01, 1, 2)
    c:emit(0x20, 3, 4, 5)
    local ser = c:serialize()
    assert(type(ser) == "string", "Serialization should return string")
    assert(ser:find("|"), "Should contain separator")
end)

test("Compiler - Simple compilation", function()
    local c = obf.Compiler.new()
    c:compile_simple([[print("test")]])
    assert(#c.code > 0, "Should generate code")
    assert(#c.constants > 0, "Should have constants")
end)

--[[═══════════════════════════════════════════════════════════════
    VM TESTS
═══════════════════════════════════════════════════════════════]]

test("VM - Create VM instance", function()
    local vm = obf.VM.new({}, {}, {})
    assert(vm ~= nil, "VM creation failed")
    assert(vm.pc == 1, "PC should start at 1")
    assert(vm.running == true, "VM should be running")
end)

test("VM - LOADK instruction", function()
    local code = {{op = 0x01, args = {0, 0}}, {op = 0x72, args = {0}}}
    local consts = {"test"}
    local vm = obf.VM.new(code, consts, {})
    vm:run()
    assert(vm.reg[0] == "test", "LOADK failed")
end)

test("VM - ADD instruction", function()
    local code = {
        {op = 0x01, args = {0, 0}}, -- LOADK R0, K0 (5)
        {op = 0x01, args = {1, 1}}, -- LOADK R1, K1 (3)
        {op = 0x20, args = {2, 0, 1}}, -- ADD R2, R0, R1
        {op = 0x72, args = {0}}  -- RETURN
    }
    local consts = {5, 3}
    local vm = obf.VM.new(code, consts, {})
    vm:run()
    assert(vm.reg[2] == 8, "ADD failed: expected 8, got " .. tostring(vm.reg[2]))
end)

--[[═══════════════════════════════════════════════════════════════
    OBFUSCATION TESTS
═══════════════════════════════════════════════════════════════]]

test("Obfuscation - Basic protection", function()
    local source = [[print("test")]]
    local protected = obf.protect(source, {
        password = "test",
        vm_layers = 1,
        math_obfuscation = false
    })
    assert(type(protected) == "string", "Protection should return string")
    assert(#protected > #source, "Protected code should be larger")
end)

test("Obfuscation - Multi-layer protection", function()
    local source = [[print(123)]]
    local protected = obf.protect(source, {
        password = "test",
        vm_layers = 3,
        math_obfuscation = true
    })
    assert(type(protected) == "string", "Protection should return string")
    assert(protected:find("vm_layers"), "Should contain VM layer reference")
end)

test("Obfuscation - Math obfuscation enabled", function()
    local source = [[print(42)]]
    local protected = obf.protect(source, {
        password = "test",
        vm_layers = 1,
        math_obfuscation = true
    })
    -- Should NOT contain literal "42" anymore
    local has_literal = protected:find("42") ~= nil
    assert(not has_literal or protected:find("math%."), "Number should be obfuscated")
end)

test("Obfuscation - Anti-debug enabled", function()
    local source = [[print("test")]]
    local protected = obf.protect(source, {
        password = "test",
        vm_layers = 1,
        anti_debug = true
    })
    assert(protected:find("debug"), "Should contain debug check")
end)

--[[═══════════════════════════════════════════════════════════════
    RESULTS
═══════════════════════════════════════════════════════════════]]

print()
print("╔═══════════════════════════════════════════════════════════╗")
print("║   TEST RESULTS                                            ║")
print("╠═══════════════════════════════════════════════════════════╣")
print(string.format("║   Passed: %-3d                                            ║", tests_passed))
print(string.format("║   Failed: %-3d                                            ║", tests_failed))
print(string.format("║   Total:  %-3d                                            ║", tests_passed + tests_failed))
print("╚═══════════════════════════════════════════════════════════╝")
print()

if tests_failed == 0 then
    print("✓ All tests passed!")
    os.exit(0)
else
    print("✗ Some tests failed!")
    os.exit(1)
end
