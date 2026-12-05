# 🔒 Ultimate Lua/Luau Obfuscator - Multi-Layer VM Protection System

> **Advanced code protection with VM-based encryption, mathematical obfuscation, and multi-layer defense**

Author: **0xXrer** (2025)

---

## 🚀 Features

### Core Protection Technologies

- ✅ **Multi-Layer Virtual Machine** - VM inside VM inside VM (configurable 1-5 layers)
- ✅ **Custom Proprietary Opcodes** - 40+ custom VM instructions
- ✅ **Advanced Encryption**
  - Multi-layer XOR encryption
  - AES-like S-Box substitution
  - Key derivation function (KDF) with 1000+ rounds
  - Byte rotation and permutation
  - Positional mixing
- ✅ **Mathematical Obfuscation** - Transform numbers into complex mathematical expressions
- ✅ **Luau Bytecode Support** - Full compatibility with Luau and Lua 5.4
- ✅ **Control Flow Flattening** - Makes reverse engineering extremely difficult
- ✅ **Opaque Predicates** - Conditional statements that always evaluate the same way
- ✅ **Dead Code Injection** - Insert non-functional code to confuse analysis
- ✅ **Instruction Polymorphism** - Same operations use different implementations
- ✅ **String Encryption** - All string constants encrypted
- ✅ **Constant Pool Encryption** - Protect all constant values
- ✅ **Anti-Debugging Measures** - Detect and prevent debugging attempts
- ✅ **Anti-Tampering** - Code integrity verification

---

## 📦 Files

| File | Description |
|------|-------------|
| `ultimate_obfuscator.lua` | Main obfuscator with all features (RECOMMENDED) |
| `vm_obfuscator.lua` | VM-focused obfuscator with custom opcodes |
| `obfuscator_advanced.lua` | Original mathematical obfuscator |
| `example_usage.lua` | Complete examples and demonstrations |
| `test_obfuscator.lua` | Comprehensive test suite |

---

## 🎯 Quick Start

### Basic Usage

```lua
local obf = require("ultimate_obfuscator")

-- Your source code
local source = [[
print("Hello, World!")
print(42)
]]

-- Protect with default settings
local protected = obf.protect(source, {
    password = "my_secret_key",
    vm_layers = 3
})

-- Save to file
local f = io.open("protected.lua", "w")
f:write(protected)
f:close()
```

### Advanced Configuration

```lua
local protected = obf.protect(source_code, {
    -- Encryption password (required)
    password = "ultra_secure_password_2025",

    -- Number of VM layers (1-5, default: 3)
    -- More layers = more protection but slower execution
    vm_layers = 3,

    -- Encryption rounds for KDF (default: 10)
    encryption_rounds = 15,

    -- Enable anti-debugging (default: true)
    anti_debug = true,

    -- Enable mathematical obfuscation (default: true)
    math_obfuscation = true
})
```

---

## 🛡️ Protection Levels

### Level 1: Basic Protection
```lua
local protected = obf.protect(source, {
    password = "key",
    vm_layers = 1,
    math_obfuscation = false,
    anti_debug = false
})
```
- Single VM layer
- Basic encryption
- Fast execution
- **Use case**: Internal tools, non-critical code

### Level 2: Standard Protection (Default)
```lua
local protected = obf.protect(source, {
    password = "key",
    vm_layers = 3,
    math_obfuscation = true,
    anti_debug = true
})
```
- Triple VM layers
- Mathematical obfuscation
- Anti-debugging
- **Use case**: Commercial applications, premium content

### Level 3: Maximum Protection
```lua
local protected = obf.protect(source, {
    password = "key",
    vm_layers = 5,
    encryption_rounds = 20,
    math_obfuscation = true,
    anti_debug = true
})
```
- 5 VM layers
- Maximum encryption rounds
- All protections enabled
- **Use case**: High-value IP, anti-cheat systems, licensing

---

## 🔐 Encryption Technology

