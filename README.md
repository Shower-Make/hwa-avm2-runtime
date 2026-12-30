# HWA AVM2 Runtime

An embeddable AVM2 and SWF runtime extracted from Here_We_Are. The repository owns generic ActionScript and SWF behavior, full JIT execution, playerglobal-compatible state, VM snapshots, deterministic headless fallbacks, and runtime regressions.

Full JIT is enabled by default. Interpreter and JIT modes remain available as runtime controls for differential testing. JIT counter fields are always present and are not selected by build macros.

Hosts provide concrete display, media, resource, font, video, and platform services as needed. BitmapData keeps CPU pixels in the runtime. The runtime can execute without a renderer or media device.

Here_We_Are retains GGPO, battle logic, game-specific rollback policy, hitbox extraction, local display integration, and the game-specific MovieClip bridge.

Start with MIGRATION.md, docs/EXTRACTION_PLAN_20261229.md, and docs/HOST_CAPABILITIES.md. The [WholeJIT 0.2.0 report](docs/evidence/wholejit-20261230/README.md) includes three local Flash 23 and Flash 35 runs, a paired baseline comparison, and static coverage. The [December 29 captures](docs/evidence/flash-compare-20261229) remain as historical evidence.
