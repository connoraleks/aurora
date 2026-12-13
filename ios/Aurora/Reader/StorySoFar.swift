import CryptoKit
import Foundation
import Observation
import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

// The Story So Far: short recaps of the chapters the reader has finished, plus the current
// chapter up to where they are, and questions about the story so far. Everything runs on the
// phone with Apple Intelligence (the Foundation Models framework, iOS 26+). The book's text
// never leaves the device, and the model only ever sees pages the reader has already read.

// MARK: - What the model may see

/// The book's text up to the reader's place, chapter by chapter. Built by ReaderModel from
/// the saved reading position (not a page they're only peeking at), so it can't spoil.
struct StorySource {
    struct Chapter {
        let index: Int
        let title: String
        let text: String
        /// False for the chapter the reader is in the middle of.
        let complete: Bool
    }

    let bookKey: String
    let bookTitle: String
    let chapters: [Chapter]
    /// 0...100, the reading position the text stops at.
    let readPercent: Double
    /// "Only from the 112 pages you've read", or a percent when pages aren't known.
    let limitLabel: String
}

// MARK: - Cache

/// Recaps already made, on the device in `Recaps/<hash of the book key>.json`.
struct RecapCache: Codable {
    struct Entry: Codable {
        let title: String
        let summary: String
        /// Characters of text the summary covers; a partial chapter is redone once it grows.
        let length: Int
    }

    var chapters: [Int: Entry] = [:]

    static let directory = LibraryStore.rootDirectory.appendingPathComponent("Recaps", isDirectory: true)

    static func url(for bookKey: String) -> URL {
        let digest = SHA256.hash(data: Data(bookKey.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(digest).json")
    }

    static func load(bookKey: String) -> RecapCache {
        guard let data = try? Data(contentsOf: url(for: bookKey)),
              let cache = try? JSONDecoder().decode(RecapCache.self, from: data) else { return RecapCache() }
        return cache
    }

    func save(bookKey: String) {
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: Self.url(for: bookKey), options: .atomic) }
    }
}

// MARK: - Splitting text for a small model

enum RecapText {
    /// The on-device model has a small context window (about 4,000 tokens in and out), so
    /// chapters go in pieces of about 1,500 tokens.
    static let chunkCharacters = 6_000
    /// Front matter, a title page or an epigraph isn't worth a recap.
    static let minimumCharacters = 400

    /// Splits at paragraph or sentence ends near `size`, never mid-word.
    static func chunks(_ text: String, size: Int = chunkCharacters) -> [String] {
        var result: [String] = []
        var rest = Substring(text)
        while rest.count > size {
            let window = rest.prefix(size)
            let half = window.index(window.startIndex, offsetBy: size / 2)
            // Cut just after a break in the second half of the window, else at the window's end.
            func after(_ i: Substring.Index?) -> Substring.Index? {
                guard let i, i >= half else { return nil }
                return window.index(after: i)
            }
            let cut = after(window.lastIndex(of: "\n"))
                ?? after(window.lastIndex(where: { $0 == "." || $0 == "!" || $0 == "?" }))
                ?? after(window.lastIndex(of: " "))
                ?? window.endIndex
            let piece = rest[..<cut].trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { result.append(piece) }
            rest = rest[cut...]
        }
        let last = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        if !last.isEmpty { result.append(last) }
        return result
    }

    /// The last `characters` of the text read so far, for answering questions about "now".
    static func tail(_ text: String, characters: Int) -> String {
        text.count <= characters ? text : String(text.suffix(characters))
    }
}

// MARK: - Availability

enum StorySoFar {
    enum Availability: Equatable {
        case available
        /// Turned off, still downloading, or the phone can't run it; the text says which.
        case unavailable(String)
    }

    static var availability: Availability {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(.appleIntelligenceNotEnabled):
                return .unavailable("Turn on Apple Intelligence in Settings to get recaps.")
            case .unavailable(.modelNotReady):
                return .unavailable("Apple Intelligence is still getting ready on this \(DeviceName.model). Try again in a little while.")
            case .unavailable(.deviceNotEligible):
                return .unavailable("Recaps need an \(DeviceName.model) that supports Apple Intelligence.")
            case .unavailable:
                return .unavailable("Apple Intelligence isn't available right now.")
            }
        }
        #endif
        return .unavailable("Recaps need iOS 26 or later with Apple Intelligence.")
    }

    /// Whether to show the button at all: hidden on phones that can never run it.
    static var isSupportedDevice: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .unavailable(.deviceNotEligible) = SystemLanguageModel.default.availability { return false }
            return true
        }
        #endif
        return false
    }
}