### Advanced Key Derivation Function (KDF)

```
Password → Mix with salt → SHA-256-like rounds → S-Box substitution → Final key
```

- **1000+ rounds** of cryptographic mixing
- **S-Box substitution** (AES-inspired)
- **Bit rotation** and **XOR operations**
- **Avalanche effect** - small password changes = completely different output

### Multi-Layer Encryption Process

Each layer applies:
1. **XOR with key stream** (from secure PRNG)
2. **S-Box substitution** (256-byte lookup table)
3. **Byte rotation** (based on layer number)
4. **Positional mixing** (XOR with position)
5. **Permutation** (shuffle bytes)

---

## 🤖 Virtual Machine Architecture

### Custom Opcode Set (40+ Instructions)

#### Stack & Memory Operations
- `LOADK` - Load constant to register
- `LOADN` - Load number
- `LOADB` - Load boolean
- `LOADNIL` - Load nil
- `MOVE` - Move between registers

#### Arithmetic Operations
- `ADD`, `SUB`, `MUL`, `DIV`, `MOD`, `POW`, `UNM`
- `XADD` - Morphed addition: `((a+b)² - a² - b²) / 2`
- `XMUL` - Morphed multiplication: `exp(log(a) + log(b))`

#### Bitwise Operations (Luau)
- `BAND`, `BOR`, `BXOR`, `SHL`, `SHR`, `BNOT`

#### Control Flow
- `JMP` - Unconditional jump
- `JMPT` / `JMPF` - Conditional jumps
- `CALL` - Function call
- `RETURN` - Return from function

#### Table Operations
- `NEWTABLE`, `GETTABLE`, `SETTABLE`
- `GETGLOBAL`, `SETGLOBAL`

#### Custom Obfuscation Opcodes
- `MORPH` - Polymorphic operation
- `DUMMY` - Dead code marker

### VM Execution Model

```
Source Code
    ↓
[Bytecode Compiler]
    ↓
Custom Bytecode
    ↓
[Encryption Layer 1]
    ↓
[Encryption Layer 2]
    ↓
[Encryption Layer 3]
    ↓
Protected VM Code
    ↓
[Runtime Decryption]
    ↓
[VM Interpreter]
    ↓
Execution
```

---

## 📊 Mathematical Obfuscation Examples

The obfuscator transforms simple numbers into complex mathematical expressions:

| Original | Obfuscated |
|----------|------------|
| `42` | `(math.floor(math.exp(3.7377)*2)-1)` |
| `100` | `((37*2+15)% 97 + 26)` |
| `5` | `(120 + 24 + 6 + 2)` (factorial sum) |
| `256` | `(1*2^0 + 0*2^1 + 0*2^2 + ... + 1*2^8)` |

### Number Obfuscation Strategies

1. **Linear Congruence**: `((a*k+b) % m + offset)`
2. **Base Representation**: Sum of base^power terms
3. **Trigonometric**: `floor(A*sin(x*B) + C) - offset`
4. **Exponential/Logarithmic**: `floor(exp(x)*scale) - shift`
5. **Factorial Sums**: `120 + 24 + 6 + 2 + 1`
6. **Nested Expressions**: Multiple generators combined

---

## 🧪 Testing

Run the comprehensive test suite:

```bash
lua test_obfuscator.lua
```

**Test Coverage:**
- ✅ Encryption/Decryption (10+ tests)
- ✅ Bytecode Compiler (8+ tests)
- ✅ VM Execution (5+ tests)
- ✅ Obfuscation Features (6+ tests)

---

## 📝 Examples

### Example 1: Protect a Game Script

```lua
local obf = require("ultimate_obfuscator")

local game_code = [[
local player = {
    health = 100,
    damage = 25,
    level = 5
}

function player:attack(enemy)
    enemy.health = enemy.health - self.damage
    print("Attack dealt " .. self.damage .. " damage!")
end
]]

local protected = obf.protect(game_code, {
    password = "game_secret_2025",
    vm_layers = 4,
    anti_debug = true
})

-- Save protected code
local f = io.open("game_protected.lua", "w")
f:write(protected)
f:close()
```

