import SwiftUI
import UniformTypeIdentifiers

/// Dragging books in the Library: hold a cover and move it onto a shelf's name to put it on that
/// shelf (they take the place of the Library's shelf row while you drag, see ShelfDropRow), or (My order) onto another cover to move it there. Status changes live in the
/// long-press menu's Move to (Connor dropped a status tray: two menus at once). The thing
/// dragged is the book's web link, so dropping it in Messages or Notes shares it.
///
/// SwiftUI doesn't say when a book is let go, and says it was picked up only the first time (iOS
/// keeps what it was given for the next drags of that cover). So everything that takes drops says
/// when a drag is over it, which book that is, and when it leaves. The shelves show only in between.
extension BookActions {
    static func dragURL(_ entry: ShelfEntry) -> URL {
        AppConfig.bookURL(entry.bookId)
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

    /// The book of a drag that's still in the air: its link can't be read until it's dropped, but
    /// its name can, and that's the title (BookDragSource). The drop itself goes by the link.
    private func entry(over info: DropInfo) -> ShelfEntry? {
        guard let title = info.itemProviders(for: [.url]).first?.suggestedName else { return nil }
        return shelf?.entries.first { $0.book.title == title }
    }

    /// The drag is moving over something that takes drops: bring up the shelves if they aren't,
    /// and keep them up. Every drop area calls this, because each hides the ones behind it. It
    /// comes many times a second, even while the finger is still, so a second without it means the
    /// book is over something that takes no drops (a title bar, the tabs) or was let go there.
    func keepDragging(_ info: DropInfo) {
        endDragSoon(after: .seconds(1))
        guard dragging == nil, let entry = entry(over: info) else { return }
        Haptics.pickUp()
        Motion.run { dragging = entry }
    }

    /// The finger left a drop area, or the drag ended without a drop. The next area it enters
    /// calls this off.
    func endDragSoon(after pause: Duration = .milliseconds(450)) {
        endTask?.cancel()
        endTask = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            Motion.run { self?.dragging = nil }
        }
    }

    func endDrag() {
        endTask?.cancel()
        Motion.run { dragging = nil }
    }

    /// A book dropped on a custom shelf's name: put it on that shelf.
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

extension BookActions {
    /// Whether a drop on this section would change anything for the book being dragged.
    func sectionWants(_ id: String) -> Bool {
        guard let entry = dragging else { return true }
        return sectionDrop(id, entry: entry) != nil
    }

    private func sectionDrop(_ id: String, entry: ShelfEntry) -> SectionDrop? {
        Bookcase.sectionDrop(id, status: entry.status, finishedOn: entry.finishedOn,
                             today: FinishDateSheet.localDay.string(from: .now))
    }

    /// A book dropped on a section of the Library (Want to read, Read in 2024, Read, date
    /// unknown…): move it there. A year asks which day, starting from a sensible one.
    func drop(_ urls: [URL], onSection id: String, title: String) -> Bool {
        endDrag()
        guard let entry = entry(dropped: urls), let action = sectionDrop(id, entry: entry) else { return false }
        switch action {
        case .status(let status):
            move(entry, to: status)
        case .pickDate(let day):
            sheet = .finishOn(entry, day)
        case .undated:
            let previous = entry.status == "finished" ? entry.finishedOn : nil
            let wasFinished = entry.status == "finished"
            Task {
                await perform(binding(\.error)) { try await self.api.finishEarlier(shelfEntryId: entry.id, day: nil) }
                await shelf?.refresh()
                guard error == nil else { return }
                Haptics.success()
                // Undo puts back the date it had; un-finishing would lose more than it saves.
                var undo: (@MainActor () async -> Void)?
                if wasFinished {
                    undo = {
                        try? await self.api.finishEarlier(shelfEntryId: entry.id, day: previous)
                        await self.shelf?.refresh()
                    }
                }
                show("Moved to \(title)", undo: undo)
            }
        }
        return true
    }
}

extension View {
    /// Lets a cover or row of your own Library be picked up and dragged.
    @ViewBuilder
    func bookDrag(ifOwn entry: ShelfEntry?, image: UIImage? = nil) -> some View {
        if let entry, BookDragSource.isOn {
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
    /// Off in the tap-through tests (`-noBookDrags`). Holding a book that can also be dragged
    /// leaves one of iOS's own animations unfinished while the menu is open, and a test waits a
    /// full minute for it before every step. Nothing runs meanwhile, so readers don't notice.
    static let isOn: Bool = {
        #if DEBUG
        !ProcessInfo.processInfo.arguments.contains("-noBookDrags")
        #else
        true
        #endif
    }()

    let entry: ShelfEntry
    let image: UIImage?

    func body(content: Content) -> some View {
        // Not .draggable: it can't name the link, and the name is how a drop area knows the book.
        content.onDrag {
            let link = NSItemProvider(object: BookActions.dragURL(entry) as NSURL)
            link.suggestedName = entry.book.title
            return link
        } preview: {
            BookCoverView(title: entry.book.title, author: entry.book.authors.first, image: image,
                          url: entry.coverUrl.flatMap(URL.init(string:)), width: 92)
        }
    }
}

/// The whole screen as a drop area that takes nothing: it only tells us a drag is still over
/// the Library, and when it leaves or ends.
private struct BookDragWatcher: DropDelegate {
    let actions: BookActions

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.url]) }
    func dropEntered(info: DropInfo) { actions.keepDragging(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        actions.keepDragging(info)
        // Not .cancel: iOS then never says the book was let go, and the pills stay lit.
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { actions.endDragSoon() }
    func performDrop(info: DropInfo) -> Bool {
        actions.endDrag()
        return false
    }
}

/// A pill that takes a dragged book: a shelf's name, or the way out of an open stack.
struct BookDropPill: ViewModifier {
    let drop: ([URL]) -> Bool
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
                drop(urls)
            } isTargeted: { on in
                targeted = on
                if on {
                    actions.endTask?.cancel()
                    Haptics.select()
                } else {
                    actions.endDragSoon()
                }
            }
    }
}

