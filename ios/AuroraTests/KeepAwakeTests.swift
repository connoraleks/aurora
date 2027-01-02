import XCTest
@testable import Aurora

@MainActor
final class KeepAwakeTests: XCTestCase {
    private var isOn = false

    private func make(_ patience: Duration) -> KeepAwake { KeepAwake(patience: patience) { [weak self] in self?.isOn = $0 } }

    func testAPageNobodyTurnsLetsThePhoneSleep() async throws {
        let awake = make(.milliseconds(50))
        awake.update(.reading)
        XCTAssertTrue(isOn)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertFalse(isOn)
        // The next page keeps it on again.
        awake.update(.reading)
        XCTAssertTrue(isOn)
    }

    func testAPageTurnedStartsTheWaitOver() async throws {
        let awake = make(.seconds(2))
        awake.update(.reading)
        try await Task.sleep(for: .milliseconds(1200))
        awake.update(.reading)
        try await Task.sleep(for: .milliseconds(1200))
        XCTAssertTrue(isOn)
    }

    func testANarratorKeepsItOn() async throws {
        let awake = make(.milliseconds(50))
        awake.update(.reading)
        awake.update(.narrator)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(isOn)
        awake.update(nil)
        XCTAssertFalse(isOn)
    }
}
