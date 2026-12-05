# Sunveil v1.9 hardening notes

## Source-derived improvement

upstream archive's validator architecture motivated a validation stage specific to Sunveil's five-word register bytecode. It runs immediately after compile and before VM emission, including for nested layers. This catches malformed instruction layouts and out-of-range references earlier, producing a compile error instead of a confusing generated-runtime failure.

## Limits

This is correctness hardening, not a claim of resistance to deobfuscation or superiority to any commercial obfuscator. Runtime behavior must be regression-tested under the target Luau runtime. Lune/Luau was unavailable during packaging.
