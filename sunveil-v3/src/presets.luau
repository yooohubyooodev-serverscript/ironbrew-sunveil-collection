--!strict
-- Strength presets. layers are nested VM re-obfuscation rounds. The runtime
-- pipeline also enforces a hard output-size budget, so the requested count is
-- an upper bound rather than a guarantee for every source program.

local M = {}

M.PRESETS = {
	light = { mode = "ast", layers = 0, junk = 0, decoys = 0 },
	medium = { mode = "vm", layers = 0, junk = 8, decoys = 4 },
	heavy = { mode = "vm", layers = 1, junk = 20, decoys = 12 },
	maximum = { mode = "vm", layers = 3, junk = 24, decoys = 14 },
	insane = { mode = "vm", layers = 5, junk = 36, decoys = 18 },
	fortress = { mode = "vm", layers = 2, junk = 32, decoys = 16 },
	titan = { mode = "vm", layers = 3, junk = 48, decoys = 20 },
}

M.DEFAULT = "fortress"

M.LABELS = {
	light = "Light (AST)",
	medium = "Medium (VM + J8 + D4)",
	heavy = "Heavy (VM + J12 + D8 + L1)",
	maximum = "Maximum (VM + J16 + D10 + L3)",
	insane = "Insane (VM + J28 + D14 + L5)",
	fortress = "Fortress (VM + J32 + D16 + L2; compressed)",
	titan = "Titan (VM + J48 + D20 + L3; compressed)",
}

return M
