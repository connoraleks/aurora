import SwiftUI

/// Asks once whether to keep your ebooks and comics in your iCloud. Settings has the same switch.
struct CloudLibraryCard: View {
    private let cloud = CloudLibrary.shared

    init() {}

    var body: some View {
        if cloud.asks {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "icloud")
                        .font(.title3)
                        .foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Keep your books in your iCloud?")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text(CloudLibrary.pitch)
                            .font(.footnote)
                            .foregroundStyle(Theme.inkMuted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { choices }
                    VStack(alignment: .leading, spacing: 8) { choices }
                }
            }
            .glassPanel()
        }
    }

    @ViewBuilder
    private var choices: some View {
        Button("Keep in iCloud") { Motion.run { cloud.choose(true) } }
            .buttonStyle(.pill)
        Button("Not now") { Motion.run { cloud.choose(false) } }
            .buttonStyle(.pillSecondary)
            .accessibilityHint("You can turn it on in Settings later")
    }
}

extension CloudLibrary {
    static let pitch = "Your ebooks and comics will be on every iPhone and iPad you use, in the Book Worms folder in iCloud Drive. Only you can see them, and they count toward your iCloud storage. Change this any time in Settings."
}

/// Where a book's file is, in a few words. Nothing when it's simply here and in iCloud.
struct CloudMarkLabel: View {
    let book: LocalBook
    private let cloud = CloudLibrary.shared

    init(book: LocalBook) { self.book = book }

    var body: some View {
        if let (words, symbol) = said {
            Label(words, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var said: (String, String)? {
        switch cloud.mark(for: book) {
        case nil, .inCloud: nil
        case .inCloudOnly: ("In your iCloud", "icloud.and.arrow.down")
        case .failed: ("Couldn't download. Open it to try again.", "exclamationmark.icloud")
        case .downloading(let part): (part.map { "Downloading, \(Percent.text($0 * 100))" } ?? "Downloading…", "icloud.and.arrow.down")
        case .uploading: ("Waiting to go to your iCloud", "icloud.and.arrow.up")
        case .onlyHere: ("Only on this \(DeviceName.casual)", DeviceName.symbol)
        case .noRoom: ("Your iCloud storage is full", "exclamationmark.icloud")
        }
    }
}

/// What can be done with a book's file, for `PhoneBookMenu`.
struct CloudMenuItems: View {
    let book: LocalBook
    private let cloud = CloudLibrary.shared

    init(book: LocalBook) { self.book = book }

    var body: some View {
        switch cloud.mark(for: book) {
        case .inCloudOnly, .failed:
            Button("Download", systemImage: "icloud.and.arrow.down") { Task { _ = try? await cloud.download(book.id) } }
        case .inCloud:
            Button("Remove download", systemImage: "icloud") { cloud.removeDownload(book) }
        case .onlyHere:
            Button("Keep in iCloud", systemImage: "icloud.and.arrow.up") { cloud.keep(book) }
        case .downloading, .uploading, .noRoom, nil:
            EmptyView()
        }
    }
}

/// Opening a book that is only in iCloud: it comes down first, then opens by itself. Closing
/// stops the download.
struct CloudDownloadView: View {
    let book: LocalBook
    let cover: UIImage?
    let onReady: (LocalBook) -> Void

    @State private var problem: String?
    @State private var attempt = 0
    private let cloud = CloudLibrary.shared

    init(book: LocalBook, cover: UIImage?, onReady: @escaping (LocalBook) -> Void) {
        self.book = book
        self.cover = cover
        self.onReady = onReady
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    BookCoverView(title: book.title, author: book.authors.first, image: cover, width: 150)
                        .accessibilityHidden(true)
                    Text(book.title)
                        .font(Theme.display(24))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                    if let problem {
                        Text(problem)
                            .foregroundStyle(Theme.inkMuted)
                            .multilineTextAlignment(.center)
                        Button("Try again") {
                            self.problem = nil
                            attempt += 1
                        }
                        .buttonStyle(.pill)
                    } else {
                        if case .downloading(let part?) = cloud.mark(for: book) {
                            AuroraProgressBar(fraction: part).frame(maxWidth: 220)
                        } else {
                            ProgressView()
                        }
                        Text("Downloading from your iCloud…")
                            .font(.subheadline)
                            .foregroundStyle(Theme.inkMuted)
                    }
                }
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.vertical, 48)
            }
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
        }
        .sheetClose("Cancel")
        .followsAppTheme()
        .task(id: attempt) {
            do {
                let ready = try await cloud.download(book.id)
                if !Task.isCancelled { onReady(ready) }
            } catch {
                if !Task.isCancelled { problem = ErrorText.reason(error) }
            }
        }
    }
}

/// Settings > Book files.
struct CloudSettingsSection: View {
    @Environment(LibraryStore.self) private var library
    private let cloud = CloudLibrary.shared
    @State private var asksToStop = false

    init() {}

    /// Books that would leave this device if it stopped now.
    private var away: Int { library.books.filter(\.isAway).count }

    var body: some View {
        Section {
            Toggle("Keep ebooks and comics in iCloud", isOn: Binding(
                get: { cloud.isOn },
                set: { on in if !on, away > 0 { asksToStop = true } else { cloud.choose(on) } }
            ))
            .asksFirst("Stop keeping books in iCloud on this \(DeviceName.model)?", isPresented: $asksToStop, confirm: "Stop",
                       message: "\(away == 1 ? "1 book that isn't" : "\(away) books that aren't") downloaded will leave this \(DeviceName.model). Your files stay in iCloud Drive, in the Book Worms folder.") {
                cloud.choose(false)
            }
        } header: {
            Text("Book files")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("They stay in the Book Worms folder in your iCloud Drive, so they're on every iPhone and iPad you use. You can add files to that folder yourself. Only you can see them, and they count toward your iCloud storage. Audiobooks stay on this \(DeviceName.model).")
                if cloud.isOn, cloud.availability == .signedOut {
                    Text("iCloud isn't available right now. In the Settings app, sign in to iCloud and turn on iCloud Drive for Book Worms.").foregroundStyle(Theme.danger)
                } else if cloud.turnedAway > 0 {
                    Text("Your iCloud storage is full. \(cloud.turnedAway == 1 ? "1 book is" : "\(cloud.turnedAway) books are") waiting for room.").foregroundStyle(Theme.danger)
                }
            }
        }
    }
}
