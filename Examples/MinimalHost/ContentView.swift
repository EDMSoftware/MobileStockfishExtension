import SwiftUI
import Observation

@MainActor
@Observable
final class AnalysisViewModel {
    static let startPosition = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

    var fen = startPosition
    var status = "Ready"
    var resultText = "No analysis yet."
    var isAnalyzing = false

    private let client = AnalysisClient()
    private var activeRequestID: String?

    func analyze() {
        guard !isAnalyzing else { return }
        let requestID = UUID().uuidString
        activeRequestID = requestID
        isAnalyzing = true
        status = "Connecting to analysis extension…"
        resultText = ""

        Task {
            defer {
                isAnalyzing = false
                activeRequestID = nil
            }
            do {
                let response = try await client.analyze(
                    MSEAnalysisRequest(requestID: requestID, fen: fen, depth: 12)
                )
                if response.success {
                    status = "Analysis complete"
                    let evaluation: String
                    if let mateIn = response.mateIn {
                        evaluation = "Mate in \(mateIn)"
                    } else if let evaluationCp = response.evaluationCp {
                        evaluation = String(format: "%.2f pawns", Double(evaluationCp) / 100)
                    } else {
                        evaluation = "No score"
                    }
                    resultText = """
                    Best move: \(response.bestMove ?? "none")
                    Evaluation: \(evaluation) (side to move)
                    Depth: \(response.depth)    Nodes: \(response.nodes)
                    Principal variation: \(response.principalVariation.joined(separator: " "))
                    """
                } else {
                    status = "Analysis failed"
                    resultText = "\(response.errorCode?.rawValue ?? "internalError"): \(response.errorMessage ?? "Unknown error")"
                }
            } catch {
                status = "Communication failed"
                resultText = error.localizedDescription
            }
        }
    }

    func stop() {
        guard let activeRequestID else { return }
        do {
            try client.stop(requestID: activeRequestID)
            status = "Stopping analysis…"
        } catch {
            status = "Unable to stop analysis"
            resultText = error.localizedDescription
        }
    }
}

struct ContentView: View {
    @State private var model = AnalysisViewModel()

    var body: some View {
        NavigationStack {
            Form {
                Section("FEN position") {
                    TextEditor(text: $model.fen)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 100)
                        .accessibilityLabel("FEN position")
                }

                Section {
                    HStack {
                        Button("Analyze", action: model.analyze)
                            .disabled(model.isAnalyzing)
                        Button("Stop", action: model.stop)
                            .disabled(!model.isAnalyzing)
                    }
                    LabeledContent("Status", value: model.status)
                }

                Section("Analysis") {
                    Text(model.resultText)
                        .textSelection(.enabled)
                        .font(.system(.body, design: .monospaced))
                }

                Section("Diagnostics") {
                    Text("Host process: \(ProcessInfo.processInfo.processIdentifier)")
                        .font(.footnote.monospaced())
                    Text("Stockfish runs in the separate ExtensionFoundation process.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Mobile Stockfish")
        }
    }
}
