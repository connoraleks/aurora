import SwiftUI

/// The Tags row of a book page's "More": this copy's tags (each opens the Library showing
/// the books that carry it, with a button to take it off), tags you already use to add with
/// one tap, and a box for a new one. Only you see your tags. Same as TagsEditor on the website.
struct BookTagsRow: View {
    /// This copy's tags, in the order they were added.
    let tags: [String]
    /// Every tag you use, most used first.
    let mine: [BookTags.Count]
    /// A checked tag, in the spelling you already use, to put on the book.
    let add: (String) -> Void
    let remove: (String) -> Void
    /// Opens the Library on the books that carry the tag.
    let open: (String) -> Void
    @State private var draft = ""
    @State private var problem: String?
    /// What the box held when `problem` was set: the note goes once the text changes.
    @State private var problemDraft = ""
    @FocusState private var typing: Bool

    private var full: Bool { tags.count >= BookTags.perBook }

    var body: some View {
        BookMoreRow(icon: "tag", label: "Tags", value: BookTags.line(tags)) {
            Text("Your own labels for this book, like comfort read or borrowed from Mom. Only you see them.")
                .font(.footnote).foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if !tags.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(tags, id: \.self) { tag in chip(tag) }
                }
            }
            // Narrowed by what's typed; when nothing of yours starts that way, all of them stay.
            let narrowed = full ? [] : BookTags.suggestions(mine, onBook: tags, typed: draft)
            let suggestions = narrowed.isEmpty && !full ? BookTags.suggestions(mine, onBook: tags) : narrowed
            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tags you use").font(.caption).foregroundStyle(Theme.inkFaint)
                    FlowLayout(spacing: 8) {
                        ForEach(suggestions, id: \.self) { tag in
                            Button {
                                submit(tag)
                            } label: {
                                Label(tag, systemImage: "plus")
                            }
                            .buttonStyle(.smallPill)
                            .accessibilityLabel("Add tag \(tag)")
                        }
                    }
                }
            }
            if full {
                Text("That's \(BookTags.perBook) tags, the most a book can have. Take one off to add another.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // Notes sit above the box: the keyboard covers what is under it while typing.
                if BookTags.tooLong(draft) {
                    Text(BookTags.tooLongNote).font(.footnote).foregroundStyle(Theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let problem, draft == problemDraft {
                    Text(problem).font(.footnote).foregroundStyle(Theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    TextField("New tag", text: $draft)
                        .textInputAutocapitalization(.never)
                        .submitLabel(.done)
                        .focused($typing)
                        .onSubmit { submit(draft) }
                        // The text is left as typed and tidied when it's added: nothing
                        // watches each keystroke (rewriting it mid-keystroke dropped letters).
                        .glassField()
                    Button("Add tag") { submit(draft) }
                        .buttonStyle(.smallPill)
                        .disabled(BookTags.clean(draft).isEmpty || BookTags.tooLong(draft))
                }
                .frame(maxWidth: 420)
            }
        }
    }

    /// One tag of this book: its name opens the Library on that tag, the cross takes it off.
    private func chip(_ tag: String) -> some View {
        HStack(spacing: 0) {
            Button { open(tag) } label: {
                Text(tag)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(Theme.ink)
                    .padding(.leading, 14)
                    .padding(.trailing, 4)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tag)
            .accessibilityHint("Shows your books with this tag")
            Button { remove(tag) } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.inkMuted)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove tag \(tag)")
        }
        // Chips sit in rows: past the second accessibility size one would be wider than the screen.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        // The capsule is drawn shorter than the 44pt the two buttons take taps on.
        .background(Capsule().fill(Theme.surfaceSunken).padding(.vertical, 5))
        .overlay(Capsule().stroke(Theme.line).padding(.vertical, 5))
    }

    private func submit(_ text: String) {
        // Return on the keyboard gets here too; the note under the box already says why.
        if BookTags.tooLong(text) { return }
        if let why = BookTags.problem(text, onBook: tags) {
            problem = why
            problemDraft = draft
            return
        }
        problem = nil
        add(BookTags.knownSpelling(mine, text))
        draft = ""
    }
}

/// Your tags on a book as small ribbons under its title (only you see them); one opens the
/// Library on the books that carry it.
struct BookTagRibbons: View {
    let tags: [String]
    let open: (String) -> Void

    var body: some View {
        if !tags.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    Button { open(tag) } label: {
                        Text(tag)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                            .foregroundStyle(Theme.ink)
                            .padding(.leading, 9)
                            .padding(.trailing, 10)
                            .padding(.vertical, 5)
                            .background(Theme.surface, in: Self.shape)
                            .overlay(Self.shape.stroke(Theme.line))
                            // The ribbon's colored edge.
                            .overlay(alignment: .leading) {
                                Rectangle().fill(Theme.accent).frame(width: 3)
                            }
                            .clipShape(Self.shape)
                            .onCard()
                            // Looks the same size, but taps land above and below (about 44pt in all).
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                            .padding(.vertical, -9)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Your tag \(tag)")
                    .accessibilityHint("Shows your books with this tag")
                }
            }
            // Labels, not reading text: they stop growing at the first accessibility size.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.top, 2)
        }
    }

    /// Square at the colored edge, round at the far end.
    private static let shape = UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3, bottomTrailingRadius: 14, topTrailingRadius: 14)
}
