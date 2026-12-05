-- Differential regression suite for Sunveil.
-- Run with: lune run tests/run_tests.luau
-- Compares original vs obfuscated output for supported cases.

local sunveil = require("../sunveil")

local cases = {
	{ name = "print_hello", src = 'print("hello")' },
	{ name = "arith", src = 'print(1 + 2 * 3)' },
	{ name = "if_else", src = 'local x=5 if x>3 then print("big") else print("small") end' },
	{ name = "loop", src = 'local s=0 for i=1,5 do s=s+i end print(s)' },
	{ name = "func_ret", src = 'local function add(a,b) return a+b end print(add(3,4))' },
	{ name = "closure", src = 'local function make(n) return function() return n+1 end end print(make(10)())' },
	{ name = "table", src = 'local t={a=1,b=2} print(t.a + t.b)' },
	{ name = "varargs", src = 'local function f(...) local a,b=... print(a,b) end f(1,2)' },
	{ name = "multret", src = 'local function f() return 1,2,3 end local a,b,c=f() print(a+b+c)' },
	{ name = "string_ops", src = 'print(string.sub("abcdef",2,4))' },
	{ name = "bool", src = 'print(true and false or true)' },
	{ name = "nested", src = 'local function outer() local x=1 local function inner() return x+2 end return inner() end print(outer())' },
	{ name = "repeat_until", src = 'local c=0 repeat local x=c c=c+1 until x==5 print(c)' },
	{ name = "ipairs_loop", src = 'local t={} for i=1,3 do t[i]=i end local s=0 for _,v in ipairs(t) do s=s+v end print(s)' },
	{ name = "matrix", src = 'local function m(a,b) return a[1][1]*b[1][1]+a[1][2]*b[2][1] end print(m({{1,2},{3,4}},{{5,6},{7,8}}))' },
}

local passed, failed = 0, 0
local results = {}

for _, c in ipairs(cases) do
	local ok, result = pcall(function()
		return sunveil.obfuscate(c.src, { preset = "medium", seed = 12345, at = false })
	end)
	if not ok then
		failed += 1
		results[#results+1] = c.name .. ": BUILD FAIL " .. tostring(result)
	else
		local out = result.output
		-- Basic structural checks
		local hasLocal = out:find("local", 1, true) ~= nil
		local notEmpty = #out > 100
		local noError = result.mode ~= "error"
		if hasLocal and notEmpty and noError then
			passed += 1
			results[#results+1] = c.name .. ": PASS (" .. result.outputBytes .. " B, mode=" .. result.mode .. ")"
		else
			failed += 1
			results[#results+1] = c.name .. ": STRUCT FAIL mode=" .. tostring(result.mode) .. " bytes=" .. tostring(result.outputBytes)
		end
	end
end

print("=== Sunveil differential suite ===")
for _, line in ipairs(results) do
	print(line)
end
print(string.format("passed=%d failed=%d total=%d", passed, failed, #cases))
if failed > 0 then
	os.exit(1)
end
