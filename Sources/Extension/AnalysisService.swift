import Foundation
import os

private let analysisLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "MobileStockfishExtension",
                                    category: "Analysis")

final class AnalysisService: NSObject, MSEAnalysisXPCProtocol {
    private let lock = NSLock()
    private let analysisQueue = DispatchQueue(label: "com.edmundmeyers.mobilestockfish.analysis",
                                              qos: .userInitiated)
    private var engine: OpaquePointer?
    private var activeRequestID: String?
    private var cancelledRequestIDs = Set<String>()
    private var invalidated = false

    func analyze(_ requestData: Data, reply: @escaping (Data) -> Void) {
        guard requestData.count <= 16_384 else {
            replyData(MSEAnalysisResponse(requestID: "", errorCode: .invalidRequest,
                                          errorMessage: "The request exceeds the 16 KiB limit."),
                      reply: reply)
            return
        }

        let request: MSEAnalysisRequest
        do {
            request = try JSONDecoder().decode(MSEAnalysisRequest.self, from: requestData)
        } catch {
            replyData(MSEAnalysisResponse(requestID: "", errorCode: .invalidRequest,
                                          errorMessage: "The request is not valid versioned analysis data."),
                      reply: reply)
            return
        }

        guard request.version == MSEAnalysisRequest.currentVersion else {
            replyData(MSEAnalysisResponse(requestID: request.requestID, errorCode: .unsupportedVersion,
                                          errorMessage: "Only analysis protocol version 1 is supported."),
                      reply: reply)
            return
        }
        guard !request.requestID.isEmpty, request.requestID.utf8.count <= 128,
              !request.fen.isEmpty, request.fen.utf8.count <= 256,
              (1...64).contains(request.depth), (1...3).contains(request.multiPV),
              request.timeLimitMilliseconds.map({ (1...120_000).contains($0) }) ?? true else {
            replyData(MSEAnalysisResponse(requestID: request.requestID, errorCode: .invalidRequest,
                                          errorMessage: "Use a request ID, a FEN, depth 1–64, MultiPV 1–3, and an optional time limit from 1–120000 ms."),
                      reply: reply)
            return
        }

        lock.lock()
        if invalidated {
            lock.unlock()
            replyData(MSEAnalysisResponse(requestID: request.requestID, errorCode: .engineUnavailable,
                                          errorMessage: "The extension is shutting down."),
                      reply: reply)
            return
        }
        guard activeRequestID == nil else {
            lock.unlock()
            replyData(MSEAnalysisResponse(requestID: request.requestID, errorCode: .engineBusy,
                                          errorMessage: "Another analysis request is active."),
                      reply: reply)
            return
        }
        activeRequestID = request.requestID
        lock.unlock()

        analysisQueue.async { [weak self] in
            self?.run(request, reply: reply)
        }
    }

    func stop(_ requestID: String) {
        lock.lock()
        guard activeRequestID == requestID else {
            lock.unlock()
            return
        }
        cancelledRequestIDs.insert(requestID)
        let activeEngine = engine
        lock.unlock()

        if let activeEngine {
            mse_engine_stop(activeEngine)
        }
    }

