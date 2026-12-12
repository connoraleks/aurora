import SwiftUI

/// Books as a bookcase: sections of covers standing on shelves, or a list. Used for the
/// reader's own Library tab and for profiles (what friends see). `route` says where a tap goes.
struct BookcaseSectionsView<Item: BookcaseItem, Route: Hashable>: View {
    let sections: [Bookcase.Section<Item>]
    let layout: BookcaseLayout
    let route: (Item) -> Route
    /// Covers stored on this phone, for EPUBs the reader imported.
    var localCover: (Item) -> UIImage? = { _ in nil }
    /// Books you can read in the app (an EPUB on this phone is linked to them).
    var inApp: (Item) -> Bool = { _ in false }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 26) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(section.title).font(Theme.display(22)).foregroundStyle(Theme.ink)
                        Spacer()
                        Text(Bookcase.countLabel(section.entries.count)).font(.footnote).foregroundStyle(Theme.inkFaint)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    if layout == .covers {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92, maximum: 150), spacing: 14, alignment: .top)], alignment: .leading, spacing: 22) {
                            ForEach(section.entries) { item in
                                NavigationLink(value: route(item)) { CoverTile(item: item, image: localCover(item), inApp: inApp(item)) }
                                    .buttonStyle(.plain)
                            }
                        }
                        // The shelf the covers stand on.
                        .padding(.bottom, 6)
                        .overlay(alignment: .bottom) {
                            Capsule().fill(Theme.line).frame(height: 1)
                        }
                    } else {
                        VStack(spacing: 0) {
                            ForEach(section.entries) { item in
                                NavigationLink(value: route(item)) { BookcaseRow(item: item, image: localCover(item), inApp: inApp(item)) }
                                    .buttonStyle(.plain)
                                if item.id != section.entries.last?.id { RowDivider() }
                            }
                        }
                        .glassPanel(padding: 14)
                    }
                }
            }
        }
    }
}

private struct CoverTile<Item: BookcaseItem>: View {
    let item: Item
    let image: UIImage?
    var inApp = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            BookCoverView(title: item.bookcaseTitle, author: item.bookcaseAuthors.first, image: image, url: item.bookcaseCoverURL)
                .overlay(alignment: .topTrailing) { if inApp { InAppBadge().padding(5) } }
            if item.status == "reading" {
                AuroraProgressBar(fraction: item.progressPercent / 100, height: 3)
            } else if let rating = item.rating {
                Stars(rating: rating, size: 10)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
        .accessibilityAddTraits(.isButton)
    }

    private var accessibility: String {
        var parts = [item.bookcaseTitle]
        if let author = item.bookcaseAuthors.first { parts.append("by \(author)") }
        if item.status == "reading" { parts.append("\(Int(item.progressPercent.rounded()))% read") }
        if let rating = item.rating { parts.append(Review.formatStars(rating)) }
        if inApp { parts.append("readable in the app") }
        return parts.joined(separator: ", ")
    }
}

private struct BookcaseRow<Item: BookcaseItem>: View {
    let item: Item
    let image: UIImage?
    var inApp = false

    var body: some View {
        HStack(spacing: 14) {
            BookCoverView(title: item.bookcaseTitle, author: item.bookcaseAuthors.first, image: image, url: item.bookcaseCoverURL, width: 44)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.bookcaseTitle).font(Theme.display(17)).foregroundStyle(Theme.ink).lineLimit(2)
                Text(item.bookcaseAuthors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                if inApp {
                    Label("Read in app", systemImage: "book.fill").font(.caption2.weight(.semibold)).foregroundStyle(Theme.accent)
                }
                if item.status == "reading" {
                    HStack(spacing: 8) {
                        AuroraProgressBar(fraction: item.progressPercent / 100)
                        Text("\(Int(item.progressPercent.rounded()))%").font(.caption.monospacedDigit()).foregroundStyle(Theme.inkMuted)
                    }
                } else if let rating = item.rating {
                    Stars(rating: rating, size: 11)
                } else if item.status == "finished", let day = item.finishedOn {
                    Text(FinishDateSheet.describe(day))
                        .font(.caption).foregroundStyle(Theme.inkFaint)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.inkFaint)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// "All books" plus each custom shelf, as a row of pills.
struct ShelfChips: View {
    let total: Int
    let collections: [ShelfCollection]
    /// Entry ids that exist, so counts skip books since removed.
    let present: Set<UUID>
    @Binding var selected: UUID?
    var onNew: (() -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All books", count: total, on: selected == nil) { selected = nil }
                ForEach(collections) { c in
                    chip(c.name, count: c.entryIds.filter(present.contains).count, on: selected == c.id) { selected = c.id }
                }
                if let onNew {
                    Button(action: onNew) { Label("New shelf", systemImage: "plus") }
                        .buttonStyle(.smallPill)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(_ title: String, count: Int, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                Text("\(count)").opacity(0.6).monospacedDigit()
            }
        }
        .buttonStyle(.smallPill(selected: on))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Sort and covers/list, as one toolbar menu.
struct BookcaseOptionsMenu: View {
    @Binding var sort: BookcaseSort
    @Binding var layout: BookcaseLayout

    var body: some View {
        Menu {
            Picker("Show as", selection: $layout) {
                Label("Covers", systemImage: "square.grid.3x2").tag(BookcaseLayout.covers)
                Label("List", systemImage: "list.bullet").tag(BookcaseLayout.list)
            }
            Picker("Sort by", selection: $sort) {
                ForEach(BookcaseSort.allCases) { Text($0.label).tag($0) }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle").foregroundStyle(Theme.ink)
        }
        .accessibilityLabel("Sort and view")
    }
}

/// Name a new shelf (or rename one), with the same checks as the database.
struct ShelfNameSheet: View {
    let title: String
    var initialName = ""
    var initialDescription = ""
    var showsDescription = false
    let existing: [String]
    let save: (_ name: String, _ description: String?) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Favorites, Cozy fantasy…", text: $name)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit(submit)
                } footer: {
                    Text("Friends who can see your library see your shelves too.")
                }
                if showsDescription {
                    Section("Description") {
                        TextField("Optional", text: $description, axis: .vertical).lineLimit(2 ... 5)
                    }
                }
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: submit).disabled(saving) }
            }
            .onAppear {
                name = initialName
                description = initialDescription
            }
        }
        .presentationDetents([.medium])
    }

    private func submit() {
        switch Bookcase.validateShelfName(name, existing: existing) {
        case .failure(let e):
            error = e.localizedDescription
        case .success(let clean):
            saving = true
            let desc = description.trimmingCharacters(in: .whitespacesAndNewlines)
            Task {
                do {
                    try await save(clean, desc.isEmpty ? nil : String(desc.prefix(300)))
                    dismiss()
                } catch {
                    self.error = "Couldn't save that shelf. \(error.localizedDescription)"
                }
                saving = false
            }
        }
    }
}

/// Marks a cover you can open in the app's reader.
private struct InAppBadge: View {
    var body: some View {
        Image(systemName: "book.fill")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(Theme.primaryInk)
            .padding(5)
            .background(Theme.accent, in: Circle())
            .accessibilityHidden(true)
    }
}
