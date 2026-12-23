import ExtensionFoundation
import Foundation
import XCTest

private final class BridgeContinuation {
    let value: CheckedContinuation<String, Error>
    init(_ value: CheckedContinuation<String, Error>) { self.value = value }
}

private let bridgeCallback: @convention(c) (
    UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?
) -> Void = { response, error, context in
    let continuation = Unmanaged<BridgeContinuation>.fromOpaque(context!).takeRetainedValue().value
    if let error {
        continuation.resume(throwing: NSError(domain: "MobileStockfishHostTests", code: 1,
                                             userInfo: [NSLocalizedDescriptionKey: String(cString: error)]))
    } else if let response {
        continuation.resume(returning: String(cString: response))
    } else {
        continuation.resume(throwing: NSError(domain: "MobileStockfishHostTests", code: 2))
    }
}

private extension AppExtensionPoint {
    @Definition
    static var testStockfishAnalysis: AppExtensionPoint {
        Name("com.edmundmeyers.mobilestockfish.analysis")
        UserInterface(false)
    }
}

final class ExtensionIntegrationTests: XCTestCase {
    func testHostBridgeAnalyzesPosition() async throws {
        let request = MSEAnalysisRequest(
            requestID: UUID().uuidString,
            fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
            depth: 4
        )
        let response = try await analyzeThroughBridge(request)
        XCTAssertEqual(response.requestID, request.requestID)
        XCTAssertTrue(response.success, response.errorMessage ?? "")
        XCTAssertNotNil(response.bestMove)
        XCTAssertGreaterThan(response.nodes, 0)
    }

    func testHostBridgeReturnsInvalidFenError() async throws {
        let request = MSEAnalysisRequest(requestID: UUID().uuidString, fen: "not a FEN", depth: 4)
        let response = try await analyzeThroughBridge(request)
        XCTAssertEqual(response.requestID, request.requestID)
        XCTAssertFalse(response.success)
        XCTAssertEqual(response.errorCode, .invalidFEN)
    }

    func testHostBridgeReturnsThreeRankedVariations() async throws {
        let request = MSEAnalysisRequest(
            requestID: UUID().uuidString,
            fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
            depth: 6,
            multiPV: 3
        )
        let response = try await analyzeThroughBridge(request)
        XCTAssertTrue(response.success, response.errorMessage ?? "")
        let variations = try XCTUnwrap(response.variations)
        XCTAssertEqual(variations.count, 3)
        XCTAssertEqual(variations[0].principalVariation.first, response.bestMove)
        XCTAssertEqual(Set(variations.compactMap { $0.principalVariation.first }).count, 3)
        XCTAssertTrue(variations.allSatisfy {
            ($0.evaluationCp != nil) != ($0.mateIn != nil) && $0.depth > 0 && $0.nodes > 0
        })
    }

    private func analyzeThroughBridge(_ request: MSEAnalysisRequest) async throws -> MSEAnalysisResponse {
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(request), encoding: .utf8))
        let result: String = try await withCheckedThrowingContinuation { continuation in
            let context = Unmanaged.passRetained(BridgeContinuation(continuation)).toOpaque()
            json.withCString { mseHostAnalyze($0, bridgeCallback, context) }
        }
        return try JSONDecoder().decode(MSEAnalysisResponse.self, from: Data(result.utf8))
    }

    func testEmbeddedExtensionAnalyzesPosition() async throws {
        let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: .testStockfishAnalysis)
        let identity = try XCTUnwrap(monitor.identities.first, "The embedded extension was not discovered.")
        let process = try await AppExtensionProcess(configuration: .init(appExtensionIdentity: identity))
        let connection = try process.makeXPCConnection()
        defer { connection.invalidate() }
        connection.remoteObjectInterface = NSXPCInterface(with: MSEAnalysisXPCProtocol.self)
        connection.resume()

        let request = MSEAnalysisRequest(
            requestID: UUID().uuidString,
            fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
            depth: 4
        )
        let data = try JSONEncoder().encode(request)
        let responseData: Data = try await withCheckedThrowingContinuation { continuation in
            guard let service = connection.remoteObjectProxyWithErrorHandler({ error in
                continuation.resume(throwing: error)
            }) as? MSEAnalysisXPCProtocol else {
                continuation.resume(throwing: NSError(domain: "ExtensionIntegrationTests", code: 1))
                return
            }
            service.analyze(data) { response in
                continuation.resume(returning: response)
            }
        }
        let response = try JSONDecoder().decode(MSEAnalysisResponse.self, from: responseData)
        XCTAssertEqual(response.requestID, request.requestID)
        XCTAssertTrue(response.success, response.errorMessage ?? "")
        XCTAssertNotNil(response.bestMove)
        XCTAssertGreaterThan(response.nodes, 0)
        withExtendedLifetime(process) {}
    }
}
