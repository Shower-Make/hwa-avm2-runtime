# WholeJIT 0.2.0 on Windows

Measured on 2026-12-30 on a Windows x64 Intel Core i9-13980HX with Haxe 4.3.7 and HashLink 1.16.0. The baseline is runtime commit 6db863d. The updated runtime uses WholeJIT ABI 2.

## Flash comparison

Both standalone Flash Players ran the same checked-in testing/as3/FlashVmCompare.swf. The fixture SHA-256 is D5C381ACC81B5217EE5524CA1A769794C2B02A707A136BCF4E79DE60A5D6CE34. The Flash captures came from fresh local SharedObject writes. The header gives the exact player version and confirms a non-debug build. The fixture checksums match both runtime revisions and all interpreter and JIT modes. The runtime instruction counts also agree across those runs.

Times are milliseconds per workload invocation, measured after warmup. Within each Flash run, take the median of seven wall-clock samples and divide by the number of invocations per sample. For runtime samples, discard sample 0 and take the median of the remaining seven. Take the median across three process runs. The baseline and updated runtimes ran in separate working directories with their matching native libraries and alternated order across trials. Flash results were captured separately on the same machine.

| Workload | Flash 23 | Flash 35 | Baseline JIT | Updated JIT | Change vs baseline |
|---|---:|---:|---:|---:|---:|
| benchObjects | 1.969 | 1.906 | 1.012 | 1.038 | +2.5% |
| benchSelfSlots | 1.969 | 1.938 | 1.009 | 1.008 | −0.1% |
| runTimelineFrameLoop | 6.125 | 6.000 | 3.623 | 2.937 | −19.0% |
| oneStepAtATime | 1.625 | 1.656 | 1.379 | 1.245 | −9.7% |
| dispatchFrames | 1.969 | 1.875 | 1.181 | 1.496 | +26.7% |
| literals | 2.563 | 2.375 | 0.01335 | 0.01407 | +5.4% |

The updated JIT took less time than either Flash Player on these six fixtures. Across the five object and timeline workloads, Flash elapsed time was about 1.25–2.09× the updated runtime time. The literal loop is a small kernel with unusually low native cost. Its ratio is specific to that loop. These fixtures omit renderer, audio, battle, and host scheduling costs.

The short dispatch workload regressed despite unchanged PIC and mixed-entry counters and zero mixed callbacks. Those counters do not explain the regression. The measurements provide a target for profiling.

## Static coverage

An identical eager-coverage probe scanned the host's launch SWF with matching native libraries. The two versions each decoded 2,959 bodies and 84,035 AVM2 operations. A WholeJIT body is counted only when it has a compiled native bundle.

| Coverage | Baseline bodies | Updated bodies | Baseline operations | Updated operations |
|---|---:|---:|---:|---:|
| Typed | 180 | 180 | 1,611 | 1,611 |
| Mixed, including WholeJIT | 1,213 | 2,214 | 61,354 | 76,440 |
| WholeJIT subset | 568 | 2,207 | 23,361 | 76,033 |
| Typed or mixed | 1,393 (47.08%) | 2,394 (80.91%) | 62,965 (74.93%) | 78,051 (92.88%) |

Coverage counts instructions inside selected bodies. It does not measure how often they execute, how much work stays native, or how much wall time they occupy. The host's launch path decodes eagerly and compiles hot methods on demand. Its separate four-character measurement showed no interpreter-to-JIT hot-sweep speedup in these runs. The host report records the game-specific fixture details.

## Reproduce

Build the Windows plugin and run the standalone comparison from the runtime checkout. The host has the same HXML target and a rebuild wrapper that synchronizes its plugin copies.

~~~bat
call native\avm2_sljit\rebuild_win64_hdll.bat
haxe testing/swf-avm2-flash-compare.hxml
hl bin/hl/jit/flash_compare.hl --expect-whole-abi=2
hl bin/hl/jit/flash_compare.hl --expect-whole-abi=2 --stats
haxe testing/swf-avm2-whole-jit-expansion.hxml
hl testing/swf-avm2-whole-jit-expansion.hl
~~~

Run `python docs/evidence/wholejit-20261230/summarize.py` to validate and summarize the captured samples. The additional runtime*.csv files are three runs through the host's HXML path. hlc-probe-stats.csv comes from the generated Windows HL/C probe. legacy-abi-stats.csv records execution with the pre-upgrade plugin, with WholeJIT disabled by the ABI guard. A mismatch in WholeJIT ABI leaves typed execution and interpreter fallback available. Rebuild the plugin to enable the new WholeJIT paths. The rebuilt Win64 plugin had SHA-256 64B38A5E63E3610C975188370845376395FF388FEC093A9130B62B1C74E23B91 across the standalone and host copies.

## Functional checks

The standalone Windows tests passed 171 WholeJIT expansion checks, 164 whole-VM rollback checks, 156 record escape and pool checks, and 6,054 stability assertions. JIT differential, direct runtime, and host capability checks also passed. The added expansion tests cover native dynamic string keys, static dispatch, deep reentry, and snapshot restore. The native bridge reserves about 2.03 MiB of scratch root storage per VM that initializes WholeJIT. Measure that cost in hosts that create many concurrent VMs.

The Windows static host executable linked and opened its SDL window. Android ARM64 linked and passed six exported-symbol checks, including the WholeJIT entry. APK packaging and Android device execution were outside this verification. The POSIX build script passed shell syntax checking. Linux and macOS native execution remain unverified.
