import ReaderKit
import SwiftUI

/// A slider over the whole book: a thin track with a tick at each chapter, filled with the
/// aurora gradient up to the reader's place. Dragging previews where it lands; letting go
/// jumps there.
struct BookScrubber: View {
    /// 0...100.
    let percent: Double
    /// 0...1, where each chapter starts.
    let ticks: [Double]
    var onChanged: (Double?) -> Void
    var onCommit: (Double) -> Void

    @State private var dragPercent: Double?
    private let thumb: CGFloat = 18

    private var shown: Double { dragPercent ?? percent }

    var body: some View {
        GeometryReader { geo in
            let usable = max(1, geo.size.width - thumb)
            let x = thumb / 2 + CGFloat(shown / 100) * usable
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.surfaceSunken)
                    .frame(height: 4)
                    .padding(.horizontal, thumb / 2)
                Capsule()
                    .fill(Theme.aurora)
                    .frame(width: max(0, x - thumb / 2), height: 4)
                    .offset(x: thumb / 2)
                ForEach(Array(ticks.enumerated()), id: \.offset) { _, tick in
                    Capsule()
                        .fill(Theme.inkFaint)
                        .frame(width: 1.5, height: 9)
                        .offset(x: thumb / 2 + CGFloat(tick) * usable - 0.75)
                }
                Circle()
                    .fill(Theme.surfaceRaised)
                    .overlay(Circle().strokeBorder(Theme.lineStrong, lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .frame(width: dragPercent == nil ? thumb : thumb + 6, height: dragPercent == nil ? thumb : thumb + 6)
                    .offset(x: x - (dragPercent == nil ? thumb : thumb + 6) / 2)
                    .animation(.easeOut(duration: 0.12), value: dragPercent == nil)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = (value.location.x - thumb / 2) / usable
                        let next = (min(1, max(0, Double(fraction))) * 100)
                        if dragPercent == nil { UISelectionFeedbackGenerator().selectionChanged() }
                        dragPercent = next
                        onChanged(next)
                    }
                    .onEnded { _ in
                        if let target = dragPercent { onCommit(target) }
                        dragPercent = nil
                        onChanged(nil)
                    }
            )
        }
        .frame(height: 30)
        .accessibilityElement()
        .accessibilityLabel("Position in book")
        .accessibilityValue("\(Int(percent.rounded())) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onCommit(min(100, percent + 1))
            case .decrement: onCommit(max(0, percent - 1))
            @unknown default: break
            }
        }
    }
}

/// A round glass button floating over the page, like Apple Books' reading controls.
struct ReaderBarButton: View {
    let systemImage: String
    let label: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(isOn ? Theme.accent : Color.primary)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .readerGlass(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

extension View {
    /// Liquid Glass on iOS 26 and later; a frosted material with a hairline before that.
    @ViewBuilder
    func readerGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Theme.line, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
        }
    }
}

