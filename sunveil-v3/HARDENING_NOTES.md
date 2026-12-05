# Sunveil v1.1 hardening notes

- Fixed random identifier generation in the postprocessor and VM emitter: each generated character now uses one RNG draw and always appends exactly one character.
- Added the `fortress` preset (5 VM layers, junk budget 36). This can produce very large output and significantly increase compile/runtime cost; test on representative scripts before production use.
- Bounded user-provided layer and junk settings to supported ranges.
- Obfuscation failures now fail closed: generated output no longer appends the original unobfuscated source to an error comment. Inspect the returned `warning` field or CLI diagnostics instead.
- Bumped version to 3.1.0.

Validation note: this environment does not have Luau or Lune installed, so runtime equivalence tests and bundle regeneration could not be executed here. The bundle was updated using the repository's build script structure; verify with `lune run build_bundle.luau` and `luau tests/run.luau` in a Luau-capable environment.


## v3.2 Fortress pass

- Fortress junk budget increased from 36 to 48 instructions per prototype.
- Token-aware arithmetic rewriting now handles integer literals up to 65,535 using equivalent bounded arithmetic forms.
- Opaque/dead-code prologue is larger (8 dead locals and 4 predicates).
- These are obfuscation-cost increases, not cryptographic protection; generated output must still be tested in the target Luau runtime.


## v3.3 post-processing correctness fix

Identifier rewriting now avoids property/method names and named table keys. These tokens can look like internal local names or globals but are data-schema names, and changing them can break VM runtime tables. The fix is mirrored in `dist/sunveil.luau`. Runtime regression testing still requires Luau/Lune.


## v3.5 robustness pass

- Rejects unknown presets rather than silently choosing a different strength level.
- Validates source and options types at the library boundary.
- Rejects non-finite numeric options and non-boolean flags.
- CLI validates booleans and supported layer/junk ranges, exposes compile diagnostics, and prevents report/output path collision.
- JSON report escaping handles all ASCII control characters.
- Corrected original input byte accounting when wrapper-unwrapping is enabled.
- Added regression checks for invalid preset, source type, and option type.

Runtime tests were not run in the build environment; see the testing section in README.