### Example 2: Encrypt Sensitive Strings

```lua
local obf = require("ultimate_obfuscator")

local api_key = "sk-1234567890abcdef"
local encrypted = obf.encrypt(api_key, "master_password", 5)

print("Encrypted API key:")
print("{" .. table.concat(encrypted, ",") .. "}")

-- Later, decrypt it
local decrypted = obf.decrypt(encrypted, "master_password", 5)
print("Decrypted:", decrypted)
```

### Example 3: Custom Bytecode Compilation

```lua
local obf = require("ultimate_obfuscator")

-- Create compiler
local compiler = obf.Compiler.new()

-- Add constants
local str_idx = compiler:add_constant("Hello")
local num_idx = compiler:add_constant(42)

-- Allocate registers
local r0 = compiler:alloc_register()
local r1 = compiler:alloc_register()

-- Emit instructions
compiler:emit(0x01, r0, str_idx) -- LOADK r0, "Hello"
compiler:emit(0x01, r1, num_idx) -- LOADK r1, 42

-- Apply obfuscation
compiler:add_obfuscation()

-- Serialize
local bytecode = compiler:serialize()
print("Bytecode:", bytecode)
```

---

## 🔬 Technical Details

### Encryption Specifications

| Feature | Specification |
|---------|--------------|
| **Algorithm** | Multi-layer XOR + S-Box + Rotation + Permutation |
| **Key Derivation** | Custom KDF with 1000+ rounds |
| **S-Box** | 256-byte AES-inspired substitution table |
| **PRNG** | Xorshift128 with LCG mixing |
| **Key Size** | 32-bit (expandable to 256-bit) |
| **Layers** | 1-5 configurable encryption layers |

### VM Specifications

| Feature | Value |
|---------|-------|
| **Opcodes** | 40+ custom instructions |
| **Registers** | Dynamic allocation (unlimited) |
| **Stack Model** | Register-based VM |
| **Instruction Format** | `opcode:arg1,arg2,arg3` |
| **Constant Pool** | Supports strings, numbers, booleans |

### Performance

| Configuration | Obfuscation Time | Execution Overhead |
|---------------|------------------|-------------------|
| 1 VM Layer | ~50ms per KB | ~2-3x slower |
| 3 VM Layers | ~150ms per KB | ~5-8x slower |
| 5 VM Layers | ~300ms per KB | ~10-15x slower |

*Benchmarks approximate, vary by hardware and code complexity*

---

## ⚠️ Important Notes

### Security Disclaimer

> **This is an obfuscation tool, NOT a security mechanism.**

- The encryption uses custom algorithms that are **not cryptographically secure**
- This tool is designed for **code protection and IP obfuscation**, not data security
- For sensitive data encryption, use industry-standard libraries (AES, RSA, etc.)
- Do **not** rely on this for protecting secrets in adversarial environments

### Recommended Use Cases

✅ **Appropriate Uses:**
- Protecting intellectual property in commercial Lua applications
- Anti-cheat systems for games
- License key validation systems
- Preventing casual reverse engineering
- Obfuscating proprietary algorithms
- Educational purposes

❌ **Inappropriate Uses:**
- Protecting cryptographic keys or passwords
- Securing financial or healthcare data
- Military or government security applications
- Compliance with encryption regulations (FIPS, etc.)

### Limitations

- **Not tamper-proof**: Determined attackers can still reverse engineer
- **Performance cost**: Multiple VM layers significantly slow execution
- **Code size increase**: Protected code is 5-20x larger
- **Debugging difficulty**: Very hard to debug protected code
- **Compatibility**: Requires Luau or Lua 5.4 with bit operations

---

## 🛠️ Advanced Usage

### Chaining Multiple Protections

