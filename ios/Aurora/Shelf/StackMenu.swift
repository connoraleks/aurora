import SwiftUI

/// What happens when you hold one of your own stacks in the Library: rename it, or take it
/// apart (which asks first; every book stays in your library). A tap still opens it. A series
/// stacked by itself has no menu: it isn't a stack you made, and the "Stack series" switch
/// under Arrange is what folds it. Mirrors the website's stack menu (src/components/stack-menu.tsx).
private struct StackMenu: ViewModifier {
    let stack: BookActions.StackTarget
    // Optional: with no host on the screen there is no menu.
    @Environment(BookActions.self) private var actions: BookActions?

    func body(content: Content) -> some View {
        if let actions {
            // The lifted copy is a little bigger than the tile, so the edges of its name and
            // count aren't cut off; the tile itself stays the size it was.
            content
                .padding(8)
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contextMenu {
                    Button("Rename…", systemImage: "pencil") {
                        actions.stackName = stack.name
                        actions.renamingStack = stack
                        actions.showsStackRename = true
                    }
                    Button("Unstack all", systemImage: "square.stack.3d.up.slash", role: .destructive) { actions.unstacking = stack }
                }
                .padding(-8)
        } else {
            content
        }
    }
}

extension View {
    /// Long-press menu for one of the reader's own stacks (nil: someone else's, or a series).
    @ViewBuilder
    func stackMenu(_ stack: BookActions.StackTarget?) -> some View {
        if let stack { modifier(StackMenu(stack: stack)) } else { self }
    }

    /// An empty slot of a series (a book you don't have yet): the short book menu, so it can
    /// be added without opening its page.
    @ViewBuilder
    func missingBookMenu(_ book: MissingSeriesBook, enabled: Bool = true) -> some View {
        if enabled {
            bookMenu(bookId: book.id, title: book.title, coverURL: book.coverUrl.flatMap(URL.init(string:)))
        } else {
            self
        }
    }
}
