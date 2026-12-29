# Host capability boundary

The runtime owns ActionScript and SWF semantics. A host owns resources that
need a renderer, an audio device, a video decoder, a network stack, or a local
filesystem.

## Runtime-owned behavior

- Sprite, MovieClip, Bitmap, BitmapData, Graphics, TextField, and related
  playerglobal types
- Property, event, timeline, and error semantics
- BitmapData pixel storage and deterministic memory operations
- Sound and Video state objects when no device is attached
- Resource identity and snapshot references

## Host-provided capabilities

- Display node creation and parenting
- Texture upload and image decoding
- Text rasterization
- Sound sample decoding and playback
- Video frame decoding and presentation
- Network and filesystem access
- Clock, input, and platform notification sources

The initial callback boundary is `SwfAvm2HostCapabilities`. Its resource,
media, font, and video callbacks are optional. Existing callback fields remain
compatible while projects migrate to the capability object.

## Fallback rules

The runtime must remain usable without a host implementation. Pure memory
operations continue to work. Display creation returns a stable in-memory peer.
Sound may complete silently. Video may expose metadata and an empty frame
stream. Unsupported operations raise the standard AVM2 error through the same
path used by a connected host.

## Snapshot rules

The VM snapshot contains AVM2-visible state and host resource identities. It
does not serialize GPU objects, device handles, windows, or decoder internals.
The host receives restore callbacks and recreates those resources from the
identities it owns.
