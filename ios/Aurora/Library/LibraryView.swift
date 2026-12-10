import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(LibraryStore.self) private var library
    @Environment(SessionLog.self) private var sessions
    @Environment(ShelfModel.self) private var shelf
    let api: AuroraAPI

    @State private var showsImporter = false
    @State private var importError: String?
    @State private var isImporting = false
    @State private var openBook: LocalBook?
    @State private var linkingBook: LocalBook?
    @State private var searchingBooks = false
    @Binding var incomingFile: URL?

    var body: some View {
        NavigationStack {
            Group {
                if library.books.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(library.sortedBooks) { book in
                                Button { openBook = book } label: { BookRow(book: book, cover: library.coverImage(for: book)) }
                                    .buttonStyle(.plain)
                                    .contextMenu { menu(for: book) }
                                Divider().overlay(Theme.line)
                            }
                            Text("Books stay on this device. Only your reading position is shared with Aurora.")
                                .font(.caption)
                                .foregroundStyle(Theme.inkFaint)
                                .padding(.top, 14)
                        }
                        .glassPanel(padding: 16)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(AmbientBackground())
            .navigationTitle("Library")
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { AccountMenu() }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Import an EPUB", systemImage: "doc.badge.plus") { showsImporter = true }
                        // Paper, Kindle or Audible books: put them on the shelf to log progress.
                        Button("Find a book to track", systemImage: "magnifyingglass") { searchingBooks = true }
                    } label: {
                        Image(systemName: "plus").foregroundStyle(Theme.ink)
                    }
                    .accessibilityLabel("Add a book")
                    .disabled(isImporting)
                }
            }
            .overlay { if isImporting { ProgressView("Adding book…").padding().background(.regularMaterial, in: .rect(cornerRadius: 12)) } }
        }
        .sheet(isPresented: $searchingBooks) {
            BookSearchSheet(api: api, purpose: .shelf) { await shelf.refresh() }
        }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.epub], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { importBook(url) }
        }
        .onChange(of: incomingFile) { _, url in
            if let url {
                incomingFile = nil
                importBook(url)
            }
        }
        .fullScreenCover(item: $openBook) { book in
            ReaderView(book: book, library: library, sessions: sessions, api: api)
        }
        .sheet(item: $linkingBook) { book in
            LinkBookSheet(book: book, api: api, library: library)
        }
        .alert("Couldn't add that book", isPresented: .constant(importError != nil)) {
            Button("OK") { importError = nil }
        } message: {
            Text(importError ?? "")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "books.vertical")
                .font(.system(size: 44))
                .foregroundStyle(Theme.aurora)
            (Text("Your library is ") + Text("empty.").italic().fontWeight(.regular))
                .font(Theme.display(30))
                .foregroundStyle(Theme.ink)
            Text("Add a DRM-free EPUB from Files, or share one to Aurora from another app. Books stay on this device.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.inkMuted)
            Button("Add a book") { showsImporter = true }
                .buttonStyle(.pill)
        }
        .padding(28)
        .glassPanel()
        .padding(20)
    }

    @ViewBuilder
    private func menu(for book: LocalBook) -> some View {
        Button(book.isLinked ? "Change Aurora link" : "Link to Aurora", systemImage: "link") {
            linkingBook = book
        }
        Button("Remove from this device", systemImage: "trash", role: .destructive) {
            library.remove(book)
        }
    }

    private func importBook(_ url: URL) {
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                switch try await BookImporter.importBook(from: url, into: library) {
                case .added(let book):
                    linkingBook = book
                case .alreadyInLibrary(let book):
                    openBook = book
                }
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}

private struct BookRow: View {
    let book: LocalBook
    let cover: UIImage?

    var body: some View {
        HStack(spacing: 14) {
            BookCoverView(title: book.title, author: book.authors.first, image: cover, width: 52)

            VStack(alignment: .leading, spacing: 6) {
                Text(book.title)
                    .font(Theme.display(17))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                Text(book.authorLine)
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    AuroraProgressBar(fraction: book.percent / 100)
                    Text("\(Int(book.percent.rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.inkMuted)
                    if !book.isLinked {
                        Image(systemName: "icloud.slash")
                            .font(.caption)
                            .foregroundStyle(Theme.inkFaint)
                            .accessibilityLabel("Not linked to Aurora")
                    }
                }
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
