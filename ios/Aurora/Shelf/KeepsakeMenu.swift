import SwiftUI

/// What your own bookcase lets you do with a keepsake: move it to another shelf, put it away,
/// and open Bookcase look in Customize your page.
struct KeepsakeActions {
    let api: AuroraAPI
    /// Changes the look the bookcase shows, so a move or a put-away is on screen at once
    /// (your Library keeps the look on this phone; a profile keeps it on its page).
    let changed: (_ update: @escaping (ShelfLook) -> ShelfLook) -> Void
    /// Says what a menu choice did, at the bottom of the screen: the shelf can be off screen.
    let said: (_ note: String) -> Void
}

/// What happens when you hold a keepsake on your own bookcase: a lifted preview and a menu to
/// move it to a shelf or put it away, like a book's (BookMenu.swift). It does by menu what
/// dragging does by hand. Matches the website's menu (src/components/keepsake-card.tsx).
struct KeepsakeMenu {
    /// A section a keepsake can stand in.
    struct Shelf: Identifiable, Equatable {
        let id: String
        let title: String
    }

    /// The section it stands in now.
    let standsOn: String?
    /// The section it was moved to, when that section shows in this bookcase. Nil: Automatic.
    let chosen: String?
    /// The sections it can stand in, in order.
    let shelves: [Shelf]
    /// To the end of a shelf, or (nil) wherever it finds one by itself.
    let move: (Shelf?) -> Void
    let putAway: () -> Void
    let customize: () -> Void

    var standingTitle: String? { shelves.first { $0.id == standsOn }?.title }
}

private struct KeepsakeMenuItems: View {
    let menu: KeepsakeMenu

    var body: some View {
        Menu {
            // A picker, so the shelf it's on is checked, and VoiceOver says so.
            Picker("Move to", selection: Binding(get: { menu.chosen }, set: { id in
                if id != menu.chosen { menu.move(menu.shelves.first { $0.id == id }) }
            })) {
                Text("Automatic").tag(String?.none)
                ForEach(menu.shelves) { Text($0.title).tag(Optional($0.id)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label("Move to", systemImage: "arrow.right.circle")
            if let title = menu.standingTitle { Text(menu.chosen == nil ? "Automatic, now on \(title)" : title) }
        }
        Button("Put away", systemImage: "archivebox", action: menu.putAway)
        Divider()
        Button("Bookcase look", systemImage: "books.vertical", action: menu.customize)
    }
}

/// The lifted card shown above the menu: the keepsake, its name and where it stands.
private struct KeepsakeMenuPreview: View {
    let keepsake: Keepsake
    let standingTitle: String?

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            KeepsakeView(keepsake: keepsake, decorative: true)
                .frame(width: 84, height: 126)
                .frame(height: 84 * keepsake.height, alignment: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                Text(keepsake.name).font(Theme.display(20)).foregroundStyle(Theme.ink)
                Text("From the \(keepsake.stampName) stamp").font(.footnote).foregroundStyle(Theme.inkMuted)
                if let standingTitle { Text(standingTitle).font(.caption).foregroundStyle(Theme.inkMuted) }
            }
            .frame(width: 170, alignment: .leading)
        }
        .padding(14)
        .background(Theme.surfaceRaised)
        .onCard()
    }
}

extension View {
    /// Hold a keepsake for its menu; nothing on someone else's bookcase (nil).
    @ViewBuilder
    func keepsakeMenu(_ keepsake: Keepsake, _ menu: KeepsakeMenu?) -> some View {
        if let menu {
            contextMenu {
                KeepsakeMenuItems(menu: menu)
            } preview: {
                KeepsakeMenuPreview(keepsake: keepsake, standingTitle: menu.standingTitle)
            }
        } else {
            self
        }
    }
}
