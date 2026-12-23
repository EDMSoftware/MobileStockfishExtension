import Foundation

public enum MSEAnalysisErrorCode: String, Codable, Sendable {
    case unsupportedVersion
    case invalidRequest
    case invalidFEN
    case engineInitializationFailed
    case networkUnavailable
    case analysisCancelled
    case engineBusy
    case engineUnavailable
    case noLegalMove
    case internalError
}

public struct MSEAnalysisRequest: Codable, Sendable {
    public static let currentVersion = 1

    public let version: Int
    public let requestID: String
    public let fen: String
    public let depth: Int
    public let multiPV: Int
    public let timeLimitMilliseconds: Int?

    public init(
        requestID: String,
        fen: String,
        depth: Int,
        multiPV: Int = 1,
        timeLimitMilliseconds: Int? = nil
    ) {
        self.version = Self.currentVersion
        self.requestID = requestID
        self.fen = fen
        self.depth = depth
        self.multiPV = multiPV
        self.timeLimitMilliseconds = timeLimitMilliseconds
    }
}

public struct MSEAnalysisVariation: Codable, Sendable {
    public let evaluationCp: Int?
    public let mateIn: Int?
    public let depth: Int
    public let nodes: UInt64
    public let principalVariation: [String]

    public init(evaluationCp: Int?, mateIn: Int?, depth: Int, nodes: UInt64, principalVariation: [String]) {
        self.evaluationCp = evaluationCp
        self.mateIn = mateIn
        self.depth = depth
        self.nodes = nodes
        self.principalVariation = principalVariation
    }
}

public struct MSEAnalysisResponse: Codable, Sendable {
    public let version: Int
    public let requestID: String
    public let success: Bool
    public let bestMove: String?
    public let evaluationCp: Int?
    public let mateIn: Int?
    public let evaluationPerspective: String
    public let depth: Int
    public let nodes: UInt64
    public let principalVariation: [String]
    public let variations: [MSEAnalysisVariation]?
    public let errorCode: MSEAnalysisErrorCode?
    public let errorMessage: String?

    public init(
        requestID: String,
        bestMove: String? = nil,
        evaluationCp: Int? = nil,
        mateIn: Int? = nil,
        depth: Int = 0,
        nodes: UInt64 = 0,
        principalVariation: [String] = [],
        variations: [MSEAnalysisVariation]? = nil,
        errorCode: MSEAnalysisErrorCode? = nil,
        errorMessage: String? = nil
    ) {
        self.version = MSEAnalysisRequest.currentVersion
        self.requestID = requestID
        self.success = errorCode == nil
        self.bestMove = bestMove
        self.evaluationCp = evaluationCp
        self.mateIn = mateIn
        self.evaluationPerspective = "sideToMove"
        self.depth = depth
        self.nodes = nodes
        self.principalVariation = principalVariation
        self.variations = variations
        self.errorCode = errorCode
        self.errorMessage = errorMessage
    }
}

@objc(MSEAnalysisXPCProtocol)
public protocol MSEAnalysisXPCProtocol {
    func analyze(_ requestData: Data, reply: @escaping (Data) -> Void)
    func stop(_ requestID: String)
}

public enum MSEExtensionPoint {
    public static let name: StaticString = "com.edmundmeyers.mobilestockfish.analysis"
    public static let hostBundleIdentifier: StaticString = "com.edmundmeyers.mobilestockfish.minimalhost"
}