// MARK: - The model calls

enum RecapError: LocalizedError {
    case unavailable(String)
    case declined
    var errorDescription: String? {
        switch self {
        case .unavailable(let why): why
        case .declined: "Apple Intelligence couldn't recap this part."
        }
    }
}

/// Talks to the on-device model. A new session per call keeps each prompt small.
enum Recapper {
    private static let recapInstructions = """
    You help someone keep track of a novel they are reading. You are given a passage they \
    have already read. Summarize only what happens in the passage: who does what, and why \
    it matters. Never guess or hint at what happens later. Write plain prose in the past \
    tense, two to four sentences, with no heading, list or preamble.
    """

    private static let combineInstructions = """
    You are given short summaries of consecutive parts of one chapter of a novel, in order. \
    Merge them into one recap of three to five sentences in the past tense. Use only what the \
    summaries say. No heading, list or preamble.
    """

    private static let answerInstructions = """
    You answer a reader's question about a novel using only the notes and passage provided, \
    which cover just the pages they have read so far. If the answer isn't in them, say you \
    can't tell from what they've read yet. Never speculate about later events. Answer in at \
    most four sentences of plain prose.
    """

    /// A recap of one chapter's text (or the part read so far).
    static func recap(_ text: String, chapterTitle: String, bookTitle: String) async throws -> String {
        let pieces = RecapText.chunks(text)
        var summaries: [String] = []
        for piece in pieces {
            try Task.checkCancellation()
            summaries.append(try await ask(
                instructions: recapInstructions,
                prompt: "From \(bookTitle), \(chapterTitle):\n\n\(piece)"
            ))
        }
        if summaries.count <= 1 { return summaries.first ?? "" }
        // Long chapters: merge the parts (in groups, in case there are many).
        var merged = summaries
        while merged.count > 1 {
            try Task.checkCancellation()
            var next: [String] = []
            for group in stride(from: 0, to: merged.count, by: 6).map({ Array(merged[$0 ..< min($0 + 6, merged.count)]) }) {
                if group.count == 1 {
                    next.append(group[0])
                } else {
                    let parts = group.enumerated().map { "Part \($0.offset + 1): \($0.element)" }.joined(separator: "\n\n")
                    next.append(try await ask(instructions: combineInstructions, prompt: parts))
                }
            }
            merged = next
        }
        return merged[0]
    }

    /// An answer from the recaps so far plus the most recent pages.
    static func answer(_ question: String, recaps: [String], recentText: String, bookTitle: String) async throws -> String {
        // Keep the prompt inside the small context window: newest recaps first, trimmed.
        var notes = ""
        for recap in recaps.reversed() {
            if notes.count + recap.count > 4_000 { break }
            notes = recap + "\n" + notes
        }
        let prompt = """
        Book: \(bookTitle)

        Notes on the chapters read so far:
        \(notes)

        The most recent pages:
        \(RecapText.tail(recentText, characters: 3_500))

        Question: \(question)
        """
        return try await ask(instructions: answerInstructions, prompt: prompt)
    }

    private static func ask(instructions: String, prompt: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard case .available = StorySoFar.availability else {
                if case .unavailable(let why) = StorySoFar.availability { throw RecapError.unavailable(why) }
                throw RecapError.declined
            }
            let session = LanguageModelSession(instructions: instructions)
            do {
                let response = try await session.respond(to: prompt)
                return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Guardrails (fiction can be violent) or a passage too long: skip this part.
                throw RecapError.declined
            }
        }
        #endif
        throw RecapError.unavailable("Recaps need iOS 26 or later with Apple Intelligence.")
    }
}

// MARK: - State for the sheet

@MainActor
@Observable
final class StorySoFarModel {
    struct Card: Identifiable {
        let index: Int
        let title: String
        var summary: String?
        var failed = false
        let complete: Bool
        var id: Int { index }
    }

    private(set) var cards: [Card] = []
    private(set) var working: String?
    private(set) var limitLabel = ""
    private(set) var answer: String?
    private(set) var answering = false
    var question = ""

    @ObservationIgnored private var source: StorySource?
    @ObservationIgnored private var cache = RecapCache()

    let availability = StorySoFar.availability

