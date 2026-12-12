import SwiftUI
import UniformTypeIdentifiers

/// Dragging books in the Library: hold a cover and move it onto a status in the tray that
/// slides up ("Reading now", "Want to read", "Read", "Didn't finish") or onto a shelf pill.
/// The thing dragged is the book's web link, so dropping it in Messages or Notes shares it.
///
/// SwiftUI says when a drag starts (its preview is drawn) but not when it ends, so the screen
/// watches the drag over itself: once the finger has been off every drop target for a moment,
/// or the drag was dropped or cancelled, the tray goes away.
extension BookActions {
    static func dragURL(_ entry: ShelfEntry) -> URL {
        AppConfig.webURL.appending(path: "books/\(entry.bookId.uuidString.lowercased())")
    }

    /// The shelf entry behind a dropped book link, if it's one of yours.
    func entry(dropped urls: [URL]) -> ShelfEntry? {
        for url in urls {
            guard url.host() == AppConfig.webURL.host(),
                  url.pathComponents.dropLast().last == "books",
                  let id = UUID(uuidString: url.lastPathComponent)
            else { continue }
            if let entry = shelf?.entry(bookId: id) { return entry }
        }
        return nil
    }

    /// The drag preview was built. iOS builds it when a long-press lifts the cover, before
    /// anyone knows whether this is a drag or the menu, so only remember the book here; the
    /// tray comes up once the finger actually moves it over the screen (keepDragging).
    func beginDrag(_ entry: ShelfEntry) {
        pendingDrag = entry
    }

    /// The drag is moving over something that takes drops: bring up the tray if it isn't,
    /// and keep it up.
    func keepDragging() {
        endTask?.cancel()
        guard dragging == nil, let entry = pendingDrag else { return }
        Haptics.pickUp()
        withAnimation(.snappy) { dragging = entry }
    }

    /// The finger left the screen's drop areas, or the drag ended without a drop.
    func endDragSoon() {
        endTask?.cancel()
        endTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            self?.pendingDrag = nil
            withAnimation(.snappy) { self?.dragging = nil }
        }
    }

    func endDrag() {
        endTask?.cancel()
        pendingDrag = nil
        withAnimation(.snappy) { dragging = nil }
    }

    /// A book dropped on a status: move it there (Read asks when you finished).
    func drop(_ urls: [URL], onStatus status: String) -> Bool {
        endDrag()
        guard let entry = entry(dropped: urls) else { return false }
        if entry.status == status {
            show("Already in \(Self.statusLabel(status))")
        } else {
            move(entry, to: status)
        }
        return true
    }

    /// A book dropped on a custom shelf pill: put it on that shelf.
    func drop(_ urls: [URL], onShelf collection: ShelfCollection) -> Bool {
        endDrag()
        guard let entry = entry(dropped: urls) else { return false }
        if collection.entryIds.contains(entry.id) {
            show("Already on \(collection.name)")
        } else {
            setShelf(collection, entry: entry, on: true)
        }
        return true
    }
}

extension View {
    /// Lets a cover or row of your own Library be picked up and dragged.
    @ViewBuilder
    func bookDrag(ifOwn entry: ShelfEntry?, image: UIImage? = nil) -> some View {
        if let entry {
            modifier(BookDragSource(entry: entry, image: image))
        } else {
            self
        }
    }

    /// Watches drags over this screen so the status tray can come and go.
    func watchesBookDrags(_ actions: BookActions) -> some View {
        onDrop(of: [.url], delegate: BookDragWatcher(actions: actions))
    }
}

private struct BookDragSource: ViewModifier {
    let entry: ShelfEntry
    let image: UIImage?
    @Environment(BookActions.self) private var actions

    func body(content: Content) -> some View {
        content.draggable(BookActions.dragURL(entry)) {
            BookCoverView(title: entry.book.title, author: entry.book.authors.first, image: image,
                          url: entry.coverUrl.flatMap(URL.init(string:)), width: 92)
                .onAppear { actions.beginDrag(entry) }
        }
    }
}

/// The whole screen as a drop area that takes nothing: it only tells us a drag is still over
/// the Library, and when it leaves or ends.
private struct BookDragWatcher: DropDelegate {
    let actions: BookActions

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.url]) }
    func dropEntered(info: DropInfo) { actions.keepDragging() }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        actions.keepDragging()
        return DropProposal(operation: .cancel)
    }
    func dropExited(info: DropInfo) { actions.endDragSoon() }
    func performDrop(info: DropInfo) -> Bool {
        actions.endDrag()
        return false
    }
}

/// The four statuses, slid up from the bottom while a book is being dragged.
struct BookDropTray: View {
    @Environment(BookActions.self) private var actions

    var body: some View {
        if let book = actions.dragging {
            HStack(spacing: 8) {
                ForEach(BookActions.statusOrder, id: \.self) { status in
                    StatusDropTarget(status: status, current: book.status == status)
                }
            }
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 20, y: 8)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: 560)
            .watchesBookDrags(actions)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityHidden(true)
        }
    }
}

private struct StatusDropTarget: View {
    let status: String
    let current: Bool
    @Environment(BookActions.self) private var actions
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.body.weight(.semibold))
            Text(BookActions.statusLabel(status))
                .font(.caption.weight(.medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(targeted ? Theme.primaryInk : current ? Theme.inkFaint : Theme.ink)
        .frame(maxWidth: .infinity, minHeight: 64)
        .padding(.horizontal, 4)
        .background(targeted ? Theme.primary : Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .scaleEffect(targeted ? 1.06 : 1)
        .animation(.snappy(duration: 0.18), value: targeted)
        .dropDestination(for: URL.self) { urls, _ in
            actions.drop(urls, onStatus: status)
        } isTargeted: { on in
            targeted = on
            if on {
                actions.keepDragging()
                UISelectionFeedbackGenerator().selectionChanged()
            } else {
                actions.endDragSoon()
            }
        }
    }

    private var icon: String {
        switch status {
        case "reading": return "book"
        case "want_to_read": return "bookmark"
        case "finished": return "checkmark.circle"
        default: return "xmark.circle"
        }
    }
}

/// A shelf pill that takes a dragged book.
struct ShelfDropTarget: ViewModifier {
    let collection: ShelfCollection
    @Environment(BookActions.self) private var actions
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if actions.dragging != nil {
                    Capsule()
                        .strokeBorder(targeted ? Theme.accent : Theme.accent.opacity(0.55), style: StrokeStyle(lineWidth: targeted ? 2.5 : 1.5, dash: targeted ? [] : [5, 4]))
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(targeted ? 1.08 : 1)
            .animation(.snappy(duration: 0.18), value: targeted)
            .dropDestination(for: URL.self) { urls, _ in
                actions.drop(urls, onShelf: collection)
            } isTargeted: { on in
                targeted = on
                if on {
                    actions.keepDragging()
                    UISelectionFeedbackGenerator().selectionChanged()
                } else {
                    actions.endDragSoon()
                }
            }
    }
}
