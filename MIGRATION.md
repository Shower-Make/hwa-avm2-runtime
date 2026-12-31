# Migration and verification — 2026-12-30

## Checkout and builds

The Here_We_Are checkout consumes this project through the relative Haxe classpath ../hwa-avm2-runtime/src in desktop, Windows HL/C, Android HL/C, and test configurations. Keep the checkouts as siblings.

From Here_We_Are:

- Run haxe compile.hxml to build desktop HL bytecode.
- Run haxe compile_win_hlc.hxml to generate Windows HL/C code.
- Run haxe compile_android_hlc.hxml to generate Android HL/C code.
- Run call native\avm2_sljit\rebuild_win64_hdll.bat to build the runtime-owned SLJIT extension and synchronize it to the legacy root and bin/hl/jit paths.
- Run haxe testing/swf-avm2-flash-compare.hxml then hl bin/hl/jit/flash_compare.hl for the six-workload local Flash-compatible microbenchmark. Add --stats for extra counter output.

The native/avm2_sljit directory in Here_We_Are now contains only the compatibility rebuild wrapper. The runtime owns the SLJIT source and standalone builds. Here_We_Are keeps its game display contracts and concrete Heaps/local backends. The prebuilt host dependency archives still contain the previous SLJIT object. Windows links the current SLJIT source ahead of the archive. Android removes the old object from a build-local copy of the archive and compiles the current source.

## Host capability model

A host can implement the optional display, resource, media, font, and video capabilities as needed. Runtime state and API behavior remain available without renderer or device services. Generic BitmapData retains CPU storage. A null audio or video implementation uses deterministic silent/empty behavior.

The host resource snapshot table serializes owner IDs and stable string identities. Device handles are not snapshot values. Restore validates the snapshot schema and owner references before side effects, restores VM state, then lets the host reconcile all bindings. This does not serialize the existing arbitrary dynamic hostState callback payload.

## Win64 update from the complete runtime package

The package and the desktop checkout both identify as 0.2.0. This integration uses WholeJIT ABI 3. It allocates a separate root array per active depth, adds Dictionary calibration and extends the method header with local register counts. Rebuild the native extension and host bytecode together. With an older native extension, WholeJIT is disabled and typed bundles containing new opcodes fall back.

From Here_We_Are, run the rebuild wrapper above, then run `haxe compile.hxml`, `haxe testing/swf-avm2-flash-compare.hxml` and `hl bin/hl/jit/flash_compare.hl --expect-whole-abi=3`. Run `haxe testing/swf-heaps-preview.hxml` and `hl testing/swf-heaps-preview.hl dump/swf-preview` to capture the local fighter fixtures. Include the host bin/hl/jit directory on PATH when running host tests.

## Earlier WholeJIT 0.2.0 verification (ABI 2)

Full JIT remains enabled by default in desktop HL and the host HL/C builds. The application normally decodes methods at load time and compiles hot methods on demand. Interpreter and typed-only modes are available for comparison at run time. JIT fields and counters are present in all builds.

The following measurements used the earlier native extension with WholeJIT ABI 2.

- Desktop HL and Windows and Android HL/C code generation passed. The Windows static executable built with the MSVCRT MinGW-w64 toolchain and opened the SDL window. The host Windows command is build_windows.bat hlc.
- The host Android build entry accepts --native-only. It built ARM64 libmain.so and verified six exports including avm2_sljit_invoke_whole. APK signing, installation, and device execution were not run. Both static build paths use Python 3 to prepare the missing HashLink SSL archive.
- The standalone suite passed 171 WholeJIT expansion checks, 164 whole-VM rollback checks, 156 record escape and pool checks, and 6,054 stability assertions. Direct runtime, JIT differential, and host capability tests passed.
- Host verification covered cross-engine rollback, shadow and token lifetime, sandbox rollback, and the Launch API. The strict sho.swf sweep still has the two pre-existing null dereferences in getCtrler and isAlive. Diagnostic parity does not establish that the script assets are error-free.
- The [Windows evidence](docs/evidence/wholejit-20261230/README.md) includes fresh local Flash 23 and 35 results, paired timings against 6db863d, and a static coverage comparison. Timing for short frame dispatch regressed. Four headless fighter fixtures did not show a hot-sweep speedup against the interpreter. The host's game measurements are recorded separately in its docs/AVM2-evaluation/wholejit-20261230 directory.

The [December 29 Flash captures](docs/evidence/flash-compare-20261229) remain available as different runs with the previous runtime.

## Remaining work

- Profile frame dispatch and callback costs on realistic default-on workloads.
- Verify the Android APK and run on a device. Exercise native POSIX builds beyond shell syntax checking.
- Add CI for Windows Haxe and HashLink builds and standalone runtime tests.
