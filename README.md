# HWA AVM2 Runtime

High-performance AVM2 and SWF runtime extracted from Here_We_Are.

Current migration baseline includes the AVM2 interpreter/runtime, whole-method SLJIT JIT, generic SWF runtime types, whole-VM snapshot/restore, and focused regression/benchmark sources.

The default runtime policy is full JIT. Diagnostic tests may still disable tiers at runtime for differential verification.

## Migration boundary

This repository owns generic AVM2 and SWF behavior, VM snapshot/restore, JIT backends, ABC decoding/execution, playerglobal-style runtime APIs, and compatibility/performance tests.

Here_We_Are remains responsible for battle logic, GGPO orchestration, game-specific rollback policy, and the bridge from MovieClip/display semantics to its concrete local display tree.

## Status

This repository starts from the 2026-12-29 Phase 3 baseline. The extraction is being completed incrementally while preserving behavior and benchmark reproducibility. The standalone Flash comparison HXML compiles and runs locally with the Windows SLJIT backend.
