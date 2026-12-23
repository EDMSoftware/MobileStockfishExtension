# Proposed .NET MAUI integration

This remains a design and validation plan, not an available package or working
MAUI sample. An experimental source-based .NET iOS client, Swift host bridge,
and MSBuild integration now live in `src/MobileStockfish` and
`Sources/HostBridge`. The native host, extension, and engine build with Xcode 27.3 for
ARM64 iOS devices and the simulator. Native adapter/protocol tests and an
extension discovery and XPC analysis test passed on an iOS 27.2 simulator.
ChessEpic's in-process integration has also returned three legal starting-position
candidates on an iOS 27.2 simulator and a physical iPhone running iOS 27.2.1.

The source-based integration requires a local checkout with the pinned Stockfish
submodule and verified network. A consuming app sets `MobileStockfishRoot`,
references `src/MobileStockfish/MobileStockfish.csproj`, and imports
`src/MobileStockfish/MobileStockfish.iOS.targets` into its iOS app project.
The targets build a native host framework for `iossimulator-arm64` and
`ios-arm64`, embedding it and the NNUE network in the app. Analysis runs in the
app process: on the tested iPhone, the separate extension exceeded its 35 MB
memory limit and was terminated. The bridge supports one active request and
does not expose cancellation. It requires iOS 26 or later at runtime.
Set `MobileStockfishEnabled=false` to omit the native artifacts. Calling the
client without the framework fails explicitly. This checkout-based integration
remains experimental and has not been validated in a clean consumer checkout.

The extension-based NuGet architecture described below is a proposed alternative,
not the architecture of the current source-based MAUI integration.

## Goal

A MAUI app in this or another repository would reference a NuGet package and
call an asynchronous C# API without dealing directly with Swift or XPC:

```csharp
// The source-based client currently exposes this API.
var result = await stockfish.AnalyzeAsync(
    fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
    depth: 12,
    cancellationToken: cancellationToken);

Console.WriteLine($"{result.BestMove}: {result.EvaluationCp} cp");
```

The proposed first implementation targets iOS 26 and later. It does not
provide an Android, Windows, or Mac Catalyst engine. A multi-target MAUI app
should either use the package only on iOS or provide explicit unsupported
platform implementations; it must not silently return a fabricated result.

## Proposed architecture

```text
MAUI UI / view model
    -> C# IStockfishService and .NET iOS binding
    -> Objective-C-compatible Swift bridge in an XCFramework
    -> ExtensionFoundation discovery and XPC, using versioned JSON
    -> embedded MobileStockfishExtension.appex, in a separate process
    -> native adapter, Stockfish, and bundled NNUE network
```

The bridge would adapt the existing Swift host client in
[`Examples/MinimalHost/AnalysisClient.swift`](../Examples/MinimalHost/AnalysisClient.swift).
Expose an Objective-C-compatible asynchronous interface to the .NET iOS
binding; Swift-only types, `async` methods, and `Codable` models cannot simply
be assumed to bind directly. The managed layer would translate callbacks and
errors to `Task` results and cancellation. The bridge must retain the extension
process and XPC connection, propagate interruption and invalidation as errors,
and complete each request exactly once. Cancellation should send `stop` for
the active request and resolve the task according to a documented cancellation
contract; it must not leave the engine busy indefinitely.

Preserve the existing protocol's request ID and version checks, depth 1-64,
MultiPV 1, optional 1-120000 ms time limit, one active request, and explicit
error responses. Results include UCI moves, node count, depth, principal
variation, and either centipawn or mate score from the side-to-move
perspective. Engine execution and the NNUE network remain in the extension,
not linked into the MAUI host.

## Proposed NuGet contents and build

Publish a versioned package, for example `MobileStockfish.Maui`, to a local
feed during development and later to a private feed such as GitHub Packages:

| Component | Purpose |
| --- | --- |
| Managed API and iOS binding | Async C# interface and bridge to native code. |
| Swift bridge XCFramework | Separate device and simulator slices; expose an Objective-C-compatible interface and include the Swift runtime support required by the chosen build. |
| Extension build inputs and NNUE | Build or assemble the host-specific extension; include the verified network in its bundle, not just in the host. |
| MSBuild props/targets | Connect packaging to the consuming iOS app's build, bundle identifier, target architecture, configuration, and signing settings. |
| License notices and source information | Support distribution review for this repository, Stockfish, and the network. |

These are intended contents, not a claim that NuGet or MAUI already handles
all of them automatically. Decide during implementation whether extension
inputs belong in this package, a companion package, or a separately versioned
build artifact. A NuGet package is a distribution mechanism, not itself an
iOS app extension or an XCFramework.

### Chosen direction: generate and build per app

NuGet can distribute the managed API, bridge, extension build inputs, and
MSBuild integration even though the extension is built separately for each
app. The consuming developer restores the package; the app build produces
the host-specific `.appex`. This requires a compatible macOS/Xcode and .NET
iOS toolchain and the necessary native build inputs on the build machine.
It is a proposed design, not an implemented or validated package.

The intended build sequence is:

1. Restore the package and obtain the consuming app's **effective iOS bundle
   identifier** from its evaluated build configuration. Reject a missing or
   invalid identifier rather than substituting the sample's ID.
2. Derive or explicitly configure a distinct extension bundle identifier
   compatible with the host and signing profile. Generate host-specific
   extension binding input in the consuming build's intermediate directory.
   The binding must name the host ID from step 1 and the agreed extension
   point name. Verify that Xcode's metadata extractor recognizes the chosen
   generated form; replacing a literal with a runtime variable is not
   assumed to work.
