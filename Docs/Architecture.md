# Architecture

## Components and process boundary

```text
MinimalHost.app (SwiftUI process)
  ├─ declares the MobileStockfish analysis extension point
  ├─ discovers an installed matching extension with ExtensionFoundation
  └─ AppExtensionProcess → Foundation NSXPCConnection → versioned JSON protocol
                                       │
                                       ▼
MobileStockfishExtension.appex (separate process)
  ├─ accepts the host's XPC connection
  ├─ validates protocol requests and serializes one analysis at a time
  └─ NativeAdapter → Stockfish 19 C++ Engine → bundled NNUE network
```

The extension is a real embedded app-extension target. The host discovers its
extension point with `AppExtensionPoint.Monitor`, creates an
`AppExtensionProcess`, and uses the process-provided `NSXPCConnection`.
The engine library is a dependency of the extension only; it is not linked into
the host executable. The extension logs its process identifier at startup and
around analysis. The host displays its own process identifier.

Custom ExtensionFoundation extension points are available starting with
iOS 26. The extension binding names the host bundle identifier and extension
point, and Xcode generates the registration metadata when
`EX_ENABLE_EXTENSION_POINT_GENERATION=YES` is enabled. A reusable integration
therefore embeds/builds the extension with the host application and updates
the host bundle identifier in the shared protocol configuration; this is not
a separately installable standalone engine service.

## Native engine and network

The C-compatible `StockfishAdapter.h` API hides Stockfish C++ types. The
Objective-C++ adapter initializes Stockfish once, loads the bundled
`nn-1a298aa575a0.nnue` file, accepts FEN, applies a depth and optional time
limit, and returns a best UCI move, score, node count, and PV. Stockfish stays
inside the extension process; no subprocess, network service, or host-linked
engine is used.

The response represents ordinary evaluations in centipawns and forced mates
in the separate `mateIn` field. Both score conventions are from the
side-to-move perspective. Stockfish's tablebase win/loss score is reported
using its UCI-compatible ±20000-centipawn convention. MultiPV values other
than 1 are rejected in Draft 1.

## Threading and lifecycle

The XPC service validates and accepts work off the UI process. A dedicated
serial dispatch queue lazily initializes Stockfish and runs one analysis at a
time. Concurrent requests receive `engineBusy`; a matching stop request sets
the native stop flag and returns an `analysisCancelled` response after the
search has joined. Engine creation, search, and destruction are serialized;
the stop operation is the only supported concurrent native call. Connection
invalidation stops active analysis and schedules engine shutdown.

XPC messages carry versioned JSON `Data` values rather than C++ structures or
memory pointers. Request and response models are `Codable`, with FEN and UCI
strings and explicit error codes.

## Limitations

Xcode 27.3 simulator and unsigned device builds have succeeded. Native
adapter/protocol tests and an extension discovery and XPC analysis test have
passed on an iOS 27.2 simulator. Physical-iPhone execution and process-ID
confirmation have not been verified. Host-specific extension bindings and
metadata can be built as described in `Integration.md`; experimental source-based
MAUI simulator packaging exists but has not been verified end-to-end.
