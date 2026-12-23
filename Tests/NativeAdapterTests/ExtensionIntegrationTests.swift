import ExtensionFoundation
import Foundation
import XCTest

private extension AppExtensionPoint {
    @Definition
    static var testStockfishAnalysis: AppExtensionPoint {
        Name("com.edmundmeyers.mobilestockfish.analysis")
        UserInterface(false)
    }
}

final class ExtensionIntegrationTests: XCTestCase {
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