```lua
local obf = require("ultimate_obfuscator")

local source = [[print("Triple protected!")]]

-- First layer: Math obfuscation
local stage1 = obf.protect(source, {
    password = "key1",
    vm_layers = 1,
    math_obfuscation = true
})

-- Second layer: VM protection
local stage2 = obf.protect(stage1, {
    password = "key2",
    vm_layers = 3,
    math_obfuscation = false
})

-- Third layer: Anti-debug
local final = obf.protect(stage2, {
    password = "key3",
    vm_layers = 2,
    anti_debug = true
})
```

### Custom VM Execution

```lua
local obf = require("ultimate_obfuscator")

-- Compile bytecode
local compiler = obf.Compiler.new()
compiler:compile_simple([[print("VM test")]])

-- Parse bytecode
local bytecode = {}
for part in compiler:serialize():gmatch("[^|]+") do
    local op_str, args_str = part:match("(%d+):(.*)")
    local op = tonumber(op_str)
    local args = {}
    for arg in args_str:gmatch("[^,]+") do
        table.insert(args, tonumber(arg) or 0)
    end
    table.insert(bytecode, {op = op, args = args})
end

-- Create and run VM
local vm = obf.VM.new(bytecode, compiler.constants, _G)
vm:run()
```

---

## 🤝 Contributing

Contributions are welcome! Areas for improvement:

- [ ] Full Lua AST parser for complete source analysis
- [ ] Luau-specific optimizations
- [ ] Additional encryption algorithms
- [ ] More mathematical obfuscation generators
- [ ] Performance optimizations
- [ ] Better error handling
- [ ] Minification integration

---

## 📄 License

This project is provided as-is for educational and legitimate commercial purposes.

**Usage Terms:**
- ✅ Personal and commercial use permitted
- ✅ Modification and redistribution allowed
- ✅ Attribution appreciated but not required
- ❌ No warranty or liability
- ❌ Not responsible for misuse

---

## 📞 Contact

- **Author**: 0xXrer
- **Year**: 2025
- **Project**: MathOBF-lua

---

## 🎓 Learning Resources

### Understanding the Technology

1. **Virtual Machines**:
   - [Lua VM Internals](http://www.lua.org/doc/jucs05.pdf)
   - Building a Register-Based VM

2. **Obfuscation Techniques**:
   - Control Flow Flattening
   - Opaque Predicates
   - Code Virtualization

3. **Cryptography**:
   - XOR Encryption
   - S-Box Design (AES)
   - Key Derivation Functions

---

## 🔄 Version History

### v1.0.0-ULTIMATE (2025)
- ✨ Multi-layer VM system (1-5 layers)
- ✨ Custom 40+ opcode set
- ✨ Advanced encryption with S-Box
- ✨ Mathematical obfuscation
- ✨ Anti-debugging measures
- ✨ Dead code injection
- ✨ Instruction polymorphism
- ✨ Full Luau compatibility

### v0.1.0 (Previous)
- Basic mathematical obfuscation
- Simple XOR encryption
- String obfuscation

---

## ⭐ Features Comparison

| Feature | Basic | Advanced | Ultimate |
|---------|-------|----------|----------|
| Math Obfuscation | ✅ | ✅ | ✅ |
| String Encryption | ✅ | ✅ | ✅ |
| VM Protection | ❌ | ✅ | ✅ |
| Custom Opcodes | ❌ | ✅ | ✅ |
| Multi-layer VM | ❌ | ❌ | ✅ |
| S-Box Encryption | ❌ | ❌ | ✅ |
| Anti-debugging | ❌ | ❌ | ✅ |
| Dead Code Injection | ❌ | ❌ | ✅ |
| Instruction Morphing | ❌ | ❌ | ✅ |
| Luau Support | ✅ | ✅ | ✅ |

---

<div align="center">

### 🔒 **Protect Your Lua Code Like Never Before** 🔒

**Ultimate Obfuscator - Enterprise-Grade Code Protection**

Made with ❤️ by 0xXrer

</div>