    func invalidate() {
        lock.lock()
        invalidated = true
        if let activeRequestID {
            cancelledRequestIDs.insert(activeRequestID)
        }
        let activeEngine = engine
        lock.unlock()

        if let activeEngine {
            mse_engine_stop(activeEngine)
        }
        analysisQueue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let engine = self.engine
            self.engine = nil
            self.lock.unlock()
            if let engine {
                mse_engine_destroy(engine)
            }
        }
    }

    private func run(_ request: MSEAnalysisRequest, reply: @escaping (Data) -> Void) {
        defer {
            lock.lock()
            activeRequestID = nil
            cancelledRequestIDs.remove(request.requestID)
            lock.unlock()
        }

        guard !isCancelled(request.requestID) else {
            deliver(MSEAnalysisResponse(requestID: request.requestID, errorCode: .analysisCancelled,
                                        errorMessage: "Analysis was cancelled."),
                    reply: reply)
            return
        }

        if engine == nil {
            guard let networkURL = Bundle.main.url(forResource: "nn-1a298aa575a0", withExtension: "nnue") else {
                deliver(MSEAnalysisResponse(requestID: request.requestID, errorCode: .networkUnavailable,
                                            errorMessage: "The Stockfish NNUE network is missing from the extension bundle."),
                        reply: reply)
                return
            }

            var createdEngine: OpaquePointer?
            var errorBuffer = [CChar](repeating: 0, count: 1024)
            let status = networkURL.path.withCString { networkPath in
                errorBuffer.withUnsafeMutableBufferPointer { buffer in
                    mse_engine_create(networkPath, &createdEngine, buffer.baseAddress, buffer.count)
                }
            }
            guard status == MSEngineStatusSuccess, let createdEngine else {
                let code: MSEAnalysisErrorCode = status == MSEngineStatusNetworkUnavailable
                    ? .networkUnavailable : .engineInitializationFailed
                let message = String(cString: errorBuffer)
                deliver(MSEAnalysisResponse(requestID: request.requestID, errorCode: code,
                                            errorMessage: message.isEmpty ? "Stockfish initialization failed." : message),
                        reply: reply)
                return
            }

            lock.lock()
            engine = createdEngine
            let shouldStop = invalidated || cancelledRequestIDs.contains(request.requestID)
            lock.unlock()
            if shouldStop {
                mse_engine_stop(createdEngine)
            }

            analysisLogger.info("Stockfish initialized in extension process \(ProcessInfo.processInfo.processIdentifier).")
        }

        guard let engine else {
            deliver(MSEAnalysisResponse(requestID: request.requestID, errorCode: .engineInitializationFailed,
                                        errorMessage: "The Stockfish engine is unavailable."),
                    reply: reply)
            return
        }
        guard !isCancelled(request.requestID) else {
            deliver(MSEAnalysisResponse(requestID: request.requestID, errorCode: .analysisCancelled,
                                        errorMessage: "Analysis was cancelled."),
                    reply: reply)
            return
        }

        lock.lock()
        guard !invalidated, activeRequestID == request.requestID,
              !cancelledRequestIDs.contains(request.requestID) else {
            lock.unlock()
            deliver(MSEAnalysisResponse(requestID: request.requestID, errorCode: .analysisCancelled,
                                        errorMessage: "Analysis was cancelled."),
                    reply: reply)
            return
        }
        mse_engine_begin_request(engine)
        lock.unlock()

        analysisLogger.info("Analysis request \(request.requestID, privacy: .public) received in process \(ProcessInfo.processInfo.processIdentifier).")
        var result = MSEngineResult()
        var bestMoveBuffer = [CChar](repeating: 0, count: 16)
        var principalVariationBuffer = [CChar](repeating: 0, count: 4096)
        var errorBuffer = [CChar](repeating: 0, count: 1024)
        let status = request.fen.withCString { fen in
            bestMoveBuffer.withUnsafeMutableBufferPointer { bestMove in
                principalVariationBuffer.withUnsafeMutableBufferPointer { principalVariation in
                    errorBuffer.withUnsafeMutableBufferPointer { error in
                        mse_engine_analyze(engine, fen, Int32(request.depth), Int32(request.multiPV),
                                           Int32(request.timeLimitMilliseconds ?? 0), &result,
                                           bestMove.baseAddress, bestMove.count,
                                           principalVariation.baseAddress, principalVariation.count,
                                           error.baseAddress, error.count)
                    }
                }
            }
        }

        guard status == MSEngineStatusSuccess else {
            let code: MSEAnalysisErrorCode
            switch status {
            case MSEngineStatusInvalidFEN:
                code = .invalidFEN
            case MSEngineStatusCancelled:
                code = .analysisCancelled
            case MSEngineStatusNetworkUnavailable:
                code = .networkUnavailable
            case MSEngineStatusInitializationFailed:
                code = .engineInitializationFailed
            case MSEngineStatusInvalidArgument:
                code = .invalidRequest
            case MSEngineStatusNoBestMove:
                code = .noLegalMove
            default:
                code = .internalError
            }
            let message = String(cString: errorBuffer)
            deliver(MSEAnalysisResponse(requestID: request.requestID, errorCode: code,
                                        errorMessage: message.isEmpty ? "Stockfish analysis failed." : message),
                    reply: reply)
            return
        }

        let count = mse_engine_variation_count(engine)
        guard count > 0, count <= request.multiPV else {
            deliver(MSEAnalysisResponse(requestID: request.requestID, errorCode: .internalError,
                                        errorMessage: "Stockfish returned an incomplete ranked analysis."),
                    reply: reply)
            return
        }
        var variations: [MSEAnalysisVariation] = []
        for index in 0..<count {
            var lineResult = MSEngineResult()
            var lineBuffer = [CChar](repeating: 0, count: 4096)
            let lineStatus = lineBuffer.withUnsafeMutableBufferPointer { buffer in
                mse_engine_get_variation(engine, index, &lineResult, buffer.baseAddress, buffer.count)
            }
            guard lineStatus == MSEngineStatusSuccess else {
                deliver(MSEAnalysisResponse(requestID: request.requestID, errorCode: .internalError,
                                            errorMessage: "Stockfish returned an invalid ranked variation."),
                        reply: reply)
                return
            }
            variations.append(MSEAnalysisVariation(
                evaluationCp: lineResult.hasEvaluationCp == 1 ? Int(lineResult.evaluationCp) : nil,
                mateIn: lineResult.hasMateIn == 1 ? Int(lineResult.mateIn) : nil,
                depth: Int(lineResult.depth),
                nodes: lineResult.nodes,
                principalVariation: String(cString: lineBuffer).split(whereSeparator: \.isWhitespace).map(String.init)
            ))
        }
        let pv = variations[0].principalVariation
        let response = MSEAnalysisResponse(
            requestID: request.requestID,
            bestMove: String(cString: bestMoveBuffer),
            evaluationCp: result.hasEvaluationCp == 1 ? Int(result.evaluationCp) : nil,
            mateIn: result.hasMateIn == 1 ? Int(result.mateIn) : nil,
            depth: Int(result.depth),
            nodes: result.nodes,
            principalVariation: pv,
            variations: variations
        )
        analysisLogger.info("Analysis request \(request.requestID, privacy: .public) completed.")
        deliver(response, reply: reply)
    }

    private func isCancelled(_ requestID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return invalidated || cancelledRequestIDs.contains(requestID)
    }

    private func deliver(_ response: MSEAnalysisResponse, reply: @escaping (Data) -> Void) {
        lock.lock()
        let shouldReply = !invalidated
        lock.unlock()
        guard shouldReply else { return }
        replyData(response, reply: reply)
    }

    private func replyData(_ response: MSEAnalysisResponse, reply: @escaping (Data) -> Void) {
        do {
            reply(try JSONEncoder().encode(response))
        } catch {
            analysisLogger.error("Unable to serialize analysis response: \(error.localizedDescription, privacy: .public)")
            reply(Data())
        }
    }
}
