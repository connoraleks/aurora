import SwiftUI

/// Appearance, typeface, size, spacing and layout for the reader.
struct ReaderSettingsSheet: View {
    @Bindable var model: ReaderModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Appearance", selection: $model.preferences.appearance) {
                        ForEach(ReaderPreferences.Appearance.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Text") {
                    Picker("Typeface", selection: $model.preferences.typeface) {
                        ForEach(ReaderPreferences.Typeface.allCases) { Text($0.label).tag($0) }
                    }
                    LabeledSlider(label: "Size", icon: "textformat.size", value: $model.preferences.fontSize, range: ReaderPreferences.fontSizeRange, step: 0.1, format: { "\(Int(($0 * 100).rounded()))%" })
                    LabeledSlider(label: "Line spacing", icon: "arrow.up.and.down.text.horizontal", value: $model.preferences.lineHeight, range: ReaderPreferences.lineHeightRange, step: 0.1, format: { String(format: "%.1f×", $0) })
                    LabeledSlider(label: "Margins", icon: "arrow.left.and.right.text.vertical", value: $model.preferences.margins, range: ReaderPreferences.marginsRange, step: 0.25, format: { String(format: "%.2g×", $0) })
                    Button("Reset text") {
                        model.preferences.typeface = .publisher
                        model.preferences.fontSize = 1
                        model.preferences.lineHeight = 1
                        model.preferences.margins = 1
                    }
                    .font(.footnote)
                }
                Section {
                    Toggle("Scroll instead of pages", isOn: $model.preferences.scroll)
                    Toggle("Keep the screen awake", isOn: $model.preferences.keepAwake)
                } footer: {
                    Text("Select a word and choose Look Up for the dictionary.")
                }
            }
            .navigationTitle("Reading")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct LabeledSlider: View {
    let label: String
    let icon: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(label, systemImage: icon)
                Spacer()
                Text(format(value)).monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.subheadline)
            Slider(value: $value, in: range, step: step) { Text(label) }
        }
        .accessibilityElement(children: .combine)
    }
}
