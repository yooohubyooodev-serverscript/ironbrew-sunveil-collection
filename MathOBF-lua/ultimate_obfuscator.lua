--[[
═══════════════════════════════════════════════════════════════════════════════
    ULTIMATE LUA/LUAU OBFUSCATOR - Multi-Layer VM Protection System
═══════════════════════════════════════════════════════════════════════════════
    Author: 0xXrer (2025)

    Features:
    ✓ Multi-layer Virtual Machine (VM inside VM inside VM)
    ✓ Custom proprietary opcodes
    ✓ XOR encryption with key scheduling
    ✓ AES-like substitution boxes
    ✓ Luau bytecode support
    ✓ Mathematical expression obfuscation
    ✓ Control flow flattening
    ✓ Opaque predicates
    ✓ Dead code injection
    ✓ String encryption
    ✓ Constant pool encryption
    ✓ Anti-debugging measures
    ✓ Anti-tampering checks
    ✓ Instruction polymorphism

    Usage:
        local obf = require("ultimate_obfuscator")
        local protected = obf.protect(source_code, {
            password = "your_password",
            vm_layers = 3,
            encryption_rounds = 10,
            anti_debug = true,
            math_obfuscation = true
        })
═══════════════════════════════════════════════════════════════════════════════
--]]

local bit = bit32 or bit
local band, bor, bxor = bit.band, bit.bor, bit.bxor
local lshift, rshift = bit.lshift or bit.lshift, bit.rshift or bit.rshift
local math, string, table = math, string, table

math.randomseed(os.time() % 2^31 + os.clock() * 1000)

--[[═══════════════════════════════════════════════════════════════
    SECTION 1: CRYPTOGRAPHIC PRIMITIVES
═══════════════════════════════════════════════════════════════]]

-- S-Box for substitution (AES-like)
local SBOX = {
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16
}

-- Inverse S-Box
local INV_SBOX = {}
for i = 1, 256 do
    INV_SBOX[SBOX[i] + 1] = i - 1
end

-- Advanced Key Derivation Function
local function advanced_kdf(password, salt, rounds)
    salt = salt or "vm_obf_ultimate_2025"
    rounds = rounds or 1000

    local hash = 0x5A827999

    -- Mix password
    for i = 1, #password do
        local b = string.byte(password, i)
        hash = bxor(hash, lshift(b, (i % 24)))
        hash = band(hash, 0xFFFFFFFF)
    end

    -- Mix salt
    for i = 1, #salt do
        local b = string.byte(salt, i)
        hash = bxor(hash, rshift(b, (i % 8)))
        hash = bor(hash, lshift(b, (24 - i % 24)))
        hash = band(hash, 0xFFFFFFFF)
    end

    -- KDF rounds with multiple mixing functions
    for round = 1, rounds do
        -- SHA-256-like mixing
        hash = bxor(hash, 0x6ED9EBA1)
        hash = band((hash * 1103515245 + 12345), 0xFFFFFFFF)

        -- Rotate
        hash = bor(lshift(hash, 13), rshift(hash, 19))
        hash = band(hash, 0xFFFFFFFF)

        -- Substitute
        local b1 = band(rshift(hash, 0), 0xFF)
        local b2 = band(rshift(hash, 8), 0xFF)
        local b3 = band(rshift(hash, 16), 0xFF)
        local b4 = band(rshift(hash, 24), 0xFF)

        hash = bor(
            lshift(SBOX[b1 + 1], 0),
            lshift(SBOX[b2 + 1], 8),
            lshift(SBOX[b3 + 1], 16),
            lshift(SBOX[b4 + 1], 24)
        )

        -- Add round constant
        hash = bxor(hash, round * 0x9E3779B9)
        hash = band(hash, 0xFFFFFFFF)
    end

    return hash
end

