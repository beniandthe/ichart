// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "iChart",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "iChart",
            targets: ["iChart"]
        )
    ],
    targets: [
        .target(
            name: "iChart",
            path: "iChart",
            exclude: [
                "App",
                "Features/Editor",
                "Features/RecognitionStudy",
                "Features/Library/LibraryView.swift",
                "Features/Library/LibraryChartHelp.swift",
                "Features/Library/LibraryOperationalHelp.swift",
                "Features/Library/LibrarySettingsHelp.swift",
                "Features/Library/PDFEditableChartReviewView.swift",
                "Features/Library/PDFImportView.swift",
                "Features/Library/SetlistsView.swift",
                "Resources",
                "Shared/ChartFontPreset+SwiftUI.swift"
            ]
        ),
        .testTarget(
            name: "iChartTests",
            dependencies: ["iChart"],
            path: "iChartTests",
            exclude: [
                "Fixtures"
            ]
        )
    ]
)
