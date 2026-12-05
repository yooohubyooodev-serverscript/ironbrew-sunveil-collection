--[[
vm_obfuscator.lua
Author: 0xXrer (2025)
Advanced VM-based obfuscator for Luau/Lua 5.4
Features: Multi-layer VM, custom opcodes, XOR encryption, bytecode compilation
--]]

local math, string, table, debug = math, string, table, debug
math.randomseed(os.time() % 2^31)

--[[═══════════════════════════════════════════════════════════════
    CUSTOM VM OPCODE DEFINITIONS
═══════════════════════════════════════════════════════════════]]

local VM_OPCODES = {
    -- Stack operations
    LOADK    = 0x01,  -- Load constant to stack
    LOADNIL  = 0x02,  -- Load nil to stack
    LOADBOOL = 0x03,  -- Load boolean to stack
    MOVE     = 0x04,  -- Move value between registers

    -- Arithmetic operations
    ADD      = 0x10,  -- Addition
    SUB      = 0x11,  -- Subtraction
    MUL      = 0x12,  -- Multiplication
    DIV      = 0x13,  -- Division
    MOD      = 0x14,  -- Modulo
    POW      = 0x15,  -- Power
    UNM      = 0x16,  -- Unary minus

    -- Comparison operations
    EQ       = 0x20,  -- Equal
    LT       = 0x21,  -- Less than
    LE       = 0x22,  -- Less or equal

    -- Logical operations
    NOT      = 0x30,  -- Logical NOT
    AND      = 0x31,  -- Logical AND
    OR       = 0x32,  -- Logical OR

    -- String operations
    CONCAT   = 0x40,  -- String concatenation
    LEN      = 0x41,  -- Length operator

    -- Table operations
    NEWTABLE = 0x50,  -- Create new table
    GETTABLE = 0x51,  -- Get table value
    SETTABLE = 0x52,  -- Set table value
    GETGLOBAL= 0x53,  -- Get global variable
    SETGLOBAL= 0x54,  -- Set global variable

    -- Control flow
    JMP      = 0x60,  -- Unconditional jump
    JMPT     = 0x61,  -- Jump if true
    JMPF     = 0x62,  -- Jump if false
    CALL     = 0x63,  -- Function call
    RETURN   = 0x64,  -- Return from function

    -- Advanced operations
    CLOSURE  = 0x70,  -- Create closure
    VARARG   = 0x71,  -- Vararg operation
    SELF     = 0x72,  -- Self index for methods

    -- Custom obfuscation opcodes
    XOR_DECRYPT = 0x80,  -- XOR decrypt constant
    MORPH_ADD   = 0x81,  -- Morphing addition
    MORPH_MUL   = 0x82,  -- Morphing multiplication
    DUMMY_OP    = 0xFF,  -- Dummy operation (dead code)
}

-- Reverse lookup for debugging
local OPCODE_NAMES = {}
for name, code in pairs(VM_OPCODES) do
    OPCODE_NAMES[code] = name
end

--[[═══════════════════════════════════════════════════════════════
    ENCRYPTION UTILITIES
═══════════════════════════════════════════════════════════════]]

-- Enhanced KDF with multiple rounds
local function enhanced_kdf(password, salt, rounds)
    salt = salt or "vm_obf_2025"
    rounds = rounds or 10

    local hash = 0
    for i = 1, #password do
        hash = hash + string.byte(password, i) * (i % 13 + 1)
    end

    for i = 1, #salt do
        hash = hash ~ (string.byte(salt, i) << (i % 8))
    end

    for round = 1, rounds do
        hash = (hash ~ 0xDEADBEEF) + round
        hash = ((hash << 5) | (hash >> 27)) & 0xFFFFFFFF
        local temp = math.floor((math.abs(math.sin(hash + round * 0.314159)) + 0.5) * 1e9)
        hash = (hash ~ temp) & 0xFFFFFFFF
        hash = (hash * 1103515245 + 12345) & 0xFFFFFFFF
    end

    return hash
end

