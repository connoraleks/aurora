import SwiftUI

/// Library → Discover: rows of suggestions, each saying why it's here, with Want to read
/// and Not for me. Matches the website's /shelf/discover.
struct DiscoverSection: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @State private var rows: [SuggestionRow]?
    @State private var failed = false
    @State private var opened: BookRoute?
    @State private var busy: Set<String> = []
    @State private var added: Set<String> = []
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("Picks from your friends and clubs, more of what you loved, and what's trending.")
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)

            if let rows {
                if rows.isEmpty {
                    EmptyNote("No suggestions yet", detail: "Rate a few books you've loved, or add friends, and suggestions will start showing up here.")
                        .glassPanel()
                } else {
                    ForEach(rows, id: \.rowKey) { row in rowView(row) }
                    Text("Ratings and trending books come from Open Library. Friends' picks only include people whose library you can already see.")
                        .font(.caption)
                        .foregroundStyle(Theme.inkFaint)
                }
            } else if failed {
                EmptyNote("Couldn't load suggestions", detail: "Pull down to try again.")
                    .glassPanel()
            } else {
                ProgressView("Finding books…")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            }
        }
        .task { if rows == nil { await load() } }
        .navigationDestination(item: $opened) { route in
            BookRouteView(api: api, bookId: route.bookId)
        }
        .errorAlert($error)
    }

    func load() async {
        do {
            rows = try await api.discover()
            failed = false
        } catch {
            failed = rows == nil
        }
    }

    private func rowView(_ row: SuggestionRow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(Theme.display(22)).foregroundStyle(Theme.ink)
                if let note = row.note {
                    Text(note).font(.footnote).foregroundStyle(Theme.inkFaint)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(row.items) { item in
                        SuggestionCardView(
                            item: item,
                            busy: busy.contains(item.key),
                            added: added.contains(item.key),
                            onOpen: { open(item) },
                            onWant: { want(item) },
                            onDismiss: { dismiss(item) }
                        )
                    }
                }
                .padding(.horizontal, 20)
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .padding(.horizontal, -20)
        }
    }

    private func open(_ item: Suggestion) {
        Task {
            await perform($error) { opened = BookRoute(bookId: try await api.bookId(for: item)) }
        }
    }

    private func want(_ item: Suggestion) {
        busy.insert(item.key)
        Task {
            await perform($error) {
                try await api.wantToRead(item)
                added.insert(item.key)
            }
            busy.remove(item.key)
            await shelf.refresh()
        }
    }

    private func dismiss(_ item: Suggestion) {
        withAnimation { remove(item) }
        Task { await perform($error) { try await api.dismissSuggestion(item) } }
    }

    private func remove(_ item: Suggestion) {
        rows = rows?.compactMap { row in
            let items = row.items.filter { $0.key != item.key }
            return items.isEmpty ? nil : SuggestionRow(id: row.id, title: row.title, note: row.note, items: items)
        }
    }
}

/// One suggestion: cover, why it's here, its rating, Want to read and Not for me.
struct SuggestionCardView: View {
    let item: Suggestion
    var busy = false
    var added = false
    let onOpen: () -> Void
    let onWant: () -> Void
    let onDismiss: () -> Void

    private var c: BookCandidate { item.candidate }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onOpen) {
                BookCoverView(title: c.title, author: c.authors.first, url: c.coverUrl.flatMap(URL.init), width: 140)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(c.title)")

            Text(c.title)
                .font(Theme.display(16))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
            if !c.authors.isEmpty {
                Text(c.authors.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .lineLimit(1)
            }
            Text(item.reason)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.accent)
                .lineLimit(2)
            if let rating = item.rating {
                Text(rating.summary).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
            if let detail = item.detail {
                Text(detail).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(1)
            }
            Spacer(minLength: 2)
            Button(action: onWant) {
                if busy {
                    ProgressView().controlSize(.small)
                } else {
                    Text(added ? "On your list" : "Want to read")
                }
            }
            .buttonStyle(.smallPill(selected: !added))
            .disabled(busy || added)
            Button("Not for me", action: onDismiss)
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .buttonStyle(.plain)
                .padding(.leading, 4)
                .accessibilityLabel("Not for me: \(c.title)")
        }
        .frame(width: 140, alignment: .leading)
    }
}

