import XCTest
@testable import Aurora

final class AppIconChoiceTests: XCTestCase {
    func testNightIsTheAppsOwnIconAndTheOthersAreAlternates() {
        XCTAssertNil(AppIconChoice.night.iconName)
        XCTAssertEqual(AppIconChoice.paper.iconName, "AppIcon-Paper")
        XCTAssertEqual(AppIconChoice.allCases.compactMap(\.iconName),
                       ["AppIcon-Paper", "AppIcon-Aurora", "AppIcon-Bookplate", "AppIcon-Bookworm", "AppIcon-Shelf", "AppIcon-Winter", "AppIcon-Autumn"])
    }

    func testReadsWhatIOSReports() {
        XCTAssertEqual(AppIconChoice(iconName: nil), .night)
        XCTAssertEqual(AppIconChoice(iconName: "AppIcon-Shelf"), .shelf)
        // An icon a newer version added: shown as the app's own.
        XCTAssertEqual(AppIconChoice(iconName: "AppIcon-Spring"), .night)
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
