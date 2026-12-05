# Fortress 10-layer request and output budget

Sunveil now defaults to the `fortress` preset and requests up to 10 nested VM layers. The build applies layers in a loop and accepts each candidate only if it remains within 200 KiB (204,800 bytes). If the next candidate would exceed the cap, that candidate is discarded and the previous valid output is retained with a warning. Final post-processing is also checked against the same cap.

This is a bounded best-effort policy: the actual layer count may be lower than 10 for a given source, because ten nested VMs and a 200 KiB ceiling can conflict. The size limit is enforced rather than silently truncating source. A 200 KiB ceiling does not make output impossible to reverse engineer, and this change has not been runtime-tested with Luau/Lune in this environment. Run `lune run tests/run.luau` and test representative Roblox scripts before production use.
