-- Sunveil v1 staged-key / integrity-manifest smoke checks.
-- Run with: lune run tests/key_schedule.luau
-- These are source-level API checks; the full semantic suite remains tests/run.luau.
local fs = require("@lune/fs")
local emitter = fs.readFile("src/vmemitter.luau")
assert(emitter:find("codeSeed", 1, true), "missing code stage key")
assert(emitter:find("stringSeed", 1, true), "missing string-vault stage key")
assert(emitter:find("integritySeed", 1, true), "missing integrity stage key")
assert(emitter:find("local meta={p[1],p[2],p[3],p[4],p[5]}", 1, true), "runtime metadata verification missing")
assert(emitter:find("_seedS", 1, true), "runtime string key missing")
assert(emitter:find("_seedC", 1, true), "runtime code key missing")
assert(emitter:find("_seedI", 1, true), "runtime integrity key missing")
assert(emitter:find("local _micro=", 1, true), "startup integrity micro-VM missing")
assert(emitter:find("microIds", 1, true), "per-build micro-op assignment missing")
print("staged-key source checks passed; run tests/run.luau for semantic regression")
