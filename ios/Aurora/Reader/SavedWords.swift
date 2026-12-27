import SwiftUI
import UIKit

/// The system dictionary for a word (Apple's Look Up).
struct DictionaryView: UIViewControllerRepresentable {
    let term: String

    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController {
        UIReferenceLibraryViewController(term: term)
    }

    func updateUIViewController(_ controller: UIReferenceLibraryViewController, context: Context) {}
}

/// The sentence with the word in bold.
func sentenceText(_ sentence: String, word: String) -> Text {
    guard let range = WordDefinitions.range(of: word, in: sentence) else { return Text(sentence) }
    return Text(sentence[..<range.lowerBound])
        + Text(sentence[range]).bold().foregroundStyle(Theme.ink)
        + Text(sentence[range.upperBound...])
}

/// What Look Up on one selected word opens: what the word means, the sentence it is in, Save, and
/// Apple's dictionary for more.
struct WordSheet: View {
    let model: ReaderModel
    let picked: PickedWord
    @State private var showsDictionary = false

    private var saved: Annotation? { model.savedEntry(for: picked.word) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(picked.word)
                            .font(Theme.display(30))
                            .foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                        WordMeanings(word: picked.word, sentence: picked.sentence)
                        if !picked.sentence.isEmpty {
                            sentenceText(picked.sentence, word: picked.word)
                                .font(.callout)
                                .foregroundStyle(Theme.inkMuted)
                                .lineLimit(6)
                        }
                        Text("Saved words are under Contents and in Stats.")
                            .font(.caption)
                            .foregroundStyle(Theme.inkFaint)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                // Under the text, not in it: they stay in reach however much a word means.
                HStack(spacing: 10) {
                    saveButton
                    Button {
                        showsDictionary = true
                    } label: {
                        Label("Dictionary", systemImage: "character.book.closed")
                    }
                    .buttonStyle(.pillSecondary)
                    .accessibilityHint("Opens your iPhone's dictionary")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .themedForm()
            .sheetCloseToolbarItem(.trailing)
            .sheet(isPresented: $showsDictionary) {
                DictionaryView(term: picked.word).ignoresSafeArea()
            }
        }
        .sheetClose("Done")
        .presentationDetents([.height(400), .large])
        .presentationContentInteraction(.scrolls)
    }

    @ViewBuilder
    private var saveButton: some View {
        if let saved {
            Button {
                model.remove([saved])
            } label: {
                Label("Saved", systemImage: "checkmark")
            }
            .buttonStyle(.pillSecondary)
            .accessibilityHint("Removes it from your saved words")
        } else {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                model.saveWord(picked)
            } label: {
                Label("Save word", systemImage: "plus")
            }
            .buttonStyle(.pill)
        }
    }
}

/// What a word means, looked up by itself in the dictionary inside the app.
struct WordMeanings: View {
    let word: String
    let sentence: String
    /// Nil until it has been looked up.
    @State private var entries: [WordDefinitions.Entry]?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let entries {
                if entries.isEmpty {
                    Text("No definition here for this word. Your iPhone's dictionary may have it.")
                        .font(.body)
                        .foregroundStyle(Theme.inkMuted)
                        .accessibilityIdentifier("word-not-found")
                }
                ForEach(Array(entries.prefix(4).enumerated()), id: \.element.id) { place, entry in
                    // The kind of word it is in this sentence comes first, and says more.
                    meanings(of: entry, most: place == 0 ? 3 : 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: word) {
            let asked = (word: word, sentence: sentence)
            entries = await Task.detached(priority: .userInitiated) {
                WordDefinitions.bundled?.entries(for: asked.word, in: asked.sentence) ?? []
            }.value
        }
    }

    private func meanings(of entry: WordDefinitions.Entry, most: Int) -> some View {
        let shown = Array(entry.meanings.prefix(most))
        let kind: Text = Text(entry.kind.label).italic().foregroundStyle(Theme.inkMuted)
        return VStack(alignment: .leading, spacing: 4) {
            // "lummox's" is under lummox, so it says so.
            (entry.word == word ? kind : Text(entry.word).bold().foregroundStyle(Theme.ink) + Text("  ") + kind)
                .font(.subheadline)
            ForEach(Array(shown.enumerated()), id: \.offset) { number, meaning in
                Text(shown.count > 1 ? "\(number + 1). \(meaning)" : meaning)
                    .font(.body)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("word-meaning")
    }
}

/// One saved word in a list.
struct SavedWordRow: View {
    let word: Annotation
    var showsBook = false

    @Environment(\.colorScheme) private var scheme
    /// It sits on Paper or your theme's color, from Stats and in the reader.
    private var themed: Bool { AppThemeStore.shared.fillsForms(in: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(word.excerpt).font(.headline).foregroundStyle(.primary)
                Spacer()
                Text(word.createdAt, format: .dateTime.month(.abbreviated).day())
                    .font(.caption).foregroundStyle(Theme.quietInk)
            }
            if let context = word.context, !context.isEmpty {
                sentenceText(context, word: word.excerpt)
                    .font(.callout)
                    .foregroundStyle(Theme.quietInk)
                    .lineLimit(3)
            }
            let source = [showsBook ? word.bookTitle : nil, word.chapterTitle].compactMap { $0 }.joined(separator: " · ")
            if !source.isEmpty {
                Text(source).font(.caption).foregroundStyle(themed ? AnyShapeStyle(Theme.inkFaint) : AnyShapeStyle(.tertiary)).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Every saved word from every book on this iPhone, newest first.
struct SavedWordsView: View {
    @State private var words: [Annotation] = []
    @State private var lookingUp: String?
    @State private var query = ""

    private var shown: [Annotation] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return words }
        return words.filter { $0.excerpt.lowercased().contains(q) || ($0.bookTitle ?? "").lowercased().contains(q) }
    }

    var body: some View {
        Group {
            if words.isEmpty {
                ContentUnavailableView(
                    "No saved words yet",
                    systemImage: "character.book.closed",
                    description: Text("While reading, press and hold a word, then tap Look Up to save it.").foregroundStyle(Theme.secondaryText)
                )
            } else {
                List {
                    ForEach(shown) { word in
                        Button { lookingUp = word.excerpt } label: { SavedWordRow(word: word, showsBook: true) }
                            .clearRow()
                    }
                    .onDelete { offsets in
                        let gone = offsets.map { shown[$0] }
                        for word in gone { AnnotationStore.removeWord(id: word.id) }
                        words.removeAll { w in gone.contains { $0.id == w.id } }
                    }
                }
                .themedList()
                .searchable(text: $query, prompt: "Search words")
                .searchHint("Search words", typed: query)
            }
        }
        .themedForm()
        .navigationTitle("Saved words")
        .onAppear { words = AnnotationStore.allWords() }
        .sheet(item: Binding(get: { lookingUp.map(LookupTerm.init) }, set: { lookingUp = $0?.term })) { item in
            DictionaryView(term: item.term).ignoresSafeArea()
        }
    }

    private struct LookupTerm: Identifiable {
        let term: String
        var id: String { term }
    }
}

extension PickedWord: Identifiable {
    var id: String { "\(chapter):\(offset)" }
}