/// Home, between books: three picks from Discover, with a way to see more.
struct NextReadCard: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @Environment(DeepLinks.self) private var links
    @State private var picks: [Suggestion] = []
    @State private var busy: Set<String> = []
    @State private var error: String?
    @State private var opened: BookRoute?

    var body: some View {
        Group {
            if !picks.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Find your next read").font(Theme.display(22)).foregroundStyle(Theme.ink)
                        Spacer()
                        Button("See more") { links.pending = .discover }
                            .font(.subheadline)
                            .foregroundStyle(Theme.inkMuted)
                    }
                    VStack(spacing: 0) {
                        ForEach(picks) { item in
                            row(item)
                            if item.key != picks.last?.key { RowDivider() }
                        }
                    }
                }
                .glassPanel()
            }
        }
        .task { await load() }
        .navigationDestination(item: $opened) { route in
            BookRouteView(api: api, bookId: route.bookId)
        }
        .errorAlert($error)
    }

    private func load() async {
        guard let rows = try? await api.discover(quick: true) else { return }
        picks = Array(rows.flatMap(\.items).prefix(3))
    }

    private func row(_ item: Suggestion) -> some View {
        HStack(spacing: 12) {
            Button {
                Task { await perform($error) { opened = BookRoute(bookId: try await api.bookId(for: item)) } }
            } label: {
                HStack(spacing: 12) {
                    BookCoverView(title: item.candidate.title, author: item.candidate.authors.first,
                                  url: item.candidate.coverUrl.flatMap(URL.init), width: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.candidate.title).font(Theme.display(16)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(item.reason).font(.caption.weight(.medium)).foregroundStyle(Theme.accent).lineLimit(1)
                        if let rating = item.rating {
                            Text(rating.summary).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                busy.insert(item.key)
                Task {
                    await perform($error) { try await api.wantToRead(item) }
                    busy.remove(item.key)
                    withAnimation { picks.removeAll { $0.key == item.key } }
                    await shelf.refresh()
                }
            } label: {
                if busy.contains(item.key) { ProgressView().controlSize(.small) } else { Text("Want to read") }
            }
            .buttonStyle(.smallPill)
            .disabled(busy.contains(item.key))
        }
        .padding(.vertical, 8)
    }
}

/// "What readers say": Book Worms readers (numbers only), Open Library and Google Books,
/// each source named. Shows nothing when no source knows the book.
struct WhatReadersSayView: View {
    let api: AuroraAPI
    let bookId: UUID
    @State private var ratings: BookRatings?

    private static let pace = ["slow": "slow-paced", "medium": "medium-paced", "fast": "fast-paced"]

    var body: some View {
        Group {
            if let ratings, !ratings.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("What readers say").font(Theme.display(20)).foregroundStyle(Theme.ink)
                    VStack(alignment: .leading, spacing: 0) {
                        if let bw = ratings.bookWorms {
                            line(
                                value: bw.average.map { String(format: "%.1f★", $0) } ?? "\(bw.readers)",
                                label: bw.average != nil
                                    ? "from \(bw.ratingsCount) Book Worms \(bw.ratingsCount == 1 ? "rating" : "ratings")"
                                    : "Book Worms \(bw.readers == 1 ? "reader" : "readers")",
                                detail: describe(bw)
                            )
                        }
                        if let ol = ratings.openLibrary {
                            if ratings.bookWorms != nil { RowDivider() }
                            line(
                                value: ol.count > 0 ? String(format: "%.1f★", ol.average) : (ol.wantToRead ?? 0).formatted(),
                                label: ol.count > 0 ? "from \(ol.count.formatted()) ratings" : "want to read it",
                                detail: ol.count > 0 && (ol.wantToRead ?? 0) > 0 ? "\((ol.wantToRead ?? 0).formatted()) want to read it" : nil,
                                source: "Open Library",
                                link: URL(string: ol.url)
                            )
                        }
                        if let g = ratings.google {
                            if ratings.bookWorms != nil || ratings.openLibrary != nil { RowDivider() }
                            line(
                                value: String(format: "%.1f★", g.average),
                                label: "from \(g.count.formatted()) ratings",
                                detail: "Powered by Google",
                                source: "Google Books",
                                link: g.url.flatMap(URL.init)
                            )
                        }
                    }
                }
                .glassPanel()
            }
        }
        .task(id: bookId) { ratings = try? await api.bookRatings(bookId: bookId) }
    }

    private func describe(_ bw: BookRatings.BookWorms) -> String? {
        let words = bw.moods + [bw.pace.flatMap { Self.pace[$0] }].compactMap { $0 }
        return words.isEmpty ? nil : "Readers call it " + words.joined(separator: ", ")
    }

    private func line(value: String, label: String, detail: String?, source: String? = nil, link: URL? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value).font(Theme.display(24)).foregroundStyle(Theme.ink)
                Text(label).font(.subheadline).foregroundStyle(Theme.inkMuted)
            }
            HStack(spacing: 4) {
                if let detail { Text(detail) }
                if detail != nil && source != nil { Text("·") }
                if let source {
                    if let link { Link(source, destination: link).underline() } else { Text(source) }
                }
            }
            .font(.caption)
            .foregroundStyle(Theme.inkFaint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
    }
}
