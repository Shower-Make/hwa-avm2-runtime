# Migration and verification — 2026-12-30

## Checkout and builds

The Here_We_Are checkout consumes this project through the relative Haxe classpath ../hwa-avm2-runtime/src in desktop, Windows HL/C, Android HL/C, and test configurations. Keep the checkouts as siblings.

From Here_We_Are:

- Run haxe compile.hxml to build desktop HL bytecode.
- Run haxe compile_win_hlc.hxml to generate Windows HL/C code.
- Run haxe compile_android_hlc.hxml to generate Android HL/C code.
- Run call native\avm2_sljit\rebuild_win64_hdll.bat to build the runtime-owned SLJIT extension and synchronize it to the legacy root and bin/hl/jit paths.
- Run haxe testing/swf-avm2-flash-compare.hxml then hl bin/hl/jit/flash_compare.hl for the six-workload local Flash-compatible microbenchmark. Add --stats for extra counter output.

The native/avm2_sljit directory in Here_We_Are now contains only the compatibility rebuild wrapper. The runtime owns the SLJIT source and standalone builds. Here_We_Are keeps its game display contracts and concrete Heaps/local backends. The host C and mobile prebuilt dependency archives still contain their existing SLJIT object. Rebuilding those archives is separate from generating Haxe C code.

## Host capability model

A host can implement the optional display, resource, media, font, and video capabilities as needed. Runtime state and API behavior remain available without renderer or device services. Generic BitmapData retains CPU storage. A null audio or video implementation uses deterministic silent/empty behavior.

The host resource snapshot table serializes owner IDs and stable string identities. Device handles are not snapshot values. Restore validates the snapshot schema and owner references before side effects, restores VM state, then lets the host reconcile all bindings. This does not serialize the existing arbitrary dynamic hostState callback payload.

## Validation performed

The extracted project was tested from the sibling checkout on 2026-12-29.

- Haxe 4.3.7 and HashLink 1.16.0 Windows SLJIT build succeeded. The rebuilt plugin SHA-256 matched the copies in Here_We_Are/bin/hl/jit and Here_We_Are/.
- compile.hxml, compile_win_hlc.hxml, and compile_android_hlc.hxml succeeded. Windows HL/C and Android HL/C code generation both passed. The Windows C file also compiled after adding MSVC /bigobj to build_windows.bat, but the MSVC link did not pass. Linking with the supplied MinGW dependency archive produced duplicate HashLink symbols and unresolved MinGW runtime symbols. No extracted-test executable was produced and the existing HWA.exe was left untouched. Android native link and device smoke test remain unrun.
- Standalone whole-VM rollback passed 164 checks. JIT differential coverage and direct-runtime execution passed.
- Stability/security audit passed all 6054 assertions. The record escape and rollback audit passed all 156 checks, including its intentional null-trap parity case.
- Host Native API, Launch API, API expansion, and network tests passed across their applicable modes. Launch coverage included PCM, pixels, HTTP AMF, RTMP, and remote SharedObject.
- The host display checks passed 3450 assertions, visual rendering passed, timeline ordering passed, SWF loader passed 51 checks, and display effects passed.
- Heavy fighter rollback passed 1174 assertions with bit-identical off/mixed replay for two local character assets. Its fixture emitted 236 AVM2 diagnostics, so this result is not a zero-diagnostic claim.
- The full sho.swf real-fighter sweep failed its zero-script-error assertion on two null dereferences, getCtrler and isAlive. The same two errors were observed before extraction, so this remains existing game SWF behavior and is not hidden by the cutover.
- Six local Flash Player and runtime microbenchmarks matched checksums across Flash 23.0.0.207, Flash 35.0.0.204, tape, typed JIT, and AVM2 JIT. The measured AVM2 mixed/full JIT was 1.07–1.82x the Flash-player time on five object and dispatch workloads, and about 160x on the small literal loop. Raw captures and timing methodology are in docs/evidence/flash-compare-20261229. These are microbenchmarks and do not establish whole-game frame-rate improvement.
- The archived JIT review retest passed. The compiled-coverage comparison reports 1393 of 2959 bodies and 62965 of 84035 AVM2 operations in typed or mixed JIT paths, with 2377 operations in native regions. Its loop and churn workload checksums matched across modes.
- testing/avm2_launch_api_test.py passed off/on/mixed. testing/avm2_api_expansion_test.py passed.

## Remaining work

- Rebuild and link the host's static Windows and Android dependency archives from the extracted native C source instead of relying on their currently bundled SLJIT objects.
- Run the full package/installer paths, Android native link and device smoke test, and an interactive game launch using the checked-out runtime.
- Keep checking generic runtime sources for accidental game bridge imports.
- Add CI for Windows Haxe/HashLink build and standalone runtime tests.
