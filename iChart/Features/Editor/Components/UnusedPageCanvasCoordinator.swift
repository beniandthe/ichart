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
            case .unavailable: return "Page removal is unavailable until the canvas is ready."
            case .activeInput: return "Finish the current stroke before removing a page."
            case .pendingInk: return "Let the current ink update finish, then check pages again."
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
