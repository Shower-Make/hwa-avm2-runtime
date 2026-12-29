# AVM2 Runtime Extraction Plan — 2026-12-29

## Goal

Turn this repository into an embeddable high-performance AVM2/SWF runtime with full JIT enabled by default. The runtime owns ActionScript-visible semantics and deterministic headless fallbacks. Applications provide renderer, audio, video, filesystem, network, clock, input, and other platform services through host capabilities.

Here_We_Are should ultimately retain GGPO orchestration, battle rules/state, game-specific rollback policy, hitbox/business logic, concrete renderer/audio/video integration, resource conventions, and the bridge from generic MovieClip/display semantics to the local project display tree.

## Runtime ownership

- ABC decoding and AVM2 execution
- Object model, classes, closures, namespaces, multinames, properties, errors, and builtins
- Playerglobal-compatible generic APIs
- SWF timeline and display-list semantics
- Sprite, MovieClip, Bitmap, BitmapData, Graphics, TextField, Sound, SoundChannel, Video, NetStream, and related ActionScript-visible state
- CPU-backed BitmapData storage and deterministic pixel operations
- Whole-method SLJIT, mixed/auxiliary JIT, PEA/PIC/object-pool optimizations, and runtime-only diagnostic tier controls
- Whole-VM snapshot/restore of AVM2-visible state and host resource identities
- Headless deterministic fallbacks for display/media APIs
- Flash compatibility, JIT differential, snapshot/rollback, stability, security, and performance tests

## Host ownership

- Concrete display nodes and renderer objects
- Texture upload, GPU resources, shaders, and presentation
- Platform image decoding where desired
- Audio device output and platform codec integration
- Video decoding and frame presentation
- Filesystem and project asset lookup conventions
- Network transport
- Device fonts, input, clocks, windows, notifications, and platform services

## Fallback contract

- Sprite/MovieClip/display-list state remains functional without a renderer.
- BitmapData keeps CPU pixel storage and deterministic memory operations.
- Bitmap keeps logical linkage to BitmapData without requiring a GPU texture.
- Graphics keeps ActionScript-visible drawing state and commands even when no concrete renderer is attached.
- Sound/SoundChannel state remains valid with silent completion when no audio host exists.
- Video/NetStream retains metadata and logical state with an empty-frame fallback when no decoder/presenter exists.
- Unsupported operations use the same standard AVM2 error path regardless of whether a host is attached.

## Snapshot boundary

Snapshots contain AVM2-observable state, deterministic CPU data, and stable host resource identities. GPU objects, device handles, decoder internals, windows, audio handles, and other platform resources are excluded. Restore callbacks let the host recreate platform resources from the stored identities.

## Migration sequence

### Display capability

Introduce a display capability that owns node creation, text/image creation, bitmap tile upload/disposal, image decode, and z-order operations. Keep the legacy backend/tileFactory/stageRoot constructor arguments temporarily so Here_We_Are can migrate without a flag day. Route AVM2 UI code through the capability first.

### Resource capability

Remove AVM2 runtime dependence on Here_We_Are resource conventions. SharedObject, Loader, URL normalization, and byte loading should use `SwfAvm2ResourceHost`. Replace `tools.AssetPaths` with runtime-neutral fallback rules.

### Media capabilities

Move all audio/video device calls behind `SwfAvm2MediaHost` and `SwfAvm2VideoHost`. Retire the legacy `onPlayPcm`, `onPlaySound`, and related callback fields after the host project has migrated.

### Generic display semantics

Keep ActionScript display-list and timeline behavior in this repository. Keep concrete Heaps/local display objects and game-specific MovieClip binding in Here_We_Are. Generic geometry stays in the runtime. Battle hitbox extraction remains project-owned.

### Snapshot host hooks

Define stable resource-identity records and host restore callbacks. Verify that GPU/audio/video/platform objects never enter the VM snapshot payload.

### Repository cutover

Make Here_We_Are consume this repository through a Haxe classpath or haxelib dependency. Delete duplicated generic `src/swf/avm2` and generic SWF runtime sources from Here_We_Are once the dependency build is green.

### Verification

Run the standalone Windows SLJIT build, Flash 23/35 comparison, JIT differential tests, snapshot/rollback suites, and stability/security checks. Then run the Here_We_Are desktop HL and HL/C builds plus representative battle/rollback flows against the extracted runtime.

## Current compatibility debt

- `SwfAvm2UiContext` still exposes `IDisplayBackend`, `IDisplayTileFactory`, and `stageRoot` directly.
- `SwfVisualAssets` still consumes the legacy display backend contracts.
- `SwfAvm2SharedObject` now uses the resource capability. No runtime
  `tools.AssetPaths` dependency remains on this path.
- Media playback, device-font lookup, and multi-channel capability queries now
  use `SwfAvm2HostCapabilities`. Legacy UI-context callbacks were removed.
- The standalone repository carries display contract types and a memory display backend for headless tests.

These are migration aids and should be removed only after the equivalent host-capability path is exercised by both the standalone tests and Here_We_Are.


## Progress recorded on 2026-12-29

- Added `SwfDisplayHost` for generic timeline and visual-asset operations.
- Added a legacy display adapter and a headless memory display fallback.
- Routed SWF visual assets, timeline node/text creation, Bitmap upload,
  image decode, mesh creation, and depth swaps through the display host.
- Added a platform-neutral resource path fallback and routed SharedObject file
  operations through the resource host.
- Added a host-capability smoke test and migrated the required raw-SWF/JIT
  fixtures into this repository.
- Switched Here_We_Are desktop, Windows HL/C, Android HL/C, Flash comparison,
  direct-runtime, JIT coverage, and stability/security HXMLs to the extracted
  runtime classpath.
- Here_We_Are supplies its asset path and save-directory rules through the
  resource capability and supplies its current display implementation through
  the legacy adapter.
- Verified desktop HL and Windows HL/C compilation, Flash comparison checksums,
  headless capability smoke, direct-runtime JIT/snapshot regression, JIT
  differential coverage, and stability/security soak.
- Removed the duplicate `onPlayPcm`, `onPlaySound`, `onStopAllSounds`,
  `onDeviceFont`, and `onMultiChannelAudio` fields from the UI context.
- Verified the updated host paths with the Native API suite in `off`, `on`, and
  `mixed` modes and the Launch API suite in all three modes. The Launch API
  fixture covered PCM playback, pixels, HTTP AMF, RTMP, and remote SharedObject.

The generic source copies in Here_We_Are are intentionally still present for
rollback safety. The battle-integrated whole-VM rollback test also remains in
the host project because its fixture imports game battle and bridge types.
