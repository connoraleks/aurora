import SwiftUI

/// Where a book opens from a friend's bookcase (or anywhere a book id is all we have): your
/// own book page when it's on your shelf, else a preview you can add it from.
struct BookRouteView: View {
    let api: AuroraAPI
    let bookId: UUID
    @Environment(ShelfModel.self) private var shelf

    var body: some View {
        if let entry = shelf.entry(bookId: bookId) {
            BookDetailView(api: api, entryId: entry.id)
        } else {
            BookPreviewView(api: api, bookId: bookId)
        }
    }
}

/// A book that isn't on the reader's shelf: what friends thought, and a way to add it.
struct BookPreviewView: View {
    let api: AuroraAPI
    let bookId: UUID
    @Environment(ShelfModel.self) private var shelf
    @State private var book: BookSummary?
    @State private var reviews: [FriendReview] = []
    @State private var backdrop: UIImage?
    @State private var loaded = false
    @State private var adding = false
    @State private var showsAlreadyRead = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            if let book {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(spacing: 16) {
                        BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 150)
                        VStack(spacing: 6) {
                            Text(book.title).font(Theme.display(26)).multilineTextAlignment(.center).foregroundStyle(Theme.ink)
                            Text(book.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.inkMuted)
                            SeriesLineView(api: api, bookId: bookId)
                        }
                        addButtons
                            .disabled(adding)
                        Text("Not in your library yet.").font(.caption).foregroundStyle(Theme.inkFaint)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)

                    if !reviews.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("What friends thought").font(Theme.display(20)).foregroundStyle(Theme.ink)
                                Spacer()
                                if let avg = Review.averageStars(reviews.map(\.rating)) {
                                    Text("\(avg, specifier: "%.1f") stars").font(.caption).foregroundStyle(Theme.inkMuted)
                                }
                            }
                            ForEach(reviews) { FriendReviewRow(review: $0) }
                        }
                        .glassPanel()
                    }
                    WhatReadersSayView(api: api, bookId: bookId)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            } else if loaded {
                ContentUnavailableView("Book not found", systemImage: "book.closed").padding(.top, 60)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .ambientBackground(cover: backdrop)
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            book = try? await api.book(bookId)
            loaded = true
            reviews = (try? await api.friendsReviews(bookId: bookId)) ?? []
            if let url = book?.coverURL { backdrop = await CoverLoader.image(for: url) }
        }
        .errorAlert($error)
        .sheet(isPresented: $showsAlreadyRead) {
            AlreadyReadSheet(api: api, bookId: bookId, title: book?.title ?? "it") { await shelf.refresh() }
        }
    }

    /// Want to read, reading now, or already read. One row when there's room; on the folded
    /// Duo (~380pt beside the status column) the first two share a row over a wide third.
    private var addButtons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Button("Want to read") { add("want_to_read") }.buttonStyle(.pill)
                Button("Reading now") { add("reading") }.buttonStyle(.pillSecondary)
                Button("Already read") { showsAlreadyRead = true }.buttonStyle(.pillSecondary)
            }
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button("Want to read") { add("want_to_read") }.buttonStyle(.pillWide)
                    Button("Reading now") { add("reading") }.buttonStyle(.pillSecondaryWide)
                }
                Button("Already read") { showsAlreadyRead = true }.buttonStyle(.pillSecondaryWide)
            }
            .frame(maxWidth: 400)
        }
    }

    private func add(_ status: String) {
        adding = true
        Task {
            // Once the shelf reloads, BookRouteView swaps this for the full book page.
            await perform($error) { _ = try await api.shelve(bookId: bookId, status: status) }
            await shelf.refresh()
            adding = false
        }
    }
}
