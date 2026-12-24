import XCTest
@testable import Aurora

final class AppIconChoiceTests: XCTestCase {
    func testShelfIsTheAppsOwnIconAndTheOthersAreAlternates() {
        XCTAssertEqual(AppIconChoice.allCases.first, .shelf)
        XCTAssertNil(AppIconChoice.shelf.iconName)
        XCTAssertEqual(AppIconChoice.night.iconName, "AppIcon-Night")
        XCTAssertEqual(AppIconChoice.allCases.compactMap(\.iconName),
                       ["AppIcon-SpringShelf", "AppIcon-SummerShelf", "AppIcon-AutumnShelf", "AppIcon-WinterShelf",
                        "AppIcon-Night", "AppIcon-Paper", "AppIcon-Aurora", "AppIcon-Bookplate", "AppIcon-Bookworm", "AppIcon-Winter", "AppIcon-Autumn"])
    }

    func testReadsWhatIOSReports() {
        XCTAssertEqual(AppIconChoice(iconName: nil), .shelf)
        XCTAssertEqual(AppIconChoice(iconName: "AppIcon-Night"), .night)
        XCTAssertEqual(AppIconChoice(iconName: "AppIcon-Paper"), .paper)
        XCTAssertEqual(AppIconChoice(iconName: "AppIcon-WinterShelf"), .winterShelf)
        // Shelf was an alternate before it became the app's own icon.
        XCTAssertEqual(AppIconChoice(iconName: "AppIcon-Shelf"), .shelf)
        // An icon a newer version added: shown as the app's own.
        XCTAssertEqual(AppIconChoice(iconName: "AppIcon-Spring"), .shelf)
    }

    func testEveryIconHasAPictureForThePickerAndIsInTheBundlesList() throws {
        for choice in AppIconChoice.allCases {
            XCTAssertNotNil(UIImage(named: choice.previewName), choice.previewName)
        }
        // The build writes the alternates into Info.plist from the project's list.
        let icons = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let alternates = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: Any])
        XCTAssertEqual(Set(alternates.keys), Set(AppIconChoice.allCases.compactMap(\.iconName)))
    }
}
