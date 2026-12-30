import XCTest
@testable import Aurora

/// The last-seen shelf is saved as JSON and read back on the next launch.
final class ShelfSnapshotTests: XCTestCase {
    func testShelfEntryRoundTrips() throws {
        let json = """
        [{"id":"7C9E6679-7425-40DE-944B-E07FC1F90AE7","book_id":"0A1B2C3D-0000-4000-8000-000000000001","status":"reading",
          "format":"ebook","progress_percent":42.5,"total_pages":320,"total_seconds":null,"rating":null,"review":null,
          "review_has_spoilers":false,"moods":["cozy"],"pace":null,"finished_on":null,"spoiler_shield":true,
          "updated_at":"2026-12-12T20:00:00Z","cover_url":null,
          "book":{"id":"0A1B2C3D-0000-4000-8000-000000000001","title":"Piranesi","authors":["Susanna Clarke"],
                  "cover_url":"https://covers.openlibrary.org/b/id/1-L.jpg","isbn13":null}}]
        """
        let entries = try JSONDecoder().decode([ShelfEntry].self, from: Data(json.utf8))
        let again = try JSONDecoder().decode([ShelfEntry].self, from: JSONEncoder().encode(entries))
        XCTAssertEqual(entries, again)
        XCTAssertEqual(again.first?.coverUrl, "https://covers.openlibrary.org/b/id/1-L.jpg")
    }

    func testReadingStatsRoundTrips() throws {
        let json = """
        {"timeZone":"UTC","today":"2026-12-12","streaks":{"current":3,"longest":9,"atRisk":false},
         "thisWeek":{"pages":120,"seconds":3600,"activeDays":3},
         "lastSevenDays":[{"date":"2026-12-12","pages":20,"seconds":0,"percent":5.5}],
         "year":{"year":2026,"pages":4000,"seconds":72000,"activeDays":150,"booksFinished":20,"finishedPages":6000,
                 "finishedSeconds":0,"finishedByMonth":[1,2,3,1,2,3,1,2,3,1,1,0],"didNotFinish":1},
         "heatmap":[[{"date":"2026-12-12","level":2,"day":null,"future":false}]],
         "allTime":{"pages":9000,"seconds":100000,"activeDays":300,"booksFinished":40},
         "hasActivity":true,"goal":null,
         "estimates":{"x":{"remaining":"120 pages left","percentPerDay":2.5,"daysLeft":20,"finishDate":"2027-01-01"}},
         "rings":[{"key":"today","label":"Today","value":20,"target":20,"fraction":1,"closed":true,"caption":"20 of 20 pages"}],
         "dailyGoal":20}
        """
        let stats = try JSONDecoder().decode(ReadingStats.self, from: Data(json.utf8))
        let again = try JSONDecoder().decode(ReadingStats.self, from: JSONEncoder().encode(stats))
        XCTAssertEqual(again.streaks.current, 3)
        XCTAssertEqual(again.year.finishedByMonth, stats.year.finishedByMonth)
        XCTAssertEqual(again.estimates["x"]?.daysLeft, 20)
        // Home's narrow book card has no room for the pace.
        XCTAssertEqual(again.estimates["x"]?.finishText(today: "2026-12-12"), "Done by Fri, Jan 1 at your pace")
        XCTAssertEqual(again.estimates["x"]?.finishText(today: "2026-12-12", pace: false), "Done by Fri, Jan 1")
        XCTAssertEqual(again.rings, stats.rings)
    }
}

final class CoverImagesTests: XCTestCase {
    func testSmallCoversUseTheMediumOpenLibrarySize() {
        let large = URL(string: "https://covers.openlibrary.org/b/id/12345-L.jpg")!
        XCTAssertEqual(CoverImages.sourceURL(large, maxPixels: 180).absoluteString, "https://covers.openlibrary.org/b/id/12345-M.jpg")
        XCTAssertEqual(CoverImages.sourceURL(large, maxPixels: 900), large)
        let google = URL(string: "https://books.google.com/books/content?id=x&zoom=1")!
        XCTAssertEqual(CoverImages.sourceURL(google, maxPixels: 100), google)
    }

    func testOpenLibraryCoversLoadFromTheWebsitesCopy() {
        let large = URL(string: "https://covers.openlibrary.org/b/id/12345-L.jpg")!
        XCTAssertEqual(CoverImages.storedURL(large).absoluteString, "https://bookworms.live/covers/ol/12345-L.jpg")
        let medium = CoverImages.sourceURL(large, maxPixels: 180)
        XCTAssertEqual(CoverImages.storedURL(medium).absoluteString, "https://bookworms.live/covers/ol/12345-M.jpg")
        for other in [
            "https://covers.openlibrary.org/b/id/12345.jpg",
            "https://covers.openlibrary.org/b/isbn/9780441013593-L.jpg",
            "https://assets.hardcover.app/edition/1/abc.jpg",
            "https://showcase.invalid/showcase-covers/x.jpg",
        ] {
            let url = URL(string: other)!
            XCTAssertEqual(CoverImages.storedURL(url), url)
        }
    }

    func testDownsamplesToTheRequestedSize() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 900), format: {
            let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f
        }())
        let data = renderer.jpegData(withCompressionQuality: 0.8) { ctx in
            UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 900))
        }
        let image = try XCTUnwrap(CoverImages.downsample(data, maxPixels: 300))
        XCTAssertEqual(max(image.size.width, image.size.height), 300, accuracy: 1)
    }
}
