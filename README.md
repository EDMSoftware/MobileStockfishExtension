# MobileStockfishExtension

Native, fully offline Stockfish analysis for iOS applications using Apple's
ExtensionFoundation framework.

## Draft 1 implementation status

The repository now contains source for a native Stockfish adapter, a
non-UI ExtensionFoundation extension, a separate SwiftUI test host, a versioned
FEN/UCI request and response protocol, Xcode project wiring, build/test scripts,
and GitHub Actions. The engine is configured for one active request and uses
the upstream NNUE network bundled in the extension.

**Important validation status:** the host, extension, and native adapter have
built with Xcode 27.3 for ARM64 simulator and device targets. Native
adapter/protocol tests and a test of extension discovery and XPC analysis
passed on an iOS 27.2 simulator. Physical-iPhone execution and process-ID
confirmation remain pending.

### Implemented in source

- Official Stockfish 19 source pinned to commit
  `edb0d9db6731067ec50ce619ff372b463bc4dd5d`.
- C-compatible Objective-C++ adapter for FEN, depth/time-limited search,
  cancellation, best move, score, node count, and principal variation.
- Versioned `Codable` protocol types and ExtensionFoundation custom extension
  point / XPC host and extension implementations.
- Minimal SwiftUI host with a FEN editor, Analyze and Stop controls, status,
  results, and host PID diagnostics.
- Automated native and protocol tests, macOS build workflow, and GPL notices.

### Not yet verified

- Extension discovery and XPC execution on iOS 26.
- Extension analysis and separate-process confirmation on a physical iPhone.
- The GitHub Actions workflow's first run.

## Requirements and build

- macOS with Xcode 26 or later and the iOS 26 SDK.
- Git, `curl`, `shasum`, and an installed iOS Simulator for tests.

Initialize the pinned source and download the version-matched network:

```sh
git submodule update --init --recursive
./Scripts/fetch-stockfish.sh
```

Build both the generic simulator and device targets, then run XCTest:

```sh
./Scripts/build.sh
./Scripts/test.sh
```

Scripts require macOS/Xcode and fail clearly on unsupported hosts. See
[`Docs/Building.md`](Docs/Building.md) for VS Code, Terminal, Xcode, signing,
and simulator details.

## Architecture and integration

The host declares an extension point, discovers a matching extension using
`AppExtensionPoint.Monitor`, and launches it through `AppExtensionProcess`.
Analysis runs in the extension process through Apple's XPC connection APIs.
The host does not link the Stockfish engine. See
[`Docs/Architecture.md`](Docs/Architecture.md) and
[`Docs/Integration.md`](Docs/Integration.md) for details and Swift examples.
An experimental source-based .NET iOS host bridge and MSBuild integration are
available under `src/MobileStockfish`. They are not yet a NuGet package. For
their status and the remaining work, see
[`Docs/MauiIntegrationPlan.md`](Docs/MauiIntegrationPlan.md).

This is a custom host-defined extension point available on iOS 26 or later.
An integrating app must build and embed the extension in its own containing
app and configure the binding for its bundle identifier; this is not a
standalone or system-wide engine installation.

The public protocol uses FEN positions, UCI moves, centipawns, and explicit
mate scores. Scores use the side-to-move perspective. Draft 1 supports depth
1–64, optional time limits, and up to three ranked MultiPV lines; concurrent requests receive an
`engineBusy` response.

## Scope and known limitations

This is a technical draft, not a complete chess application. It has no
chessboard, PGN support, cloud analysis, or .NET MAUI example. The .NET host
bridge and app packaging have not yet been verified end-to-end in a MAUI app.
Simulator
success will not by itself establish physical-device behavior. Extension
availability, lifecycle, signing, distribution, and App Store suitability
must be validated with Xcode and on supported Apple devices.

## Licensing

The original project code is GPL-3.0-only. Stockfish 19 is GPL-3.0-or-later
and is preserved as a pinned source submodule with upstream notices. The NNUE
network is fetched from the official Stockfish network service at build time
and included in the extension bundle; analysis itself is offline. Process
isolation does not determine or remove GPL obligations, and this project makes
no legal or App Store distribution claim. See
[`Docs/Licensing.md`](Docs/Licensing.md), [`NOTICE.md`](NOTICE.md), and
[`LICENSE.md`](LICENSE.md).

MobileStockfishExtension is an independent project and is not affiliated with
or endorsed by the Stockfish developers.
