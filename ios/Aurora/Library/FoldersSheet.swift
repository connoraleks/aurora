import SwiftUI
import UniformTypeIdentifiers

/// Folders in iCloud Drive or Files that feed the library: every EPUB and comic in them
/// is listed, and a file is copied onto the phone the first time it's opened.
struct FoldersSheet: View {
    let api: AuroraAPI?
    @Environment(LibraryStore.self) private var library
    @Environment(SessionLog.self) private var sessions
    @Environment(\.dismiss) private var dismiss

    @State private var store = LinkedFolderStore()
    @State private var picking = false
    @State private var openBook: LocalBook?
    @State private var problem: String?
    @State private var removing: LinkedFolder?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if store.folders.isEmpty {
                        empty
                    } else {
                        ForEach(store.folders) { folder in
                            FolderSection(
                                folder: folder,
                                store: store,
                                library: library,
                                onOpen: { open($0) },
                                onRemove: { removing = folder },
                                onProblem: { problem = $0 }
                            )
                        }
                        Text("Files are copied onto this \(DeviceName.casual) when you open them, so they work offline. Books stay on this device; only your reading position is shared.")
                            .font(.caption)
                            .foregroundStyle(Theme.inkFaint)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                }
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .navigationTitle("Folders")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add a folder", systemImage: "folder.badge.plus") { picking = true }
                }
            }
            .refreshable { await store.rescan() }
            .task { await store.rescan() }
        }
        .followsAppTheme()
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            Task {
                do { try await store.add(url) } catch { problem = error.localizedDescription }
            }
        }
        .fullScreenCover(item: $openBook) { book in
            OpenBookView(book: book, library: library, sessions: sessions, api: api)
        }
        .confirmationDialog("Remove “\(removing?.name ?? "")”?", isPresented: .constant(removing != nil), titleVisibility: .visible) {
            Button("Remove folder", role: .destructive) {
                if let removing { store.remove(removing) }
                removing = nil
            }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: {
            Text("Books already copied onto this \(DeviceName.casual) stay. Nothing in the folder itself is deleted.")
        }
        .alert("That didn't work", isPresented: .constant(problem != nil)) {
            Button("OK") { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Image(systemName: "folder")
                .font(.system(size: 40))
                .foregroundStyle(Theme.accent)
            Text("Read from a folder").font(Theme.display(24)).foregroundStyle(Theme.ink)
            Text("Pick a folder in iCloud Drive or Files. Its EPUBs and comics show up here, and files you add to it later appear on their own.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.inkMuted)
            Button("Choose a folder") { picking = true }
                .buttonStyle(.pill)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .glassPanel()
        .padding(.top, 20)
    }

    private func open(_ file: FolderFile) {
        Task {
            do { openBook = try await store.bring(file, into: library) } catch { problem = error.localizedDescription }
        }
    }
}

/// One linked folder: its files, in order, with what's on the phone already.
private struct FolderSection: View {
    let folder: LinkedFolder
    let store: LinkedFolderStore
    let library: LibraryStore
    let onOpen: (FolderFile) -> Void
    let onRemove: () -> Void
    let onProblem: (String) -> Void

    private var files: [FolderFile] { store.files[folder.id] ?? [] }
    private var waiting: Int { files.filter { store.book(for: $0, in: library) == nil }.count }
    private var isDownloadingAll: Bool { store.downloadingAll.contains(folder.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.name).font(Theme.display(20)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(summary).font(.footnote).foregroundStyle(Theme.inkMuted)
                }
                Spacer(minLength: 0)
                Menu {
                    if isDownloadingAll {
                        Button("Stop downloading", systemImage: "stop.circle") { store.stopDownloadingAll(folder) }
                    } else if waiting > 0 {
                        Button("Download all", systemImage: "arrow.down.circle") { downloadAll() }
                    }
                    Button("Remove folder", systemImage: "folder.badge.minus", role: .destructive, action: onRemove)
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(Theme.ink)
                        .frame(width: 44, height: 44, alignment: .trailing)
                }
                .accessibilityLabel("\(folder.name) options")
            }
            if store.unreachable.contains(folder.id) {
                Text("Book Worms can't open this folder any more. Remove it and add it again.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted).padding(.vertical, 10)
            } else if files.isEmpty {
                Text(store.isScanning ? "Looking for books…" : "No EPUBs or comics in this folder yet.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted).padding(.vertical, 10)
            }
            ForEach(files) { file in
                Divider().overlay(Theme.line)
                let book = store.book(for: file, in: library)
                Button { onOpen(file) } label: {
                    FolderFileRow(
                        file: file,
                        book: book,
                        cover: book.flatMap { library.coverImage(for: $0) },
                        isWorking: store.importing.contains(file.id)
                    )
                }
                .buttonStyle(.plain)
                .disabled(store.importing.contains(file.id))
            }
        }
        .glassPanel(padding: 16)
    }

    private var summary: String {
        let count = files.count
        let books = count == 1 ? "1 book" : "\(count) books"
        if count == 0 { return "Folder" }
        if isDownloadingAll { return "\(books), downloading \(waiting) more" }
        return waiting == 0 ? "\(books), all on this \(DeviceName.casual)" : "\(books), \(count - waiting) on this \(DeviceName.casual)"
    }

    private func downloadAll() {
        Task {
            let failed = await store.downloadAll(folder, into: library)
            if failed > 0 {
                onProblem(failed == 1 ? "1 file couldn't be downloaded. Check your connection and try again." : "\(failed) files couldn't be downloaded. Check your connection and try again.")
            }
        }
    }
}

private struct FolderFileRow: View {
    let file: FolderFile
    let book: LocalBook?
    let cover: UIImage?
    let isWorking: Bool

    var body: some View {
        HStack(spacing: 14) {
            BookCoverView(title: book?.title ?? file.title, author: book?.authors.first, image: cover, width: 44)
                .opacity(book == nil ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(book?.title ?? file.title)
                    .font(Theme.display(16))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.inkMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if isWorking {
                ProgressView()
            } else if book == nil {
                Image(systemName: file.isDownloaded ? "arrow.down.circle" : "icloud.and.arrow.down")
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(book == nil ? "Downloads and opens it" : "Opens it")
    }

    private var detail: String {
        if isWorking { return "Downloading…" }
        if let book {
            if ComicRun.isFinished(book) { return "Read" }
            return book.percent > 0.5 ? "\(Int(book.percent.rounded(.down)))% read" : "On this \(DeviceName.casual)"
        }
        let size = ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file)
        return file.isDownloaded || file.size > 0 ? size : "In iCloud"
    }
}
