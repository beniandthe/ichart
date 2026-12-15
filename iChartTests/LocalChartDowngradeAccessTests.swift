import XCTest
@testable import iChart

@MainActor
final class LocalChartDowngradeAccessTests: XCTestCase {
    private final class RecordingRepository: ChartRepository {
        var snapshots: [ChartLibrarySnapshot] = []

        func loadSnapshot() throws -> ChartLibrarySnapshot? { snapshots.last }
        func saveSnapshot(_ snapshot: ChartLibrarySnapshot) throws { snapshots.append(snapshot) }
    }

    #if DEBUG
    func testBasicPreviewMasksProWithoutSavingOrChangingActualAccess() async throws {
        for policy in [IChartProductAccessPolicy.freeAllFeatures, .paidSubscription] {
            for layout in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
                let actual = AppEntitlements(subscription: .activePro(), accessPolicy: policy)
                let repo = RecordingRepository()
                var charts = (1...6).map { Chart.blank(title: "Saved \($0)", layoutStyle: layout) }
                charts[0].stylePreset = .gigSheet
                let store = ChartLibraryStore(charts: charts, entitlements: actual, repository: repo)
                let original = store.snapshot
                var notified = false
                store.onSnapshotSaved = { _ in notified = true }
                XCTAssertFalse(store.previewAsBasic)
                store.previewAsBasic = true
                XCTAssertEqual(store.snapshot, original)
                XCTAssertEqual(store.entitlements, actual)
                XCTAssertEqual(store.subscriptionState, actual.subscription)
                XCTAssertFalse(notified)
                XCTAssertTrue(repo.snapshots.isEmpty)
                XCTAssertEqual(store.localChartLimit, 5)
                XCTAssertFalse(store.canCreateChart)
                XCTAssertFalse(store.featureEntitlements.canUsePremiumFonts)
                XCTAssertTrue(store.canUse(.pdfExport))
                for feature: EntitledFeature in [.penSettings, .sheetStyles, .editablePDF, .projects, .cloudBackup, .forums] {
                    XCTAssertFalse(store.canUse(feature))
                    XCTAssertTrue(store.entitlements.includes(feature))
                }
                let converted = await store.saveConvertedPDFChart(Chart.blank(title: "PDF", layoutStyle: layout))
                XCTAssertFalse(converted)
                XCTAssertTrue(repo.snapshots.isEmpty)
                #if canImport(UIKit)
                let choice = FreeInkPenSettings(style: .fountainPen, width: 4, stabilization: 0.8)
                XCTAssertEqual(choice.forNewStrokes(using: store.featureEntitlements), FreeInkPenSettings())
                #endif
                XCTAssertTrue(store.renameChart(id: charts[0].id, to: "Edited while previewing"))
                let saved = try XCTUnwrap(repo.snapshots.last)
                XCTAssertEqual(saved.entitlements, actual)
                XCTAssertEqual(saved.charts.first?.stylePreset, .gigSheet)
                XCTAssertEqual(saved.charts.first?.title, "Edited while previewing")
                let reopened = ChartLibraryStore(snapshot: saved)
                XCTAssertFalse(reopened.previewAsBasic)
                XCTAssertTrue(reopened.canUse(.penSettings))
                let writes = repo.snapshots.count
                store.previewAsBasic = false
                XCTAssertEqual(repo.snapshots.count, writes)
                XCTAssertEqual(store.featureEntitlements, actual)
                XCTAssertTrue(store.canCreateChart)
                #if canImport(UIKit)
                XCTAssertEqual(choice.forNewStrokes(using: store.featureEntitlements), choice)
                #endif
            }
        }
    }

    func testBasicPreviewTracksLiveAccessWithoutRestoringStaleProOrGrantingPro() {
        let store = ChartLibraryStore(charts: [], entitlements: AppEntitlements(
            subscription: .activePro(), accessPolicy: .freeAllFeatures))
        store.previewAsBasic = true
        store.applyAccessPolicy(.paidSubscription)
        store.applySubscriptionState(.proExpired())
        store.previewAsBasic = false
        XCTAssertFalse(store.canUse(.penSettings))
        XCTAssertEqual(store.subscriptionState.status, .proExpired)

        store.previewAsBasic = true
        store.applySubscriptionState(.activePro())
        XCTAssertFalse(store.canUse(.penSettings))
        XCTAssertTrue(store.entitlements.canSyncPDFSetlists)
        store.previewAsBasic = false
        XCTAssertTrue(store.canUse(.penSettings))
        store.applyAccessPolicy(.betaBasic)
        store.previewAsBasic = true
        store.previewAsBasic = false
        XCTAssertFalse(store.canUse(.penSettings))
    }
    #endif

    func testExpiredPaidProKeepsEverySavedChartEditableAboveBasicCapacity() throws {
        let charts = [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet].flatMap { style in
            (1...3).map { Chart.blank(title: "Saved \(style.rawValue) \($0)", layoutStyle: style) }
        }
        let repository = RecordingRepository()
        let store = ChartLibraryStore(charts: charts,
            entitlements: AppEntitlements(subscription: .activePro(), accessPolicy: .paidSubscription),
            selectedChartID: charts.last?.id, repository: repository)

        store.applySubscriptionState(.proExpired())

        XCTAssertEqual(store.charts, charts, "Downgrading must not remove or rewrite saved charts")
        XCTAssertEqual(store.localChartLimit, 5)
        XCTAssertTrue(store.canUse(.pdfExport))
        XCTAssertFalse(store.canCreateChart)
        XCTAssertFalse(store.createBlankChart())
        XCTAssertFalse(store.createPreparedChart(Chart.blank(title: "New prepared chart")))
        XCTAssertNil(store.duplicateChart(id: charts[0].id))

        for chart in charts {
            let binding = try XCTUnwrap(store.editorBinding(for: chart.id))
            var edited = binding.wrappedValue
            edited.title += " edited"
            binding.wrappedValue = edited
            XCTAssertEqual(store.charts.first { $0.id == chart.id }, edited)
        }

        XCTAssertEqual(store.charts.map(\.id), charts.map(\.id))
        XCTAssertEqual(store.selectedChartID, charts.last?.id)
        let saved = try XCTUnwrap(repository.snapshots.last)
        XCTAssertEqual(saved.charts, store.charts)
        XCTAssertEqual(saved.charts.count, 6)
    }

    func testUnavailableBillingAndVoluntaryBetaBasicAlsoKeepOverCapacityChartsOpen() throws {
        let policies: [AppEntitlements] = [
            AppEntitlements(subscription: .basic, accessPolicy: .paidSubscription),
            AppEntitlements(subscription: .unavailable, accessPolicy: .paidSubscription),
            AppEntitlements(subscription: .basic, accessPolicy: .betaBasic)
        ]
        for entitlements in policies {
            let charts = (1...(AppEntitlements.recommendedBasicChartLimit + 1)).map { Chart.blank(title: "Retained \($0)") }
            let store = ChartLibraryStore(charts: charts, entitlements: entitlements)
            XCTAssertFalse(store.canCreateChart)
            XCTAssertEqual(store.charts, charts)
            for chart in charts {
                let binding = try XCTUnwrap(store.editorBinding(for: chart.id))
                XCTAssertEqual(binding.wrappedValue, chart)
                var edited = binding.wrappedValue
                edited.title += " edited"
                binding.wrappedValue = edited
                XCTAssertEqual(store.charts.first { $0.id == chart.id }, edited)
            }
            XCTAssertEqual(store.charts.map(\.id), charts.map(\.id))
        }
    }

    func testBasicCapacityOnlyBlocksNewChartsAndDuplicatesWhenAllFiveSlotsAreUsed() {
        let existing = (1...4).map { Chart.blank(title: "Saved \($0)") }
        let store = ChartLibraryStore(charts: existing,
            entitlements: AppEntitlements(subscription: .basic, accessPolicy: .paidSubscription))

        XCTAssertNotNil(store.duplicateChart(id: existing[0].id))
        XCTAssertEqual(store.charts.count, 5)
        XCTAssertFalse(store.canCreateChart)
        XCTAssertFalse(store.createBlankChart(layoutStyle: .rhythmSectionSheet))
        XCTAssertNil(store.duplicateChart(id: existing[1].id))
        XCTAssertTrue(store.renameChart(id: existing[1].id, to: "Still editable"))
        XCTAssertEqual(store.charts.first { $0.id == existing[1].id }?.title, "Still editable")
    }

    func testBasicAdmitsFourthAndFifthChartsAndRejectsEverySixthChartPathInBothStyles() {
        for policy in [IChartProductAccessPolicy.paidSubscription, .betaBasic] {
            for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
                let existing = (1...3).map { Chart.blank(title: "Saved \($0)", layoutStyle: style) }
                let repository = RecordingRepository()
                let store = ChartLibraryStore(charts: existing,
                    entitlements: AppEntitlements(subscription: .basic, accessPolicy: policy), repository: repository)

                XCTAssertTrue(store.createBlankChart(layoutStyle: style))
                XCTAssertEqual(store.charts.count, 4)
                XCTAssertTrue(store.canCreateChart)
                var prepared = Chart.blank(title: "Prepared fifth", layoutStyle: style)
                prepared.stylePreset = .basicDefault(for: style)
                XCTAssertTrue(prepared.hasCompletedInitialSetup)
                XCTAssertTrue(store.createPreparedChart(prepared))
                XCTAssertEqual(store.charts.count, 5)
                XCTAssertFalse(store.canCreateChart)
                let savedAtCapacity = store.charts
                let selectedAtCapacity = store.selectedChartID
                let writesAtCapacity = repository.snapshots.count

                XCTAssertFalse(store.createBlankChart(layoutStyle: style))
                var sixth = Chart.blank(title: "Blocked sixth", layoutStyle: style)
                sixth.stylePreset = .basicDefault(for: style)
                XCTAssertFalse(store.createPreparedChart(sixth))
                XCTAssertNil(store.duplicateChart(id: existing[0].id))
                XCTAssertEqual(store.charts, savedAtCapacity)
                XCTAssertEqual(store.selectedChartID, selectedAtCapacity)
                XCTAssertEqual(repository.snapshots.count, writesAtCapacity,
                    "Rejected additions must not persist a changed library or selection")
                XCTAssertTrue(store.canUse(.pdfExport))
                XCTAssertNotNil(store.editorBinding(for: existing[0].id))
                XCTAssertFalse(store.canUse(.projects))
            }
        }
    }

    func testDowngradePreservesProjectMembershipReadOnlyWhileItsChartsRemainEditable() throws {
        let charts = (1...4).map { Chart.blank(title: "Part \($0)") }
        let store = ChartLibraryStore(charts: charts,
            entitlements: AppEntitlements(subscription: .activePro(), accessPolicy: .paidSubscription))
        let projectID = try XCTUnwrap(store.createProject(title: "Saved song", chartIDs: charts.prefix(2).map(\.id)))
        let originalProjects = store.projects

        store.applySubscriptionState(.proExpired())

        let project = try XCTUnwrap(store.projects.first)
        XCTAssertEqual(store.charts(in: project).map(\.id), Array(charts.prefix(2)).map(\.id))
        XCTAssertFalse(store.canUse(.projects))
        XCTAssertNil(store.createProject(title: "New project"))
        XCTAssertFalse(store.renameProject(id: projectID, to: "Renamed"))
        XCTAssertFalse(store.deleteProject(id: projectID))
        XCTAssertFalse(store.addChartToProject(chartID: charts[2].id, projectID: projectID))
        XCTAssertFalse(store.removeChartFromProject(chartID: charts[0].id, projectID: projectID))
        XCTAssertNil(store.duplicateChart(id: charts[0].id, projectID: projectID))
        XCTAssertFalse(store.createBlankChart(projectID: projectID))
        XCTAssertEqual(store.projects, originalProjects)

        let binding = try XCTUnwrap(store.editorBinding(for: charts[0].id))
        var edited = binding.wrappedValue
        edited.title = "Edited retained part"
        binding.wrappedValue = edited
        XCTAssertEqual(store.charts(in: project).first?.title, edited.title)
        XCTAssertEqual(store.projects, originalProjects)
    }

    func testBasicCannotAdmitEditablePDFConversionEvenBelowItsChartCapacity() async throws {
        let denied: [AppEntitlements] = [
            AppEntitlements(subscription: .basic, accessPolicy: .paidSubscription),
            AppEntitlements(subscription: .proExpired(), accessPolicy: .paidSubscription),
            AppEntitlements(subscription: .unavailable, accessPolicy: .paidSubscription),
            AppEntitlements(subscription: .basic, accessPolicy: .betaBasic)
        ]
        for entitlements in denied {
            let existing = Chart.blank(title: "Existing chart")
            let repository = RecordingRepository()
            let store = ChartLibraryStore(charts: [existing], entitlements: entitlements,
                selectedChartID: existing.id, repository: repository)
            let converted = try preparedPDFChart()

            XCTAssertTrue(store.canCreateChart, "The PDF gate is separate from ordinary chart capacity")
            let didSave = await store.saveConvertedPDFChart(converted)

            XCTAssertFalse(didSave)
            XCTAssertEqual(store.charts, [existing])
            XCTAssertEqual(store.selectedChartID, existing.id)
            XCTAssertTrue(repository.snapshots.isEmpty, "An unauthorized draft must never enter a persisted snapshot")
        }
    }

    func testPDFConversionRechecksAccessAfterReviewAndAllowsSameDraftAfterProReturns() async throws {
        let existing = Chart.blank(title: "Existing chart")
        let repository = RecordingRepository()
        let store = ChartLibraryStore(charts: [existing],
            entitlements: AppEntitlements(subscription: .activePro(), accessPolicy: .paidSubscription),
            selectedChartID: existing.id, repository: repository)
        let reviewedDraft = try preparedPDFChart()

        store.applySubscriptionState(.proExpired())
        let snapshotsBeforeSave = repository.snapshots.count
        let denied = await store.saveConvertedPDFChart(reviewedDraft)

        XCTAssertFalse(denied)
        XCTAssertEqual(store.charts, [existing])
        XCTAssertEqual(store.selectedChartID, existing.id)
        XCTAssertEqual(repository.snapshots.count, snapshotsBeforeSave)

        store.applySubscriptionState(.activePro())
        let retried = await store.saveConvertedPDFChart(reviewedDraft)

        XCTAssertTrue(retried)
        XCTAssertEqual(store.charts, [reviewedDraft, existing])
        XCTAssertEqual(store.charts.filter { $0.id == reviewedDraft.id }.count, 1)
        XCTAssertEqual(repository.snapshots.last?.charts, store.charts)
        XCTAssertEqual(store.selectedChartID, reviewedDraft.id)
    }

    func testFreeProBetaAndPaidProRetainEditablePDFCreation() async throws {
        let allowed: [AppEntitlements] = [
            AppEntitlements(subscription: .basic, accessPolicy: .freeAllFeatures),
            AppEntitlements(subscription: .activePro(), accessPolicy: .paidSubscription)
        ]
        for entitlements in allowed {
            let converted = try preparedPDFChart()
            let repository = RecordingRepository()
            let store = ChartLibraryStore(charts: [], entitlements: entitlements, repository: repository)
            let didSave = await store.saveConvertedPDFChart(converted)
            XCTAssertTrue(didSave)
            XCTAssertEqual(store.charts, [converted])
            XCTAssertEqual(repository.snapshots.last?.charts, [converted])
            XCTAssertEqual(store.selectedChartID, converted.id)
        }
    }

    private func preparedPDFChart() throws -> Chart {
        try PDFEditableChartDraft(title: "Reviewed PDF", rows: [["Cmaj7", "Dm7 G7"]])
            .makeChart(sourcePDFLibraryItemID: UUID())
    }
}
