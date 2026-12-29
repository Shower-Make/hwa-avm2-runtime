# Host capability boundary

The runtime owns ActionScript and generic SWF semantics. A host supplies services that require a concrete renderer, device, decoder, network stack, or project resource policy.

## Runtime-owned behavior

- Sprite, MovieClip, Bitmap, BitmapData, Graphics, TextField, and related playerglobal state
- Property, event, timeline, and error semantics
- CPU-backed BitmapData storage and deterministic pixel operations
- Logical bitmap, sound and video state with headless fallbacks
- Stable host resource identities in whole-VM snapshots

## Host-provided capabilities

- Display node creation and parenting, text and image peers, tile upload/disposal, decode, mesh creation, and z-order operations
- Filesystem and project asset policy, save directories and persistence
- PCM and sound playback, device fonts, video presentation and decoders
- Network, clock, input and platform notifications

SwfAvm2HostCapabilities holds optional display, resource, media, font, and video callbacks. SwfDisplayHost is also used by generic timeline and visual-asset code. Application services can remain absent when their APIs are not used. In headless mode the runtime creates logical in-memory nodes and deterministic state without a renderer or device.

BitmapData pixels remain CPU-owned in the runtime. Spirit bitmaps and media APIs keep their runtime-facing types and state. Projects link concrete image upload, audio output, or video decode implementations only when required.

## Snapshot rules

Snapshots contain VM-visible state, deterministic CPU data, and stable host resource identities. GPU resources, device handles, decoder internals and active audio channels are excluded. Snapshot resource identities have a versioned schema and are validated before restore. Restore stops old audio handles, restores VM state, then calls the host to reconcile the complete resource binding list, including an empty list.

The application's older arbitrary hostState snapshot callbacks remain application-owned. Their payload is not covered by the new serializable identity contract.