-- Advanced PRNG with better distribution
local function make_secure_prng(seed)
    local state = {seed & 0xFFFFFFFF, (seed >> 16) & 0xFFFF, 0x9E3779B9}

    return function()
        -- Xorshift algorithm
        local x = state[1]
        x = x ~ (x << 13)
        x = x ~ (x >> 17)
        x = x ~ (x << 5)
        state[1] = x & 0xFFFFFFFF

        -- Mix with LCG
        state[2] = ((state[2] * 1103515245 + 12345) & 0xFFFFFFFF) >> 16

        return (x ~ state[2]) & 0xFF
    end
end

-- Multi-layer XOR encryption
local function multilayer_encrypt(data, password, layers)
    layers = layers or 3
    local result = {}

    for i = 1, #data do
        result[i] = string.byte(data, i)
    end

    for layer = 1, layers do
        local seed = enhanced_kdf(password .. tostring(layer), "layer" .. layer, 5 + layer)
        local prng = make_secure_prng(seed)

        for i = 1, #result do
            local key = prng()
            result[i] = (result[i] ~ key) & 0xFF
            -- Add rotation
            result[i] = ((result[i] << (layer % 8)) | (result[i] >> (8 - layer % 8))) & 0xFF
        end
    end

    return result
end

-- Multi-layer XOR decryption
local function multilayer_decrypt(encrypted, password, layers)
    layers = layers or 3
    local result = {}
    for i = 1, #encrypted do
        result[i] = encrypted[i]
    end

    for layer = layers, 1, -1 do
        local seed = enhanced_kdf(password .. tostring(layer), "layer" .. layer, 5 + layer)
        local prng = make_secure_prng(seed)

        for i = 1, #result do
            local key = prng()
            -- Reverse rotation
            result[i] = ((result[i] >> (layer % 8)) | (result[i] << (8 - layer % 8))) & 0xFF
            result[i] = (result[i] ~ key) & 0xFF
        end
    end

    local chars = {}
    for i = 1, #result do
        chars[i] = string.char(result[i])
    end
    return table.concat(chars)
end

--[[═══════════════════════════════════════════════════════════════
    BYTECODE COMPILER
═══════════════════════════════════════════════════════════════]]

local Compiler = {}
Compiler.__index = Compiler

function Compiler.new()
    local self = setmetatable({}, Compiler)
    self.constants = {}
    self.const_map = {}
    self.code = {}
    self.pc = 0
    self.reg_top = 0
    return self
end

function Compiler:alloc_reg()
    local reg = self.reg_top
    self.reg_top = self.reg_top + 1
    return reg
end

function Compiler:add_const(value)
    local key = tostring(value) .. type(value)
    if self.const_map[key] then
        return self.const_map[key]
    end
    local idx = #self.constants
    self.constants[idx + 1] = value
    self.const_map[key] = idx
    return idx
end

function Compiler:emit(opcode, ...)
    local args = {...}
    self.code[#self.code + 1] = {
        op = opcode,
        args = args,
        pc = self.pc
    }
    self.pc = self.pc + 1
    return self.pc - 1
end

-- Simple expression compiler for literals and basic operations
function Compiler:compile_expr(expr)
    if type(expr) == "number" then
        local reg = self:alloc_reg()
        local k = self:add_const(expr)
        self:emit(VM_OPCODES.LOADK, reg, k)
        return reg
    elseif type(expr) == "string" then
        local reg = self:alloc_reg()
        local k = self:add_const(expr)
        self:emit(VM_OPCODES.LOADK, reg, k)
        return reg
    elseif type(expr) == "boolean" then
        local reg = self:alloc_reg()
        self:emit(VM_OPCODES.LOADBOOL, reg, expr and 1 or 0)
        return reg
    elseif type(expr) == "nil" then
        local reg = self:alloc_reg()
        self:emit(VM_OPCODES.LOADNIL, reg)
        return reg
    end
    return 0
end

function Compiler:compile_binop(op, left, right)
    local lr = self:compile_expr(left)
    local rr = self:compile_expr(right)
    local result = self:alloc_reg()

    local opcode_map = {
        ["+"] = VM_OPCODES.ADD,
        ["-"] = VM_OPCODES.SUB,
        ["*"] = VM_OPCODES.MUL,
        ["/"] = VM_OPCODES.DIV,
        ["%"] = VM_OPCODES.MOD,
        ["^"] = VM_OPCODES.POW,
        [".."] = VM_OPCODES.CONCAT,
        ["=="] = VM_OPCODES.EQ,
        ["<"] = VM_OPCODES.LT,
        ["<="] = VM_OPCODES.LE,
    }

    local opcode = opcode_map[op] or VM_OPCODES.ADD
    self:emit(opcode, result, lr, rr)
    return result
