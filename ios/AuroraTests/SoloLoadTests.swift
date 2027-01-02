import XCTest
@testable import Aurora

@MainActor
final class SoloLoadTests: XCTestCase {
    @MainActor private final class Counter {
        var count = 0
        var loadedAt: Date?
    }

    func testAsksWhileLoadingMakeOneMoreLoad() async {
        let loads = SoloLoad()
        let ran = Counter()
        await loads.run {
            ran.count += 1
            guard ran.count == 1 else { return }
            // Two changes while the first load is on its way.
            await loads.run { XCTFail("It goes once more by itself") }
            await loads.run { XCTFail("It goes once more by itself") }
        }
        XCTAssertEqual(ran.count, 2)
        XCTAssertFalse(loads.isRunning)
    }

    /// The app opening asks twice: as the page shows, and as the app comes to the front.
    private func askTwice(failing: Bool) async -> Int {
        let loads = SoloLoad()
        let ran = Counter()
        let load: @MainActor () async -> Void = {
            try? await Task.sleep(for: .milliseconds(50))
            ran.count += 1
            if !failing { ran.loadedAt = .now }
        }
        let first = Task { await loads.runIfStale(since: { ran.loadedAt }, load) }
        while !loads.isRunning { await Task.yield() }
        await loads.runIfStale(since: { ran.loadedAt }, load)
        await first.value
        return ran.count
    }

    func testAskedTwiceAsTheAppOpensItLoadsOnce() async {
        let loaded = await askTwice(failing: false)
        XCTAssertEqual(loaded, 1)
    }

    func testOneThatFailedIsTriedOnceMore() async {
        let loaded = await askTwice(failing: true)
        XCTAssertEqual(loaded, 2)
    }

    func testLoadsAgainAfterwards() async {
        let loads = SoloLoad()
        let ran = Counter()
        await loads.run { ran.count += 1 }
        await loads.run { ran.count += 1 }
        XCTAssertEqual(ran.count, 2)
    }
}
