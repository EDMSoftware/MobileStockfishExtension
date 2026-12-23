import Foundation

private let analysisService = AnalysisService()

@_cdecl("mse_host_analyze")
public func mseHostAnalyze(
    _ request: UnsafePointer<CChar>?,
    _ callback: @escaping @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void,
    _ context: UnsafeMutableRawPointer?
) {
    guard let request, let data = String(validatingUTF8: request)?.data(using: .utf8) else {
        "The Stockfish request is missing or invalid.".withCString { callback(nil, $0, context) }
        return
    }

    analysisService.analyze(data) { response in
        guard let json = String(data: response, encoding: .utf8), !json.isEmpty else {
            "Stockfish returned an invalid response.".withCString { callback(nil, $0, context) }
            return
        }
        json.withCString { callback($0, nil, context) }
    }
}
