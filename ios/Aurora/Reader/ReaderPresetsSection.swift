import SwiftUI

/// "Your setups" at the top of the reader's settings: the looks you saved by name. Tap one
/// to switch the page to it; save the look the page has now under a name; rename or remove
/// one from its row (swipe, or press and hold).
struct ReaderPresetsSection: View {
    @Binding var preferences: ReaderPreferences
    @State private var presets = ReaderPresets.load()
    @State private var naming: Naming?
    @State private var draft = ""
    @State private var problem: String?

    /// What the name box is for.
    private enum Naming: Equatable {
        case saving
        case renaming(ReaderPreset)
    }

    private var current: ReaderPreset? { ReaderPresets.current(presets, for: preferences) }

    var body: some View {
        Section {
            ForEach(presets) { preset in row(preset) }
            // One of these two rows is always there, so the name box hangs on it.
            Group {
                if ReaderPresets.isFull(presets) {
                    Text("That's \(ReaderPresets.most) setups, the most you can keep. Remove one to save another.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Button("Save this look as a setup…") {
                        draft = ""
                        problem = nil
                        naming = .saving
                    }
                }
            }
            .alert(alertTitle, isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
                TextField("Name", text: $draft)
                Button("Save") { finishNaming() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(alertMessage)
            }
            if let problem {
                Text(problem).font(.footnote).foregroundStyle(Theme.danger)
            }
        } header: {
            Text("Your setups")
        } footer: {
            Text(presets.isEmpty
                ? "Keep the page color, layout, typeface, size, spacing and margins under a name, like Bedtime or Daylight, and switch with one tap. Kept on this \(DeviceName.model)."
                : "Tap a setup to switch the page to it. Swipe one, or press and hold it, to rename or remove it.")
        }
    }

    private var alertTitle: String {
        if case .renaming = naming { return "Rename setup" }
        return "Name this setup"
    }

    private var alertMessage: String {
        if case .renaming = naming { return "Up to \(ReaderPresets.nameMax) characters." }
        return "Like Bedtime or Daylight. A name you already use is updated to this look."
    }

    private func row(_ preset: ReaderPreset) -> some View {
        let isCurrent = preset.id == current?.id
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            problem = nil
            var changed = preferences
            changed.apply(preset.look)
            preferences = changed
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.name).font(.body.weight(isCurrent ? .semibold : .regular)).foregroundStyle(.primary)
                    Text(preset.look.summary).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if isCurrent {
                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(preset.name), \(preset.look.summary)")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .swipeActions(edge: .trailing) {
            Button("Remove", role: .destructive) { remove(preset) }
            Button("Rename") { rename(preset) }
        }
        .contextMenu {
            Button("Rename", systemImage: "pencil") { rename(preset) }
            Button("Remove", systemImage: "trash", role: .destructive) { remove(preset) }
        }
    }

    private func rename(_ preset: ReaderPreset) {
        draft = preset.name
        problem = nil
        naming = .renaming(preset)
    }

    private func remove(_ preset: ReaderPreset) {
        problem = nil
        keep(presets.filter { $0.id != preset.id })
    }

    private func finishNaming() {
        switch naming {
        case .saving:
            if let saved = ReaderPresets.saving(preferences.look, as: draft, in: presets) { keep(saved) }
        case .renaming(let preset):
            if let why = ReaderPresets.renameProblem(draft, for: preset.id, in: presets) {
                problem = why
            } else {
                keep(ReaderPresets.renaming(preset.id, to: draft, in: presets))
            }
        case nil:
            break
        }
        naming = nil
    }

    private func keep(_ changed: [ReaderPreset]) {
        withAnimation(.snappy) { presets = changed }
        ReaderPresets.save(changed)
    }
}
