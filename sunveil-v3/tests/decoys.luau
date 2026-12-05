--!strict
-- Decoy import smoke test. Run with: luau tests/decoys.luau
local sunveil = require("../sunveil")

local result = sunveil.obfuscate('print("decoy smoke")', {
	preset = "medium",
	seed = 12345,
	layers = 0,
	decoys = 4,
	at = false,
	post = false,
	minify = false,
})
assert(result.mode ~= "error", result.warning or "obfuscation failed")
assert(result.decoyCount == 4, "expected four injected decoy constants")

local zero = sunveil.obfuscate('print("no decoys")', {
	preset = "medium",
	seed = 12345,
	layers = 0,
	decoys = 0,
	at = false,
	post = false,
	minify = false,
})
assert(zero.mode ~= "error", zero.warning or "obfuscation failed")
assert(zero.decoyCount == 0, "explicit zero should disable preset decoys")

local invalid = sunveil.obfuscate('print("invalid")', {
	preset = "medium",
	decoys = 33,
})
assert(invalid.mode == "error", "decoys above 32 must be rejected")

print("Sunveil decoy smoke tests passed")
