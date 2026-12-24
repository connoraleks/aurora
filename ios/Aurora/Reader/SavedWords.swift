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
    guard let range = sentence.range(of: word, options: [.caseInsensitive]) else { return Text(sentence) }
    return Text(sentence[..<range.lowerBound])
        + Text(sentence[range]).bold().foregroundStyle(Theme.ink)
        + Text(sentence[range.upperBound...])
}

/// What a long press on a word opens: the word in its sentence, Look Up, Save, and a way
/// on to selecting a passage from it.
struct WordSheet: View {
    let model: ReaderModel
    let picked: PickedWord
    @State private var showsDictionary = false
    @Environment(\.dismiss) private var dismiss

    private var saved: Annotation? { model.savedEntry(for: picked.word) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(picked.word)
                    .font(Theme.display(30))
                    .foregroundStyle(Theme.ink)
                if !picked.sentence.isEmpty {
                    sentenceText(picked.sentence, word: picked.word)
                        .font(.callout)
                        .foregroundStyle(Theme.inkMuted)
                        .lineLimit(6)
                }
                HStack(spacing: 10) {
                    Button {
                        showsDictionary = true
                    } label: {
                        Label("Look Up", systemImage: "character.book.closed")
                    }
                    .buttonStyle(.pillSecondary)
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
                Button {
                    model.selectText(from: picked)
                } label: {
                    Label("Select text", systemImage: "text.cursor")
                }
                .buttonStyle(.pillSecondary)
                .accessibilityHint("Selects this word on the page so you can stretch the selection")
                Text("To select a passage, hold a word and drag. Saved words are under Contents and in Stats.")
                    .font(.caption)
                    .foregroundStyle(Theme.inkFaint)
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sheetCloseToolbarItem(placement: .confirmationAction)
            .sheet(isPresented: $showsDictionary) {
                DictionaryView(term: picked.word).ignoresSafeArea()
            }
        }
        .sheetClose("Done")
        .presentationDetents([.height(350), .medium])
    }
}

/// One saved word in a list.
struct SavedWordRow: View {
    let word: Annotation
    var showsBook = false
    @Environment(\.readerLook) private var readerLook

    /// From Stats it sits on your theme's color; in the reader the grays stay.
    private var themed: Bool { !readerLook && AppThemeStore.shared.fillsForms }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(word.excerpt).font(.headline).foregroundStyle(.primary)
                Spacer()
                Text(word.createdAt, format: .dateTime.month(.abbreviated).day())
                    .font(.caption).foregroundStyle(themed ? AnyShapeStyle(Theme.secondaryText) : AnyShapeStyle(.secondary))
            }
            if let context = word.context, !context.isEmpty {
                sentenceText(context, word: word.excerpt)
                    .font(.callout)
                    .foregroundStyle(themed ? AnyShapeStyle(Theme.secondaryText) : AnyShapeStyle(.secondary))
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
                    description: Text("While reading, press and hold a word to look it up and save it.").foregroundStyle(Theme.secondaryText)
                )
            } else {
                List {
                    ForEach(shown) { word in
                        Button { lookingUp = word.excerpt } label: { SavedWordRow(word: word, showsBook: true) }
                            .listRowBackground(AppThemeStore.shared.fillsForms ? Color.clear : nil)
                    }
                    .onDelete { offsets in
                        let gone = offsets.map { shown[$0] }
                        for word in gone { AnnotationStore.removeWord(id: word.id) }
                        words.removeAll { w in gone.contains { $0.id == w.id } }
                    }
                }
                .listStyle(.plain)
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
