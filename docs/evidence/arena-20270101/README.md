# Queued display-transform bridge, 2027-01-01

This note records the follow-up optimization after the 240 Hz arena baseline. The workload is the locally authored `Here_We_Are/testing/arena` fixture. It is a synthetic dense 2D combat scene and is not BleachVsNaruto or a complete game.

## Change under test

The first transform write on a renderer-neutral DisplayObject still uses the normal Haxe path. Once that write has marked the peer dirty and placed it in the UI context's dirty-transform queue, subsequent numeric writes to `x`, `y`, `scaleX`, `scaleY`, `rotation`, or `alpha` can update the calibrated unboxed `SwfAvm2UiPeer` fields directly. The native path is guarded by the runtime, peer type, display-peer kind, dirty-queue state, accessor state, clip state, and host state. Unknown or observable objects retain the regular VM path.

The change does not access an assumed HashLink object layout. All object, runtime, peer, and field offsets are obtained during the existing WholeJIT calibration step. The normal dirty-transform flush remains responsible for submitting the final transform to the display backend.

## Verification

- WholeJIT expansion suite passed all **352** assertions.
- AIR compatibility, FileStream, and HostCapabilities suites passed.
- Direct runtime JIT and rollback verification passed.
- C plugin rebuilt with MSVC on Windows x64, WholeJIT ABI 3.
- The arena result text had the same simulation checksums and load descriptors as the previous HWA run. Timing and frame-gap arrays naturally vary between processes.

## 240 Hz visible fixture

The two runs below use the same SWF and 800x600 scene. The old run is `limit240/after/visible/1`, and the queued-peer run is `limit240/queued3/visible/1` in the Here_We_Are checkout.

| Metric | Previous HWA run | Queued-peer run |
|---|---:|---:|
| `Foundry.put` callbacks | 17,980 | 13,485 |
| `Foundry.paint` callbacks | 3,098,908 | 1,059,148 |
| total wall time | 5.53 s | 5.68 s |
| process CPU time | 4.69 s | 4.20 s |
| reported host frame IDs | 674 | 699 |

The callback reduction is stable across the two queued-peer visible samples. Wall time is affected by window scheduling and GPU/compositor timing, so this run is evidence of lower VM bridge work rather than a claim of a fixed FPS increase.

## Headless logic smoke

The same runtime and native plugin ran the 23-row pure-logic fixture without a UI context. Two representative rounds reported median microseconds per step of approximately `13.3 / 110.5 / 0.50` for low, medium, and high loads. The queued display path is inactive in this mode. These runs confirm that the new calibration fields preserve the no-renderer path.

## Artifacts

- SWF SHA-256 `73562eebdea079b73aa0a3d52798ed74fd20e8c9ce5d6b5ee90e8900b5cc716c`
- queued-peer HWA host SHA-256 `54a36c22948d9c11a4b3e8b78f14e6207b4e05235abc2932e510572fcfe29ac2`
- final HDLL SHA-256 `db08ac9086dd9c4b0d4628b151ddc2dbeba56de91bb5595de1c1c54d906b09a6`

The benchmark scripts and raw process logs remain in the sibling `Here_We_Are/testing/arena/limit240` checkout.
