# HWA AVM2 Runtime

An embeddable ActionScript 3 / AVM2 and SWF runtime extracted from [Here_We_Are](https://github.com/Shower-Make/Here_We_Are). The runtime owns generic SWF loading, AVM2 execution, playerglobal-compatible state, snapshots, headless fallbacks, and VM regression tests. The host application provides concrete display, media, resource, font, video, and platform services. Here_We_Are retains GGPO, battle logic, game-specific rollback policy, hitbox extraction, and its Heaps display integration.

## Execution and JIT

Full JIT is enabled by default. The runtime keeps interpreter and JIT controls for differential tests. Typed JIT and mixed execution are available, with the WholeJIT lowering eligible whole methods to native code through the bundled SLJIT backend and runtime-specific C fast paths. WholeJIT ABI compatibility is checked when the native plugin loads. An incompatible or missing plugin leaves interpreter fallback available.

Fast paths cover selected object, record, dictionary, vector, arithmetic, display-property, and exact type-name operations. Type or host cases that are not proven safe use the VM fallback. This is a growing compatibility surface, so use the differential and expansion tests when changing emitted opcodes or native layouts.

The generic runtime can execute without a renderer or audio device. BitmapData keeps CPU pixels in runtime-owned state. Hosts implement optional display and media capabilities as required by their platform.

AIR support is a partial 2D compatibility surface for common `NativeApplication`, `File`, `FileStream`, `Capabilities`, `Timer`, and headless `NativeWindow` behavior. It excludes Stage3D and native file-picker integration. See [AIR compatibility](docs/AIR_COMPATIBILITY.md) for the supported subset, host requirements, and regression commands.

## Build and verify

Requires Haxe and HashLink. The runtime's only declared Haxelib dependency is `format` 3.8.0. For a Windows desktop host, compile the Haxe application with its normal project configuration, rebuild the native plugin, and run the standalone tests:

```bat
call native\avm2_sljit\rebuild_win64_hdll.bat
haxe testing\swf-avm2-whole-jit-expansion.hxml
hl testing\swf-avm2-whole-jit-expansion.hl
haxe testing\swf-avm2-air-compatibility.hxml
hl testing\swf-avm2-air-compatibility.hl
haxe testing\swf-avm2-file-stream.hxml
hl testing\swf-avm2-file-stream.hl
haxe testing\swf-direct-runtime-jit.hxml
hl testing\swf-direct-runtime-jit.hl
```

`MIGRATION.md` describes the sibling-checkout integration and platform build notes. `docs/HOST_CAPABILITIES.md` describes host service contracts. `THIRD_PARTY_NOTICES.md` lists source dependencies and license evidence.

## Performance evidence

- [AVM2 microbenchmarks and WholeJIT 0.2.0 ABI 2 report](docs/evidence/wholejit-20261230/README.md) is historical and should not be read as a report for the current ABI 3 plugin.
- [ABI 3 microbenchmarks, 240 Hz HWA/Ruffle synthetic stress test, and type-guard A/B](docs/evidence/arena-20261231/README.md) records the current standalone microbenchmarks plus one visible and headless HWA/Ruffle pass. The arena fixture is locally authored and inspired by a dense fighting-game workload. It is not a test of BleachVsNaruto or another complete game.
- [Queued display-transform bridge follow-up](docs/evidence/arena-20270101/README.md) records the guarded dirty-peer fast path, its regression suites, and the callback reduction observed in the same 240 Hz fixture.
- [December 29 captures](docs/evidence/flash-compare-20261229) remain historical evidence.

The most recent isolated type-guard A/B ran three processes per plugin. The median headless combat step time went from 21.65 ms on the previous ABI 3 plugin to 0.813 ms on the optimized plugin, with matching gas and state digest. All 352 WholeJIT expansion assertions passed with both plugins. See the linked report for workload scope and file hashes.

## Open-source lineage and included code

The runtime source was extracted from Here_We_Are, which is maintained in the same project lineage. The directly declared parser dependency is [HaxeFoundation/format](https://github.com/HaxeFoundation/format). Vendored source includes [SLJIT](https://github.com/zherczeg/sljit) for native JIT code emission and an adapted LZMA decoder from [Igazine/digigun.compress.hx](https://github.com/Igazine/digigun.compress.hx). License details and the available version evidence are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Host-only packages such as Heaps and hlsdl are not listed as runtime dependencies.
