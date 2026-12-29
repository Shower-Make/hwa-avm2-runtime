# Local Flash comparison — 2026-12-29

The same benchmark SWF fixture and checksums were compared across Flash Player 23.0.0.207, Flash Player 35.0.0.204, and the extracted runtime built with Haxe 4.3.7 and HashLink 1.16.0. The host is Windows 11 with an Intel Core i9-13980HX. The local run used the standalone SLJIT avm2_sljit.hdll built from this repository. Each AVM2 workload ran in tape, typed JIT, and mixed/whole-method JIT modes, with three process runs and seven timed samples per workload and mode. The table reports median milliseconds per call. Runtime values are medians of seven warmed samples across three process runs. Flash values are taken from the saved summary.csv. AVM2 JIT means mixed mode with full-method SLJIT and mixed/region execution available.

Flash and AVM2 checksums matched for every workload. AVM2 tape, typed, and JIT checksums matched one another. The Flash Player readings are retained verbatim in flash23-run*.txt, flash35-run*.txt, and summary.csv. Runtime readings are in runtime1.csv through runtime3.csv. runtime-stats.csv contains cumulative JIT plan and call counters from an additional run.

| Workload | Checksum | Flash 23 ms | Flash 35 ms | AVM2 JIT ms | vs Flash 23 | vs Flash 35 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| benchObjects | 127376844 | 2.0000 | 1.9375 | 1.1365 | 1.76x | 1.70x |
| benchSelfSlots | 127376844 | 2.0000 | 1.9688 | 1.0960 | 1.82x | 1.80x |
| runTimelineFrameLoop | 309735 | 6.2500 | 6.3750 | 3.9206 | 1.59x | 1.63x |
| oneStepAtATime | 167 | 1.6562 | 1.7188 | 1.5504 | 1.07x | 1.11x |
| dispatchFrames | 104595 | 2.0625 | 1.9062 | 1.3087 | 1.58x | 1.46x |
| literals | 100040000 | 2.5625 | 2.4375 | 0.0153 | 167.94x | 159.74x |
This is a microbenchmark comparison. It does not represent full game frame time, launch throughput, or a mixed real-game workload. Flash and AVM2 workloads agree on checksums, although their timing loops and execution implementations differ. The strong literal-loop result has a small absolute JIT time and should not be used as a game-wide multiplier.
