import ExtensionFoundation
import Foundation

@MainActor
final class AnalysisClient {
    private var process: AppExtensionProcess?
    private var connection: NSXPCConnection?

    func analyze(_ request: MSEAnalysisRequest) async throws -> MSEAnalysisResponse {
        let connection = try await ensureConnection()
        let requestData = try JSONEncoder().encode(request)
        let responseData: Data = try await withCheckedThrowingContinuation { continuation in
            guard let service = connection.remoteObjectProxyWithErrorHandler({ error in
                continuation.resume(throwing: error)
            }) as? MSEAnalysisXPCProtocol else {
                continuation.resume(throwing: ClientError.extensionUnavailable)
                return
            }
            service.analyze(requestData) { data in
                continuation.resume(returning: data)
            }
        }
        guard !responseData.isEmpty else {
            throw ClientError.emptyResponse
        }
        let response = try JSONDecoder().decode(MSEAnalysisResponse.self, from: responseData)
        guard response.version == MSEAnalysisRequest.currentVersion,
              response.requestID == request.requestID else {
            throw ClientError.invalidResponse
        }
        return response
    }

    func stop(requestID: String) throws {
        guard let connection,
              let service = connection.remoteObjectProxyWithErrorHandler({ error in
                  NSLog("Stockfish extension stop communication failed: %@", error.localizedDescription)
              }) as? MSEAnalysisXPCProtocol else {
            throw ClientError.extensionUnavailable
        }
        service.stop(requestID)
    }

    private func ensureConnection() async throws -> NSXPCConnection {
        if let connection,
           let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
               NSLog("Stockfish extension communication failed: %@", error.localizedDescription)
           }) as? MSEAnalysisXPCProtocol {
            _ = proxy
            return connection
        }

        let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: .stockfishAnalysis)
        guard let identity = monitor.identities.first else {
            throw ClientError.extensionNotFound
        }
        let process = try await AppExtensionProcess(configuration: .init(
            appExtensionIdentity: identity,
            onInterruption: { [weak self] in
                Task { @MainActor in
                    self?.connection?.invalidate()
                    self?.connection = nil
                    self?.process = nil
                }
            }
        ))
        let connection = try process.makeXPCConnection()
        connection.remoteObjectInterface = NSXPCInterface(with: MSEAnalysisXPCProtocol.self)
        connection.invalidationHandler = { [weak self] in
            Task { @MainActor in
                self?.connection = nil
                self?.process = nil
            }
        }
        connection.resume()

        self.process = process
        self.connection = connection

        guard let _ = connection.remoteObjectProxyWithErrorHandler({ error in
            NSLog("Stockfish extension communication failed: %@", error.localizedDescription)
        }) as? MSEAnalysisXPCProtocol else {
            connection.invalidate()
            self.connection = nil
            self.process = nil
            throw ClientError.extensionUnavailable
        }
        return connection
    }

    private enum ClientError: LocalizedError {
        case extensionNotFound
        case extensionUnavailable
        case emptyResponse
        case invalidResponse

        var errorDescription: String? {
            switch self {
            case .extensionNotFound:
                return "No compatible Stockfish analysis extension is installed."
            case .extensionUnavailable:
                return "The Stockfish extension could not establish an XPC connection."
            case .emptyResponse:
                return "The extension returned an empty response."
            case .invalidResponse:
                return "The extension returned an incompatible analysis response."
            }
        }
    }
}
