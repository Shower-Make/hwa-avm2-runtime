# AVM2 Runtime Extraction Plan — 2026-12-29

## Goal

Ship a reusable, high-performance AVM2/SWF runtime. Full JIT is the source-level default and all runtime JIT fields are present in every build. A runtime switch remains for differential verification. No compile-time flag selects whether JIT state is populated.

Here_We_Are owns GGPO orchestration, game and battle state, game-specific MovieClip binding, local display-tree integration, and resource conventions. Generic SWF and playerglobal behavior, VM snapshots, and JIT are owned here.

## Ownership

The runtime owns ABC decoding and execution, AVM2 values and object model, generic playerglobal-compatible APIs, SWF parsing and timeline behavior, CPU BitmapData, deterministic headless fallbacks, full and mixed JIT, whole-VM snapshots, and generic runtime tests.

Hosts own display objects and renderers, texture upload and GPU resources, image/media codecs, audio/video device output, filesystem conventions, networking, clocks, input, windows, and platform services.

Host media and visual services follow the capability pattern. AVM2 keeps API/state semantics and a deterministic fallback. A project provides concrete implementations it needs. BitmapData remains CPU-backed inside AVM2. A spirit bitmap, sound device, or video decoder needs no linked implementation until an application uses those services.

## Snapshot boundary

Snapshots store ActionScript-visible VM state and stable resource identities. They do not serialize GPU objects, device handles, audio channels, or decoder internals. A host may capture and reconcile resource bindings after restoration. Existing dynamic hostState callbacks remain an application/game integration and do not establish a general serializable payload guarantee.

## Completed cutover through 2026-12-30

- Display, image, text, tile, z-order, decode, and mesh services use SwfDisplayHost.
- Headless display behavior is implemented inside the generic runtime and no longer imports the game's MemoryDisplayBackend, AssetPaths, map, or hitbox contracts.
- Resource, media, font, and video services use host capabilities with deterministic AVM2 fallbacks.
- Generic MovieClip geometry is exposed without battle hitbox extraction. Here_We_Are retains that bridge and owns combat shape extraction.
- Build-time JIT-stat defines were removed from runtime and JIT tests. Counters remain unconditionally present. Flash-compare statistics use the --stats argument.
- VM snapshots include PCM state and a versioned, validated host resource identity table. Audio handles are stopped before restore. Hosts reconcile resources after all VM state has been restored.
- Host compile flags select the standalone runtime source. The duplicate generic SWF and AVM2 sources have been removed from Here_We_Are. Its display contracts and concrete Heaps/local backends remain project-owned. The runtime no longer carries Here_We_Are display-backend, map, hitbox or AssetPaths dependencies. Game-specific SWF bridge files remain in the host.
- The host native rebuild command delegates to this repository and copies the generated Windows SLJIT plugin back into the expected application locations.
- Desktop HL, Windows HL/C and Android HL/C source generation, local Flash comparison, JIT coverage, host snapshots, direct runtime, security/stability, native and launch API, and battle snapshot tests were exercised. A follow-up MSVC native link on 2026-12-30 compiled the generated C after adding /bigobj, then exposed the existing MinGW dependency archive incompatibility.

## Verification and known results

See MIGRATION.md for the exact test outcomes and limitations. Local Flash microbenchmark source data, checksums, timing samples, and JIT counters are in docs/evidence/flash-compare-20261229.

The full-game sho.swf sweep still reports two null-reference AVM2 script errors for getCtrler and isAlive. This behavior also occurred against the pre-extraction runtime. The heavy fighter snapshot/differential suite passes its 1174 assertions and retains 236 diagnostics in its fixture run. A passing replay comparison does not mean those script diagnostics are zero.

## Deployment prerequisite

The Here_We_Are checkout and this repository must be siblings so ../hwa-avm2-runtime/src remains valid. Runtime source and native backend are tracked here. The host rebuild wrapper depends on this sibling location.

## WholeJIT 0.2.0 follow-up

The WholeJIT expansion was integrated against the cutover baseline. The host's Windows static and Android ARM64 native build paths link the sibling runtime's current SLJIT source. A native ABI check preserves fallback with the previous plugin. See the [local Windows evidence](evidence/wholejit-20261230/README.md) and [current verification](../MIGRATION.md).

Next, profile short method entry, dynamic frame dispatch, and host callbacks in default on-demand execution. Keep static compile coverage and measured game performance as separate metrics. Package and run the Android build on a device before making a mobile performance claim.