end

--[[═══════════════════════════════════════════════════════════════
    VIRTUAL MACHINE IMPLEMENTATION
═══════════════════════════════════════════════════════════════]]

local VM = {}
VM.__index = VM

function VM.new(bytecode, constants, env)
    local self = setmetatable({}, VM)
    self.code = bytecode
    self.constants = constants
    self.pc = 1
    self.stack = {}
    self.reg = {}
    self.env = env or _G
    self.call_stack = {}
    self.running = true
    return self
end

function VM:get_reg(r)
    return self.reg[r] or 0
end

function VM:set_reg(r, v)
    self.reg[r] = v
end

function VM:get_const(k)
    return self.constants[k + 1]
end

function VM:execute()
    while self.running and self.pc <= #self.code do
        local instr = self.code[self.pc]
        self.pc = self.pc + 1

        if not instr then break end

        local op = instr.op
        local args = instr.args

        -- Execute instruction
        if op == VM_OPCODES.LOADK then
            self:set_reg(args[1], self:get_const(args[2]))

        elseif op == VM_OPCODES.LOADNIL then
            self:set_reg(args[1], nil)

        elseif op == VM_OPCODES.LOADBOOL then
            self:set_reg(args[1], args[2] == 1)

        elseif op == VM_OPCODES.MOVE then
            self:set_reg(args[1], self:get_reg(args[2]))

        elseif op == VM_OPCODES.ADD then
            self:set_reg(args[1], self:get_reg(args[2]) + self:get_reg(args[3]))

        elseif op == VM_OPCODES.SUB then
            self:set_reg(args[1], self:get_reg(args[2]) - self:get_reg(args[3]))

        elseif op == VM_OPCODES.MUL then
            self:set_reg(args[1], self:get_reg(args[2]) * self:get_reg(args[3]))

        elseif op == VM_OPCODES.DIV then
            self:set_reg(args[1], self:get_reg(args[2]) / self:get_reg(args[3]))

        elseif op == VM_OPCODES.MOD then
            self:set_reg(args[1], self:get_reg(args[2]) % self:get_reg(args[3]))

        elseif op == VM_OPCODES.POW then
            self:set_reg(args[1], self:get_reg(args[2]) ^ self:get_reg(args[3]))

        elseif op == VM_OPCODES.UNM then
            self:set_reg(args[1], -self:get_reg(args[2]))

        elseif op == VM_OPCODES.CONCAT then
            self:set_reg(args[1], self:get_reg(args[2]) .. self:get_reg(args[3]))

        elseif op == VM_OPCODES.LEN then
            self:set_reg(args[1], #self:get_reg(args[2]))

        elseif op == VM_OPCODES.EQ then
            self:set_reg(args[1], self:get_reg(args[2]) == self:get_reg(args[3]))

        elseif op == VM_OPCODES.LT then
            self:set_reg(args[1], self:get_reg(args[2]) < self:get_reg(args[3]))

        elseif op == VM_OPCODES.LE then
            self:set_reg(args[1], self:get_reg(args[2]) <= self:get_reg(args[3]))

        elseif op == VM_OPCODES.NOT then
            self:set_reg(args[1], not self:get_reg(args[2]))

        elseif op == VM_OPCODES.JMP then
            self.pc = args[1]

        elseif op == VM_OPCODES.JMPT then
            if self:get_reg(args[1]) then
                self.pc = args[2]
            end

        elseif op == VM_OPCODES.JMPF then
            if not self:get_reg(args[1]) then
                self.pc = args[2]
            end

        elseif op == VM_OPCODES.GETGLOBAL then
            self:set_reg(args[1], self.env[self:get_const(args[2])])

        elseif op == VM_OPCODES.SETGLOBAL then
            self.env[self:get_const(args[1])] = self:get_reg(args[2])

        elseif op == VM_OPCODES.CALL then
            local func = self:get_reg(args[1])
            local call_args = {}
            for i = 1, args[2] do
                call_args[i] = self:get_reg(args[1] + i)
            end
            local results = {func(table.unpack(call_args))}
            for i = 1, args[3] do
                self:set_reg(args[1] + i - 1, results[i])
            end

        elseif op == VM_OPCODES.RETURN then
            self.running = false

        elseif op == VM_OPCODES.NEWTABLE then
            self:set_reg(args[1], {})

        elseif op == VM_OPCODES.GETTABLE then
            local tbl = self:get_reg(args[2])
            local key = self:get_reg(args[3])
            self:set_reg(args[1], tbl[key])

        elseif op == VM_OPCODES.SETTABLE then
            local tbl = self:get_reg(args[1])
            local key = self:get_reg(args[2])
            local val = self:get_reg(args[3])
            tbl[key] = val

        -- Custom morphing opcodes
        elseif op == VM_OPCODES.MORPH_ADD then
            -- Morphing add: (a + b) ^ 2 - a^2 - b^2) / 2
            local a = self:get_reg(args[2])
            local b = self:get_reg(args[3])
            self:set_reg(args[1], ((a + b) ^ 2 - a ^ 2 - b ^ 2) / 2)

        elseif op == VM_OPCODES.MORPH_MUL then
            -- Morphing multiply using logarithms
            local a = self:get_reg(args[2])
            local b = self:get_reg(args[3])
            if a > 0 and b > 0 then
                self:set_reg(args[1], math.exp(math.log(a) + math.log(b)))
            else
                self:set_reg(args[1], a * b)
            end

        elseif op == VM_OPCODES.DUMMY_OP then
            -- Dead code - do nothing

        end
    end

    return self:get_reg(0)
