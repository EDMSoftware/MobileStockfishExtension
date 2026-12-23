import Foundation
import XCTest

final class NativeAdapterTests: XCTestCase {
    private let startPosition = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
    private var engine: OpaquePointer?

    override func setUpWithError() throws {
        guard let network = Bundle(for: Self.self).url(forResource: "nn-1a298aa575a0", withExtension: "nnue") else {
            throw XCTSkip("Stockfish NNUE test resource was not packaged.")
        }

        var created: OpaquePointer?
        var error = [CChar](repeating: 0, count: 1024)
        let status = network.path.withCString { path in
            error.withUnsafeMutableBufferPointer { buffer in
                mse_engine_create(path, &created, buffer.baseAddress, buffer.count)
            }
        }
        guard status == MSEngineStatusSuccess, let created else {
            throw NSError(domain: "NativeAdapterTests", code: Int(status.rawValue),
                          userInfo: [NSLocalizedDescriptionKey: String(cString: error)])
        }
        engine = created
    }

    override func tearDownWithError() throws {
        if let engine {
            mse_engine_destroy(engine)
            self.engine = nil
        }
    }

    func testStartingPositionReturnsMoveEvaluationAndPrincipalVariation() throws {
        let response = analyze(fen: startPosition, depth: 8)

        XCTAssertEqual(response.status, MSEngineStatusSuccess, response.error)
        XCTAssertTrue(response.bestMove.range(of: "^[a-h][1-8][a-h][1-8][qrbn]?$",
                                               options: .regularExpression) != nil)
        XCTAssertGreaterThan(response.result.depth, 0)
        XCTAssertGreaterThan(response.result.nodes, 0)
        XCTAssertTrue(response.result.hasEvaluationCp == 1 || response.result.hasMateIn == 1)
        XCTAssertEqual(response.bestMove, response.principalVariation.split(separator: " ").first.map(String.init))
    }

    func testInvalidFENIsRejected() {
        let response = analyze(fen: "not a FEN", depth: 4)
        XCTAssertEqual(response.status, MSEngineStatusInvalidFEN)
        XCTAssertFalse(response.error.isEmpty)
    }

    func testMultipleVariationsAreRankedAndResetForTheNextRequest() {
        let response = analyze(fen: startPosition, depth: 6, multiPV: 3)
        XCTAssertEqual(response.status, MSEngineStatusSuccess, response.error)
        XCTAssertEqual(mse_engine_variation_count(engine), 3)
        var firstMoves = Set<String>()
        for index in 0..<3 {
            var result = MSEngineResult()
            var variation = [CChar](repeating: 0, count: 4096)
            let status = variation.withUnsafeMutableBufferPointer {
                mse_engine_get_variation(engine, Int32(index), &result, $0.baseAddress, $0.count)
            }
            XCTAssertEqual(status, MSEngineStatusSuccess)
            let first = String(cString: variation).split(separator: " ").first.map(String.init)
            if let first { firstMoves.insert(first) }
            if index == 0 { XCTAssertEqual(first, response.bestMove) }
            XCTAssertEqual(result.hasEvaluationCp + result.hasMateIn, 1)
        }
        XCTAssertEqual(firstMoves.count, 3)
        XCTAssertEqual(analyze(fen: startPosition, depth: 4).status, MSEngineStatusSuccess)
        XCTAssertEqual(mse_engine_variation_count(engine), 1)
    }

    func testFewerLegalMovesReturnOnlyAvailableVariations() {
        let response = analyze(fen: "7k/8/5K2/6Q1/8/8/8/8 b - - 0 1", depth: 4, multiPV: 3)
        XCTAssertEqual(response.status, MSEngineStatusSuccess, response.error)
        XCTAssertEqual(mse_engine_variation_count(engine), 1)
    }

    func testTimeLimitedSearchReturnsCompleteVariations() {
        for fen in [startPosition, "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2"] {
            let response = analyze(fen: fen, depth: 64, multiPV: 3, timeLimitMilliseconds: 3000)
            XCTAssertEqual(response.status, MSEngineStatusSuccess, response.error)
            XCTAssertEqual(mse_engine_variation_count(engine), 3)
        }
    }

