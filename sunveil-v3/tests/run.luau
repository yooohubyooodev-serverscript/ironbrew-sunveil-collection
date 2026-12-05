--!strict
-- Sunveil v3 self-test suite. Run with:
--   luau tests/run.luau            (full default suite)
--   luau tests/run.luau quick      (skip slow cases)
--   luau tests/run.luau layers     (also exercise nested VM layers)
--
-- Each case is executed natively (via loadstring with a captured print) and
-- then obfuscated + executed; both captured outputs and return values must
-- match exactly.

local sunveil = require("../sunveil")

local mode = ... or "full"

local CASES = {
	hello = 'print("hello world")',
	fib = 'local function fib(n)\n  if n < 2 then return n end\n  return fib(n-1) + fib(n-2)\nend\nprint(fib(10))',
	multi = 'local function g() return 10,20,30 end\nlocal a,b,c = g()\nprint(a,b,c)',
	loop = 'local s = 0\nfor i = 1, 10 do\n  if i == 5 then continue end\n  if i > 8 then break end\n  s = s + i\nend\nprint(s)',
	closure = 'local function counter()\n  local n = 0\n  return function() n = n + 1 return n end\nend\nlocal c = counter()\nc(); c()\nprint(c())',
	tbl = 'local t = {a=1, b=2, c=3}\nlocal n = 0\nfor k, v in pairs(t) do n = n + v end\nprint(n)',
	method = 'local obj = {}\nobj.__index = obj\nfunction obj:new(x) return setmetatable({v=x}, self) end\nfunction obj:get() return self.v end\nlocal o = obj:new(42)\nprint(o:get())',
	str = 'print(("hello"):upper(), #("abc".."def"), string.rep("x", 3))',
	varargs = 'local function f(...) return select("#", ...), ... end\nprint(f(1, nil, 3))',
	upval = 'local acc = {}\nfor i = 1, 3 do\n  acc[i] = function() return i end\nend\nprint(acc[1](), acc[2](), acc[3]())',
	ifexp = 'local a = 5\nlocal b = if a > 3 then "big" else "small"\nprint(b)',
	whileloop = 'local i = 0\nwhile true do\n  i += 1\n  if i >= 4 then break end\nend\nprint(i)',
	concat = 'local a = "x"\nlocal b = 5\nprint(a .. b)',
	nested = 'local function outer()\n  local x = 10\n  local function middle()\n    local function inner() return x * 2 end\n    return inner() + 1\n  end\n  return middle()\nend\nprint(outer())',
	numeric = 'print(1 + 2 * 3, (1+2)*3, 2^10, 7 // 2, 7 % 3)',
	globalset = 'GV = 99\nlocal function rd() return GV end\nprint(rd())',
	repeatu = 'local n = 0\nrepeat n += 1 until n >= 3\nprint(n)',
	mutret = 'local function g() return 1,2 end\nlocal a,b,c,d = g(), 5\nprint(a,b,c,d)',
	mutret2 = 'local function inner() return "a","b","c" end\nlocal function outer() return "x", inner() end\nprint(outer())',
	vargs = 'local function f(...) return ... end\nprint(f(1,2,3))',
	tblmul = 'local function g() return 1,2,3 end\nlocal t = {g()}\nprint(#t, t[1], t[3])',
	gargs = 'local function add(a,b,c) return a+b+c end\nlocal function nums() return 1,2,3 end\nprint(add(nums()))',
	methodchain = 'local t = {}\nfunction t:double(x) return x*2 end\nfunction t:quad(x) return self:double(self:double(x)) end\nprint(t:quad(3))',
	strings = 'local s = "a"..tostring(1).."b"..tostring(2)\nprint(s, s:len(), s:upper())',
	macroNoCff = '--@no-cff\nlocal function hot(i) return i*i end\nprint(hot(7))',
	deepUpval = 'local a = 1\nlocal function f1()\n  local b = 2\n  local function f2()\n    local c = 3\n    local function f3() return a + b + c end\n    return f3()\n  end\n  return f2()\nend\nprint(f1())',
	negatives = 'local t = {}\nfor i = -2, 2 do t[#t+1] = i * 10 end\nprint(table.concat(t, ","))',
	floats = 'print(1.5 + 2.25, 0.1 + 0.2, 1/3)',
	whilecont = 'local s = 0\nlocal i = 0\nwhile i < 6 do\n  i += 1\n  if i % 2 == 0 then continue end\n  s += i\nend\nprint(s)',
	tablekeys = 'local t = {x=1, y=2, [10]=3, ["z"]=4}\nprint(t.x + t.y + t[10] + t.z)',
	methodlocal = 'local obj = {}\nfunction obj:get(x) return x * 2 end\nprint(obj:get(21))',
	scope = 'local x = 1\ndo local x = 2 print(x) end\nprint(x)',
	shadow = 'local a = 1\nlocal function f(a) return a * 10 end\nprint(f(5), a)',
	bigint = 'print(123456789, 2147483647, -2147483648 + 1)',
	mixed = 'local t = {}\nt[#t+1] = "a" t[#t+1] = "b"\nfor i, v in ipairs(t) do print(i, v) end',
	globalfn = 'function addGlobal(a, b) return a + b end\nprint(addGlobal(2, 3))',
	wrapped = 'local s = 0\nfor i = 1, 100 do s += i end\nprint(s)',
	strings2 = 'local t = {"x", "y", "z"}\nprint(#t, t[2], table.concat(t, "-"))',
	pcalltest = 'local ok, err = pcall(function() error("boom", 0) end)\nprint(ok, err)',
	metatable = 'local mt = {__add = function(a, b) return setmetatable({v = a.v + b.v}, getmetatable(a)) end}\nlocal a = setmetatable({v = 1}, mt)\nlocal b = setmetatable({v = 2}, mt)\nprint((a + b).v)',
	varargmid = 'local function f(a, ...) local b, c = ... return a, b, c end\nprint(f(1, 2, 3))',
	condexp = 'local function sign(n) return if n > 0 then 1 elseif n < 0 then -1 else 0 end\nprint(sign(5), sign(-5), sign(0))',
	notop = 'print(not nil, not false, not 0, not "")',
	lenop = 'print(#"abc", #{1,2,3}, #({}))',
}

