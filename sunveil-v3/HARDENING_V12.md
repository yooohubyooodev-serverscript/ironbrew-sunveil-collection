# Sunveil v12 hardening notes

This update focuses on fail-fast validation of the transformed bytecode state table.

## Changes

- Added flattener input checks for malformed prototypes, non-five-word bytecode, and invalid junk budgets.
- Added post-transform validation for integer instruction words, recognized opcodes, valid fallthrough targets, and valid jump/conditional targets.
- Capped the flattener's direct junk budget at 128, matching the public pipeline's upper bound.
- Updated the project version to 3.7.0 and regenerated `dist/sunveil.luau` from the source modules.

## Verification status

The source bundle was regenerated with a local equivalent of the documented module concatenation process. Lune/Luau is not installed in this environment, so runtime semantic tests and a native bundle build could not be executed here. Run `lune run build_bundle.luau` and `lune run tests/run.luau` before using this build for production scripts.

## Security limits

Obfuscation increases analysis cost but cannot guarantee that code is impossible to reverse engineer or establish superiority over a commercial obfuscator without reproducible benchmarks and independent testing.
