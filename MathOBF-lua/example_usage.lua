--[[
    Example Usage of Ultimate Obfuscator
    Demonstrates various features and protection levels
--]]

-- Load the obfuscator
local obf = require("ultimate_obfuscator")

print("╔═══════════════════════════════════════════════════════════╗")
print("║   ULTIMATE LUA/LUAU OBFUSCATOR - Example Usage            ║")
print("╚═══════════════════════════════════════════════════════════╝")
print()

--[[═══════════════════════════════════════════════════════════════
    EXAMPLE 1: Basic Protection
═══════════════════════════════════════════════════════════════]]

print("Example 1: Basic Protection")
print("-" .. string.rep("-", 60))

local source1 = [[
print("Hello, World!")
print("This is a test")
print(42)
print(123)
]]

local protected1 = obf.protect(source1, {
    password = "my_secret_key",
    vm_layers = 2,
    math_obfuscation = true,
    anti_debug = false
})

print("Original code:")
print(source1)
print("\nProtected code (truncated):")
print(protected1:sub(1, 500) .. "...")
print()

--[[═══════════════════════════════════════════════════════════════
    EXAMPLE 2: Maximum Protection
═══════════════════════════════════════════════════════════════]]

print("\nExample 2: Maximum Protection (3-layer VM)")
print("-" .. string.rep("-", 60))

local source2 = [[
print('Highly protected code')
print(999)
]]

local protected2 = obf.protect(source2, {
    password = "ultra_secure_2025",
    vm_layers = 3,
    encryption_rounds = 15,
    math_obfuscation = true,
    anti_debug = true
})

print("Protected with:")
print("  • 3 VM layers")
print("  • Anti-debugging enabled")
print("  • Mathematical obfuscation")
print("  • 15 encryption rounds")
print()

--[[═══════════════════════════════════════════════════════════════
    EXAMPLE 3: String Encryption Test
═══════════════════════════════════════════════════════════════]]

print("\nExample 3: Encryption Test")
print("-" .. string.rep("-", 60))

local test_string = "Secret message for encryption"
local password = "test_password_123"

local encrypted = obf.encrypt(test_string, password, 5)
print("Original: " .. test_string)
print("Encrypted bytes: {" .. table.concat(encrypted, ",", 1, math.min(10, #encrypted)) .. "...}")

local decrypted = obf.decrypt(encrypted, password, 5)
print("Decrypted: " .. decrypted)
print("Match: " .. tostring(test_string == decrypted))
print()

--[[═══════════════════════════════════════════════════════════════
    EXAMPLE 4: Bytecode Compiler Test
═══════════════════════════════════════════════════════════════]]

print("\nExample 4: Bytecode Compiler")
print("-" .. string.rep("-", 60))

local compiler = obf.Compiler.new()

-- Add some constants
local k1 = compiler:add_constant("test")
local k2 = compiler:add_constant(42)

print("Constants added:")
print("  Index 0: " .. tostring(compiler.constants[1]))
print("  Index 1: " .. tostring(compiler.constants[2]))

-- Allocate registers
local r1 = compiler:alloc_register()
local r2 = compiler:alloc_register()

print("\nRegisters allocated: R" .. r1 .. ", R" .. r2)

-- Emit some opcodes
compiler:emit(0x01, r1, k1) -- LOADK
compiler:emit(0x20, r2, r1, r1) -- ADD

print("Instructions emitted: " .. #compiler.code)

-- Serialize
local serialized = compiler:serialize()
print("\nSerialized bytecode (first 100 chars):")
print(serialized:sub(1, 100) .. "...")
print()

--[[═══════════════════════════════════════════════════════════════
    EXAMPLE 5: Save Protected Code to File
═══════════════════════════════════════════════════════════════]]

print("\nExample 5: Saving Protected Code")
print("-" .. string.rep("-", 60))

local source_to_protect = [[
print("Protected application")
print("Version 1.0")
]]

local protected_code = obf.protect(source_to_protect, {
    password = "production_key_" .. os.time(),
    vm_layers = 3,
    math_obfuscation = true,
    anti_debug = true
})

local output_file = "/tmp/protected_output.lua"
local f = io.open(output_file, "w")
if f then
    f:write(protected_code)
    f:close()
    print("✓ Protected code saved to: " .. output_file)
    print("✓ File size: " .. #protected_code .. " bytes")
else
    print("✗ Failed to save file")
end
print()

--[[═══════════════════════════════════════════════════════════════
    SUMMARY
═══════════════════════════════════════════════════════════════]]

print("\n╔═══════════════════════════════════════════════════════════╗")
print("║   FEATURES DEMONSTRATED                                   ║")
print("╠═══════════════════════════════════════════════════════════╣")
print("║  ✓ Multi-layer VM protection (1-5 layers)                ║")
print("║  ✓ Custom bytecode compilation                           ║")
print("║  ✓ Advanced encryption (XOR + S-Box + rotation)          ║")
print("║  ✓ Mathematical obfuscation                              ║")
print("║  ✓ Anti-debugging measures                               ║")
print("║  ✓ Dead code injection                                   ║")
print("║  ✓ Instruction morphing                                  ║")
print("║  ✓ Constant pool encryption                              ║")
print("╚═══════════════════════════════════════════════════════════╝")
print()

print("Obfuscator version: " .. obf.version)
print("\nAll examples completed successfully!")
