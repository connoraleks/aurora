import SwiftUI

/// Connects the reader's own computer: they put Book Worms at home on it and type this code there.
struct AddComputerSheet: View {
    let api: AuroraAPI

    @Environment(\.dismiss) private var dismiss
    @State private var code: String?
    @State private var error: String?
    /// The computers there were when this opened.
    @State private var before: Set<UUID>?
    /// Goes up with each new code asked for.
    @State private var tries = 0
    private let places = BookPlaces.shared

    /// Where the program and its steps are, for the computer.
    static let page = AppConfig.webURL.appending(path: "at-home")

    init(api: AuroraAPI) { self.api = api }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        Text("On your computer, open **\(Self.page.host() ?? "bookworms.live")/at-home** and follow the steps there.")
                        ShareLink(item: Self.page) { Text("Send the link to your computer").foregroundStyle(Theme.accent) }
                    } header: {
                        Text("1. Get Book Worms at home")
                    } footer: {
                        Text("It keeps your books on your own computer, with a copy of the ones in your iCloud. Your clubs can borrow the ones you choose. The computer has to be on for that.")
                    }
                    Section {
                        if let code {
                            Text(code)
                                .font(.system(.largeTitle, design: .monospaced).weight(.semibold))
                                .foregroundStyle(Theme.ink)
                                .minimumScaleFactor(0.5)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .textSelection(.enabled)
                                .accessibilityLabel(code.map(String.init).joined(separator: " "))
                            HStack(spacing: 10) {
                                ProgressView().controlSize(.small)
                                Text("Waiting for your computer…").foregroundStyle(Theme.inkMuted)
                            }
                        } else if let error {
                            Text(error).foregroundStyle(Theme.inkMuted)
                            AccentButton("Try again") { tries += 1 }
                        } else {
                            ProgressView().frame(maxWidth: .infinity)
                        }
                    } header: {
                        Text("2. Type this code there")
                    } footer: {
                        Text("The code works once, for 15 minutes. Don't give it to anyone: it lets a computer in to your account's books.")
                    }
                }
                .themedRows()
            }
            .themedForm()
            .navigationTitle("Your computer")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
        }
        .sheetClose()
        .followsAppTheme()
        .task(id: tries) {
            if before == nil { before = Set(places.lending.computers.map(\.id)) }
            await newCode()
            if code != nil { await wait() }
        }
    }

    private func newCode() async {
        error = nil
        code = nil
        do {
            let new = try await api.computerCode()
            code = "\(new.prefix(4))-\(new.dropFirst(4))"
        } catch {
            self.error = ErrorText.reason(error)
        }
    }

    /// Looks every few seconds, for as long as a code is good.
    private func wait() async {
        for _ in 0 ..< 225 {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await places.lending.refresh()
            if let new = places.lending.computers.first(where: { before?.contains($0.id) == false }) {
                Haptics.success()
                dismiss()
                await places.refresh(new.key)
                return
            }
        }
        code = nil
        error = "That code ran out. Get a new one."
    }
}
