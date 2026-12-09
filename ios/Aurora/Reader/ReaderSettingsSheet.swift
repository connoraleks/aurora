import ReaderKit
import SwiftUI

/// Layout, appearance, typeface, size and spacing for the reader.
struct ReaderSettingsSheet: View {
    @Bindable var model: ReaderModel
    @Environment(\.dismiss) private var dismiss

    private var isPublisher: Bool { model.preferences.layoutMode == .publisher }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Layout", selection: $model.preferences.layoutMode) {
                        Text("Publisher").tag(LayoutMode.publisher)
                        Text("Aurora").tag(LayoutMode.aurora)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Layout")
                } footer: {
                    Text(isPublisher
                        ? "The book's own fonts and spacing, as the publisher designed it."
                        : "Your typeface and spacing, keeping the book's headings, italics and images.")
                }
                Section {
                    Picker("Page turn", selection: $model.preferences.pageTurn) {
                        ForEach(PageTurn.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Two pages when there's room", isOn: $model.preferences.spreads)
                } header: {
                    Text("Pages")
                } footer: {
                    Text("Two pages show side by side when the screen is wider than it is tall, like the Duo unfolded and turned sideways.")
                }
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
                    .disabled(isPublisher)
                    LabeledSlider(label: "Size", icon: "textformat.size", value: $model.preferences.fontSize, range: ReaderPreferences.fontSizeRange, step: 0.1, format: { "\(Int(($0 * 100).rounded()))%" })
                    LabeledSlider(label: "Line spacing", icon: "arrow.up.and.down.text.horizontal", value: $model.preferences.lineHeight, range: ReaderPreferences.lineHeightRange, step: 0.1, format: { String(format: "%.1f×", $0) })
                        .disabled(isPublisher)
                    Toggle("Justify text", isOn: $model.preferences.justify)
                        .disabled(isPublisher)
                    LabeledSlider(label: "Margins", icon: "arrow.left.and.right.text.vertical", value: $model.preferences.margins, range: ReaderPreferences.marginsRange, step: 0.25, format: { String(format: "%.2g×", $0) })
                    Button("Reset text") {
                        model.preferences.typeface = .publisher
                        model.preferences.fontSize = 1
                        model.preferences.lineHeight = 1
                        model.preferences.margins = 1
                        model.preferences.justify = false
                    }
                    .font(.footnote)
                }
                Section {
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
