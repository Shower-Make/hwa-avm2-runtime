# Extraction Plan

## Runtime policy

- Full AVM2 JIT is the default execution policy.
- Remove the old mixed-JIT compile-time feature switch from runtime behavior.
- Keep runtime-only diagnostic controls so interpreter/JIT differential tests remain possible.
- Preserve platform capability checks only where native executable memory or backend availability genuinely requires them.

## Repository ownership

Move into this repository:

- ABC decoding and AVM2 execution
- object model, namespaces, multinames, classes, closures and builtins
- generic SWF timeline/runtime semantics
- playerglobal-compatible generic APIs
- whole-method SLJIT and mixed/auxiliary JIT support
- VM-wide snapshot and restore
- Flash compatibility, differential, rollback and performance tests
- native avm2_sljit backend

Keep in Here_We_Are:

- GGPO session/business orchestration
- battle rules and battle state
- concrete renderer and local display-tree implementation
- game-specific MovieClip/display bridge
- game asset conventions and resource paths

## Migration phases

1. Establish independent source and test baseline.
2. Make full JIT the source-level default without the compile define.
3. Untangle display and resource dependencies behind host interfaces.
4. Move generic SWF behavior from the host project and leave concrete display binding behind.
5. Move whole-VM snapshot ownership and define host-resource snapshot hooks.
6. Point Here_We_Are at the extracted runtime and remove duplicate generic sources.
7. Run local Flash 23/35 comparison and rollback/security regression suites from the standalone repository.

## Temporary compatibility dependencies

The first extraction still carries the display contract types and the memory
display backend so the standalone benchmark can run without Heaps. `format`
remains an external Haxe dependency. Asset path handling has a fallback for
the current project layout and is being replaced by the resource capability
callbacks. The concrete Heaps renderer and battle bridge are not part of this
repository.

