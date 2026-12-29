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

The callback boundary is `SwfAvm2HostCapabilities`. Its display, resource,
media, font, and video callbacks are optional. `SwfDisplayHost` is also used
by generic SWF timeline and visual-asset code. The display capability covers
node creation, text/image creation, RGBA tile upload/disposal, image decode,
mesh creation, and z-order operations. Existing backend and tile-factory
constructors remain available through a migration adapter.

The resource capability includes byte and text reads, path normalization,
save-directory lookup, file metadata, deletion, moves, and atomic text writes.
The default local implementation is platform-neutral at the API boundary.
Projects may inject their own asset lookup and persistence rules.

The media capability owns PCM playback, path-based playback, global stop, and
the optional multi-channel-audio capability query. Device-font queries use the
font capability. The former UI-context callbacks for these operations have
been retired.

## Fallback rules

The runtime must remain usable without a host implementation. Pure memory
operations continue to work. Display creation returns a stable in-memory peer.
Sound may complete silently. Video may expose metadata and an empty frame
stream. Unsupported operations raise the standard AVM2 error through the same
path used by a connected host.

## Snapshot rules

The snapshot contract is to store AVM2-visible state and stable host resource
identities while excluding GPU objects, device handles, windows, and decoder
internals. The existing `SVHostToken` value and host capture/restore callbacks
provide the initial identity mechanism. A dedicated, versioned host-resource
schema and restore lifecycle remain migration work.
