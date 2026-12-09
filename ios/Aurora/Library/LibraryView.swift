import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(LibraryStore.self) private var library
    let api: AuroraAPI

    @State private var showsImporter = false
    @State private var importError: String?
    @State private var isImporting = false
    @State private var openBook: LocalBook?
    @State private var linkingBook: LocalBook?
    @Binding var incomingFile: URL?

    var body: some View {
        NavigationStack {
            Group {
                if library.books.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(library.sortedBooks) { book in
                            Button { openBook = book } label: { BookRow(book: book, cover: library.coverImage(for: book)) }
                                .listRowBackground(Theme.surface)
                                .contextMenu { menu(for: book) }
                                .swipeActions {
                                    Button("Remove", role: .destructive) { library.remove(book) }
                                }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { accountMenu }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showsImporter = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add a book")
                        .disabled(isImporting)
                }
            }
            .overlay { if isImporting { ProgressView("Adding book…").padding().background(.regularMaterial, in: .rect(cornerRadius: 12)) } }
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
            ReaderView(book: book, library: library, api: api)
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
                .font(.system(size: 48))
                .foregroundStyle(Theme.aurora)
            Text("Your library is empty")
                .font(Theme.display(24))
                .foregroundStyle(Theme.ink)
            Text("Add an EPUB from Files, or share one to Aurora from another app. Books stay on this device.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.inkMuted)
            Button("Add a book") { showsImporter = true }
                .buttonStyle(AuroraButtonStyle())
                .frame(maxWidth: 240)
        }
        .padding(32)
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

    private var accountMenu: some View {
        Menu {
            if case .signedIn(_, let email) = auth.state, let email {
                Text(email)
            }
            Link("Open Book Worms on the web", destination: AppConfig.webURL)
            Button("Sign out", role: .destructive) { Task { await auth.signOut() } }
        } label: {
            Image(systemName: "person.crop.circle")
        }
        .accessibilityLabel("Account")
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
            Group {
                if let cover {
                    Image(uiImage: cover).resizable().scaledToFill()
                } else {
                    ZStack {
                        Theme.surfaceSunken
                        Image(systemName: "book.closed").foregroundStyle(Theme.inkFaint)
                    }
                }
            }
            .frame(width: 52, height: 78)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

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
        .padding(.vertical, 6)
    }
}
