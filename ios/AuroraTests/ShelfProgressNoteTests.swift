import XCTest
@testable import Aurora

final class ShelfProgressNoteTests: XCTestCase {
    private let synced = Date(timeIntervalSince1970: 1_000_000)

    func testManualMoveBackAfterTheLastSendCounts() {
        // Read to chapter 60 in the app (61%), then logged chapter 51 (52%) by hand.
        XCTAssertTrue(ShelfProgressNote.isSetBack(
            shelfPercent: 52, shelfUpdatedAt: synced.addingTimeInterval(600),
            localPercent: 61, lastSyncedPercent: 61, lastSyncedAt: synced
        ))
    }

    func testStaleShelfFetchedBeforeTheSendLandedDoesNot() {
        XCTAssertFalse(ShelfProgressNote.isSetBack(
            shelfPercent: 52, shelfUpdatedAt: synced.addingTimeInterval(-60),
            localPercent: 61, lastSyncedPercent: 61, lastSyncedAt: synced
        ))
    }

    func testUnsentReadingOfflineDoesNot() {
        // Shelf matches the last send; the file read further while offline.
        XCTAssertFalse(ShelfProgressNote.isSetBack(
            shelfPercent: 50, shelfUpdatedAt: synced.addingTimeInterval(600),
            localPercent: 61, lastSyncedPercent: 50, lastSyncedAt: synced
        ))
    }

    func testNeverSyncedFileDoesNot() {
        XCTAssertFalse(ShelfProgressNote.isSetBack(
            shelfPercent: 0, shelfUpdatedAt: synced,
            localPercent: 30, lastSyncedPercent: nil, lastSyncedAt: nil
        ))
    }

    func testRereadingAnEarlierPartDoesNot() {
        // The reader paged back to reread; the shelf (forward-only) stays ahead.
        XCTAssertFalse(ShelfProgressNote.isSetBack(
            shelfPercent: 61, shelfUpdatedAt: synced.addingTimeInterval(600),
            localPercent: 40, lastSyncedPercent: 61, lastSyncedAt: synced
        ))
    }
}
