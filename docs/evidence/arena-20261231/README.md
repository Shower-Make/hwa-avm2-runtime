# AVM2 and renderer benchmark, 2026-12-31

This report records one HWA/Ruffle pass through a locally constructed 800x600 combat stress fixture. It is not a run of BleachVsNaruto or another complete game. The fixture uses its own AS3 source and generated bitmap content. The workload definition and capture scripts live in the separate [Here_We_Are host checkout](https://github.com/Shower-Make/Here_We_Are/tree/main/testing/arena).

## Result

Frame pacing was set to 240 Hz. Each visual process warmed up for 300 simulation steps and then measured 720 steps at each of three load levels. The displayed FPS below counts advancing frame IDs captured from the window. The headless column measures 7 in-process samples and reports the median microseconds per simulation step. Each player was launched once, so these are single-process results, not multi-run medians.

| Load | Actors / projectiles / particles | HWA visible FPS | Ruffle visible FPS | HWA headless us/step | Ruffle headless us/step |
|---|---:|---:|---:|---:|---:|
| Low | 2 / 16 / 96 | 238.0 | 239.0 | 18.86 | 16.60 |
| Medium | 12 / 192 / 720 | 240.0 | 240.0 | 175.37 | 216.80 |
| High | 32 / 640 / 2,400 | 238.33 | 173.00 | 812.72 | 1,112.50 |

The frame cap is reached in most samples. At the high load, HWA's measured display rate is higher than Ruffle's. HWA's headless logic time is about 27% lower. The low-load headless case is slightly faster in Ruffle. One run is too small to estimate run-to-run variance or make a general renderer claim.

The measured HWA draw-call counter had per-frame medians of 79, 95, and 126 at low, medium, and high load. The VM reported 13,170,268 callbacks in `Foundry.paint` across 3,060 method entries over the complete three-stage sequence. That is a callback count, not a measured time share. It suggests the next useful profile should separate display-list property writes, renderer submission, and GPU/compositor waiting.

## Standalone AVM2 microbenchmarks

A second fixture is the checked-in `testing/as3/FlashVmCompare.swf` (SHA-256 `D5C381ACC81B5217EE5524CA1A769794C2B02A707A136BCF4E79DE60A5D6CE34`). Its six synthetic methods cover object work, self-slot access, timeline-style frame loops, repeated short frame dispatch, and literal arithmetic. Each method checked its result checksum. Ruffle Desktop ran in standalone `--no-gui` mode and wrote a local SharedObject payload. HWA ran the same SWF through the runtime's standalone comparison entry with WholeJIT ABI 3.

| Workload | Calls per measured sample | Checksum | HWA WholeJIT median ms | Ruffle SOL median ms |
|---|---:|---:|---:|---:|
| `benchObjects` | 500,000 | 127376844 | 1.726627 | 95 |
| `benchSelfSlots` | 500,000 | 127376844 | 1.753330 | 90 |
| `runTimelineFrameLoop` | 50,000 | 309735 | 3.127098 | 42 |
| `oneStepAtATime` | 10,000 | 167 | 1.400709 | 45 |
| `dispatchFrames` | 10,000 | 104595 | 1.753330 | 55 |
| `literals` | 10,000 | 100040000 | 0.020027 | 71 |

HWA medians exclude sample 0 and use the remaining seven `Timer.stamp()` samples. Ruffle medians use seven `getTimer()` samples, each with the recorded repetition count (1, 1, 1, 4, 8, and 8 respectively). Ruffle's timer has millisecond resolution, so very short loops are coarse and batching does not remove per-sample clock quantization. This is a single process per player, it has no multi-process variance estimate, and no Flash Player was retested in this round.

The [`wholejit-summary.csv`](wholejit-summary.csv) has the condensed result. [`wholejit-compare-hwa.csv`](wholejit-compare-hwa.csv), [`wholejit-stats-hwa.csv`](wholejit-stats-hwa.csv), and [`wholejit-compare-ruffle-sol.txt`](wholejit-compare-ruffle-sol.txt) preserve the raw captures.

To reproduce the HWA pass from this repository root:

```bat
haxe testing/swf-avm2-flash-compare.hxml
hl bin/hl/jit/flash_compare.hl --expect-whole-abi=3
```

The Ruffle pass used the same SWF with `ruffle.exe --no-gui --width 800 --height 600 --storage disk --save-directory <capture-dir> --config <config-dir> --cache-directory <cache-dir> -q high testing/as3/FlashVmCompare.swf`. The result text was read from `HwaVmCompare20261229.sol` in the configured save directory.

## Isolated WholeJIT type-guard comparison

The runtime also ran an isolated headless combat-method A/B three times per binary, alternating old and new native plugins. Each process warmed up for 60 steps and timed 180 steps. The checked state digest and gas were identical, with no VM errors or warnings.

| Plugin | Median combat step time | Callbacks over the measured run |
|---|---:|---:|
| Previous ABI 3 plugin | 21.65 ms | 1,944,264 |
| Type-guard optimized ABI 3 plugin | 0.813 ms | 900 |

The type-guard change only takes exact, safe type-name cases. Special types, subtypes, and uncertain cases retain the VM fallback. The full WholeJIT expansion suite passed all 352 assertions with both plugins. This isolated workload is not the same duration or setup as the HWA/Ruffle table above.

## Environment and artifacts

- Windows 11, Intel Core i9-13980HX, NVIDIA RTX 4060 Laptop GPU, 240 Hz display.
- Haxe 4.3.7 and HashLink 1.16.0. HWA used the OpenGL backend and WholeJIT ABI 3. Ruffle Desktop was 0.8.0-stable, commit `cd4cb8f45f144d5a9209f496ee09b60ad136b5b3`, using Vulkan.
- SWF SHA-256 `65bc52ca93f9b0d6a2defe4f5a1bda4adc4884a215efbcfb21cade1f6797bb14`.
- HWA benchmark host SHA-256 `42d691c1e6b0bece5c05243de5d90232240114921798eaea735e043ab452a2f0`.
- Type-guard HDLL SHA-256 `73fe0c7adb50b8b4ca40b2313460f42bbdccb3592511bd5977b829a9e41b22f7`.
- The raw six-row visual/headless summary is [`summary.csv`](summary.csv). The originating host files are `Here_We_Are/testing/arena/limit240/steady/visible/5/` and `Here_We_Are/testing/arena/limit240/cpu/5/`. The runtime expansion suite log is `Here_We_Are/testing/arena/limit240/checks/swf-avm2-whole-jit-expansion.log`.

The scene models dense integer combat, collision loops, projectiles, particles, bitmap poses, afterimages, camera movement, and HUD transforms. It does not exercise the original game scripts, art, audio, network rollback, or complete timeline behavior. Results characterize this fixture and this machine only.

## Additional headless workload matrix

A separate ABI 3 process pass isolates the three inner loops in the synthetic `Combat` fixture. It uses the same ActionScript implementation and fresh HWA/Ruffle processes, with five timing samples per level. Values below are median microseconds per simulation step.

| Workload | HWA | Ruffle | HWA/Ruffle |
|---|---:|---:|---:|
| Actor collision, 64 / 128 / 192 actors | 135.461 / 421.638 / 868.125 | 369.792 / 1,270.833 / 2,708.333 | 2.73x / 3.01x / 3.12x |
| Projectile loop, 512 / 1,024 / 2,048 bolts | 76.006 / 142.269 / 271.413 | 153.125 / 296.875 / 562.500 | 2.01x / 2.09x / 2.07x |
| Particle loop, 2,048 / 4,096 / 8,192 particles | 161.904 / 350.841 / 698.739 | 256.250 / 518.750 / 1,025.000 | 1.58x / 1.48x / 1.47x |

The matrix is a targeted diagnostic workload. It does not represent a complete game and it does not replace the standard mixed arena run. That capture used HDLL SHA-256 `6f9ebec90b1b5047c5fb060d046ad816d214b88f4aa29e62c4b6e1d800f96f7a`. The final host-synced HDLL was rebuilt as `c3dbdafc0ba6e3452a1c7474eac0fa919613cdaccbaeba0a1951cc819236b4f4` and then passed the expansion suite and standard smoke. The raw process output is retained in the Here_We_Are checkout under `testing/arena/limit240/other-scenarios/run-20261231-232345/`.