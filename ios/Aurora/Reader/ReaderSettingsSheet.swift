import ReaderKit
import SwiftUI

/// Layout, appearance, typeface, size and spacing for the reader, and the setups saved by name.
struct ReaderSettingsSheet: View {
    @Bindable var model: ReaderModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isPublisher: Bool { model.preferences.layoutMode == .publisher }

    var body: some View {
        NavigationStack {
            Form {
                ReaderPresetsSection(preferences: $model.preferences)
                Section("Page color") {
                    AppearanceSwatches(selection: $model.preferences.appearance, systemIsDark: model.systemIsDark)
                }
                Section {
                    Picker("Layout", selection: $model.preferences.layoutMode) {
                        Text("Publisher").tag(LayoutMode.publisher)
                        Text("Custom").tag(LayoutMode.aurora)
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
                    Text(reduceMotion
                        ? "Reduce Motion is on in the iPhone's Accessibility settings, so pages change without the curl. Two pages show side by side when the screen is wider than it is tall, like the Duo unfolded and turned sideways."
                        : "Two pages show side by side when the screen is wider than it is tall, like the Duo unfolded and turned sideways.")
                }
                if FoldDetector.deviceFolds {
                    Section {
                        Toggle("Book mode", isOn: $model.preferences.bookMode)
                    } footer: {
                        Text("Open a book folded to see its cover, and unfold to open it at your page. Folding while you read closes the book and saves your place.")
                    }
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
                    AccentButton("Reset text") {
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
                    Text("Press and hold a word on the page, then tap Look Up to save it.")
                }
                if StorySoFar.isSupportedDevice {
                    Section {
                        Toggle("Get recaps ready as I read", isOn: $model.preferences.prepareRecaps)
                    } footer: {
                        Text("The Story So Far is made in the background from the pages you've read, on this \(DeviceName.model). It waits in Low Power Mode.")
                    }
                }
            }
            .themedForm()
            .navigationTitle("Themes and settings")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
        }
        .sheetClose("Done")
        // A sheet keeps the light or dark it opened with, and this one changes the page's: say it
        // here, so the sheet follows. A page of your own color keeps its own side.
        .preferredColorScheme(AppThemeStore.shared.side ?? (model.theme.isDark ? .dark : .light))
        .presentationDetents([.medium, .large])
    }
}

/// The page colours as round "Aa" swatches, like Apple Books' themes.
private struct AppearanceSwatches: View {
    @Binding var selection: ReaderPreferences.Appearance
    let systemIsDark: Bool

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ReaderPreferences.Appearance.allCases) { option in
                let theme = Self.theme(option, systemIsDark: systemIsDark)
                let selected = option == selection
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    selection = option
                } label: {
                    VStack(spacing: 6) {
                        ZStack {
                            if option == .system {
                                // Half Paper, half Night: follows the phone's own setting.
                                HStack(spacing: 0) {
                                    Color(uiColor: ReaderTheme.paper.background.platformColor)
                                    Color(uiColor: ReaderTheme.night.background.platformColor)
                                }
                                .clipShape(Circle())
                            } else {
                                Circle().fill(Color(uiColor: theme.background.platformColor))
                            }
                            Text("Aa")
                                .font(.system(size: 17, weight: .semibold, design: .serif))
                                .foregroundStyle(Color(uiColor: theme.text.platformColor))
                        }
                        .frame(width: 52, height: 52)
                        .overlay(Circle().strokeBorder(Theme.lineStrong, lineWidth: 0.5))
                        .overlay(Circle().strokeBorder(Theme.accent, lineWidth: selected ? 2.5 : 0).padding(-4))
                        Text(option.label)
                            .font(.caption.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? AnyShapeStyle(.primary) : Theme.quietInk)
                            .themedInk()
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
    }

    private static func theme(_ appearance: ReaderPreferences.Appearance, systemIsDark: Bool) -> ReaderTheme {
        var preferences = ReaderPreferences()
        preferences.appearance = appearance
        return preferences.theme(systemIsDark: systemIsDark)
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
                Text(format(value)).monospacedDigit().foregroundStyle(Theme.quietInk)
            }
            .font(.subheadline)
            .themedInk()
            Slider(value: $value, in: range, step: step) { Text(label) }
        }
        .accessibilityElement(children: .combine)
    }
}
