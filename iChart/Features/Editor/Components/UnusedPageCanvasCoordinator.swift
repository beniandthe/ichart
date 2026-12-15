#if canImport(UIKit)
import Foundation

/// Explicit page review requires a current resident-canvas snapshot.
@MainActor
final class UnusedPageCanvasCoordinator {
    enum BlockReason: Equatable {
        case unavailable
        case activeInput
        case pendingInk

        var userMessage: String {
            switch self {
            case .unavailable: return "Wait for the chart to load before deleting pages."
            case .activeInput: return "Finish the current stroke before removing pages."
            case .pendingInk: return "Wait for your ink to save, then tap Check Again."
            }
        }
    }

    enum Preparation: Equatable {
        case ready(Chart)
        case blocked(BlockReason)
    }

    var preparer: ((Chart) -> Preparation)?

    func prepare(latestChart: Chart) -> Preparation {
        preparer?(latestChart) ?? .blocked(.unavailable)
    }
}
#endif
