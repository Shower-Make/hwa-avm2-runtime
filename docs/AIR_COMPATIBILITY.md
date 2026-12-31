# AIR compatibility for 2D applications

This runtime implements a partial AIR-facing API surface for applications that use the shared AVM2 runtime. The implementation targets common application startup, local file, capability, and window-state behavior. It does not implement the AIR SDK as a whole.

## Current coverage

| API | Implemented behavior | Current limits |
|---|---|---|
| `NativeApplication` | Per-runtime `nativeApplication` singleton, common state fields, `exit`, `activate`, and `clearClipboard` | Activation and application lifecycle events are not connected to an operating-system AIR shell |
| `InvokeEvent` | `arguments`, `currentDirectory`, and `reason` fields | Native operating-system launch delivery is host-specific |
| `File` | Common directory objects, normalized paths, metadata, `parent`, `resolvePath`, directory listing, create, and delete calls | File operations are delegated to the resource host. Directory deletion depends on optional host support |
| `FileStream` | Synchronous `open`, `openAsync`, `close`, and `flush`; read, write, append, and update modes; binary primitives; byte arrays; UTF strings; AMF objects | `openAsync` completes synchronously. Hosts without binary-safe writes can only persist data that round-trips through their text service without byte changes |
| `FileMode` | `READ`, `WRITE`, `APPEND`, and `UPDATE` values | No asynchronous I/O queue is provided |
| `FileFilter` | Constructor values for `description`, `extension`, and `macType` | Native file-picker integration is not provided |
| `Capabilities` | Common static runtime, screen, audio, and input values | Values describe the configured host and do not query every operating-system facility |
| `ApplicationDomain` | Common static values including `currentDomain` and `MIN_DOMAIN_MEMORY_LENGTH` | AIR application-domain integration is not provided |
| `Timer` | Runtime timer behavior with repeat-count handling | Timing follows the host update loop |
| `NativeWindow` | `NativeWindowInitOptions`, a headless state object, and `isSupported == false` | No native window is created and window-management calls are inert |

Stage3D, `Context3D`, and related 3D rendering APIs are outside this 2D compatibility scope. Process launching, native file dialogs, system tray integration, and operating-system application lifecycle integration are also not implemented.

## Host behavior

`File` and `FileStream` use the runtime's `SwfAvm2ResourceHost`. Hosts can provide binary-safe writes and directory operations. The fallback resource host uses the HashLink system file APIs where available, so applications that load untrusted SWFs should configure a resource host with the access policy they require.

The renderer-neutral runtime can still construct and inspect these API objects without a windowing backend. `NativeWindow.isSupported` remains false in that configuration.

## Regression tests

Run the AIR API and file stream suites from the runtime repository root.

```bat
haxe testing\swf-avm2-air-compatibility.hxml
hl testing\swf-avm2-air-compatibility.hl
haxe testing\swf-avm2-file-stream.hxml
hl testing\swf-avm2-file-stream.hl
```

The API suite checks the implemented constructor and static surfaces, singleton identity, clipboard clearing, `InvokeEvent` fields, timer repeat handling, and headless window state. The file stream suite checks path metadata and listing, byte order, binary read and write, append behavior, and an AMF object round trip.
