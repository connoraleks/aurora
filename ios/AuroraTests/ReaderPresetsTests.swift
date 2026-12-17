import XCTest
@testable import Aurora

/// Reading setups saved by name (iPhone only: the reader is).
final class ReaderPresetsTests: XCTestCase {
    private func look(_ change: (inout ReaderPreferences) -> Void = { _ in }) -> ReaderPreset.Look {
        var preferences = ReaderPreferences()
        change(&preferences)
        return preferences.look
    }

    private var bedtime: ReaderPreset.Look {
        look {
            $0.layoutMode = .aurora
            $0.appearance = .night
            $0.typeface = .serif
            $0.fontSize = 1.2
            $0.margins = 1.25
        }
    }

    func testASetupKeepsThePagesLookAndNothingElse() {
        var preferences = ReaderPreferences()
        preferences.pageTurn = .slide
        preferences.keepAwake = false
        preferences.bookMode = false
        preferences.apply(bedtime)
        XCTAssertEqual(preferences.appearance, .night)
        XCTAssertEqual(preferences.typeface, .serif)
        XCTAssertEqual(preferences.fontSize, 1.2)
        XCTAssertEqual(preferences.margins, 1.25)
        XCTAssertTrue(preferences.look.matches(bedtime))
        // How pages turn and the other switches stay as they were.
        XCTAssertEqual(preferences.pageTurn, .slide)
        XCTAssertFalse(preferences.keepAwake)
        XCTAssertFalse(preferences.bookMode)
    }

    func testALookOutsideTheSlidersIsBroughtBackIn() {
        var wild = bedtime
        wild.fontSize = 9
        wild.margins = 0
        var preferences = ReaderPreferences()
        preferences.apply(wild)
        XCTAssertEqual(preferences.fontSize, ReaderPreferences.fontSizeRange.upperBound)
        XCTAssertEqual(preferences.margins, ReaderPreferences.marginsRange.lowerBound)
    }

    func testMatchesDespiteWhatASliderLeavesBehind() {
        var nearly = bedtime
        nearly.fontSize = 1.2000000000000002
        XCTAssertTrue(nearly.matches(bedtime))
        var bigger = bedtime
        bigger.fontSize = 1.3
        XCTAssertFalse(bigger.matches(bedtime))
        var justified = bedtime
        justified.justify = true
        XCTAssertFalse(justified.matches(bedtime))
    }

    func testSaysWhatASetupLooksLike() {
        XCTAssertEqual(bedtime.summary, "Night · Iowan · 120%")
        XCTAssertEqual(look().summary, "Auto · Publisher's layout · 100%")
    }

    func testTidiesANameAndNamesAnUnnamedSetup() {
        XCTAssertEqual(ReaderPresets.cleanName("  Bed   time \n"), "Bed time")
        XCTAssertEqual(ReaderPresets.cleanName(String(repeating: "x", count: 40)).count, 24)
        let one = ReaderPresets.saving(bedtime, as: "  ", in: [])
        XCTAssertEqual(one?.map(\.name), ["Setup 1"])
        let two = ReaderPresets.saving(look(), as: "", in: [ReaderPreset(name: "Setup 2", look: bedtime)])
        XCTAssertEqual(two?.map(\.name), ["Setup 2", "Setup 3"])
    }

    func testSavingUnderANameYouUseUpdatesItInPlace() {
        let first = ReaderPresets.saving(bedtime, as: "Bedtime", in: []) ?? []
        let second = ReaderPresets.saving(look(), as: "Daylight", in: first) ?? []
        XCTAssertEqual(second.map(\.name), ["Bedtime", "Daylight"])
        let changed = look { $0.appearance = .sepia }
        let third = ReaderPresets.saving(changed, as: " bedtime ", in: second) ?? []
        XCTAssertEqual(third.map(\.name), ["Bedtime", "Daylight"])
        XCTAssertEqual(third[0].look, changed)
        XCTAssertEqual(third[0].id, first[0].id)
    }

    func testStopsAtEightButStillUpdatesOne() {
        var presets: [ReaderPreset] = []
        for n in 1 ... 8 { presets = ReaderPresets.saving(bedtime, as: "Setup \(n)", in: presets) ?? [] }
        XCTAssertEqual(presets.count, 8)
        XCTAssertTrue(ReaderPresets.isFull(presets))
        XCTAssertNil(ReaderPresets.saving(bedtime, as: "One more", in: presets))
        XCTAssertNil(ReaderPresets.saving(bedtime, as: "", in: presets))
        XCTAssertEqual(ReaderPresets.saving(look(), as: "setup 3", in: presets)?[2].look, look())
    }

    func testRenamesUnlessTheNameIsEmptyOrTaken() {
        let presets = [ReaderPreset(name: "Bedtime", look: bedtime), ReaderPreset(name: "Daylight", look: look())]
        let id = presets[0].id
        XCTAssertEqual(ReaderPresets.renameProblem(" ", for: id, in: presets), "Type a name first.")
        XCTAssertEqual(ReaderPresets.renameProblem("daylight", for: id, in: presets), "Another setup already has that name.")
        XCTAssertNil(ReaderPresets.renameProblem("BEDTIME", for: id, in: presets))
        XCTAssertEqual(ReaderPresets.renaming(id, to: "  Late  night ", in: presets).map(\.name), ["Late night", "Daylight"])
        XCTAssertEqual(ReaderPresets.renaming(id, to: "Daylight", in: presets), presets)
    }

    func testKnowsWhichSetupThePageLooksLike() {
        let presets = [ReaderPreset(name: "Bedtime", look: bedtime), ReaderPreset(name: "Daylight", look: look())]
        var preferences = ReaderPreferences()
        XCTAssertEqual(ReaderPresets.current(presets, for: preferences)?.name, "Daylight")
        preferences.apply(bedtime)
        XCTAssertEqual(ReaderPresets.current(presets, for: preferences)?.name, "Bedtime")
        preferences.fontSize = 2
        XCTAssertNil(ReaderPresets.current(presets, for: preferences))
    }

    func testKeepsSetupsOnTheDevice() {
        let name = "reader-presets-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(ReaderPresets.load(from: defaults), [])
        let presets = [ReaderPreset(name: "Bedtime", look: bedtime)]
        ReaderPresets.save(presets, to: defaults)
        XCTAssertEqual(ReaderPresets.load(from: defaults), presets)
    }
}
