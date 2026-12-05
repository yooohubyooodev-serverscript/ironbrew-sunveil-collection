# Sunveil v1.2 — Feature Matrix & Threat Model

## Implemented features (actual)

| Feature | Module | Notes |
|---------|--------|-------|
| Tokenizer / parser | `src/tokenizer.luau`, `src/parser.luau` | Lua/Luau subset used by Roblox scripts |
| Optimizer | `src/optimizer.luau` | Constant folding, dead-code cleanup |
| Register compiler | `src/compiler.luau` | Custom bytecode, upvalues, multret |
| Control-flow flatten | `src/flattener.luau` | Block shuffle + junk on scratch regs |
| VM emitter | `src/vmemitter.luau` | Rolling XOR, self-reencrypt, handler diversity |
| String vault | `src/vmemitter.luau` | Chunked XOR + salt/nonce + base64, wiped on read |
| Anti-tamper battery | `src/antitamper.luau` | ~265 soft checks, adaptive budget by source size |
| Protection obfuscation | `src/antitamper.luau` | Encrypted error tags, opaque names, shuffled buckets |
| Post-process | `src/postprocess.luau` | Rename, MBA numbers, opaque predicates, indirection |
| Compression | `src/compress.luau` | LZ-style payload compression |
| Presets | `src/presets.luau` | light / medium / heavy / maximum / insane / fortress |
| CLI | `cli.luau` | Seeded, reproducible builds |

## Compatibility

| Target | Status |
|--------|--------|
| Luau / Roblox executors | Primary target — soft AT checks, bit32, pcall-safe |
| Lua 5.2+ with bit32 | Supported for non-Roblox checks |
| Lua 5.1 (no bit32) | Partial — some AT paths fall back |
| Full Luau type system | Not enforced; type annotations are ignored if present |

## What the protection does

- Hides original source behind a custom register VM
- Encrypts string constants and re-encrypts instruction words at runtime
- Injects integrity checks on code tables, handler table, and key state
- Adds control-flow flattening and junk that does not touch real locals
- Encrypts anti-tamper error markers and randomizes AT structure per build

## What it does **not** prevent

- A determined analyst who fully emulates or instruments the VM
- Runtime dumping after constants are decoded
- Side-channel or debugger-assisted recovery on a fully controlled host
- Claims of being "impossible to deobfuscate" or "better than Luraph" without equivalent tests

## Remaining weaknesses (honest)

1. VM is still pure Lua/Luau — the interpreter itself is visible in the output
2. Nested layers multiply size and memory; currently capped
3. No native runtime component
4. Differential tests currently check build success and structure, not full runtime equality on every case
5. Full typed IR / separate Lua vs Luau frontends from the external roadmap are not implemented

## How to build

```bash
lune run cli.luau -- script.lua -o out.lua --preset fortress --seed 42
lune run tests/run_tests.luau
```
