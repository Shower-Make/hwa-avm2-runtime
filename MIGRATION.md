# Integration and migration notes

## Source checkout

The Here_We_Are host consumes this project through the relative Haxe classpath `../hwa-avm2-runtime/src`. Keep the two checkouts as siblings when using the existing desktop and platform build configurations. The host retains game-specific code, rollback policy, Heaps rendering, and concrete media and platform services. This repository supplies the generic SWF and AVM2 runtime and optional host capability interfaces.

The runtime directly declares `format` 3.8.0 in `haxelib.json`. Haxe and HashLink are required for standalone HashLink builds. The Windows native extension can be rebuilt from this checkout with:

```bat
call native\avm2_sljit\rebuild_win64_hdll.bat
```

The host repository's wrapper may synchronize that extension into host-specific output folders. Keep generated `.hl`, `.hdll`, object, library, and package files local to the build.

## WholeJIT compatibility

The current runtime reports WholeJIT ABI 3. Rebuild the native extension and host bytecode together when updating the runtime. If an older plugin is present, WholeJIT is disabled and the interpreter remains available. Typed bundles containing unsupported or newer operations use the VM fallback.

## Host capability model

Hosts may implement the optional display, resource, media, font, and video capabilities they need. Runtime state and API behavior remain available without renderer or device services. Generic `BitmapData` retains CPU storage. A null audio or video implementation uses deterministic silent or empty behavior.

The host resource snapshot table serializes owner IDs and stable string identities. Device handles are not snapshot values. Restore validates the snapshot schema and owner references before side effects, restores VM state, then lets the host reconcile all bindings. Arbitrary dynamic `hostState` callback payloads are not serialized.

## Verification

From the runtime checkout, build and run focused tests with Haxe and HashLink:

```bat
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

The standalone tests generate ignored `.hl` outputs. Tests that exercise an external SWF fixture report an explicit skip when the fixture is absent. See [AIR compatibility](docs/AIR_COMPATIBILITY.md) for the supported AIR 2D surface and its additional checks.
