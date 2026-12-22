import SwiftUI

/// What your own bookcase lets a keepsake's sheet do: move it to another shelf, put it away,
/// and open Bookcase look in Customize your page.
struct KeepsakeActions {
    let api: AuroraAPI
    /// After a change is saved, with how to change the look the bookcase shows, so it moves
    /// at once (your Library keeps the look on this phone; a profile keeps it on its page).
    let changed: (_ update: @escaping (ShelfLook) -> ShelfLook) -> Void
}

/// A keepsake up close, from a tap on it in a bookcase: its name, the stamp it came with and
/// what earning it takes. On your own bookcase it also picks the shelf it stands on
/// (Automatic, or any section with books) and puts it away. Matches the website's KeepsakeCard
/// (src/components/keepsake-card.tsx).
struct KeepsakeSheet: View {
    struct Shelf: Identifiable, Equatable {
        let id: String
        let title: String
    }

    let keepsake: Keepsake
    let style: ShelfLook.Style
    /// The section it stands in now.
    let standsOn: String?
    /// The section it was moved to, when that section shows in this bookcase.
    let chosen: String?
    /// The sections it can stand in, in order.
    let shelves: [Shelf]
    /// Nil on someone else's bookcase: the sheet only shows it.
    let actions: KeepsakeActions?
    @Environment(\.dismiss) private var dismiss
    @State private var picked: String?
    @State private var saving = false
    @State private var error: String?
    @State private var customizing = false

    init(keepsake: Keepsake, style: ShelfLook.Style, standsOn: String?, chosen: String?, shelves: [Shelf], actions: KeepsakeActions?) {
        self.keepsake = keepsake
        self.style = style
        self.standsOn = standsOn
        self.chosen = chosen
        self.shelves = shelves
        self.actions = actions
        _picked = State(initialValue: chosen)
    }

    var body: some View {
        NavigationStack {
            List {
                Section { header }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                if actions != nil {
                    Section {
                        choice(nil, title: "Automatic",
                               detail: picked == nil ? "Now on \(shelves.first { $0.id == standsOn }?.title ?? "a shelf")" : "Finds a shelf by itself")
                        ForEach(shelves) { shelf in choice(shelf.id, title: shelf.title) }
                    } header: {
                        Text("Stands on")
                    } footer: {
                        Text("It stands on the same shelf in your Library and on your profile, wherever that shelf shows.")
                    }
                    Section {
                        Button("Put away", role: .destructive) { putAway() }
                            .disabled(saving)
                        Button("Shelf style and keepsakes") { customizing = true }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .listSectionSpacing(.compact)
            .contentMargins(.top, 4, for: .scrollContent)
            .background(Theme.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(placement: .confirmationAction)
        }
        .sheetClose("Done")
        .errorAlert($error)
        .sheet(isPresented: $customizing) {
            if let api = actions?.api { CustomizePageSheet(api: api, startStep: .shelfLook) }
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            ShelfSample(style: style) {
                // The drawing stands on the bottom of its 72 by 108 box; only its own height
                // takes room, so the picture sits just under the bar.
                KeepsakeView(keepsake: keepsake, decorative: true).frame(width: 72, height: 108)
                    .frame(height: 72 * keepsake.height, alignment: .bottom)
            }
            .frame(width: 140)
            .padding(.bottom, 4)
            Text(keepsake.name).font(Theme.display(26)).foregroundStyle(Theme.ink)
            Text("A keepsake from the \(keepsake.stampName) stamp")
                .font(.subheadline).foregroundStyle(Theme.ink)
            Text("Earned by: \(keepsake.goal.lowercased())")
                .font(.subheadline).foregroundStyle(Theme.inkMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    /// One shelf to stand on, checked when it's the one.
    private func choice(_ id: String?, title: String, detail: String? = nil) -> some View {
        let on = picked == id
        return Button {
            if !on { move(to: id) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Theme.ink).fontWeight(on ? .medium : .regular)
                    if let detail { Text(detail).font(.caption).foregroundStyle(Theme.inkFaint) }
                }
                Spacer()
                if on { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Theme.accent) }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(saving)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func move(to section: String?) {
        guard let actions else { return }
        let before = picked
        picked = section
        saving = true
        let spot = section.map { ShelfLook.Spot(section: $0) }
        Task {
            do {
                try await actions.api.moveKeepsake(keepsake, to: spot)
                let k = keepsake
                actions.changed { $0.moving(k, to: spot) }
            } catch {
                picked = before
                self.error = "Couldn't move it. Try again."
            }
            saving = false
        }
    }

    private func putAway() {
        guard let actions else { return }
        saving = true
        Task {
            do {
                try await actions.api.setKeepsake(keepsake, on: false)
                let k = keepsake
                actions.changed { look in
                    var next = look
                    next.keepsakes.removeAll { $0 == k }
                    return next
                }
                dismiss()
            } catch SocialError.message(let text) {
                self.error = text
            } catch {
                self.error = "Couldn't put it away. Try again."
            }
            saving = false
        }
    }
}
