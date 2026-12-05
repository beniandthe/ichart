#if canImport(Darwin)
import Darwin
import Foundation
import XCTest
@testable import RecognitionStudy

final class RecognitionStudyDirectorySynchronizationTests: XCTestCase {
    func testProtectedExcludedDirectoriesSynchronizeDespiteUnrelatedErrno() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "study-directory-sync-\(UUID().uuidString)", isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        for index in 0..<12 {
            var directory = root.appendingPathComponent("directory-\(index)", isDirectory: true)
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete]
            )
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            for unrelatedError in [ENOATTR, EAGAIN, ENOENT] {
                errno = unrelatedError
                try RecognitionStudyDirectorySynchronizer.synchronize(directory)
            }
            XCTAssertEqual(
                try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup,
                true
            )
        }
    }

    func testRealOpenFailureIsPreservedWithoutSynchronizingOrClosing() {
        for code in [EACCES, EPERM, EIO, ENOENT] {
            let calls = RecognitionStudyDirectorySynchronizer.SystemCalls(
                openDirectory: { _ in .failure(code) },
                synchronize: { _ in XCTFail("Failed open must not synchronize"); return .success(0) },
                closeDirectory: { _ in XCTFail("Failed open has no descriptor to close") }
            )
            assertPOSIX(code) {
                try RecognitionStudyDirectorySynchronizer.synchronize(fixtureURL, systemCalls: calls)
            }
        }
    }

    func testRealSynchronizationErrorsArePreservedAndDescriptorIsClosed() {
        for code in [EIO, EACCES, EPERM, EBADF, ENOATTR, EAGAIN] {
            let state = CallState(results: [.failure(code)])
            assertPOSIX(code) {
                try RecognitionStudyDirectorySynchronizer.synchronize(fixtureURL, systemCalls: state.calls)
            }
            XCTAssertEqual(state.synchronizations, 1)
            XCTAssertEqual(state.closedDescriptors, [42])
        }
    }

    func testInterruptedSynchronizationRetriesAndClosesOnce() throws {
        let state = CallState(results: [.failure(EINTR), .failure(EINTR), .success(0)])
        try RecognitionStudyDirectorySynchronizer.synchronize(fixtureURL, systemCalls: state.calls)
        XCTAssertEqual(state.synchronizations, 3)
        XCTAssertEqual(state.closedDescriptors, [42])
    }

    func testInterruptedSynchronizationHasABoundedRetryLimit() {
        let state = CallState(results: [.failure(EINTR), .failure(EINTR), .failure(EINTR), .success(0)])
        assertPOSIX(EINTR) {
            try RecognitionStudyDirectorySynchronizer.synchronize(fixtureURL, systemCalls: state.calls)
        }
        XCTAssertEqual(state.synchronizations, 3)
        XCTAssertEqual(state.closedDescriptors, [42])
    }

    func testUnsupportedDirectorySynchronizationClosesWithoutRetry() throws {
        for code in [EINVAL, ENOTSUP] {
            let state = CallState(results: [.failure(code)])
            try RecognitionStudyDirectorySynchronizer.synchronize(fixtureURL, systemCalls: state.calls)
            XCTAssertEqual(state.synchronizations, 1)
            XCTAssertEqual(state.closedDescriptors, [42])
        }
    }

    private var fixtureURL: URL { URL(fileURLWithPath: "/unused-study-test-fixture") }

    private func assertPOSIX(_ code: Int32, operation: () throws -> Void) {
        XCTAssertThrowsError(try operation()) { error in
            let actual = error as NSError
            XCTAssertEqual(actual.domain, NSPOSIXErrorDomain)
            XCTAssertEqual(actual.code, Int(code))
        }
    }
}

private final class CallState: @unchecked Sendable {
    private let lock = NSLock()
    private var results: [RecognitionStudyDirectorySynchronizer.SystemCallResult]
    private var count = 0
    private var closed: [Int32] = []

    init(results: [RecognitionStudyDirectorySynchronizer.SystemCallResult]) {
        self.results = results
    }

    var synchronizations: Int { lock.withLock { count } }
    var closedDescriptors: [Int32] { lock.withLock { closed } }
    var calls: RecognitionStudyDirectorySynchronizer.SystemCalls {
        .init(
            openDirectory: { _ in .success(42) },
            synchronize: { [self] descriptor in
                lock.withLock {
                    XCTAssertEqual(descriptor, 42)
                    count += 1
                    guard !results.isEmpty else {
                        XCTFail("Unexpected additional synchronization")
                        return .failure(EIO)
                    }
                    return results.removeFirst()
                }
            },
            closeDirectory: { [self] descriptor in lock.withLock { closed.append(descriptor) } }
        )
    }
}
#endif