/// While a book of an open stack is dragged: a place along the bottom to let it go, out of the stack.
struct TakeOutBar: View {
    let stack: UUID
    @Environment(BookActions.self) private var actions
    @Environment(ShelfModel.self) private var shelf

    var body: some View {
        if let dragged = actions.dragging, shelf.stackOf[dragged.id] == stack {
            Label("Take out of the stack", systemImage: "square.stack.3d.up.slash")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, 20)
                .frame(maxWidth: 420, minHeight: 64)
                .floatingBar(in: Capsule())
                .contentShape(Capsule())
                .modifier(BookDropPill { urls in
                    actions.endDrag()
                    guard let entry = actions.entry(dropped: urls), shelf.stackOf[entry.id] == stack else { return false }
                    actions.unstack([entry])
                    return true
                })
                .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// A section of your own Library that takes a dragged book and moves it there, and of any
/// bookcase of yours that takes your keepsakes (KeepsakeDrag.swift). Outlined while a book that
/// would change, or a keepsake going to the end of the shelf, hovers over it; a keepsake going
/// between two books shows a bar there.
struct SectionDropTarget: ViewModifier {
    let id: String
    let title: String
    let enabled: Bool
    var keepsakes: KeepsakeTarget? = nil
    @Environment(BookActions.self) private var actions: BookActions?
    @State private var targeted = false

    private var books: BookActions? { enabled && Bookcase.sectionTakesDrops(id) ? actions : nil }

    func body(content: Content) -> some View {
        if books != nil || keepsakes != nil {
            let mark = keepsakes?.carry.mark.flatMap { $0.section == id ? $0 : nil }
            let outlined = targeted || (mark != nil && mark?.bar == nil)
            content
                .coordinateSpace(.named(KeepsakeTarget.space(id)))
                .overlay(alignment: .topLeading) {
                    if let bar = mark?.bar {
                        // Outlined, so it shows on a shelf back as well as on the page.
                        Capsule().fill(Theme.accent)
                            .overlay(Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1))
                            .frame(width: bar.width, height: bar.height)
                            .offset(x: bar.minX, y: bar.minY)
                            .allowsHitTesting(false)
                    }
                }
                .padding(8)
                .background {
                    if outlined {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Theme.accent.opacity(0.08))
                            .overlay {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                            }
                            .transition(.opacity)
                    }
                }
                .padding(-8)
                .animation(.snappy(duration: 0.18), value: outlined)
                // The gaps between covers and the empty end of a row take drops too.
                .contentShape(Rectangle())
                // A drop area hides the ones behind it, the screen's BookDragWatcher included, so
                // this one takes books even when the section doesn't want them, and passes that on.
                .onDrop(of: (actions != nil ? [.url] : []) + (keepsakes != nil ? [.auroraKeepsake] : []),
                        delegate: SectionDropDelegate(id: id, title: title, actions: actions, takesBooks: books != nil, keepsakes: keepsakes, targeted: $targeted))
        } else {
            content
        }
    }
}

private struct SectionDropDelegate: DropDelegate {
    let id: String
    let title: String
    let actions: BookActions?
    /// False when no book can be moved here (a series, or while selecting).
    let takesBooks: Bool
    let keepsakes: KeepsakeTarget?
    @Binding var targeted: Bool

    private var books: BookActions? { takesBooks ? actions : nil }

    private func keepsake(_ info: DropInfo) -> KeepsakeTarget? { keepsakes.flatMap { $0.carries(info) ? $0 : nil } }

    func validateDrop(info: DropInfo) -> Bool { keepsake(info) != nil || (actions != nil && info.hasItemsConforming(to: [.url])) }

    func dropEntered(info: DropInfo) { hover(info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        hover(info)
        // Also where no book can be moved (see BookDragWatcher): letting go there moves nothing.
        return DropProposal(operation: .move)
    }

    private func hover(_ info: DropInfo) {
        if let keepsakes = keepsake(info) { return keepsakes.hover(info, over: nil) }
        guard let books else {
            actions?.keepDragging(info)
            return
        }
        books.keepDragging(info)
        let wants = books.sectionWants(id)
        if wants && !targeted { Haptics.select() }
        if wants != targeted { targeted = wants }
    }

    func dropExited(info: DropInfo) {
        targeted = false
        keepsakes?.leave(nil)
        // Straight onto the title bar, no other drop area would say the drag left.
        actions?.endDragSoon()
    }

    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        if let keepsakes = keepsake(info) { return keepsakes.drop(info, over: nil) }
        guard let books, let provider = info.itemProviders(for: [.url]).first else {
            actions?.endDrag()
            return false
        }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            Task { @MainActor in
                if let url { _ = books.drop([url], onSection: id, title: title) } else { books.endDrag() }
            }
        }
        return true
    }
}
