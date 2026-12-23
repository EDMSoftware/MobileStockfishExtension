import ExtensionFoundation
import Foundation

private typealias MSEHostCallback = @convention(c) (
    UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?
) -> Void

@available(iOS 26.0, *)
private extension AppExtensionPoint {
    @Definition
    static var mseHostAnalysis: AppExtensionPoint {
        Name("com.edmundmeyers.mobilestockfish.analysis")
        UserInterface(false)
    }
}

@available(iOS 26.0, *)
@MainActor
private final class MSEHostClient {
    static let shared = MSEHostClient()

    private struct Pending {
        let id: String
        let callback: MSEHostCallback
        let context: UnsafeMutableRawPointer?
    }

    private var pending: Pending?
    private var process: AppExtensionProcess?
    private var connection: NSXPCConnection?
    private var connectionID: UUID?

    func analyze(_ json: String, callback: @escaping MSEHostCallback, context: UnsafeMutableRawPointer?) {
        guard pending == nil else {
            complete(callback, context: context, error: "Another Stockfish analysis is already active.")
            return
        }
        guard let data = json.data(using: .utf8),
              let request = try? JSONDecoder().decode(MSEAnalysisRequest.self, from: data),
              !request.requestID.isEmpty else {
            complete(callback, context: context, error: "Invalid Stockfish analysis request.")
            return
        }
        pending = Pending(id: request.requestID, callback: callback, context: context)
        Task { [self] in
            do {
                let connection = try await ensureConnection()
                guard pending?.id == request.requestID else { return }
                guard let service = connection.remoteObjectProxyWithErrorHandler({ [weak self] error in
                    Task { @MainActor in
                        self?.failConnection(requestID: request.requestID, error: error.localizedDescription)
                    }
                }) as? MSEAnalysisXPCProtocol else {
                    finish(id: request.requestID, error: "Unable to connect to the Stockfish extension.")
                    return
                }
                service.analyze(data) { [weak self] response in
                    Task { @MainActor in
                        guard let json = String(data: response, encoding: .utf8), !json.isEmpty else {
                            self?.finish(id: request.requestID, error: "The Stockfish extension returned an invalid response.")
                            return
                        }
                        self?.finish(id: request.requestID, response: json)
                    }
                }
            } catch {
                finish(id: request.requestID, error: error.localizedDescription)
            }
        }
    }

    private func ensureConnection() async throws -> NSXPCConnection {
        if let connection { return connection }
        let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: .mseHostAnalysis)
        guard let identity = monitor.identities.first else {
            throw NSError(domain: "MobileStockfishHost", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "No compatible Stockfish extension was found."])
        }
        let id = UUID()
        let process = try await AppExtensionProcess(configuration: .init(
            appExtensionIdentity: identity,
            onInterruption: { [weak self] in
                Task { @MainActor in self?.disconnected(id) }
            }
        ))
        let connection = try process.makeXPCConnection()
        connection.remoteObjectInterface = NSXPCInterface(with: MSEAnalysisXPCProtocol.self)
        connection.invalidationHandler = { [weak self] in
            Task { @MainActor in self?.disconnected(id) }
        }
        connection.resume()
        self.process = process
        self.connection = connection
        self.connectionID = id
        return connection
    }

    private func disconnected(_ id: UUID) {
        guard connectionID == id else { return }
        connection?.invalidate()
        connection = nil
        process = nil
        connectionID = nil
        if let pending {
            finish(id: pending.id, error: "The Stockfish extension connection was interrupted.")
        }
    }

    private func failConnection(requestID: String, error: String) {
        guard pending?.id == requestID else { return }
        connectionID = nil
        connection?.invalidate()
        connection = nil
        process = nil
        finish(id: requestID, error: error)
    }

    private func finish(id: String, response: String? = nil, error: String? = nil) {
        guard let pending, pending.id == id else { return }
        self.pending = nil
        if let response {
            response.withCString { pending.callback($0, nil, pending.context) }
        } else {
            complete(pending.callback, context: pending.context, error: error ?? "Stockfish analysis failed.")
        }
    }
}

private func complete(_ callback: MSEHostCallback, context: UnsafeMutableRawPointer?, error: String) {
    error.withCString { callback(nil, $0, context) }
}

@_cdecl("mse_host_analyze")
public func mseHostAnalyze(
    _ request: UnsafePointer<CChar>?,
    _ callback: @escaping @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void,
    _ context: UnsafeMutableRawPointer?
) {
    guard let request else {
        complete(callback, context: context, error: "The Stockfish request is missing.")
        return
    }
    let json = String(cString: request)
    if #available(iOS 26.0, *) {
        Task { @MainActor in
            MSEHostClient.shared.analyze(json, callback: callback, context: context)
        }
    } else {
        complete(callback, context: context, error: "Stockfish analysis requires iOS 26 or later.")
    }
}