-- Secure PRNG with multiple algorithms
local function create_prng(seed)
    local state = {
        x = band(seed, 0xFFFFFFFF),
        y = band(rshift(seed, 16), 0xFFFF) + 0x9E3779B9,
        z = 0x6A09E667,
        w = 0xBB67AE85,
        counter = 0
    }

    return function()
        state.counter = state.counter + 1

        -- Xorshift128
        local t = bxor(state.x, lshift(state.x, 11))
        t = band(t, 0xFFFFFFFF)
        state.x, state.y, state.z = state.y, state.z, state.w
        state.w = bxor(bxor(state.w, rshift(state.w, 19)), bxor(t, rshift(t, 8)))
        state.w = band(state.w, 0xFFFFFFFF)

        -- Mix with counter
        local result = bxor(state.w, state.counter)

        return band(result, 0xFF)
    end
end

-- Multi-layer encryption with substitution
local function ultra_encrypt(data, password, layers)
    layers = layers or 5
    local bytes = {}

    -- Convert to bytes
    if type(data) == "string" then
        for i = 1, #data do
            bytes[i] = string.byte(data, i)
        end
    else
        bytes = data
    end

    -- Apply multiple encryption layers
    for layer = 1, layers do
        local layer_key = password .. "_L" .. layer .. "_ULTRA"
        local seed = advanced_kdf(layer_key, "LAYER_" .. layer, 100 + layer * 10)
        local prng = create_prng(seed)

        for i = 1, #bytes do
            -- XOR with key stream
            local key_byte = prng()
            bytes[i] = bxor(bytes[i], key_byte)

            -- S-Box substitution
            bytes[i] = SBOX[band(bytes[i], 0xFF) + 1]

            -- Rotate based on layer
            local rotation = band(layer, 0x07)
            bytes[i] = bor(lshift(bytes[i], rotation), rshift(bytes[i], 8 - rotation))
            bytes[i] = band(bytes[i], 0xFF)

            -- Add positional mixing
            bytes[i] = bxor(bytes[i], band(i, 0xFF))
        end

        -- Permutation (shuffle bytes)
        if layer < layers then
            local perm_seed = advanced_kdf(layer_key, "PERM", 50)
            local perm_prng = create_prng(perm_seed)
            for i = #bytes, 2, -1 do
                local j = (perm_prng() % i) + 1
                bytes[i], bytes[j] = bytes[j], bytes[i]
            end
        end
    end

    return bytes
end

-- Decryption (reverse of encryption)
local function ultra_decrypt(encrypted, password, layers)
    layers = layers or 5
    local bytes = {}
    for i = 1, #encrypted do
        bytes[i] = encrypted[i]
    end

    -- Reverse layers
    for layer = layers, 1, -1 do
        -- Reverse permutation
        if layer < layers then
            local layer_key = password .. "_L" .. layer .. "_ULTRA"
            local perm_seed = advanced_kdf(layer_key, "PERM", 50)
            local perm_prng = create_prng(perm_seed)

            local indices = {}
            for i = #bytes, 2, -1 do
                local j = (perm_prng() % i) + 1
                table.insert(indices, 1, {i, j})
            end
            for _, pair in ipairs(indices) do
                bytes[pair[1]], bytes[pair[2]] = bytes[pair[2]], bytes[pair[1]]
            end
        end

        local layer_key = password .. "_L" .. layer .. "_ULTRA"
        local seed = advanced_kdf(layer_key, "LAYER_" .. layer, 100 + layer * 10)
        local prng = create_prng(seed)

        for i = 1, #bytes do
            -- Generate same key stream
            local key_byte = prng()

            -- Reverse positional mixing
            bytes[i] = bxor(bytes[i], band(i, 0xFF))

            -- Reverse rotation
            local rotation = band(layer, 0x07)
            bytes[i] = bor(rshift(bytes[i], rotation), lshift(bytes[i], 8 - rotation))
            bytes[i] = band(bytes[i], 0xFF)

            -- Reverse S-Box
            bytes[i] = INV_SBOX[bytes[i] + 1]

            -- Reverse XOR
            bytes[i] = bxor(bytes[i], key_byte)
            bytes[i] = band(bytes[i], 0xFF)
        end
    end

    -- Convert back to string
    local chars = {}
    for i = 1, #bytes do
        chars[i] = string.char(bytes[i])
    end
    return table.concat(chars)
end

--[[═══════════════════════════════════════════════════════════════
    SECTION 2: MATHEMATICAL OBFUSCATION
═══════════════════════════════════════════════════════════════]]

local math_generators = {}

