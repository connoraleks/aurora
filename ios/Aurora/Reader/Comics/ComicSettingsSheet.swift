import SwiftUI

/// The comic reader's settings, in a sheet like the book reader's: how pages are read and
/// shown. Everything here used to sit in the reader's ••• menu.
struct ComicSettingsSheet: View {
    @Bindable var model: ComicReaderModel

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: Binding(get: { model.vertical }, set: { model.setVertical($0) })) {
                        Label("Vertical scroll", systemImage: "arrow.up.and.down")
                    }
                } header: {
                    Text("Reading")
                } footer: {
                    Text("Scroll down one long strip, for webtoons. Turn it off to turn pages one at a time.")
                }
                // Turning pages, pairing them and trimming margins only apply page by page.
                if !model.vertical {
                    Section {
                        Toggle(isOn: $model.preferences.panelView) {
                            Label("Panel View", systemImage: "rectangle.split.2x2")
                        }
                    } footer: {
                        Text("Taps step through a page panel by panel where the panels can be found, and show the whole page where they can't.")
                    }
                    if !model.preferences.panelView {
                        Section {
                            Picker("Pages", selection: $model.preferences.spreadMode) {
                                ForEach(ComicSpreadMode.allCases) { Text($0.label).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            Toggle(isOn: $model.preferences.coverAlone) {
                                Label("Cover on its own", systemImage: "book.closed")
                            }
                        } header: {
                            Text("Pages")
                        } footer: {
                            Text("Auto shows two pages side by side when the screen is wider than it is tall, like the Duo unfolded and turned sideways.")
                        }
                    }
                    Section {
                        Toggle(isOn: Binding(get: { model.rightToLeft }, set: { _ in model.toggleDirection() })) {
                            Label("Right to left (manga)", systemImage: "arrow.left")
                        }
                        Toggle(isOn: $model.preferences.cropBorders) {
                            Label("Crop borders", systemImage: "crop")
                        }
                    }
                }
                if FoldDetector.deviceFolds {
                    Section {
                        Toggle("Book mode", isOn: $model.preferences.bookMode)
                    } footer: {
                        Text("Open a comic folded to see its cover, and unfold to open it at your page. Folding while you read closes it and saves your place.")
                    }
                }
                Section {
                    Toggle(isOn: $model.preferences.keepAwake) {
                        Label("Keep the screen awake", systemImage: "sun.max")
                    }
                }
            }
            .themedForm()
            .startsUnderTitle()
            .navigationTitle("Comic settings")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
        }
        .sheetClose("Done")
        .presentationDetents([.medium, .large])
    }
}
