import Foundation
import ReaderKit

/// A reading setup saved under a name ("Bedtime", "Daylight"): how the page looks, so one
/// tap switches between them. Kept on this iPhone, like the reader's other settings.
struct ReaderPreset: Codable, Equatable, Identifiable {
    /// The part of the reader's settings a setup keeps: the page's look. How pages turn,
    /// book mode and the like stay as they are when you switch.
    struct Look: Codable, Equatable {
        var layoutMode: LayoutMode
        var appearance: ReaderPreferences.Appearance
        var typeface: ReaderPreferences.Typeface
        var fontSize: Double
        var lineHeight: Double
        var margins: Double
        var justify: Bool

        /// The same look, give or take what a slider's arithmetic leaves behind (1.2000000000000002).
        func matches(_ other: Look) -> Bool {
            func same(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.005 }
            return layoutMode == other.layoutMode && appearance == other.appearance && typeface == other.typeface
                && same(fontSize, other.fontSize) && same(lineHeight, other.lineHeight) && same(margins, other.margins)
                && justify == other.justify
        }

        /// "Night · Iowan · 120%", or "Sepia · Publisher's layout · 100%".
        var summary: String {
            let type = layoutMode == .publisher ? "Publisher's layout" : typeface.label
            return [appearance.label, type, "\(Int((fontSize * 100).rounded()))%"].joined(separator: " · ")
        }

        /// The rest of the look, for telling apart two setups whose summaries read the same:
        /// "Lines 1.6× · Margins 1.25× · Justified".
        var finePrint: String {
            var parts = [String(format: "Lines %.1f×", lineHeight), String(format: "Margins %.3g×", margins)]
            if justify { parts.append("Justified") }
            return parts.joined(separator: " · ")
        }
    }

    var id = UUID()
    var name: String
    var look: Look
}

extension ReaderPreferences {
    /// The page's look, as a setup keeps it.
    var look: ReaderPreset.Look {
        ReaderPreset.Look(layoutMode: layoutMode, appearance: appearance, typeface: typeface, fontSize: fontSize,
                          lineHeight: lineHeight, margins: margins, justify: justify)
    }

    /// Switches to a setup's look, within the ranges the sliders allow.
    mutating func apply(_ look: ReaderPreset.Look) {
        func within(_ value: Double, _ range: ClosedRange<Double>) -> Double { min(max(value, range.lowerBound), range.upperBound) }
        layoutMode = look.layoutMode
        appearance = look.appearance
        typeface = look.typeface
        fontSize = within(look.fontSize, Self.fontSizeRange)
        lineHeight = within(look.lineHeight, Self.lineHeightRange)
        margins = within(look.margins, Self.marginsRange)
        justify = look.justify
    }
}

/// The rules for your saved setups: up to 8, each with a short name of its own.
enum ReaderPresets {
    static let most = 8
    static let nameMax = 24
    private static let key = "reader.presets"

    /// A name as it's kept: one line, runs of spaces made one, trimmed, at most 24 characters.
    static func cleanName(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(line.prefix(nameMax)).trimmingCharacters(in: .whitespaces)
    }

    /// The name a setup gets when none is typed: "Setup 1", or the next number not in use.
    static func nextName(in presets: [ReaderPreset]) -> String {
        var n = presets.count + 1
        while presets.contains(where: { same($0.name, "Setup \(n)") }) { n += 1 }
        return "Setup \(n)"
    }

    private static func same(_ a: String, _ b: String) -> Bool { cleanName(a).lowercased() == cleanName(b).lowercased() }

    /// Whether another setup can be saved (saving under a name you already use always can).
    static func isFull(_ presets: [ReaderPreset]) -> Bool { presets.count >= most }

    /// Saves a look under a name. A name you already use (whatever its capitals) is updated
    /// in place; a new one goes last. Nil when it is a new name and there are already 8.
    static func saving(_ look: ReaderPreset.Look, as typed: String, in presets: [ReaderPreset]) -> [ReaderPreset]? {
        guard !tooLong(typed) else { return nil }
        let cleaned = cleanName(typed)
        let name = cleaned.isEmpty ? nextName(in: presets) : cleaned
        var kept = presets
        if let i = kept.firstIndex(where: { same($0.name, name) }) {
            kept[i].look = look
            return kept
        }
        guard !isFull(kept) else { return nil }
        kept.append(ReaderPreset(name: name, look: look))
        return kept
    }

    /// Why a setup can't take a new name, in words to show, or nil when it can.
    static func renameProblem(_ typed: String, for id: UUID, in presets: [ReaderPreset]) -> String? {
        let name = cleanName(typed)
        if name.isEmpty { return "Type a name first." }
        if tooLong(typed) { return tooLongNote }
        if presets.contains(where: { $0.id != id && same($0.name, name) }) { return "Another setup already has that name." }
        return nil
    }

    static func renaming(_ id: UUID, to typed: String, in presets: [ReaderPreset]) -> [ReaderPreset] {
        guard renameProblem(typed, for: id, in: presets) == nil else { return presets }
        return presets.map { preset in
            var preset = preset
            if preset.id == id { preset.name = cleanName(typed) }
            return preset
        }
    }

    /// The setup the page looks like right now, if it is one of yours. When two setups have
    /// the same look, the one you last tapped or saved (`preferring`) is the current one.
    static func current(_ presets: [ReaderPreset], for preferences: ReaderPreferences, preferring id: UUID? = nil) -> ReaderPreset? {
        let matching = presets.filter { $0.look.matches(preferences.look) }
        return matching.first { $0.id == id } ?? matching.first
    }

    /// What a setup's row says under its name: its summary, with the fine print added when
    /// another setup's summary reads the same.
    static func line(for preset: ReaderPreset, among presets: [ReaderPreset]) -> String {
        let summary = preset.look.summary
        let twin = presets.contains { $0.id != preset.id && $0.look.summary == summary }
        return twin ? "\(summary) · \(preset.look.finePrint)" : summary
    }

    /// True when the name typed is longer than a name can be (it is never cut for you).
    static func tooLong(_ typed: String) -> Bool {
        typed.split(whereSeparator: \.isWhitespace).joined(separator: " ").count > nameMax
    }

    static let tooLongNote = "A name can be up to \(nameMax) characters. Shorten it and save again."

    static func load(from defaults: UserDefaults = .standard) -> [ReaderPreset] {
        guard let data = defaults.data(forKey: key),
              let presets = try? JSONDecoder().decode([ReaderPreset].self, from: data)
        else { return [] }
        return Array(presets.prefix(most))
    }

    static func save(_ presets: [ReaderPreset], to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(presets) { defaults.set(data, forKey: key) }
    }
}