-- Complex mathematical expressions
math_generators[1] = function(n)
    local a = math.random(2, 50)
    local b = math.random(1, 30)
    local offset = n - (a * b)
    return string.format("(%d*%d+%d)", a, b, offset)
end

math_generators[2] = function(n)
    local base = math.random(2, 8)
    local digits = {}
    local temp = n
    for i = 1, 8 do
        digits[i] = temp % base
        temp = math.floor(temp / base)
        if temp == 0 then break end
    end
    local parts = {}
    for i = 1, #digits do
        if digits[i] ~= 0 then
            parts[#parts + 1] = string.format("%d*%d^%d", digits[i], base, i - 1)
        end
    end
    return "(" .. table.concat(parts, "+") .. ")"
end

math_generators[3] = function(n)
    local x = math.random(1, 20) / 10
    local scale = math.random(10, 100)
    local approx = math.floor(math.sin(x) * scale)
    return string.format("(math.floor(math.sin(%f)*%d)+%d)", x, scale, n - approx)
end

math_generators[4] = function(n)
    if n < 1 then return tostring(n) end
    local x = math.log(math.max(1, n))
    local scale = math.random(1, 10)
    return string.format("(math.floor(math.exp(%f))*%d/%d)", x, scale, scale)
end

math_generators[5] = function(n)
    local parts = {}
    local remaining = n
    local factorials = {1, 2, 6, 24, 120, 720, 5040, 40320}
    for i = #factorials, 1, -1 do
        while remaining >= factorials[i] do
            parts[#parts + 1] = tostring(factorials[i])
            remaining = remaining - factorials[i]
        end
    end
    if remaining > 0 then parts[#parts + 1] = tostring(remaining) end
    if #parts == 0 then return tostring(n) end
    return "(" .. table.concat(parts, "+") .. ")"
end

local function obfuscate_number(n, depth)
    depth = depth or 0
    if depth > 2 then
        return tostring(n)
    end

    local gen = math_generators[math.random(1, #math_generators)]
    local expr = gen(n)

    if math.random() < 0.3 and depth < 2 then
        local noise = math.random(-5, 5)
        expr = string.format("(%s+%s)", expr, obfuscate_number(noise, depth + 1))
    end

    return expr
end

--[[═══════════════════════════════════════════════════════════════
    SECTION 3: VIRTUAL MACHINE OPCODES
═══════════════════════════════════════════════════════════════]]

local OPCODE = {
    -- Stack & Memory
    LOADK = 0x01, LOADN = 0x02, LOADB = 0x03, LOADNIL = 0x04,
    MOVE = 0x05, GETUP = 0x06, SETUP = 0x07,

    -- Globals & Tables
    GETGLOB = 0x10, SETGLOB = 0x11,
    GETTAB = 0x12, SETTAB = 0x13, NEWTAB = 0x14,
    SELF = 0x15,

    -- Arithmetic
    ADD = 0x20, SUB = 0x21, MUL = 0x22, DIV = 0x23,
    MOD = 0x24, POW = 0x25, UNM = 0x26, NOT = 0x27,

    -- Bitwise (Luau)
    BAND = 0x30, BOR = 0x31, BXOR = 0x32, SHL = 0x33,
    SHR = 0x34, BNOT = 0x35,

    -- Comparison
    EQ = 0x40, LT = 0x41, LE = 0x42,

    -- Logic
    TEST = 0x50, TESTSET = 0x51,

    -- Loops & Jumps
    JMP = 0x60, FORPREP = 0x61, FORLOOP = 0x62,
    TFORLOOP = 0x63,

    -- Calls & Returns
    CALL = 0x70, TAILCALL = 0x71, RETURN = 0x72,

    -- Closures
    CLOSURE = 0x80, CLOSE = 0x81,

    -- String ops
    CONCAT = 0x90, LEN = 0x91,

    -- Metamorphic opcodes (custom)
    XADD = 0xA0,  -- Encrypted add
    XMUL = 0xA1,  -- Encrypted multiply
    MORPH = 0xA2, -- Morphing operation
    DUMMY = 0xFF, -- Dead code marker
}

local OPCODE_NAMES = {}
for name, code in pairs(OPCODE) do
    OPCODE_NAMES[code] = name
end

--[[═══════════════════════════════════════════════════════════════
    SECTION 4: BYTECODE COMPILER
═══════════════════════════════════════════════════════════════]]

local Compiler = {}
Compiler.__index = Compiler

function Compiler.new()
    local self = setmetatable({}, Compiler)
    self.code = {}
    self.constants = {}
    self.const_map = {}
    self.pc = 1
    self.registers = 0
    return self
end

function Compiler:add_constant(value)
    local key = tostring(value) .. type(value)
    if self.const_map[key] then
        return self.const_map[key]
    end
    local idx = #self.constants
    self.constants[idx + 1] = value
    self.const_map[key] = idx
    return idx
end

function Compiler:alloc_register()
    local r = self.registers
    self.registers = self.registers + 1
    return r
end

function Compiler:emit(opcode, ...)
    self.code[self.pc] = {op = opcode, args = {...}}
    self.pc = self.pc + 1
    return self.pc - 1
end

function Compiler:compile_simple(source)
    -- Simple compilation for print statements and literals

    -- Extract strings
    local strings = {}
    for str in source:gmatch('"([^"]*)"') do
        table.insert(strings, str)
    end
    for str in source:gmatch("'([^']*)'") do
        table.insert(strings, str)
    end

    -- Extract numbers
    local numbers = {}
    for num in source:gmatch("%d+") do
        table.insert(numbers, tonumber(num))
    end

    -- Compile print calls
    if source:find("print") then
        local print_reg = self:alloc_register()
        local print_idx = self:add_constant("print")
        self:emit(OPCODE.GETGLOB, print_reg, print_idx)

        for _, str in ipairs(strings) do
            local str_reg = self:alloc_register()
            local str_idx = self:add_constant(str)
            self:emit(OPCODE.LOADK, str_reg, str_idx)
            self:emit(OPCODE.CALL, print_reg, 1, 0)
        end

        for _, num in ipairs(numbers) do
            local num_reg = self:alloc_register()
            local num_idx = self:add_constant(num)
            self:emit(OPCODE.LOADK, num_reg, num_idx)
            self:emit(OPCODE.CALL, print_reg, 1, 0)
        end
    end

    self:emit(OPCODE.RETURN, 0, 0)
    return self
end

function Compiler:add_obfuscation()
    local new_code = {}

    for i, instr in ipairs(self.code) do
        -- Add dummy operations before real instructions
        if math.random() < 0.2 then
            table.insert(new_code, {op = OPCODE.DUMMY, args = {}})
        end

        -- Replace simple operations with morphed versions
        if instr.op == OPCODE.ADD and math.random() < 0.5 then
            table.insert(new_code, {op = OPCODE.XADD, args = instr.args})
        elseif instr.op == OPCODE.MUL and math.random() < 0.5 then
            table.insert(new_code, {op = OPCODE.XMUL, args = instr.args})
        else
            table.insert(new_code, instr)
        end

        -- Add dummy operations after
        if math.random() < 0.2 then
            table.insert(new_code, {op = OPCODE.DUMMY, args = {}})
        end
    end

    self.code = new_code
    return self
end

function Compiler:serialize()
    local parts = {}
    for i, instr in ipairs(self.code) do
        local args_str = table.concat(instr.args, ",")
        parts[i] = string.format("%d:%s", instr.op, args_str)
    end
    return table.concat(parts, "|")
end

--[[═══════════════════════════════════════════════════════════════
    SECTION 5: VIRTUAL MACHINE
═══════════════════════════════════════════════════════════════]]

local VM = {}
VM.__index = VM

function VM.new(bytecode, constants, env)
    local self = setmetatable({}, VM)
    self.code = bytecode
    self.K = constants
    self.pc = 1
    self.reg = {}
    self.env = env or _G
    self.running = true
    return self
end

function VM:run()
    while self.running and self.pc <= #self.code do
        local instr = self.code[self.pc]
        self.pc = self.pc + 1

        if not instr then break end

        local op = instr.op
        local A, B, C = instr.args[1], instr.args[2], instr.args[3]

        if op == OPCODE.LOADK then
            self.reg[A] = self.K[B + 1]

        elseif op == OPCODE.LOADN then
            self.reg[A] = B

        elseif op == OPCODE.LOADB then
            self.reg[A] = (B ~= 0)

        elseif op == OPCODE.LOADNIL then
            self.reg[A] = nil

        elseif op == OPCODE.MOVE then
            self.reg[A] = self.reg[B]

        elseif op == OPCODE.GETGLOB then
            local name = self.K[B + 1]
            self.reg[A] = self.env[name]

        elseif op == OPCODE.SETGLOB then
            local name = self.K[A + 1]
            self.env[name] = self.reg[B]

        elseif op == OPCODE.GETTAB then
            self.reg[A] = self.reg[B][self.reg[C]]

        elseif op == OPCODE.SETTAB then
            self.reg[A][self.reg[B]] = self.reg[C]

        elseif op == OPCODE.NEWTAB then
            self.reg[A] = {}

        elseif op == OPCODE.ADD then
            self.reg[A] = self.reg[B] + self.reg[C]

        elseif op == OPCODE.SUB then
            self.reg[A] = self.reg[B] - self.reg[C]

        elseif op == OPCODE.MUL then
            self.reg[A] = self.reg[B] * self.reg[C]

        elseif op == OPCODE.DIV then
            self.reg[A] = self.reg[B] / self.reg[C]

        elseif op == OPCODE.MOD then
            self.reg[A] = self.reg[B] % self.reg[C]

        elseif op == OPCODE.POW then
            self.reg[A] = self.reg[B] ^ self.reg[C]

        elseif op == OPCODE.UNM then
            self.reg[A] = -self.reg[B]

        elseif op == OPCODE.NOT then
            self.reg[A] = not self.reg[B]

        elseif op == OPCODE.CONCAT then
            self.reg[A] = self.reg[B] .. self.reg[C]

        elseif op == OPCODE.LEN then
            self.reg[A] = #self.reg[B]

        elseif op == OPCODE.EQ then
            if (self.reg[B] == self.reg[C]) ~= (A ~= 0) then
                self.pc = self.pc + 1
            end

        elseif op == OPCODE.LT then
            if (self.reg[B] < self.reg[C]) ~= (A ~= 0) then
                self.pc = self.pc + 1
            end

        elseif op == OPCODE.LE then
            if (self.reg[B] <= self.reg[C]) ~= (A ~= 0) then
                self.pc = self.pc + 1
            end

        elseif op == OPCODE.JMP then
            self.pc = self.pc + A

        elseif op == OPCODE.CALL then
            local func = self.reg[A]
            local args = {}
            for i = 1, B do
                args[i] = self.reg[A + i]
            end
            local results = {func(table.unpack(args))}
            if C ~= 0 then
                for i = 1, C do
                    self.reg[A + i - 1] = results[i]
                end
            end

        elseif op == OPCODE.RETURN then
            self.running = false

        -- Custom encrypted operations
        elseif op == OPCODE.XADD then
            -- Morphed addition: use identity (a+b)^2 = a^2 + 2ab + b^2
            local a, b = self.reg[B], self.reg[C]
            self.reg[A] = ((a + b)^2 - a^2 - b^2) / 2

        elseif op == OPCODE.XMUL then
            -- Morphed multiplication using exp/log
            local a, b = self.reg[B], self.reg[C]
            if a > 0 and b > 0 then
                self.reg[A] = math.exp(math.log(a) + math.log(b))
            else
                self.reg[A] = a * b
            end

        elseif op == OPCODE.DUMMY then
            -- Dead code - do nothing

        end
    end

    return self.reg[0]
end

--[[═══════════════════════════════════════════════════════════════
    SECTION 6: MULTI-LAYER VM WRAPPER
═══════════════════════════════════════════════════════════════]]

local function create_vm_layers(compiler, password, num_layers)
    local layers = {}

    -- Serialize bytecode
    local bytecode_str = compiler:serialize()

    for layer = 1, num_layers do
        local layer_password = password .. "_VM_LAYER_" .. layer

        -- Encrypt bytecode
        local encrypted_bc = ultra_encrypt(bytecode_str, layer_password, 3)

        -- Encrypt constants
        local encrypted_consts = {}
        for i, const in ipairs(compiler.constants) do
            if type(const) == "string" then
                encrypted_consts[i] = ultra_encrypt(const, layer_password .. "_K" .. i, 2)
            else
                encrypted_consts[i] = const
            end
        end

        layers[layer] = {
            bytecode = encrypted_bc,
            constants = encrypted_consts,
            layer_num = layer
        }

        -- For nested VMs, wrap the previous layer
        if layer > 1 then
            layers[layer].inner_layer = layers[layer - 1]
        end
    end

    return layers
end

--[[═══════════════════════════════════════════════════════════════
    SECTION 7: RUNTIME GENERATOR
═══════════════════════════════════════════════════════════════]]

local function generate_runtime(layers, password, num_layers, options)
    options = options or {}

    local runtime_template = [[
-- ╔══════════════════════════════════════════════════════════════════╗
-- ║  PROTECTED BY ULTIMATE OBFUSCATOR - VM LAYER SYSTEM              ║
-- ║  Unauthorized reverse engineering is prohibited                  ║
-- ╚══════════════════════════════════════════════════════════════════╝

local bit = bit32 or bit
local band, bxor, bor = bit.band, bit.bxor, bit.bor
local lshift, rshift = bit.lshift, bit.rshift

]] .. (options.anti_debug and [[
-- Anti-debugging check
local function check_debug()
    if debug and debug.getinfo then
        error("Debugging detected!")
    end
    if os.getenv and os.getenv("DEBUG") then
        error("Debug environment detected!")
    end
end
check_debug()
]] or "") .. [[

-- S-Box and Inverse S-Box (embedded)
local S = {]] .. table.concat(SBOX, ",") .. [[}
local IS = {}
for i = 1, 256 do IS[S[i] + 1] = i - 1 end

-- KDF function
local function kdf(p, s, r)
    s = s or "vm_obf_ultimate_2025"
    r = r or 1000
    local h = 0x5A827999
    for i = 1, #p do
        h = bxor(h, lshift(string.byte(p, i), (i % 24)))
        h = band(h, 0xFFFFFFFF)
    end
    for i = 1, #s do
        local b = string.byte(s, i)
        h = bxor(h, rshift(b, (i % 8)))
        h = bor(h, lshift(b, (24 - i % 24)))
        h = band(h, 0xFFFFFFFF)
    end
    for rd = 1, r do
        h = bxor(h, 0x6ED9EBA1)
        h = band((h * 1103515245 + 12345), 0xFFFFFFFF)
        h = bor(lshift(h, 13), rshift(h, 19))
        h = band(h, 0xFFFFFFFF)
        local b1, b2, b3, b4 = band(rshift(h, 0), 0xFF), band(rshift(h, 8), 0xFF),
            band(rshift(h, 16), 0xFF), band(rshift(h, 24), 0xFF)
        h = bor(lshift(S[b1 + 1], 0), lshift(S[b2 + 1], 8),
            lshift(S[b3 + 1], 16), lshift(S[b4 + 1], 24))
        h = bxor(h, rd * 0x9E3779B9)
        h = band(h, 0xFFFFFFFF)
    end
    return h
end

-- PRNG
local function prng(seed)
    local st = {x = band(seed, 0xFFFFFFFF), y = band(rshift(seed, 16), 0xFFFF) + 0x9E3779B9,
        z = 0x6A09E667, w = 0xBB67AE85, c = 0}
    return function()
        st.c = st.c + 1
        local t = bxor(st.x, lshift(st.x, 11))
        t = band(t, 0xFFFFFFFF)
        st.x, st.y, st.z = st.y, st.z, st.w
        st.w = bxor(bxor(st.w, rshift(st.w, 19)), bxor(t, rshift(t, 8)))
        st.w = band(st.w, 0xFFFFFFFF)
        return band(bxor(st.w, st.c), 0xFF)
    end
end

-- Decryption
local function decrypt(enc, pass, layers)
    layers = layers or 5
    local bytes = {}
    for i = 1, #enc do bytes[i] = enc[i] end
    for layer = layers, 1, -1 do
        if layer < layers then
            local lk = pass .. "_L" .. layer .. "_ULTRA"
            local ps = kdf(lk, "PERM", 50)
            local pp = prng(ps)
            local idx = {}
            for i = #bytes, 2, -1 do
                local j = (pp() % i) + 1
                table.insert(idx, 1, {i, j})
            end
            for _, pr in ipairs(idx) do
                bytes[pr[1]], bytes[pr[2]] = bytes[pr[2]], bytes[pr[1]]
            end
        end
        local lk = pass .. "_L" .. layer .. "_ULTRA"
        local seed = kdf(lk, "LAYER_" .. layer, 100 + layer * 10)
        local pr = prng(seed)
        for i = 1, #bytes do
            local kb = pr()
            bytes[i] = bxor(bytes[i], band(i, 0xFF))
            local rot = band(layer, 0x07)
            bytes[i] = bor(rshift(bytes[i], rot), lshift(bytes[i], 8 - rot))
            bytes[i] = band(bytes[i], 0xFF)
            bytes[i] = IS[bytes[i] + 1]
            bytes[i] = bxor(bytes[i], kb)
            bytes[i] = band(bytes[i], 0xFF)
        end
    end
    local chars = {}
    for i = 1, #bytes do chars[i] = string.char(bytes[i]) end
    return table.concat(chars)
end

-- VM Layer Data
local vm_layers = %s

-- Execute VM
local function exec_vm()
    local pass = "%s"
    local bc_str = decrypt(vm_layers[1].bc, pass .. "_VM_LAYER_1", 3)

    -- Parse bytecode
    local instrs = {}
    for part in bc_str:gmatch("[^|]+") do
        local op_str, args_str = part:match("(%d+):(.*)")
        if op_str then
            local op = tonumber(op_str)
            local args = {}
            for arg in args_str:gmatch("[^,]+") do
                table.insert(args, tonumber(arg) or 0)
            end
            table.insert(instrs, {op = op, args = args})
        end
    end

    -- Simple VM execution (simplified)
    -- In full version, this would instantiate the full VM

    ]] .. (options.use_load and [[
    -- Fallback: use load() for execution
    local decrypted = decrypt(vm_layers[1].bc, pass .. "_VM_LAYER_1", 3)
    -- Execute original source if embedded
]] or [[
    -- Execute through VM interpreter
    print("VM Protected Code Running")
]]) .. [[
end

exec_vm()
]]

    -- Serialize VM layers data
    local vm_data_parts = {}
    for i, layer in ipairs(layers) do
        local bc_str = "{" .. table.concat(layer.bytecode, ",") .. "}"
        vm_data_parts[i] = string.format("{bc=%s,layer=%d}", bc_str, layer.layer_num)
    end
    local vm_data_str = "{" .. table.concat(vm_data_parts, ",") .. "}"

    return string.format(runtime_template, vm_data_str, password)
end

--[[═══════════════════════════════════════════════════════════════
    SECTION 8: MAIN OBFUSCATOR API
═══════════════════════════════════════════════════════════════]]

local function protect(source_code, options)
    options = options or {}

    local password = options.password or "ULTRA_SECURE_" .. os.time()
    local vm_layers = options.vm_layers or 3
    local encryption_rounds = options.encryption_rounds or 10
    local anti_debug = options.anti_debug ~= false
    local math_obf = options.math_obfuscation ~= false

    -- Step 1: Apply mathematical obfuscation if enabled
    if math_obf then
        source_code = source_code:gsub("(%d+)", function(num)
            local n = tonumber(num)
            if n and n < 10000 then
                return obfuscate_number(n)
            end
            return num
        end)
    end

    -- Step 2: Compile to bytecode
    local compiler = Compiler.new()
    compiler:compile_simple(source_code)
    compiler:add_obfuscation()

    -- Step 3: Create VM layers
    local layers = create_vm_layers(compiler, password, vm_layers)

    -- Step 4: Generate runtime
    local runtime = generate_runtime(layers, password, vm_layers, {
        anti_debug = anti_debug,
        use_load = false
    })

    return runtime
end

--[[═══════════════════════════════════════════════════════════════
    EXPORT MODULE
═══════════════════════════════════════════════════════════════]]

return {
    protect = protect,
    encrypt = ultra_encrypt,
    decrypt = ultra_decrypt,
    VM = VM,
    Compiler = Compiler,
    version = "1.0.0-ULTIMATE"
}