    func load(_ source: StorySource?) async {
        guard let source else { return }
        self.source = source
        limitLabel = source.limitLabel
        cache = RecapCache.load(bookKey: source.bookKey)
        let worthy = source.chapters.filter { $0.text.count >= RecapText.minimumCharacters }
        cards = worthy.map { chapter in
            let cached = cache.chapters[chapter.index]
            // A cached partial chapter is still good if the reader hasn't gone much further.
            let fresh = cached.map { chapter.complete ? $0.length == chapter.text.count : chapter.text.count - $0.length < 2_000 } ?? false
            return Card(index: chapter.index, title: chapter.title, summary: fresh ? cached?.summary : nil, complete: chapter.complete)
        }
        guard case .available = availability else { return }
        await fillMissing()
    }

    /// Recaps chapters that don't have one yet, newest first (what the reader needs most).
    private func fillMissing() async {
        guard let source else { return }
        for card in cards.reversed() where card.summary == nil && !card.failed {
            guard let chapter = source.chapters.first(where: { $0.index == card.index }) else { continue }
            working = card.complete ? "Recapping \(card.title)…" : "Catching up on \(card.title) so far…"
            do {
                let summary = try await Recapper.recap(chapter.text, chapterTitle: card.title, bookTitle: source.bookTitle)
                update(card.index) { $0.summary = summary }
                cache.chapters[card.index] = .init(title: card.title, summary: summary, length: chapter.text.count)
                cache.save(bookKey: source.bookKey)
            } catch is CancellationError {
                break
            } catch {
                update(card.index) { $0.failed = true }
            }
        }
        working = nil
    }

    func ask() async {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let source, !q.isEmpty, !answering else { return }
        answering = true
        answer = nil
        defer { answering = false }
        let recaps = cards.compactMap { card in card.summary.map { "\(card.title): \($0)" } }
        let recent = source.chapters.last.map(\.text) ?? ""
        do {
            answer = try await Recapper.answer(q, recaps: recaps, recentText: recent, bookTitle: source.bookTitle)
        } catch {
            answer = (error as? LocalizedError)?.errorDescription ?? "Couldn't answer that right now."
        }
    }

    private func update(_ index: Int, _ change: (inout Card) -> Void) {
        guard let i = cards.firstIndex(where: { $0.index == index }) else { return }
        change(&cards[i])
    }
}

// MARK: - Sheet

/// "The Story So Far": a recap per chapter read, newest first, and a box to ask about it.
struct StorySoFarSheet: View {
    let source: @MainActor () async -> StorySource?
    @State private var model = StorySoFarModel()
    @State private var loaded = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label(model.limitLabel.isEmpty ? "Only from pages you've read" : model.limitLabel, systemImage: "lock.shield")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.inkMuted)

                    if case .unavailable(let why) = model.availability {
                        EmptyNote("Recaps aren't available", detail: why)
                    } else {
                        askBox
                        if let working = model.working {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(working).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1)
                            }
                        }
                    }

                    if loaded && model.cards.isEmpty {
                        EmptyNote("Nothing to recap yet", detail: "Read a little further and come back.")
                    }
                    ForEach(model.cards.reversed()) { card in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(card.complete ? card.title : "\(card.title) · so far")
                                .font(Theme.display(17))
                                .foregroundStyle(Theme.ink)
                            if let summary = card.summary {
                                Text(summary).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.85))
                            } else if card.failed {
                                Text("Apple Intelligence couldn't recap this one.").font(.footnote).foregroundStyle(Theme.inkFaint)
                            } else {
                                Text("Waiting…").font(.footnote).foregroundStyle(Theme.inkFaint)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassPanel(cornerRadius: 18, padding: 16)
                    }

                    Text("Made on this \(DeviceName.model) by Apple Intelligence from the pages you've read. It can be wrong.")
                        .font(.caption)
                        .foregroundStyle(Theme.inkFaint)
                }
                .padding(20)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .ambientBackground()
            .navigationTitle("The Story So Far")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task {
                guard !loaded else { return }
                let src = await source()
                loaded = true
                await model.load(src)
            }
        }
    }

    private var askBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                TextField("Ask about the story so far", text: $model.question)
                    .submitLabel(.send)
                    .onSubmit { Task { await model.ask() } }
                if model.answering {
                    ProgressView()
                } else if !model.question.isEmpty {
                    Button("Ask") { Task { await model.ask() } }.buttonStyle(.smallPill(selected: true))
                }
            }
            .glassField()
            if let answer = model.answer {
                Text(answer).font(.subheadline).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPanel(cornerRadius: 18, padding: 14)
            }
        }
    }
}
