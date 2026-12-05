# Sunveil v10 robustness pass

This update focuses on predictable failures and configuration safety rather than claiming deobfuscation is impossible.

## Changes

- Unknown preset names now produce a structured error instead of silently selecting another preset.
- The public API validates source type, options type, finite layer/junk values, boolean switches, watermark type, and finite numeric seeds.
- Original input byte counts are recorded before optional wrapper unwrapping.
- CLI accepts only `on` or `off` for boolean switches, rejects non-finite numbers, constrains layers to 0–10 and junk to 0–128, validates preset names, and rejects report/output path collisions.
- `--verify` prints the compiler diagnostic on failure and does not write output after a failed verification.
- JSON report strings escape ASCII control characters.
- Added API regression cases for unknown presets, invalid source types, and invalid option types.
- Regenerated `dist/sunveil.luau` from the source module order.

## Validation status

The ZIP archive and static integration checks were verified. Luau/Lune is not installed in this environment, so the runtime regression suite could not be executed here. No software can be honestly guaranteed bug-free without tests across supported runtime versions and representative inputs. Run `lune run tests/run.luau` and `lune run tests/run.luau layers` before production use.


## v3.6 CFF adaptation note

The AST CFF proposal supplied separately uses a `k`-tagged AST and cannot be inserted directly into this project's `type`-tagged parser/compiler pipeline. This release keeps the compatible bytecode-level CFF: basic blocks are shuffled, control-flow targets are remapped, and unreachable decoy instructions are inserted using two scratch registers above compiler-owned slots. The decoy palette has been expanded while preserving the configured junk-instruction budget. The keyed AST state-register scheme from the proposal is not claimed to be implemented here.

Runtime regression tests require a Luau/Lune executable; this environment did not have either executable available, so this change has not been runtime-tested here.