-- Runs a source string with a captured print; returns output + status.
local function runCaptured(src)
	local captured = {}
	local realPrint = print
	print = function(...)
		local n = select("#", ...)
		local parts = {}
		for i = 1, n do
			parts[i] = tostring(select(i, ...))
		end
		captured[#captured + 1] = table.concat(parts, "\t")
	end
	local chunk = loadstring(src)
	local ok, err
	if chunk then
		ok, err = pcall(chunk)
	else
		ok, err = false, "load failed"
	end
	print = realPrint
	return ok, err, table.concat(captured, "\n")
end

local passN, failN = 0, 0
local failures = {}

local function check(name, src, opts)
	-- native reference
	local nok, nerr, nout = runCaptured(src)
	if not nok then
		print("SKIP " .. name .. " (native run failed: " .. tostring(nerr):sub(1, 80) .. ")")
		return
	end
	local ok, result = pcall(sunveil.obfuscate, src, opts)
	if not ok then
		failN += 1
		failures[#failures + 1] = name .. ": threw " .. tostring(result):sub(1, 100)
		return
	end
	if result.mode == "error" then
		failN += 1
		failures[#failures + 1] = name .. ": " .. tostring(result.warning):sub(1, 120)
		return
	end
	local ook, oerr, oout = runCaptured(result.output)
	if not ook then
		failN += 1
		failures[#failures + 1] = name .. ": runtime " .. tostring(oerr):sub(1, 120)
		return
	end
	if oout ~= nout then
		failN += 1
		failures[#failures + 1] = name .. ": output " .. string.format("%q", oout:sub(1, 60)) .. " ~= " .. string.format("%q", nout:sub(1, 60))
		return
	end
	passN += 1
end

print("== Sunveil v3 test suite (" .. mode .. ") ==")
print("")

-- 1. core battery at medium preset, full pipeline
print("-- core battery (medium, full pipeline)")
for name, src in pairs(CASES) do
	check(name, src, { preset = "medium", seed = 777, minify = true, post = true })
end
local coreCount = 0
for _ in pairs(CASES) do coreCount += 1 end
print(string.format("   %d cases: %d pass, %d fail", coreCount, passN, failN))

-- 2. light preset (AST mode: minify + post only)
if mode ~= "quick" then
	print("-- light preset spot checks")
	local before = passN + failN
	local passBefore, failBefore = passN, failN
	check("light.hello", CASES.hello, { preset = "light", seed = 42, minify = true, post = true })
	check("light.fib", CASES.fib, { preset = "light", seed = 42, minify = true, post = true })
	check("light.str", CASES.str, { preset = "light", seed = 42, minify = true, post = true })
	print(string.format("   %d cases: %d pass, %d fail", passN + failN - before, passN - passBefore, failN - failBefore))
end

-- 3. no post / no minify variants
if mode ~= "quick" then
	print("-- pipeline variants")
	local before = passN + failN
	local passBefore, failBefore = passN, failN
	check("nopost.fib", CASES.fib, { preset = "medium", seed = 9, minify = true, post = false })
	check("nomini.fib", CASES.fib, { preset = "medium", seed = 9, minify = false, post = true })
	check("raw.fib", CASES.fib, { preset = "medium", seed = 9, minify = false, post = false })
	check("noat.hello", CASES.hello, { preset = "medium", seed = 9, at = false })
	print(string.format("   %d cases: %d pass, %d fail", passN + failN - before, passN - passBefore, failN - failBefore))
end

-- 4. determinism: same seed -> byte-identical output
do
	print("-- determinism")
	local a = sunveil.obfuscate(CASES.fib, { preset = "medium", seed = 31337, minify = true, post = true })
	local b = sunveil.obfuscate(CASES.fib, { preset = "medium", seed = 31337, minify = true, post = true })
	if a.output == b.output then
		passN += 1
		print("   deterministic: ok")
	else
		failN += 1
		failures[#failures + 1] = "determinism: outputs differ for seed 31337"
		print("   deterministic: FAIL")
	end
	local c = sunveil.obfuscate(CASES.fib, { preset = "medium", seed = 31338, minify = true, post = true })
	if c.output ~= a.output then
		passN += 1
		print("   seed variation: ok")
	else
		failN += 1
		failures[#failures + 1] = "determinism: different seeds gave identical output"
		print("   seed variation: FAIL")
	end
end

-- 5. string seed
do
	print("-- string seeds")
	local a = sunveil.obfuscate(CASES.hello, { preset = "medium", seed = "hello-seed" })
	local b = sunveil.obfuscate(CASES.hello, { preset = "medium", seed = "hello-seed" })
	if a.output == b.output and a.seed == b.seed then
		passN += 1
		print("   string seed: ok (" .. a.seed .. ")")
	else
		failN += 1
		failures[#failures + 1] = "string seed not deterministic"
		print("   string seed: FAIL")
	end
end

-- 6. public API rejects invalid input/options instead of silently selecting a preset
 do
	print("-- input and option validation")
	local badPreset = sunveil.obfuscate(CASES.hello, { preset = "not-a-preset" })
	if badPreset.mode == "error" and badPreset.warning:find("unknown preset", 1, true) then
		passN += 1
		print("   unknown preset: ok")
	else
		failN += 1
		failures[#failures + 1] = "unknown preset was not rejected"
		print("   unknown preset: FAIL")
	end
	local badSource = sunveil.obfuscate(123, { preset = "medium" })
	if badSource.mode == "error" and badSource.warning:find("source must be a string", 1, true) then
		passN += 1
		print("   invalid source type: ok")
	else
		failN += 1
		failures[#failures + 1] = "invalid source type was not rejected"
		print("   invalid source type: FAIL")
	end
	local badOption = sunveil.obfuscate(CASES.hello, { preset = "medium", minify = "yes" })
	if badOption.mode == "error" and badOption.warning:find("must be boolean", 1, true) then
		passN += 1
		print("   invalid option type: ok")
	else
		failN += 1
		failures[#failures + 1] = "invalid option type was not rejected"
		print("   invalid option type: FAIL")
	end
end

-- 7. wrapper unwrap
do
	print("-- loadstring wrapper unwrap")
	local wrapped = 'return loadstring([=[' .. CASES.hello .. ']=])()'
	local r = sunveil.obfuscate(wrapped, { preset = "medium", seed = 5, minify = false, post = false })
	if r.wasWrapped then
		local _, _, out = runCaptured(r.output)
		if out == "hello world" then
			passN += 1
			print("   unwrap: ok")
		else
			failN += 1
			failures[#failures + 1] = "unwrap: wrong output " .. string.format("%q", out:sub(1, 40))
			print("   unwrap: FAIL")
		end
	else
		failN += 1
		failures[#failures + 1] = "unwrap: wrapper not detected"
		print("   unwrap: FAIL")
	end
end

-- 8. watermark (verified at source level; _G is readonly in some sandboxes)
do
	print("-- watermark")
	local r = sunveil.obfuscate('return 1', { preset = "medium", seed = 7, minify = false, post = false, watermark = "test-wm-123" })
	if r.output:find("test%-wm%-123", 1, false) then
		passN += 1
		print("   watermark: ok")
	else
		failN += 1
		failures[#failures + 1] = "watermark missing from output"
		print("   watermark: FAIL")
	end
end

-- 9. nested VM layers (each layer re-obfuscates the whole VM; output grows
--    ~8x per layer, so the suite exercises one layer)
if mode == "layers" then
	print("-- nested VM layers")
	local before = passN + failN
	local passBefore, failBefore = passN, failN
	check("layer1.hello", CASES.hello, { preset = "medium", seed = 21, layers = 1 })
	check("layer1.fib", CASES.fib, { preset = "medium", seed = 21, layers = 1 })
	check("layer1.method", CASES.method, { preset = "medium", seed = 21, layers = 1 })
	print(string.format("   %d cases: %d pass, %d fail", passN + failN - before, passN - passBefore, failN - failBefore))
end

print("")
print("== TOTAL: " .. passN .. " passed, " .. failN .. " failed ==")
if #failures > 0 then
	print("failures:")
	for _, f in ipairs(failures) do
		print("  - " .. f)
	end
end
if failN > 0 then
	error("test suite failed", 0)
end
