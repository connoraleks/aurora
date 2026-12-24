import SwiftUI
import XCTest
@testable import Aurora

/// Which cover a book's page grows from: the one that was pressed (CoverZoom.swift; the
/// website's choice is `pickCover` in src/domain/cover-morph.test.ts).
@MainActor final class CoverZoomTests: XCTestCase {
    private let book = UUID()
    private let other = UUID()
    /// Two links on one screen. Read outside a view, a namespace matches nothing but itself,
    /// which is what two links are to each other.
    private let shelf = Namespace().wrappedValue
    private let upNext = Namespace().wrappedValue

    func testAPageGrowsFromTheCoverThatWasPressed() {
        let taps = CoverZoomTaps()
        taps.press(CoverZoomID(book: book, site: shelf))
        XCTAssertEqual(taps.last(book), CoverZoomID(book: book, site: shelf))
    }

    func testTheSameBookTwiceOnAScreenGoesByTheLastPress() {
        let taps = CoverZoomTaps()
        taps.press(CoverZoomID(book: book, site: shelf))
        taps.press(CoverZoomID(book: book, site: upNext))
        XCTAssertEqual(taps.last(book), CoverZoomID(book: book, site: upNext))
        XCTAssertNotEqual(taps.last(book), CoverZoomID(book: book, site: shelf))
    }

    func testEachBookKeepsItsOwnPress() {
        let taps = CoverZoomTaps()
        taps.press(CoverZoomID(book: book, site: shelf))
        taps.press(CoverZoomID(book: other, site: upNext))
        XCTAssertEqual(taps.last(book)?.site, shelf)
        XCTAssertEqual(taps.last(other)?.site, upNext)
    }

    func testABookNobodyPressedHasNoCoverToGrowFrom() {
        XCTAssertNil(CoverZoomTaps().last(book))
    }

    /// The page takes the press with it: opened again from a notification, it slides in.
    func testAPressIsUsedOnce() {
        let taps = CoverZoomTaps()
        taps.press(CoverZoomID(book: book, site: shelf))
        XCTAssertEqual(taps.take(book), CoverZoomID(book: book, site: shelf))
        XCTAssertNil(taps.last(book))
        XCTAssertNil(taps.take(book))
    }

    func testWithReduceMotionThePageDoesntZoom() {
        let zoom = CoverZoom(namespace: shelf, taps: CoverZoomTaps())
        zoom.taps.press(CoverZoomID(book: book, site: shelf))
        XCTAssertNil(CoverZoomPage.source(zoom, bookId: book, reduceMotion: true, take: true))
        // And the press is still there for the day it's switched off.
        XCTAssertEqual(CoverZoomPage.source(zoom, bookId: book, reduceMotion: false, take: false)?.site, shelf)
    }

    func testAStackWithoutAScopeOpensPagesAsBefore() {
        XCTAssertNil(CoverZoomPage.source(nil, bookId: book, reduceMotion: false, take: true))
    }
}
