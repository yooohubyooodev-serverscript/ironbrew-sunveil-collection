# Sunveil anti-tamper integration

This build includes `src/antitamper.luau` (inline environment guard) and integrates its per-build environment/builtin integrity fragment into `src/antitamper.luau`'s generated prelude. The existing portable builtin checks were also repaired so a failed predicate raises the randomized build error instead of swallowing it inside `pcall`.

`build_bundle.luau` includes the new module in the dependency order, and `dist/sunveil.luau` has been regenerated to include it. Environment checks use the standard probe budget; the CPU-burn/punishment helper remains opt-in and is not emitted by default. The generated guard reports high-severity evidence to the existing fail path; medium/informational evidence is not independently fatal, reducing host-compatibility false positives.

Validation in this environment is static/archive-level. A Luau/Lune runtime was not available, so run the project's test suite and verify on the intended Roblox/Luau host before production use.
