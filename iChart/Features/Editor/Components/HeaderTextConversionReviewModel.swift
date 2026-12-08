#if canImport(UIKit)
import Foundation
import SwiftUI

@MainActor
final class HeaderTextConversionReviewModel: ObservableObject {
    enum Phase: Equatable {
        case idle, recognizing, review, noRead, failed(String), stale, cancelled, applied
    }
    typealias Recognizer = @Sendable (Data) async throws -> HeaderTextRecognitionOutput

    let snapshot: HeaderTextConversionSnapshot
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var draft: HeaderTextConversionDraft?
    private let recognize: Recognizer
    private let timeoutNanoseconds: UInt64
    private var generation = UUID()
    private var recognitionTask: Task<Void, Never>?
    private var deadlineTask: Task<Void, Never>?

    init(snapshot: HeaderTextConversionSnapshot,
         recognize: @escaping Recognizer = { try await HeaderHandwritingRecognizer.shared.recognize(drawingData: $0) },
         timeoutNanoseconds: UInt64 = 20_000_000_000) {
        self.snapshot = snapshot
        self.recognize = recognize
        self.timeoutNanoseconds = timeoutNanoseconds
    }

    deinit {
        recognitionTask?.cancel()
        deadlineTask?.cancel()
    }

    func start() {
        guard phase == .idle else { return }
        phase = .recognizing
        let token = UUID()
        generation = token
        let operation = recognize
        let data = snapshot.sourceDrawingData
        recognitionTask = Task { [weak self] in
            do {
                let output = try await operation(data)
                guard !Task.isCancelled else { return }
                self?.complete(output, token: token)
            } catch is CancellationError {
                // A cancelled/stale review never publishes an old result.
            } catch {
                self?.fail(error, token: token)
            }
        }
        let timeout = timeoutNanoseconds
        deadlineTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: timeout) }
            catch { return }
            guard !Task.isCancelled, let self, self.generation == token,
                  self.phase == .recognizing else { return }
            // Do not wait for an OS recognizer that ignores cancellation. The
            // off-main operation may finish later; its generation cannot apply.
            self.generation = UUID()
            self.recognitionTask?.cancel()
            self.phase = .failed("Conversion took too long. Your original header is unchanged. You can return to writing or try again.")
        }
    }

    func retry() {
        switch phase {
        case .noRead, .failed:
            stopTasks()
            draft = nil
            phase = .idle
            start()
        default: break
        }
    }

    func cancel() {
        stopTasks()
        guard phase != .applied else { return }
        draft = nil
        phase = .cancelled
    }

    func invalidate(ifChanged chart: Chart) {
        guard phase != .applied, phase != .cancelled, chart != snapshot.chart else { return }
        stopTasks()
        draft = nil
        phase = .stale
    }

    func assign(lineAt index: Int, to field: HeaderTextConversionField) {
        guard phase == .review, var edited = draft else { return }
        guard edited.assign(lineAt: index, to: field) else { return }
        draft = edited
    }

    func updateText(_ text: String, for field: HeaderTextConversionField) {
        guard phase == .review, var edited = draft else { return }
        edited.updateText(text, for: field)
        draft = edited
    }

    @discardableResult
    func apply(to chart: inout Chart) -> HeaderTextConversionUndo? {
        guard phase == .review, let draft else { return nil }
        guard let undo = HeaderTextConversionPolicy.apply(draft, to: &chart) else {
            invalidate(ifChanged: chart)
            return nil
        }
        stopTasks()
        phase = .applied
        return undo
    }

    private func complete(_ output: HeaderTextRecognitionOutput, token: UUID) {
        guard token == generation, phase == .recognizing else { return }
        deadlineTask?.cancel()
        let proposal = HeaderTextConversionDraft(snapshot: snapshot, recognizedLines: output.lines)
        guard !proposal.recognizedLines.isEmpty else { phase = .noRead; return }
        draft = proposal
        phase = .review
    }

    private func fail(_ error: Error, token: UUID) {
        guard token == generation, phase == .recognizing else { return }
        deadlineTask?.cancel()
        let message = (error as? HeaderHandwritingRecognitionError)?.userMessage
            ?? "The header could not be recognized. Your original handwriting and typed fields are unchanged."
        phase = .failed(message)
    }

    private func stopTasks() {
        generation = UUID()
        recognitionTask?.cancel()
        deadlineTask?.cancel()
        recognitionTask = nil
        deadlineTask = nil
    }
}
#endif
