import SwiftUI

/// "How others see your bookcase", from your own profile: how its bookcase is arranged for
/// everyone who can see it, whether it shows when you read each book, and the groups pinned
/// to the top. Each change saves at once, and the profile behind redraws as others see it.
/// Matches the website's menu of the same name on your profile.
struct ProfileBookcaseSheet: View {
    let api: AuroraAPI
    /// Your saved choice when the sheet opened.
    let initial: ProfileBookcase
    /// The groups that can be pinned under a choice (pinned first).
    let choices: (ProfileBookcase) -> [Bookcase.PinChoice]
    /// Called with each saved choice.
    let onSaved: (ProfileBookcase) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var choice = ProfileBookcase()
    @State private var loaded = false
    @State private var error: String?
    /// Bookcase look, over this sheet. Closing it comes back here.
    @State private var customizing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // First: the long list scrolls, and the look is what people notice first.
                    Button { customizing = true } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Bookcase look").foregroundStyle(Theme.ink)
                                Text("Shelf style and keepsakes").font(.caption).foregroundStyle(Theme.inkFaint)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Section {
                    ForEach(ArrangeBy.allCases) { by in
                        // The year shelves are the dates.
                        let off = by == .year && !choice.showDates
                        Button {
                            save(choice.arranged(by: by))
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(by.label).foregroundStyle(Theme.ink)
                                    if off {
                                        Text("Needs your reading dates shown").font(.caption).foregroundStyle(Theme.inkFaint)
                                    }
                                }
                                Spacer()
                                if choice.arrange == by {
                                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(off)
                        .opacity(off ? 0.5 : 1)
                        .accessibilityAddTraits(choice.arrange == by ? .isSelected : [])
                    }
                } header: {
                    Text("Group by")
                } footer: {
                    Text("Your own Library keeps its own arrangement.")
                }

                Section {
                    Toggle(isOn: Binding(get: { choice.stackSeries }, set: { on in
                        var next = choice
                        next.stackSeries = on
                        save(next)
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Stack series")
                            Text("Each series shows as one stack").font(.caption).foregroundStyle(Theme.inkFaint)
                        }
                    }
                    Toggle(isOn: Binding(get: { choice.showDates }, set: { save(choice.showingDates($0)) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Show when I read each book")
                            Text(choice.showDates ? "Your profile shows the years and dates" : "No years or dates on your profile's bookcase")
                                .font(.caption).foregroundStyle(Theme.inkFaint)
                        }
                    }
                }

                Section {
                    let groups = choices(choice)
                    if groups.isEmpty {
                        Text("Group by series, author or your shelves to pin your favorite groups to the top.")
                            .font(.subheadline).foregroundStyle(Theme.inkMuted)
                    }
                    ForEach(groups) { group in
                        Button {
                            pin(group, among: groups)
                        } label: {
                            HStack {
                                Text(group.title).foregroundStyle(Theme.ink).lineLimit(1)
                                Spacer()
                                Image(systemName: group.pinned ? "pin.fill" : "pin")
                                    .foregroundStyle(group.pinned ? Theme.accent : Theme.inkFaint)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(group.title)
                        .accessibilityValue(group.pinned ? "Pinned" : "Not pinned")
                        .accessibilityHint(group.pinned ? "Unpins this group" : "Pins this group to the top")
                    }
                } header: {
                    Text("Pinned first")
                }
            }
            .themedForm()
            .navigationTitle("How others see your bookcase")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .onAppear {
                guard !loaded else { return }
                choice = initial
                loaded = true
            }
            .errorAlert($error)
        }
        .sheetClose("Done")
        .sheet(isPresented: $customizing) { CustomizePageSheet(api: api, startStep: .shelfLook) }
        .presentationDetents([.medium, .large])
    }

    private func pin(_ group: Bookcase.PinChoice, among groups: [Bookcase.PinChoice]) {
        switch choice.pinning(group.id, !group.pinned, showing: groups.map(\.id)) {
        case .success(let next): save(next)
        case .failure(let failure): error = failure.message
        }
    }

    /// Shows the change at once and saves it; a failed save puts the last saved choice back.
    private func save(_ next: ProfileBookcase) {
        guard next != choice else { return }
        let before = choice
        choice = next
        onSaved(next)
        UISelectionFeedbackGenerator().selectionChanged()
        Task {
            await perform($error) { try await api.saveProfileBookcase(next) }
            if error != nil, choice == next {
                choice = before
                onSaved(before)
            }
        }
    }
}

/// One stack of someone's bookcase opened from their profile: its books, to look at (their
/// stacks are theirs to change). Mirrors /people/<name>?stack= and ?series= on the web.
struct ProfileStackView: View {
    let title: String
    let sections: [Bookcase.Section<FriendShelfEntry>]
    /// Every book on their bookcase (see BookcaseSectionsView).
    let library: [FriendShelfEntry]
    let layout: BookcaseLayout
    /// Each book's number and year ("#2 · 2025").
    var note: (FriendShelfEntry) -> BookNote = { _ in BookNote() }
    /// The owner's shelf style: the stack stands on the same boards as their bookcase.
    var shelfLook = ShelfLook()
    /// A friend's stack: the books in it they want to read can be given to them.
    var giveTo: GiftFriend?
    /// Pull to refresh: loads the profile this stack belongs to again.
    var refresh: () async -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if sections.isEmpty {
                    EmptyNote("This stack is empty.", detail: "Its books may have moved.")
                }
                BookcaseSectionsView(sections: sections, layout: layout, route: { BookRoute(bookId: $0.book.id) }, library: library, eager: true, giveTo: giveTo, note: note,
                                     shelfLook: shelfLook)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .refreshable { await refresh() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension Bookcase {
    /// The page behind a stack on someone's profile. One of their own stacks: its books in
    /// their order, numbered when they share a series and dated when read over several years.
    /// A series stacked by itself: every book of it on the bookcase, in reading order.
    static func profileStack(_ ref: StackRef, entries: [FriendShelfEntry], names: [UUID: String])
        -> (title: String, sections: [Section<FriendShelfEntry>], note: (FriendShelfEntry) -> BookNote) {
        switch ref {
        case .series(let key):
            let own = entries.filter { SeriesShelf.placement($0.bookcaseSeries)?.key == key }
            let shelf = sections(own, sort: .series).filter { $0.id == "series-\(key)" }
            return (shelf.first?.title ?? "Series", shelf, { _ in BookNote() })
        case .own(let id):
            let members = entries.filter { $0.stackId == id }
            let positions = Dictionary(members.compactMap { e in e.stackPosition.map { (e.id, $0) } }, uniquingKeysWith: { first, _ in first })
            let books = stackOrder(members, positions: positions)
            let name = names[id] ?? "Stack"
            let numbered = sharedSeries(books) != nil
            let years = stackYears(books)
            let note: (FriendShelfEntry) -> BookNote = { entry in
                let number = numbered ? SeriesShelf.placement(entry.bookcaseSeries)?.position : nil
                let year = years != nil && entry.status == "finished" ? entry.finishedOn.map { String($0.prefix(4)) } : nil
                return BookNote(number: number, year: year)
            }
            return (name, books.isEmpty ? [] : [Section(id: "stack-\(id.uuidString)", title: name, entries: books)], note)
        }
    }
}