3. Use the packaged, version-matched native inputs to build the extension
   for the selected device or simulator architecture and configuration.
   Include the verified NNUE network in the extension bundle.
4. Generate and incorporate the corresponding host extension-point metadata
   by a supported mechanism, then embed the built `.appex` in the MAUI app.
   For device builds, sign the extension and containing app with compatible
   identifiers, entitlements, profiles, and a valid signing identity.
5. Inspect the final app bundle and test discovery and communication. A
   successful NuGet restore or native compilation alone is not proof.

Separate generated files and build outputs by app, configuration, target
framework, and runtime identifier. Invalidate them when the host ID,
extension ID, point name, package/native inputs, or relevant toolchain changes;
never write host-specific changes into the shared NuGet cache or mutate a
pre-signed extension. Define explicit MSBuild inputs, outputs, and errors
once the supported integration hooks have been verified.

The alternative of distributing one prebuilt `.appex` per app is not the
chosen default. Prebuilt reusable bridge or engine components may still be
possible, but they do not eliminate host-specific binding and packaging.

The host also needs a valid ExtensionFoundation extension-point definition
and generated registration metadata. The native Xcode sample declares this
in Swift and uses `EX_ENABLE_EXTENSION_POINT_GENERATION`; adding an
XCFramework or setting that Xcode flag on the extension alone does not prove
that a MAUI-built host gets the required metadata. Determine and test a
supported way to generate and place the host metadata in the final MAUI app.
This is an open feasibility item, not an established MSBuild recipe.
The installed .NET iOS SDK's standard `AdditionalAppExtensions` path places
`.appex` bundles in `PlugIns`; the native ExtensionKit sample requires
`Extensions` instead. A MAUI integration must explicitly handle the correct
location and nested signing rather than rely on that default.

The sample's previous host identifier mismatch has been corrected.
[`build-host-extension.sh`](../Scripts/build-host-extension.sh) is an
experimental native build helper that stages the source and generates an
extension binding for a supplied host ID. Two host IDs have been checked
against the generated simulator metadata; the native sample's default ID has
also passed an XPC analysis test. The helper depends on this checkout and is
not yet wired to NuGet or MAUI. Keep the host definition's literal
extension-point name and the extension's binding name consistent, and verify
generated metadata and runtime discovery for a consuming MAUI app.

Build integration should be deterministic and incremental, fail clearly for
missing Xcode, SDK, signing inputs, or network, and avoid downloading
unverified assets during app builds. The existing
[`fetch-stockfish.sh`](../Scripts/fetch-stockfish.sh) verifies the pinned
network's SHA-256; a package containing that asset must retain equivalent
provenance and version checks. Verify any Xcode/.NET iOS workload pairing
before choosing supported SDK versions; do not assume every workload supports
every installed Xcode.

## Proposed repository layout

```text
src/
  MobileStockfish.Maui/         # Managed API and NuGet build integration
  MobileStockfish.iOS.Binding/  # .NET binding to the Swift bridge
Sources/
  HostBridge/                   # Proposed Objective-C-compatible Swift bridge
Examples/
  MauiHost/                     # Proposed MAUI sample
```

The exact project names and locations can change. Keep the existing Xcode
native host as an independent diagnostic baseline. The MAUI sample should
consume the actual locally packed `.nupkg`, not only a project reference, so
it exercises the same assets and build targets another repository would use.
A temporary local feed can provide the package without publishing it.

## Sample app

Create a small MAUI app with an iOS-specific service implementation and a
simple view containing:

- Editable FEN, depth, and optional time limit; Analyze and Stop controls.
- Best move, score or mate, depth, nodes, and principal variation.
- Visible progress, cancellation, and actionable errors.
- Host and extension process diagnostics sufficient to demonstrate isolation,
  without relying solely on a successful build or an engine result.

For unsupported targets, show an explicit unavailable message or exclude
those targets from this initial sample. Use the same cancellation and error
path as a real consumer, and do not block the UI while analyzing.

## Implementation and proof

1. Extend the native baseline's successful discovery and XPC analysis test
   to verify cancellation and separate process IDs.
2. Implement and independently test the bridge and iOS binding, including
   callback lifetime, error propagation, cancellation, interruption, and
   cleanup.
3. Implement package build integration. Inspect the built app's extension
   point metadata, embedded `.appex`, extension binding, identifiers,
   architecture, and bundled NNUE file. Verify simulator and signed device
   builds separately.
4. Pack to a local feed; restore the MAUI sample using a `PackageReference`.
   Check that a clean consumer build does not depend on untracked files,
   local source paths, or a prior Xcode build.
5. On a simulator, demonstrate discovery and a starting-position analysis
   with a legal UCI best move, score or mate, depth, nodes, and PV. Exercise
   invalid FEN, cancellation, a concurrent request, and reconnection after
   interruption. Confirm host and extension are different processes.
6. Repeat on a signed physical iPhone, including installation and analysis;
   verify deployment and signing settings. Simulator success is not device or
   App Store validation.
7. Test a second host bundle identifier and a clean consumer in another
   repository using the same package version. This is necessary to validate
   host-specific metadata and packaging rather than only the sample.

Automate native and managed tests, package creation, and simulator integration
where CI has the required SDK and runtime. Device signing and device tests may
require separately configured credentials and hardware. Report compile,
simulator, device, and distribution status independently.

## Distribution and licensing

Version the package, native bridge, extension, protocol, and Stockfish/network
inputs coherently. Include notices and provide the corresponding source and
other materials as required by the applicable licenses; review package-feed
and app-distribution obligations with qualified counsel. Process isolation
does not settle GPL obligations. See [`Licensing.md`](Licensing.md).
The NuGet package and App Store suitability remain unverified.
