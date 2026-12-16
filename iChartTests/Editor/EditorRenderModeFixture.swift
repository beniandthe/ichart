#if canImport(UIKit) && canImport(PencilKit)
import Foundation
@testable import iChart

/// PencilKit's replica data can cross the persistent preferences limit during
/// the full suite. Put the fixture's input mode in the process-only argument
/// domain so a preferences reload cannot switch modes while writing.
@MainActor
enum EditorRenderModeFixture {
    static func install(manual: Bool) -> @MainActor () -> Void {
        let defaults = IChartStorageNamespace.defaults
        let domain = UserDefaults.argumentDomain
        let key = ChordInkWorkflowSettings.manualRenderWithPreviewKey
        var arguments = defaults.volatileDomain(forName: domain)
        let previous = arguments.updateValue(manual, forKey: key)
        defaults.setVolatileDomain(arguments, forName: domain)
        return {
            var current = defaults.volatileDomain(forName: domain)
            current[key] = previous
            defaults.setVolatileDomain(current, forName: domain)
        }
    }
}
#endif
