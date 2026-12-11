import SwiftUI

/// Pick the edition's cover you know, when the automatic one is a translation, a
/// large-print reissue or just not your copy. Mirrors the website's /books/:id/cover.
struct CoverPickerSheet: View {
    let api: AuroraAPI
    let bookId: UUID
    let title: String
    let onChosen: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var options: [CoverOption]?
    @State private var saving: String?
    @State private var error: String?

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Pick the edition you know. Everyone in your clubs sees the cover you choose.")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkMuted)
                    if let options {
                        if options.isEmpty {
                            Text("Open Library doesn't list other editions of this book with covers.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.inkMuted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 40)
                        } else {
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                                ForEach(options) { option in tile(option) }
                            }
                        }
                    } else if error == nil {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                    }
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(Theme.danger)
                    }
                }
                .padding()
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Choose a cover")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .task { await load() }
        }
    }

    private func tile(_ option: CoverOption) -> some View {
        let isCurrent = option.current == true
        return Button {
            choose(option)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                AsyncImage(url: option.thumbnailURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Theme.surfaceSunken
                }
                .aspectRatio(2 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isCurrent ? Theme.accent : Color.clear, lineWidth: 2.5)
                }
                .overlay {
                    if saving == option.coverUrl { ProgressView() }
                }
                Group {
                    if isCurrent {
                        Text("Current").fontWeight(.semibold).foregroundStyle(Theme.ink)
                    } else if option.recommended {
                        Text("Suggested").fontWeight(.semibold).foregroundStyle(Theme.ink)
                    }
                    Text(option.label + languageSuffix(option.language)).foregroundStyle(Theme.inkMuted)
                }
                .font(.caption2)
                .lineLimit(3)
            }
        }
        .buttonStyle(.plain)
        .disabled(isCurrent || saving != nil)
        .accessibilityLabel("Use the \(option.label) cover")
    }

    private func languageSuffix(_ code: String?) -> String {
        guard let code, code != "eng" else { return "" }
        let names = ["spa": "Spanish", "fre": "French", "ger": "German", "ita": "Italian", "por": "Portuguese", "dut": "Dutch", "jpn": "Japanese"]
        return " · " + (names[code] ?? code)
    }

    private func load() async {
        do {
            options = try await api.coverOptions(bookId: bookId)
        } catch {
            self.error = "Open Library didn't answer. Try again in a minute."
        }
    }

    private func choose(_ option: CoverOption) {
        saving = option.coverUrl
        error = nil
        Task {
            do {
                try await api.chooseCover(bookId: bookId, coverUrl: option.coverUrl)
                await onChosen()
                dismiss()
            } catch {
                self.error = "Couldn't change the cover. Try again."
            }
            saving = nil
        }
    }
}
