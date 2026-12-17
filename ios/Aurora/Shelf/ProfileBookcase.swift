import Foundation

/// "How others see your bookcase": the arrangement of the bookcase on your profile, which you
/// set once for everyone who can see it (your own Library keeps its own, per-device Arrange
/// menu). Arrange by and Stack series work as in the Library; you can also hide when you read
/// each book, and pin groups (a series, an author, one of your shelves) to the top. Stored in
/// user_settings.bookcase_*; other people get it from the profile_bookcase() function.
/// Mirrors src/domain/profile-bookcase.ts.
struct ProfileBookcase: Equatable {
    /// A profile starts as the Library does: one shelf per status, Read with the latest first.
    var arrange: ArrangeBy = .status
    /// Every series with two or more books on a shelf shows as one stack.
    var stackSeries = false
    /// Whether the profile shows when each book was read (the year shelves, dates in the list).
    var showDates = true
    /// Pin keys of the groups shown first, in this order ("series-dune", "author-…", "shelf-<id>").
    var pinned: [String] = []
    /// The shelf style the bookcase stands on and the keepsakes set out (ShelfLook). It comes
    /// in the same profile_bookcase() row, and is saved from Customize your page, not from here.
    var look = ShelfLook()

    /// As many groups as fit comfortably at the top of a profile (the database allows a few more).
    static let maxPinned = 12

    /// What the profile is arranged by. Year read needs the dates, so with the dates hidden it
    /// falls back to Status (the same shelves with Read as one).
    var arrangeBy: ArrangeBy { arrange == .year && !showDates ? .status : arrange }

    /// The profile's bookcase as a Library arrangement. Your shelves show in your own order;
    /// the rest lead with what was read or updated last.
    var arrangement: LibraryArrangement {
        LibraryArrangement(by: arrangeBy, order: arrangeBy == .shelves ? .mine : .recent, stackSeries: stackSeries)
    }

    /// Your choice with the arrangement changed. Year read can't be chosen while the dates
    /// are hidden (the year shelves are the dates, and they never come back on their own).
    func arranged(by next: ArrangeBy) -> ProfileBookcase {
        guard next != .year || showDates else { return self }
        var copy = self
        copy.arrange = next
        return copy
    }

    /// Your choice with the dates shown or hidden; hiding them moves Year read to Status.
    func showingDates(_ on: Bool) -> ProfileBookcase {
        var copy = self
        copy.showDates = on
        if !on, copy.arrange == .year { copy.arrange = .status }
        return copy
    }

    /// Pins as they are stored: no repeats, capped.
    static func cleanPins(_ pins: [String]) -> [String] {
        var seen = Set<String>()
        return Array(pins.filter { !$0.isEmpty && $0.count <= 200 && seen.insert($0).inserted }.prefix(maxPinned))
    }

    /// Pin or unpin a group. Past the limit, pins that no longer show (a shelf since deleted,
    /// a group of another arrangement) make room first; only when every pin shows is it refused.
    func pinning(_ key: String, _ on: Bool, showing: [String]) -> Result<ProfileBookcase, PinError> {
        var next = pinned.filter { $0 != key }
        if on {
            guard Bookcase.pinnable(key) else { return .failure(.notPinnable) }
            next.append(key)
            let shown = Set(showing)
            while next.count > Self.maxPinned {
                guard let stale = next.firstIndex(where: { !shown.contains($0) }) else { return .failure(.full) }
                next.remove(at: stale)
            }
        }
        var copy = self
        copy.pinned = next
        return .success(copy)
    }

    enum PinError: Error, Equatable {
        case notPinnable, full

        var message: String {
            switch self {
            case .notPinnable: return "That group can't be pinned."
            case .full: return "You can pin \(ProfileBookcase.maxPinned) groups. Unpin one first."
            }
        }
    }
}

/// The profile_bookcase() row, or the user_settings columns.
extension ProfileBookcase: Decodable {
    private enum CodingKeys: String, CodingKey {
        case arrange, pinned
        case stackSeries = "stack_series"
        case showDates = "show_dates"
    }

    /// Anything unreadable is the default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            arrange: (try? c.decode(String.self, forKey: .arrange)).flatMap(ArrangeBy.init(rawValue:)) ?? .status,
            stackSeries: (try? c.decode(Bool.self, forKey: .stackSeries)) ?? false,
            showDates: (try? c.decode(Bool.self, forKey: .showDates)) ?? true,
            pinned: Self.cleanPins((try? c.decode([String].self, forKey: .pinned)) ?? []),
            look: (try? ShelfLook(from: decoder)) ?? ShelfLook()
        )
    }
}

extension Bookcase {
    /// A section's key as pins store it. The website writes a shelf's id in lower case and
    /// this app in upper case, so shelf sections are pinned by the lower-case one everywhere.
    static func pinKey(_ sectionId: String) -> String {
        sectionId.hasPrefix("shelf-") ? sectionId.lowercased() : sectionId
    }

    /// Whether a section of the profile's arrangement can be pinned: a group, not a status or a year.
    static func pinnable(_ key: String) -> Bool {
        key.hasPrefix("series-") || (key.hasPrefix("author-") && key != singleAuthorsId)
            || (key.hasPrefix("genre-") && key != noGenreId) || key.hasPrefix("shelf-")
    }

    /// The sections with the pinned ones first, in pinned order; the rest keep their order.
    static func pinSections<T>(_ sections: [Section<T>], pinned: [String]) -> [Section<T>] {
        guard !pinned.isEmpty else { return sections }
        var first: [Section<T>] = []
        var taken = Set<String>()
        for key in pinned {
            guard let section = sections.first(where: { pinKey($0.id) == key }), taken.insert(section.id).inserted else { continue }
            first.append(section)
        }
        return first + sections.filter { !taken.contains($0.id) }
    }

    struct PinChoice: Identifiable, Equatable {
        /// The pin key (see pinKey).
        let id: String
        let title: String
        let pinned: Bool
    }

    /// The groups the owner can pin in an arrangement, with whether each is pinned (pinned first).
    static func pinChoices<T>(_ sections: [Section<T>], pinned: [String]) -> [PinChoice] {
        let on = Set(pinned)
        return pinSections(sections, pinned: pinned)
            .map { (key: pinKey($0.id), title: $0.title) }
            .filter { pinnable($0.key) }
            .map { PinChoice(id: $0.key, title: $0.title, pinned: on.contains($0.key)) }
    }
}
