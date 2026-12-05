# Obfuscation Example

This directory contains a practical demonstration of LuaObfVM obfuscation.

## Example Files

- **[input.lua](file:///e:/Project/LuaEncrypt/examples/input.lua)**: The original, clean Lua source code.
- **[output_source.lua](file:///e:/Project/LuaEncrypt/examples/output_source.lua)**: The obfuscated output generated as readable Lua source code (using the `--no-dump-binary` flag). This version includes the custom VM interpreter and the virtualized instructions as strings.
- **[output_binary.lua](file:///e:/Project/LuaEncrypt/examples/output_binary.lua)**: The default obfuscated output generated as binary bytecode.

---

### Original Code (`input.lua`)

```lua
-- Example Lua script to demonstrate LuaObfVM obfuscation

local function greet(name)
    local message = "Hello, " .. tostring(name) .. "!"
    print(message)
    return message
end

local sum = 0
for i = 1, 10 do
    sum = sum + i
end

greet("World")
print("Sum of 1 to 10 is: " .. tostring(sum))
```

---

### How to Compile

To generate the source-based obfuscated VM (`output_source.lua`):
```sh
lua compiler.lua examples/input.lua examples/output_source.lua --no-dump-binary
```

To generate the default binary bytecode (`output_binary.lua`):
```sh
lua compiler.lua examples/input.lua examples/output_binary.lua
```

---

### Execution and Verification

You can run any of the files using your Lua runtime (e.g., Lua 5.3):

```sh
# Run the original script
lua examples/input.lua

# Run the source-based obfuscated script
lua examples/output_source.lua

# Run the binary-based obfuscated script
lua examples/output_binary.lua
```

All three commands will yield the exact same output:
```text
Hello, World!
Sum of 1 to 10 is: 55
```
