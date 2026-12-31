# HWA AVM2 Runtime

An embeddable ActionScript 3, AVM2, and SWF runtime extracted from [Here_We_Are](https://github.com/Shower-Make/Here_We_Are). This repository owns generic SWF loading, AVM2 execution, playerglobal-compatible state, snapshots, headless fallbacks, and VM regression tests. The Here_We_Are host owns game and rollback policy, hitbox extraction, its Heaps display integration, and concrete media and platform services.

The runtime can execute without a renderer or audio device. `BitmapData` keeps CPU pixels in runtime-owned state. Full JIT is enabled by default, with interpreter and JIT controls available for differential tests. WholeJIT lowers eligible whole methods to native code through the bundled SLJIT backend and runtime-specific C fast paths. An incompatible or missing native plugin leaves interpreter fallback available.

AIR support is a partial 2D compatibility surface for common `NativeApplication`, `File`, `FileStream`, `Capabilities`, `Timer`, and headless `NativeWindow` behavior. It excludes Stage3D, native file-picker integration, and operating-system window lifecycle behavior. See [AIR compatibility](docs/AIR_COMPATIBILITY.md) and [host capability contracts](docs/HOST_CAPABILITIES.md).

## Source and test asset policy

GitHub contains the Haxe, C, and AS3 sources, build scripts, test sources, core documentation, and license notices. Generated `.hl`, `.hdll`, object, library, package, log, and benchmark output files are not tracked. SWF fixtures are also excluded from the repository. Tests that need a SWF accept an externally supplied fixture where supported, and otherwise print an explicit skip message. The AS3 source for `FlashVmCompare` and `JitCoverageProbe` remains under `testing/as3`.

## Build and verify

Requirements are Haxe, HashLink, and the `format` Haxelib dependency at version 3.8.0. For a Windows desktop host, rebuild the native plugin and compile/run the standalone checks from the repository root.

```bat
call native\avm2_sljit\rebuild_win64_hdll.bat
haxe testing\swf-avm2-whole-jit-expansion.hxml
hl testing\swf-avm2-whole-jit-expansion.hl
haxe testing\swf-avm2-air-compatibility.hxml
hl testing\swf-avm2-air-compatibility.hl
haxe testing\swf-avm2-file-stream.hxml
hl testing\swf-avm2-file-stream.hl
haxe testing\swf-avm2-host-capabilities.hxml
hl testing\swf-avm2-host-capabilities.hl
haxe testing\swf-direct-runtime-jit.hxml
hl testing\swf-direct-runtime-jit.hl
```

The direct runtime test runs its source-generated AVM2, JIT, and rollback assertions without a SWF fixture. Its raw-SWF performance segment reports a skip when `PureComputeBench.swf` is unavailable. The standalone comparison and JIT coverage tests likewise report skips unless their fixtures are supplied. Haxe-generated `.hl` files are local build products and are ignored by Git.

For integration details across sibling checkouts and host builds, see [MIGRATION.md](MIGRATION.md).

## Open-source origins

This runtime follows the source lineage of [Here_We_Are](https://github.com/Shower-Make/Here_We_Are), under the same project publisher. Its direct Haxe library dependency is [HaxeFoundation/format](https://github.com/HaxeFoundation/format). Vendored code includes [SLJIT](https://github.com/zherczeg/sljit) for native JIT code emission and an adapted LZMA decoder from [Igazine/digigun.compress.hx](https://github.com/Igazine/digigun.compress.hx). Versions and license notices are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Host-only dependencies such as Heaps and hlsdl are not runtime dependencies declared here.