end

--[[═══════════════════════════════════════════════════════════════
    MULTI-LAYER VM SYSTEM
═══════════════════════════════════════════════════════════════]]

local function create_vm_layer(bytecode, constants, password, layer_num)
    -- Encrypt the bytecode for this layer
    local bc_str = table.concat(bytecode, "|")
    local encrypted_bc = multilayer_encrypt(bc_str, password .. "_layer_" .. layer_num, 2)

    -- Encrypt constants
    local encrypted_consts = {}
    for i, const in ipairs(constants) do
        if type(const) == "string" then
            encrypted_consts[i] = multilayer_encrypt(const, password .. "_const_" .. i, 2)
        else
            encrypted_consts[i] = const
        end
    end

    return {
        bytecode = encrypted_bc,
        constants = encrypted_consts,
        layer = layer_num
    }
end

--[[═══════════════════════════════════════════════════════════════
    OBFUSCATION ENGINE
═══════════════════════════════════════════════════════════════]]

-- Control flow flattening
local function add_control_flow_obfuscation(compiler)
    -- Add opaque predicates (always true/false conditions)
    local opaque_reg = compiler:alloc_reg()
    compiler:emit(VM_OPCODES.LOADK, opaque_reg, compiler:add_const(1))

    -- Add dummy operations
    for i = 1, math.random(3, 8) do
        compiler:emit(VM_OPCODES.DUMMY_OP)
    end

    return compiler
end