    func testCheckmatePositionHasNoBestMove() {
        let response = analyze(fen: "7k/6Q1/5K2/8/8/8/8/8 b - - 0 1", depth: 4)
        XCTAssertEqual(response.status, MSEngineStatusNoBestMove)
    }

    func testAnalysisCanBeStopped() {
        let finished = expectation(description: "cancelled search completes")
        DispatchQueue.global(qos: .userInitiated).async {
            let response = self.analyze(fen: self.startPosition, depth: 64)
            XCTAssertEqual(response.status, MSEngineStatusCancelled, response.error)
            finished.fulfill()
        }
        Thread.sleep(forTimeInterval: 0.05)
        if let engine {
            mse_engine_stop(engine)
        }
        wait(for: [finished], timeout: 10)
    }

    func testRepeatedEngineInitializationAndShutdown() throws {
        if let engine {
            mse_engine_destroy(engine)
            self.engine = nil
        }
        guard let network = Bundle(for: Self.self).url(forResource: "nn-1a298aa575a0", withExtension: "nnue") else {
            throw XCTSkip("Stockfish NNUE test resource was not packaged.")
        }
        for _ in 0..<2 {
            var engine: OpaquePointer?
            var error = [CChar](repeating: 0, count: 1024)
            let status = network.path.withCString { path in
                error.withUnsafeMutableBufferPointer { buffer in
                    mse_engine_create(path, &engine, buffer.baseAddress, buffer.count)
                }
            }
            XCTAssertEqual(status, MSEngineStatusSuccess, String(cString: error))
            mse_engine_destroy(engine)
        }
    }

    func testAnalysisProtocolRoundTripsVersionedRequest() throws {
        let request = MSEAnalysisRequest(
            requestID: "unit-test",
            fen: startPosition,
            depth: 12
        )
        let encoded = try JSONEncoder().encode(request)
        let decoded = try JSONDecoder().decode(MSEAnalysisRequest.self, from: encoded)
        XCTAssertEqual(decoded.version, MSEAnalysisRequest.currentVersion)
        XCTAssertEqual(decoded.requestID, request.requestID)
        XCTAssertEqual(decoded.fen, request.fen)
        XCTAssertEqual(decoded.multiPV, 1)

        let response = MSEAnalysisResponse(
            requestID: request.requestID,
            bestMove: "e2e4",
            evaluationCp: 24,
            depth: 12,
            nodes: 1000,
            principalVariation: ["e2e4", "e7e5"]
        )
        let decodedResponse = try JSONDecoder().decode(
            MSEAnalysisResponse.self,
            from: JSONEncoder().encode(response)
        )
        XCTAssertEqual(decodedResponse.bestMove, "e2e4")
        XCTAssertEqual(decodedResponse.evaluationCp, 24)
        XCTAssertEqual(decodedResponse.principalVariation, ["e2e4", "e7e5"])
    }

    private func analyze(fen: String, depth: Int, multiPV: Int = 1, timeLimitMilliseconds: Int = 0)
        -> (status: MSEngineStatus, bestMove: String,
                                                       principalVariation: String, result: MSEngineResult,
                                                       error: String) {
        guard let engine else {
            return (MSEngineStatusInitializationFailed, "", "", MSEngineResult(), "Engine not initialized.")
        }
        var result = MSEngineResult()
        var bestMove = [CChar](repeating: 0, count: 16)
        var pv = [CChar](repeating: 0, count: 4096)
        var error = [CChar](repeating: 0, count: 1024)
        mse_engine_begin_request(engine)
        let status = fen.withCString { position in
            bestMove.withUnsafeMutableBufferPointer { bestBuffer in
                pv.withUnsafeMutableBufferPointer { pvBuffer in
                    error.withUnsafeMutableBufferPointer { errorBuffer in
                        mse_engine_analyze(engine, position, Int32(depth), Int32(multiPV), Int32(timeLimitMilliseconds), &result,
                                           bestBuffer.baseAddress, bestBuffer.count,
                                           pvBuffer.baseAddress, pvBuffer.count,
                                           errorBuffer.baseAddress, errorBuffer.count)
                    }
                }
            }
        }
        return (
            status,
            String(cString: bestMove),
            String(cString: pv),
            result,
            String(cString: error)
        )
    }
}
