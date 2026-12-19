import SwiftUI

/// Arrange Home: put Home's cards in your order and switch off the ones you don't use.
/// Saved with the account, so the website shows the same Home.
struct ArrangeHomeSheet: View {
    let api: AuroraAPI
    var onSaved: (HomeArrangement) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var home: HomeArrangement
    @State private var isSaving = false
    @State private var error: String?

    init(api: AuroraAPI, current: HomeArrangement, onSaved: @escaping (HomeArrangement) -> Void) {
        self.api = api
        self.onSaved = onSaved
        _home = State(initialValue: current)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ArrangeHomeRows(home: $home)
                } footer: {
                    Text("Your greeting stays at the top. The book you put first sits right under it, ahead of New for you and the getting-started card. A card with nothing to show, like Up next with an empty list, stays out of the way on its own. It's the same on the website.")
                }
                Section {
                    Button("Back to the usual Home") { withAnimation(.snappy) { home = .usual } }
                        .disabled(home == .usual)
                }
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle("Arrange Home")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(isSaving)
                }
            }
        }
        .sheetClose("Cancel")
    }

    private func save() {
        isSaving = true
        Task {
            do {
                try await api.saveHomeArrangement(home)
                onSaved(home)
                dismiss()
            } catch {
                self.error = "Couldn't save your Home. Check your connection and try again."
            }
            isSaving = false
        }
    }
}

/// Home's cards in order: move one up or down, or switch it off. Rows of a Form.
struct ArrangeHomeRows: View {
    @Binding var home: HomeArrangement

    var body: some View {
        ForEach(Array(home.order.enumerated()), id: \.element) { index, card in
            let hidden = home.isHidden(card)
            HStack(spacing: 10) {
                Text("\(index + 1)").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.inkMuted).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.label).foregroundStyle(Theme.ink)
                    Text(hidden ? "Hidden from Home" : card.hint).font(.caption).foregroundStyle(Theme.inkMuted)
                }
                .opacity(hidden ? 0.6 : 1)
                Spacer(minLength: 4)
                Menu {
                    Button("Move up", systemImage: "arrow.up") { home.order = home.order.moving(from: index, to: index - 1) }
                        .disabled(index == 0)
                    Button("Move down", systemImage: "arrow.down") { home.order = home.order.moving(from: index, to: index + 1) }
                        .disabled(index == home.order.count - 1)
                    Button("Move to top", systemImage: "arrow.up.to.line") { home.order = home.order.moving(from: index, to: 0) }
                        .disabled(index == 0)
                } label: {
                    Image(systemName: "arrow.up.arrow.down").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Move \(card.label)")
                Toggle("Show \(card.label)", isOn: Binding(
                    get: { !home.isHidden(card) },
                    set: { show in
                        if show { home.hidden.removeAll { $0 == card } } else if !home.hidden.contains(card) { home.hidden.append(card) }
                    }
                ))
                .labelsHidden()
            }
        }
        .onMove { home.order.move(fromOffsets: $0, toOffset: $1) }
    }
}
