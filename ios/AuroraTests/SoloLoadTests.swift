import XCTest
@testable import Aurora

@MainActor
final class SoloLoadTests: XCTestCase {
    @MainActor private final class Counter { var count = 0 }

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

    func testLoadsAgainAfterwards() async {
        let loads = SoloLoad()
        let ran = Counter()
        await loads.run { ran.count += 1 }
        await loads.run { ran.count += 1 }
        XCTAssertEqual(ran.count, 2)
    }
}
