# Sunveil v1.0 — tiered VM hardening

## Adapted from upstream archive concepts

- **Domain-separated stage keys:** code-word encryption, string-vault encryption, and integrity manifests derive distinct deterministic keys from the build seed plus layer/domain identifiers. This reduces accidental key reuse; it is not a claim of cryptographic secrecy because generated artifacts necessarily contain the runtime material needed to execute.
- **Stronger vault binding:** string chunks now use the string-specific stage key rather than sharing the code stream's seed.
- **Metadata-bound integrity manifest:** per-prototype checksums cover encrypted instruction words and the runtime frame/control metadata (`numParams`, vararg flag, `maxSlot`, entry, exit). The emitted runtime recomputes the same manifest before execution.
- **Startup integrity micro-VM:** a tiny build-randomized dispatcher runs the manifest checks, validates constant-chunk metadata and chunk-map references, and checks expected prototype/chunk counts before user code executes.
- **Existing CFF/VM retained:** Sunveil's native bytecode flattener still shuffles blocks and validates remapped targets. The incompatible upstream archive AST CFF was not copied verbatim.

## Not a full port

upstream archive's complete Tier-1 and Tier-3 micro-VMs, its cryptographic vault implementation, and its staged-key module are tied to its own compiler, serialized prototype schema, and runtime harness. They are **not** drop-in modules for Sunveil. This release adapts the key-separation and integrity-manifest concepts in Sunveil's existing VM. It does not claim to reproduce upstream archive's full tier architecture or to outperform Luraph.

## Validation status

Static source checks are included in `tests/key_schedule.luau`. The full runtime semantic suite should be run with `lune run tests/run.luau` and the new source checks with `lune run tests/key_schedule.luau`. No runtime pass is claimed when Lune/Luau is unavailable.
