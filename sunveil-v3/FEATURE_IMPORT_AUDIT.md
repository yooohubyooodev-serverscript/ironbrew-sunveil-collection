# upstream archive → Sunveil feature import audit (v3.9)

Source basis: `upstream-1.4.1-hardened-v2 (2).zip`, especially `docs/FEATURE_MATRIX.md`, `docs/SECURITY_ARCHITECTURE.md`, `src/bcvalidate.lua`, `src/config.lua`, `src/cff.lua`, `src/vmemit.lua`, and `src/vault.lua`.

## Added in Sunveil v3.9

- **Sunveil-native bytecode verifier**, adapted from the validation discipline in upstream archive's `bcvalidate.lua`. It validates five-word instruction framing, integer words, known live opcodes, jump targets, constant-pool references, closure prototype references, boxed-register indices, upvalue descriptor shape, and main-prototype index.
- The verifier runs after compilation and on each nested VM layer before emission.
- Existing v3.8 decoy-string feature and preset budgets are retained.

## Already present in Sunveil

- Bytecode-level control-flow flattening, shuffled blocks, junk instructions, and validation of flattened targets (`src/flattener.luau`).
- Randomized opcode IDs and decoy handler slots (`src/compiler.luau`).
- Rolling instruction encoding and encrypted/chunked constants (`src/vmemitter.luau`).
- Environment/anti-tamper checks (`src/antitamper.luau`).
- Output cap of 200 KiB and bounded VM layers/junk budgets.

## Deliberately not copied wholesale

upstream archive uses a distinct parser/AST, prototype layout, serializer, crypto implementation, and runtime. Its CFF, Tier-1/Tier-3 micro-VMs, staged key hierarchy, vault, wide ISA, and environment probe bank are not drop-in modules. Porting those requires a separate architecture project and semantic tests. Copying those files directly would not constitute a compatible integration.

## Verification status

Packaging and source-level wiring were checked. The environment does not have Lune/Luau installed, so runtime tests could not be executed. Treat this release as requiring regression testing before production use. The validator is intended to fail closed on malformed compiler output; if a valid program hits a check, report the source and diagnostic so the invariant can be corrected rather than bypassed.
