import SwiftUI

/// The box to write in. The book button ties a message to a book: whoever hasn't reached your
/// place in it sees that something is waiting, not the words. The book stays picked for the next
/// message, since one spoiler tends to follow another; the line above the box always says so.
struct ChatComposer: View {
    let name: String
    let books: [ChatPlace]
    @Binding var reply: ChatMessage?
    let send: (String, UUID?) -> Void
    @State private var text = ""
    @State private var picked: UUID?
    @FocusState private var focused: Bool

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var book: ChatPlace? { books.first { $0.id == picked } }

    var body: some View {
        VStack(spacing: 8) {
            if let reply {
                WritingStrip(title: "Replying to \(reply.authorName)", detail: reply.body ?? "", clear: "Stop replying") { self.reply = nil }
            }
            if let book {
                WritingStrip(title: "About \(book.title)", detail: Chat.coverHint(book.percent), clear: "Not about \(book.title)") { picked = nil }
            }
            HStack(alignment: .bottom, spacing: 8) {
                if !books.isEmpty { bookButton }
                field
            }
        }
        .padding(.horizontal, ChatView.margin)
        .padding(.vertical, 8)
        .settles(on: [reply?.id, picked])
        .onChange(of: reply?.id) { _, id in if id != nil { focused = true } }
    }

    private var field: some View {
        WritingField("Message", spoken: "Message \(name)", text: $text, focused: $focused, send: sendIt)
            .onChange(of: text) { _, now in
                if now.count > Chat.messageLimit { text = String(now.prefix(Chat.messageLimit)) }
            }
    }

    private var bookButton: some View {
        Menu {
            Section("Which book is this about?") {
                ForEach(books) { book in
                    Toggle(isOn: Binding(get: { picked == book.id }, set: { picked = $0 ? book.id : nil })) {
                        Text(book.title)
                        Text(Chat.placeLine(book.percent))
                    }
                }
            }
            if picked != nil { Button("Not about a book") { picked = nil } }
        } label: {
            Image(systemName: picked == nil ? "book" : "book.fill")
                .staysInCircle()
                .foregroundStyle(picked == nil ? Theme.inkMuted : Theme.accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(picked == nil ? Theme.surface : Theme.accentSoft))
                .background(Theme.frost, in: Circle())
                .overlay { if picked == nil { Circle().strokeBorder(Theme.line) } }
                .contentShape(Circle())
        }
        .accessibilityLabel(book.map { "About \($0.title). Change the book" } ?? "Say which book this is about")
    }

    private func sendIt() {
        guard !words.isEmpty else { return }
        Haptics.tap()
        send(words, book?.id)
        text = ""
        reply = nil
    }
}

/// A line above a `WritingField` about what is being written ("Replying to Ana"), with a way to
/// take it off.
struct WritingStrip: View {
    let title: String
    let detail: String
    /// What VoiceOver calls the ✕.
    let clear: String
    let onClear: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(Theme.inkMuted) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Button {
                KeyboardDismissal.keepOpen()
                onClear()
            } label: {
                Image(systemName: "xmark").font(.caption.weight(.bold)).staysInCircle().foregroundStyle(Theme.inkMuted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(clear)
        }
        .padding(.leading, 14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface))
        .background(Theme.frost, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
        .onCard()
        .transition(.opacity)
    }
}

/// The round box to write a message or a reply in, over a page that scrolls behind it. The arrow
/// that sends it comes with the first letter, inside the box, so an empty one is all box.
struct WritingField: View {
    let hint: String
    /// What VoiceOver calls the box, when the hint alone doesn't say who it goes to.
    var spoken: String?
    /// One is on its way already.
    var sending = false
    @Binding var text: String
    let focused: FocusState<Bool>.Binding
    let send: () -> Void

    init(_ hint: String, spoken: String? = nil, text: Binding<String>, sending: Bool = false, focused: FocusState<Bool>.Binding, send: @escaping () -> Void) {
        self.hint = hint
        self.spoken = spoken
        self.sending = sending
        _text = text
        self.focused = focused
        self.send = send
    }

    private var hasWords: Bool { text.contains { !$0.isWhitespace } }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            TextField(hint, text: $text, axis: .vertical)
                .lineLimit(1 ... 6)
                .focused(focused)
                .font(.callout)
                .foregroundStyle(Theme.ink)
                .accessibilityLabel(spoken ?? hint)
                // Return sends from a keyboard you can touch-type on, as on the website; the one on
                // screen starts a new line.
                .onKeyPress(keys: [.return], phases: .down) { press in
                    guard !press.modifiers.contains(.shift) else { return .ignored }
                    send()
                    return .handled
                }
                .padding(.leading, 16)
                .padding(.trailing, hasWords ? 4 : 16)
                .padding(.vertical, 11)
            if hasWords {
                SendArrow(enabled: !sending, action: send)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .frame(minHeight: 44)
        .settles(on: hasWords)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.surface))
        // Messages pass behind the box and its buttons.
        .background(Theme.frost, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.fieldEdge))
        .onCard()
    }
}

/// The round arrow that sends what's in a `WritingField`. The keyboard stays up for the next one.
private struct SendArrow: View {
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button {
            KeyboardDismissal.keepOpen()
            action()
        } label: {
            Image(systemName: "arrow.up")
                .font(.body.weight(.bold))
                .staysInCircle()
                .foregroundStyle(.pagePrimaryInk)
                .frame(width: 36, height: 36)
                .background(Circle().fill(.pagePrimary))
                // The whole end of the box answers, not only the circle.
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel("Send")
    }
}

private extension View {
    /// A symbol in a 44-point circle stops growing before it leaves the circle.
    func staysInCircle() -> some View { dynamicTypeSize(...DynamicTypeSize.xxLarge) }
}
