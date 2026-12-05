local parser = require("../src/parser")
local cases = {
	{ src = 'print("hello world")', len = 1 },
	{ src = 'local function fib(n)\n  if n < 2 then return n end\n  return fib(n-1) + fib(n-2)\nend\nprint(fib(10))', len = 2 },
	{ src = 'local t = {a=1, [2]="x", "list"}', len = 1 },
	{ src = 'for k, v in pairs(t) do print(k, v) end', len = 1 },
	{ src = 'x = y and z or w', len = 1 },
	{ src = 'local b = if a > 3 then "big" else "small"', len = 1 },
	{ src = 'type Foo = { x: number }\nlocal a: Foo = { x = 1 }\nprint(a.x)', len = 3 },
	{ src = 'local s = `hello`', len = 1 },
	{ src = 'if x ~= nil then print("a", [[long\nstring]]) end', len = 1 },
	{ src = 'local a, b = 1, 2\na, b = b, a', len = 2 },
	{ src = 'local x = 0x10 + 0b101 + 1e2 + 3.5', len = 1 },
	{ src = 'f"str"\ng{1,2}', len = 2 },
	{ src = 'local n = -5 // 2\nn += 3\nx ..= "s"', len = 3 },
	{ src = 'local v = a.b.c[1]:m(1, 2):n()', len = 1 },
	{ src = 'repeat x += 1 until x > 3', len = 1 },
	{ src = 'local function g(...) return select("#", ...) end', len = 1 },
	{ src = 'local t = setmetatable({}, {__index=function(_, k) return k end})', len = 1 },
	{ src = 'while true do if x then break end end', len = 1 },
	{ src = 'local a = 1 :: number', len = 1 },
	{ src = 'do local x = 1 end', len = 1 },
}
local pass, fail = 0, 0
for i, c in ipairs(cases) do
	local ok, ast = pcall(parser.parse, c.src)
	if not ok then
		print("FAIL", i, "parse error:", tostring(ast):match("%:%d+%: (.*)") or tostring(ast))
		fail += 1
	elseif #ast.body ~= c.len then
		print("FAIL", i, "stmt count", #ast.body, "~=", c.len)
		fail += 1
	else
		pass += 1
	end
end
print("parse:", pass, "passed,", fail, "failed")