/// Contents, bookmarks, highlights and saved words, in one sheet with a switch at the top.
struct ReaderContentsSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        case contents = "Contents"
        case bookmarks = "Bookmarks"
        case highlights = "Highlights"
        case words = "Words"
        var id: String { rawValue }
    }

    let model: ReaderModel
    @Binding var isPresented: Bool
    @State private var tab: Tab = .contents

    var body: some View {
        NavigationStack {
            Group {
                switch tab {
                case .contents: contents
                case .bookmarks: bookmarks
                case .highlights: highlights
                case .words: words
                }
            }
            .navigationTitle(model.title)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                Picker("Show", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { isPresented = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var contents: some View {
        let progress = model.contentsProgress()
        let items = model.tableOfContents
        return ScrollViewReader { proxy in
            List(Array(items.enumerated()), id: \.element.id) { index, item in
                Button {
                    isPresented = false
                    model.go(to: item)
                } label: {
                    contentsRow(item, fraction: progress.fractions[safe: index] ?? 0, isCurrent: progress.current == index)
                }
                .id(item.id)
            }
            .listStyle(.plain)
            .onAppear {
                if let current = progress.current, items.indices.contains(current) {
                    proxy.scrollTo(items[current].id, anchor: .center)
                }
            }
        }
    }

    private func contentsRow(_ item: ReaderTOCItem, fraction: Double, isCurrent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.title)
                    .font(isCurrent ? .body.weight(.semibold) : .body)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if isCurrent {
                    Text("You're here")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
            if fraction > 0 {
                AuroraProgressBar(fraction: fraction, height: 2)
                    .opacity(fraction >= 1 ? 0.45 : 1)
            }
        }
        .padding(.leading, CGFloat(item.depth) * 16)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isCurrent ? "You're here" : fraction >= 1 ? "Read" : fraction > 0 ? "\(Int(fraction * 100)) percent read" : "")
    }

    @ViewBuilder
    private var bookmarks: some View {
        let marks = model.bookmarks
        if marks.isEmpty {
            ContentUnavailableView(
                "No bookmarks yet",
                systemImage: "bookmark",
                description: Text("Tap the bookmark button while reading to save a page.")
            )
        } else {
            List {
                ForEach(marks) { mark in
                    Button {
                        isPresented = false
                        model.go(to: mark)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(mark.chapterTitle ?? "Bookmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer()
                                Text(mark.createdAt, format: .dateTime.month(.abbreviated).day())
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if !mark.excerpt.isEmpty {
                                Text(mark.excerpt)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .onDelete { offsets in
                    model.remove(offsets.map { marks[$0] })
                }
            }
            .listStyle(.plain)
        }
    }
}

extension ReaderContentsSheet {
    @ViewBuilder
    var highlights: some View {
        let marks = model.highlights
        if marks.isEmpty {
            ContentUnavailableView(
                "No highlights yet",
                systemImage: "highlighter",
                description: Text("Hold a word on the page and drag to select a passage, then tap Highlight.")
            )
        } else {
            List {
                ForEach(marks) { mark in
                    Button {
                        isPresented = false
                        model.go(to: mark)
                    } label: {
                        HighlightRow(mark: mark)
                    }
                    .contextMenu {
                        Button {
                            UIPasteboard.general.string = mark.excerpt
                        } label: {
                            Label("Copy", systemImage: "doc.on.doc")
                        }
                        ShareLink(item: model.quote(mark)) {
                            Label("Share quote", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                .onDelete { offsets in
                    model.remove(offsets.map { marks[$0] })
                }
            }
            .listStyle(.plain)
        }
    }

    @ViewBuilder
    var words: some View {
        let saved = model.savedWords
        if saved.isEmpty {
            ContentUnavailableView(
                "No saved words yet",
                systemImage: "character.book.closed",
                description: Text("Press and hold a word on the page to look it up and save it.")
            )
        } else {
            List {
                ForEach(saved) { word in
                    Button {
                        isPresented = false
                        model.go(to: word)
                    } label: {
                        SavedWordRow(word: word)
                    }
                }
                .onDelete { offsets in
                    model.remove(offsets.map { saved[$0] })
                }
            }
            .listStyle(.plain)
        }
    }
}

/// One highlight in a list: its colour, the passage, and where it's from.
struct HighlightRow: View {
    let mark: Annotation

    private var colour: HighlightColour {
        mark.colour.flatMap(HighlightColour.init) ?? .yellow
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(uiColor: colour.swatch))
                .frame(width: 4)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(mark.excerpt)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .lineLimit(5)
                    .multilineTextAlignment(.leading)
                HStack {
                    Text(mark.chapterTitle ?? "Highlight")
                        .lineLimit(1)
                    Spacer()
                    Text(mark.createdAt, format: .dateTime.month(.abbreviated).day())
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(colour.label) highlight: \(mark.excerpt)")
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
