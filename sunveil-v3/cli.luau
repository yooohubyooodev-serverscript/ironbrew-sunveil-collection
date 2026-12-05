--!strict
-- Sunveil v3.8 CLI. Run with Lune (https://lune-org.github.io/docs):
--
--   lune run cli.luau -- input.lua -o out.lua --preset heavy --seed 42
--
-- Without -o the result goes to stdout. --verify compile-checks the output.

local sunveil = require("./sunveil")
local fs = require("@lune/fs")
local stdio = require("@lune/stdio")
local process = require("@lune/process")

local function usage()
	print([=[
Sunveil v3.8 — Lua/Luau obfuscator (Luau port)

Usage:
  lune run cli.luau -- <input.lua> [options]

Options:
  -o, --output <file>   write result to file (default: stdout; "-" also stdout)
  -p, --preset <name>   light | medium | heavy | maximum | insane | fortress (default: fortress)
  -s, --seed <value>    deterministic seed (number or text)
  -l, --layers <n>      nested VM layers, 0-10 (overrides preset; output capped at 200 KiB)
  -j, --junk <n>        junk instructions per proto (overrides preset)
      --minify <on|off> one-line output (default: on)
      --watermark <t>   embed a watermark string into _G.__SV_WM__
      --at <on|off>     anti-tamper prelude (default: on)
      --post <on|off>   token-aware post passes (default: on)
      --unwrap <on|off> unwrap loadstring([[...]])() wrappers (default: on)
      --verify          compile-check the output before writing
      --report <file>   write a JSON report
  -h, --help            this message

Examples:
  lune run cli.luau -- script.lua -o script.obf.lua
  lune run cli.luau -- script.lua -o - --preset insane --seed helloworld
  lune run cli.luau -- script.lua -o out.lua --layers 10 --junk 48 --verify]=])
end

local function fail(msg)
	stdio.ewrite("error: " .. msg .. "\n")
	stdio.ewrite("run with --help for usage\n")
	process.exit(1)
end

local function parseOnOff(value, option)
	if value == "on" then return true end
	if value == "off" then return false end
	fail(option .. " must be 'on' or 'off'")
end

local function parseArgs(args)
	local opts = {
		input = nil,
		output = nil,
		preset = nil,
		seed = nil,
		layers = nil,
		junk = nil,
		decoys = nil,
		minify = nil,
		watermark = nil,
		at = nil,
		post = nil,
		unwrap = nil,
		verify = false,
		report = nil,
		help = false,
	}
	local i = 1
	while i <= #args do
		local a = args[i]
		if a == "-h" or a == "--help" then
			opts.help = true
		elseif a == "-o" or a == "--output" then
			i += 1
			opts.output = args[i] or fail("--output needs a value")
		elseif a == "-p" or a == "--preset" then
			i += 1
			opts.preset = args[i] or fail("--preset needs a value")
		elseif a == "-s" or a == "--seed" then
			i += 1
			opts.seed = args[i] or fail("--seed needs a value")
		elseif a == "-l" or a == "--layers" then
			i += 1
			local n = tonumber(args[i] or "")
			if not n or n ~= n or n == math.huge or n == -math.huge then
				fail("--layers needs a finite number")
			end
			if n < 0 or n > 10 then fail("--layers must be between 0 and 10") end
			opts.layers = math.floor(n)
		elseif a == "-j" or a == "--junk" then
			i += 1
			local n = tonumber(args[i] or "")
			if not n or n ~= n or n == math.huge or n == -math.huge then
				fail("--junk needs a finite number")
			end
			if n < 0 or n > 128 then fail("--junk must be between 0 and 128") end
			opts.junk = math.floor(n)
		elseif a == "--decoys" then
			i += 1
			local n = tonumber(args[i] or "")
			if not n or n ~= n or n == math.huge or n == -math.huge then
				fail("--decoys needs a finite number")
			end
			if n < 0 or n > 32 then fail("--decoys must be between 0 and 32") end
			opts.decoys = math.floor(n)
		elseif a == "--minify" then
			i += 1
			opts.minify = parseOnOff(args[i], "--minify")
		elseif a == "--watermark" then
			i += 1
			opts.watermark = args[i] or ""
		elseif a == "--at" then
			i += 1
			opts.at = parseOnOff(args[i], "--at")
		elseif a == "--post" then
			i += 1
			opts.post = parseOnOff(args[i], "--post")
		elseif a == "--unwrap" then
			i += 1
			opts.unwrap = parseOnOff(args[i], "--unwrap")
		elseif a == "--verify" then
			opts.verify = true
		elseif a == "--report" then
			i += 1
			opts.report = args[i] or fail("--report needs a value")
		elseif a:sub(1, 1) == "-" and #a > 1 then
			fail("unknown option " .. a)
		elseif opts.input == nil then
			opts.input = a
		else
			fail("unexpected extra argument " .. a)
		end
		i += 1
	end
	return opts
end

local function fmtBytes(n)
	if n < 1024 then
		return n .. " B"
	end
	if n < 1024 * 1024 then
		return string.format("%.1f KB", n / 1024)
	end
	return string.format("%.1f MB", n / 1048576)
end

local function jsonEscape(s)
	return s:gsub("[\\\"%z\1-\31]", function(c)
		if c == "\\" then return "\\\\" end
		if c == '"' then return "\\\"" end
		if c == "\b" then return "\\b" end
		if c == "\f" then return "\\f" end
		if c == "\n" then return "\\n" end
		if c == "\r" then return "\\r" end
		if c == "\t" then return "\\t" end
		return string.format("\\u%04x", string.byte(c))
	end)
end

local args = process.args
-- drop a leading "--" that lune keeps in process.args
local clean = {}
for i, a in ipairs(args) do
	if i == 1 and a == "--" then
		continue
	end
	clean[#clean + 1] = a
end

local opts = parseArgs(clean)
if opts.help then
	usage()
	return
end
if not opts.input then
	usage()
	process.exit(1)
end
if opts.preset and not sunveil.PRESETS[opts.preset] then
	fail("unknown preset '" .. opts.preset .. "'")
end
if opts.output and opts.report and opts.output ~= "-" and opts.output == opts.report then
	fail("--output and --report must use different paths")
end

if not fs.isFile(opts.input) then
	fail("input file not found: " .. opts.input)
end
local src = fs.readFile(opts.input)

local obfOpts = {}
if opts.preset then
	obfOpts.preset = opts.preset
end
if opts.seed ~= nil then
	obfOpts.seed = opts.seed
end
if opts.layers then
	obfOpts.layers = opts.layers
end
if opts.junk then
	obfOpts.junk = opts.junk
end
if opts.minify ~= nil then
	obfOpts.minify = opts.minify
end
if opts.watermark then
	obfOpts.watermark = opts.watermark
end
if opts.at ~= nil then
	obfOpts.at = opts.at
end
if opts.post ~= nil then
	obfOpts.post = opts.post
end
if opts.unwrap ~= nil then
	obfOpts.unwrap = opts.unwrap
end

local t0 = os.clock()
local result = sunveil.obfuscate(src, obfOpts)
local elapsed = os.clock() - t0

if result.mode == "error" then
	stdio.ewrite("obfuscation failed: " .. tostring(result.warning) .. "\n")
	process.exit(1)
end

if opts.verify then
	local chunk, compileErr = loadstring(result.output)
	if not chunk then
		stdio.ewrite("verify: output failed to compile: " .. tostring(compileErr) .. "\n")
		process.exit(1)
	end
end

if opts.output and opts.output ~= "-" then
	fs.writeFile(opts.output, result.output)
else
	stdio.write(result.output)
	end

local toStderr = opts.output and opts.output ~= "-"
local report = string.format(
	"[%s] %s -> %s | mode=%s seed=%d protos=%d states=%d junk=%d decoys=%d chunks=%d at=%d layers=%d%s | %.2fs%s",
	os.date("%Y-%m-%d %H:%M:%S"),
	fmtBytes(result.originalBytes),
	fmtBytes(result.outputBytes),
	result.mode,
	result.seed,
	result.protoCount,
	result.stateCount,
	result.junkCount,
	result.decoyCount or 0,
	result.chunkCount,
	result.atChecks,
	result.layers,
	opts.verify and " verified" or "",
	elapsed,
	result.warning and (" | warning: " .. result.warning) or ""
)
if toStderr then
	stdio.ewrite(report .. "\n")
else
	stdio.ewrite(report .. "\n")
end

if opts.report then
	local json = string.format(
		[[{
  "input_bytes": %d,
  "output_bytes": %d,
  "mode": "%s",
  "seed": %d,
  "protos": %d,
  "states": %d,
  "junk": %d,
  "decoys": %d,
  "chunks": %d,
  "at_checks": %d,
  "layers": %d,
  "seconds": %.3f,
  "verified": %s,
  "warning": %s
}]],
		result.originalBytes,
		result.outputBytes,
		jsonEscape(result.mode),
		result.seed,
		result.protoCount,
		result.stateCount,
		result.junkCount,
		result.decoyCount or 0,
		result.chunkCount,
		result.atChecks,
		result.layers,
		elapsed,
		tostring(opts.verify),
		result.warning and ('"' .. jsonEscape(result.warning) .. '"') or "null"
	)
	fs.writeFile(opts.report, json)
end
