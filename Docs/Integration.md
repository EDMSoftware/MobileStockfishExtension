# Integration

## Packaging requirement

This project uses a host-defined ExtensionFoundation extension point. The
extension must be built and embedded in the containing application as a
genuine `.appex`; it is not an independently installable engine app or a
system-wide service. Each host application defines its extension point and
the extension's binding must match that host's bundle identifier. For another
app, the extension binding must use that app's bundle identifier and the
same extension point name as the host. Review Apple's current platform and
distribution requirements before shipping.

Build both the host and extension with `EX_ENABLE_EXTENSION_POINT_GENERATION`
set to `YES`, target iOS 26 or later, and embed the ExtensionKit product in
the host app's `Extensions` folder alongside its extension-point metadata.
The sample project does this.

The repository includes an experimental host-specific build helper:

```sh
./Scripts/fetch-stockfish.sh
./Scripts/build-host-extension.sh com.example.myapp simulator build/myapp-extension
```

Replace `simulator` with `device` for a generic ARM64 device build. The helper
uses the local pinned Stockfish checkout and verified network, stages source
under the supplied build directory, generates a literal host binding, and
builds an **unsigned** extension and example host metadata. It is not a NuGet
package or a MAUI integration and does not sign or embed the extension in a
different app. The consuming app still needs matching host metadata and proper
embedding and signing.

## Discover and connect

The shared interface is `MSEAnalysisXPCProtocol`; requests and responses are
the versioned `Codable` `MSEAnalysisRequest` and `MSEAnalysisResponse` models.
The host defines the point that the extension binds to, then creates an
ExtensionFoundation monitor, launches a matching `AppExtensionProcess`, and
creates the XPC connection from that process:

```swift
import ExtensionFoundation
import Foundation

extension AppExtensionPoint {
    @Definition
    static var stockfishAnalysis: AppExtensionPoint {
        Name("com.edmundmeyers.mobilestockfish.analysis")
        UserInterface(false)
    }
}

let monitor = try await AppExtensionPoint.Monitor(
    appExtensionPoint: .stockfishAnalysis
)
guard let identity = monitor.identities.first else {
    throw IntegrationError.extensionNotFound
}

let process = try await AppExtensionProcess(configuration: .init(
    appExtensionIdentity: identity,
    onInterruption: {
        // Discard the connection and rediscover/relaunch before retrying.
    }
))
let connection = try process.makeXPCConnection()
connection.remoteObjectInterface = NSXPCInterface(
    with: MSEAnalysisXPCProtocol.self
)
connection.resume()
```

The host and extension compile the same `MSEAnalysisXPCProtocol` declaration.
Send the typed request as JSON data over XPC. The callback is asynchronous; use
an error handler and decode the response rather than blocking the UI:

```swift
enum IntegrationError: Error {
    case extensionNotFound
    case extensionUnavailable
    case remote(MSEAnalysisErrorCode?, String?)
}

let request = MSEAnalysisRequest(
    requestID: UUID().uuidString,
    fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
    depth: 12
)
let requestData = try JSONEncoder().encode(request)

let responseData: Data = try await withCheckedThrowingContinuation { continuation in
    guard let service = connection.remoteObjectProxyWithErrorHandler({ error in
        continuation.resume(throwing: error)
    }) as? MSEAnalysisXPCProtocol else {
        continuation.resume(throwing: IntegrationError.extensionUnavailable)
        return
    }
    service.analyze(requestData) { data in
        continuation.resume(returning: data)
    }
}
let response = try JSONDecoder().decode(MSEAnalysisResponse.self, from: responseData)
guard response.success else {
    throw IntegrationError.remote(response.errorCode, response.errorMessage)
}
print(response.bestMove ?? "")
print(response.evaluationCp as Any, response.mateIn as Any)
print(response.principalVariation)
```

`IntegrationError` is an application-defined `Error` type for these local
failure cases; replace it with the host application's error type.

Keep the `AppExtensionProcess` and connection alive while a request is active.
The demo's `AnalysisClient` adds response validation and interruption
recovery; reuse it as a starting point for application-specific error handling.

## Cancellation, limits, and errors

`stop(_:)` takes the active request identifier. Draft 1 accepts one active
request and returns `engineBusy` for another. Supported request values are
depth 1–64, MultiPV 1, and an optional time limit 1–120000 milliseconds.
The `Stop` button calls `stop` with the active ID; the original request's
callback then returns `analysisCancelled`.

Responses have protocol version 1. Errors include unsupported version,
invalid request/FEN, engine initialization/network failure, cancellation,
busy engine, unavailable extension, no legal move, and internal errors. A
host should treat XPC interruption/invalidation as a failed operation, discard
the connection, and rediscover the extension rather than assuming it remains
alive. Do not retry invalid requests automatically.

Centipawn evaluations and mate scores are mutually exclusive. They are
expressed from the side-to-move perspective; UCI best moves and PV moves are
coordinate notation.