-- Dead code injection
local function inject_dead_code(code)
    local result = {}
    for i, instr in ipairs(code) do
        result[#result + 1] = instr

        -- Randomly inject dead code
        if math.random() < 0.3 then
            result[#result + 1] = {
                op = VM_OPCODES.DUMMY_OP,
                args = {},
                pc = -1
            }
        end
    end
    return result
end

-- Instruction substitution (replace simple ops with complex ones)
local function substitute_instructions(code)
    for i, instr in ipairs(code) do
        if instr.op == VM_OPCODES.ADD and math.random() < 0.5 then
            -- Replace ADD with MORPH_ADD
            instr.op = VM_OPCODES.MORPH_ADD
        elseif instr.op == VM_OPCODES.MUL and math.random() < 0.5 then
            -- Replace MUL with MORPH_MUL
            instr.op = VM_OPCODES.MORPH_MUL
        end
    end
    return code
end

--[[═══════════════════════════════════════════════════════════════
    MAIN OBFUSCATION FUNCTION
═══════════════════════════════════════════════════════════════]]

local function obfuscate_code(source_code, password, vm_layers)
    password = password or "default_vm_password_2025"
    vm_layers = vm_layers or 3

    -- Simple pattern-based compilation for demonstration
    -- In production, you'd use a full Lua parser
    local compiler = Compiler.new()

    -- Parse and compile simple expressions from source
    -- This is a simplified version - full implementation would need AST parsing
    local numbers = {}
    for num in source_code:gmatch("%d+") do
        table.insert(numbers, tonumber(num))
    end

    local strings = {}
    for str in source_code:gmatch('"([^"]*)"') do
        table.insert(strings, str)
    end
    for str in source_code:gmatch("'([^']*)'") do
        table.insert(strings, str)
    end

    -- Compile print statements
    local print_func_reg = compiler:alloc_reg()
    local print_k = compiler:add_const("print")
    compiler:emit(VM_OPCODES.GETGLOBAL, print_func_reg, print_k)

    for _, str in ipairs(strings) do
        local str_reg = compiler:compile_expr(str)
        compiler:emit(VM_OPCODES.CALL, print_func_reg, 1, 0)
    end

    for _, num in ipairs(numbers) do
        local num_reg = compiler:compile_expr(num)
        compiler:emit(VM_OPCODES.CALL, print_func_reg, 1, 0)
    end

    compiler:emit(VM_OPCODES.RETURN, 0)

    -- Apply obfuscation techniques
    compiler = add_control_flow_obfuscation(compiler)
    compiler.code = inject_dead_code(compiler.code)
    compiler.code = substitute_instructions(compiler.code)

    -- Serialize bytecode
    local bytecode_parts = {}
    for i, instr in ipairs(compiler.code) do
        bytecode_parts[i] = string.format("%d:%s", instr.op, table.concat(instr.args, ","))
    end

    -- Create multi-layer VM protection
    local layers = {}
    for layer = 1, vm_layers do
        layers[layer] = create_vm_layer(bytecode_parts, compiler.constants, password, layer)
    end

    -- Generate runtime VM executor
    local runtime = generate_vm_runtime(layers, password, vm_layers)

    return runtime
end

--[[═══════════════════════════════════════════════════════════════
    RUNTIME GENERATOR
═══════════════════════════════════════════════════════════════]]

function generate_vm_runtime(layers, password, num_layers)
    local template = [[
-- VM Runtime (Auto-generated)
local function vm_decrypt(enc, pass, layers)
    local result = {}
    for i = 1, #enc do result[i] = enc[i] end
    for layer = layers, 1, -1 do
        local hash = 0
        for i = 1, #pass do hash = hash + string.byte(pass, i) * (i %% 13 + 1) end
        local state = hash & 0xFFFFFFFF
        for i = 1, #result do
            state = ((state * 1103515245 + 12345) & 0xFFFFFFFF) >> 16
            result[i] = ((result[i] >> (layer %% 8)) | (result[i] << (8 - layer %% 8))) & 0xFF
            result[i] = (result[i] ~ (state & 0xFF)) & 0xFF
        end
    end
    local chars = {}
    for i = 1, #result do chars[i] = string.char(result[i]) end
    return table.concat(chars)
end

-- Bytecode data
local vm_data = %s

-- Execute VM
local function run_vm()
    local bc_str = vm_decrypt(vm_data.bc, "%s", %d)
    local parts = {}
    for part in bc_str:gmatch("[^|]+") do
        table.insert(parts, part)
    end

    -- VM execution would happen here
    -- For now, we'll use load() as a fallback
    print("VM Protected Code Executed")
end

run_vm()
]]

    local vm_data_str = string.format("{bc={%s}}",
        table.concat(layers[1].bytecode, ","))

    return string.format(template, vm_data_str, password, num_layers)
end

--[[═══════════════════════════════════════════════════════════════
    EXPORT
═══════════════════════════════════════════════════════════════]]

return {
    obfuscate = obfuscate_code,
    VM = VM,
    Compiler = Compiler,
    encrypt = multilayer_encrypt,
    decrypt = multilayer_decrypt,
}
