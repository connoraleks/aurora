import SwiftUI

// MARK: - On the profile

/// The profile header: a glass panel over the page's backdrop, edged and topped in its accent.
struct ThemedHeaderBackground: View {
    let theme: PageTheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        GlassFill(shape: shape)
            .overlay(alignment: .top) { theme.tint.frame(height: 4) }
            .clipShape(shape)
            .overlay(shape.stroke(theme.tint.opacity(0.45), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// Your own page's two buttons, one slim row along the bottom of its header card: make it
/// yours, and its library card (which also shares the page's link). One above the other at the
/// largest text sizes, where half the card is too narrow for "Library card".
struct ProfileHeaderActions: View {
    let onCustomize: () -> Void
    let onLibraryCard: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        VStack(spacing: 0) {
            line(across: true)
            if stacked {
                customize
                line(across: true)
                libraryCard
            } else {
                HStack(spacing: 0) {
                    customize
                    line(across: false).padding(.vertical, 10)
                    libraryCard
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        // A pressed half fills to the card's own corners.
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 28, bottomTrailingRadius: 28, style: .continuous))
    }

    private var customize: some View {
        Button(action: onCustomize) { ProfileActionLabel(title: "Customize", symbol: "paintbrush") }
            .buttonStyle(ProfileActionStyle())
            .accessibilityLabel("Customize your page")
    }

    private var libraryCard: some View {
        Button(action: onLibraryCard) { ProfileActionLabel(title: "Library card", symbol: "person.text.rectangle") }
            .buttonStyle(ProfileActionStyle())
    }

    @ViewBuilder private func line(across: Bool) -> some View {
        if across {
            Rectangle().fill(Theme.line).frame(height: 1).accessibilityHidden(true)
        } else {
            Rectangle().fill(Theme.line).frame(width: 1).accessibilityHidden(true)
        }
    }
}

/// Its icon sits in a box of one size, so words beside different symbols line up. Not a Label:
/// that lines the words up with each symbol's own baseline, which differs from symbol to symbol.
private struct ProfileActionLabel: View {
    let title: String
    let symbol: String
    /// Taller than either symbol, and grows with the text.
    @ScaledMetric(relativeTo: .subheadline) private var iconBox: CGFloat = 22

    var body: some View {
        HStack(alignment: .center, spacing: 7) {
            Image(systemName: symbol).frame(width: iconBox, height: iconBox).accessibilityHidden(true)
            Text(title).lineLimit(1).minimumScaleFactor(0.75)
        }
        .font(.subheadline.weight(.semibold))
    }
}

/// Half of the row (the whole of it at the largest text sizes), tappable edge to edge.
private struct ProfileActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(configuration.isPressed ? AnyShapeStyle(Theme.surfaceSunken) : AnyShapeStyle(.clear))
            .contentShape(Rectangle())
    }
}

/// The small preview in Customize: the chosen backdrop behind a sample of the page.
struct ThemePreviewBackground: View {
    let theme: PageTheme
    var cover: URL?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        ZStack {
            if let wash = theme.wash {
                shape.fill(wash.gradient)
            } else {
                shape.fill(theme.backdropGradient).opacity(AppTheme.glowOpacity(scheme == .dark ? .night : .paper))
            }
            if theme.backdrop == .cover, let cover {
                // Laid over an empty color, which is the preview's size: a cover filling the space is
                // taller than it, and stretched the preview over the card's edges (Connor, 2026-12-25).
                Color.clear.overlay {
                    AsyncImage(url: cover) { image in
                        image.resizable().scaledToFill().blur(radius: 30).opacity(0.6)
                    } placeholder: {
                        Color.clear
                    }
                }
            }
        }
        .clipShape(shape)
        .overlay(shape.stroke(Theme.line, lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// A section title in the page's heading font, with a short rule in its accent.
struct PageSectionTitle: View {
    let text: String
    let theme: PageTheme
    var size: CGFloat = 26

    var body: some View {
        HStack(spacing: 10) {
            Capsule().fill(theme.tint).frame(width: 5, height: size * 0.8).accessibilityHidden(true)
            Text(text).font(theme.font.font(size)).foregroundStyle(Theme.ink)
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// "Ch. 32, do not talk to me" under the name, like an away message.
struct StatusLineView: View {
    let status: ProfileSpace.Status
    let theme: PageTheme
    let filterProfanity: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(theme.tint).frame(width: 9, height: 9).accessibilityHidden(true)
            Text(DiscussionCopy.display(status.text, filter: filterProfanity)).italic().foregroundStyle(Theme.ink)
            Text(ProfileSpaceRules.statusAge(setAt: status.setAt, pinned: status.pinned)).font(.caption).foregroundStyle(Theme.inkFaint)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Status: \(status.text)")
    }
}

/// Up to eight favorite books in the owner's order.
struct TopEightView: View {
    let books: [SpaceBook]
    let isMe: Bool
    let firstName: String
    let theme: PageTheme
    var onEdit: () -> Void = {}

    var body: some View {
        if !books.isEmpty || isMe {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    PageSectionTitle(text: isMe ? "Your Top 8" : "\(firstName)'s Top 8", theme: theme)
                    Spacer()
                    if isMe {
                        Button(books.isEmpty ? "Pick" : "Change", action: onEdit)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.pageAccent)
                            .frame(minHeight: 44)
                    }
                }
                if books.isEmpty {
                    Text("Your eight all-time favorite books, in your order, right at the top of your page.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassPanel()
                } else {
                    CoverGridLayout.eight {
                        ForEach(Array(books.enumerated()), id: \.element.id) { index, book in
                            NavigationLink(value: BookRoute(bookId: book.id)) {
                                BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init(string:)))
                                    .overlay(alignment: .topLeading) {
                                        Text("\(index + 1)")
                                            // One digit in a circle on the cover: at one size, so it never spills out.
                                            .font(.system(size: 12, weight: .bold).monospacedDigit())
                                            .foregroundStyle(theme.tintInk)
                                            .frame(width: 24, height: 24)
                                            .background(Circle().fill(theme.tint))
                                            .offset(x: -6, y: -6)
                                    }
                            }
                            .zoomsFromCover(of: book.id)
                            .accessibilityLabel("Number \(index + 1): \(book.title)")
                        }
                    }
                }
            }
        }
    }
}

/// The theme book: one cover shown big, with the owner's line about it.
struct ThemeBookView: View {
    let themeBook: ProfileSpace.ThemeBook
    let isMe: Bool
    let theme: PageTheme
    let filterProfanity: Bool
    var onEdit: () -> Void = {}

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            NavigationLink(value: BookRoute(bookId: themeBook.book.id)) {
                BookCoverView(title: themeBook.book.title, author: themeBook.book.authors.first,
                              url: themeBook.book.coverUrl.flatMap(URL.init(string:)), width: 92)
            }
            .zoomsFromCover(of: themeBook.book.id)
            VStack(alignment: .leading, spacing: 6) {
                Text("THEME BOOK").font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(theme.tint)
                Text(themeBook.book.title).font(theme.font.font(22)).foregroundStyle(Theme.ink).lineLimit(3)
                if !themeBook.book.authors.isEmpty {
                    Text(themeBook.book.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
                if let note = themeBook.note {
                    Text("\u{201C}\(DiscussionCopy.display(note, filter: filterProfanity))\u{201D}").foregroundStyle(Theme.ink)
                }
                if isMe {
                    Button("Change", action: onEdit)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.pageAccent)
                        .frame(minHeight: 44)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .glassPanel()
    }
}

/// Notes friends left on a page, newest first, with the sign box for friends.
struct GuestbookSection: View {
    let api: AuroraAPI
    let ownerId: UUID
    let firstName: String
    let isMe: Bool
    let canSign: Bool
    let theme: PageTheme
    /// Kept by the page, which asks for the notes first: with none to show this section draws
    /// nothing at all, and a view that isn't there can't run its own load.
    @Binding var notes: [GuestbookNote]?
    @State private var me: UUID?
    @State private var filterProfanity = true
    @State private var draft = ""
    @State private var posting = false
    @State private var error: String?
    @State private var reporting: GuestbookNote?
    @State private var removing: GuestbookNote?
    @FocusState private var writing: Bool

    var body: some View {
        Group {
            if let notes, isMe || canSign || !notes.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    PageSectionTitle(text: ProfileSpaceRules.guestbookTitle(firstName: firstName, isMe: isMe), theme: theme)
                    if canSign { signBox }
                    if notes.isEmpty {
                        Text(isMe ? "Friends can leave you notes here: a rec, a hello, a \u{201C}you HAVE to read this.\u{201D}" : "No notes yet. Be the first.")
                            .font(.footnote).foregroundStyle(Theme.inkMuted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassPanel()
                    }
                    ForEach(notes) { note in row(note) }
                }
            }
        }
        .task(id: ownerId) { await load() }
        .sheet(item: $reporting) { note in
            ReportSheet(api: api, subject: .guestbook, subjectId: note.id, title: "Report note")
        }
        .confirmationDialog("Remove this note?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { note in
            Button("Remove", role: .destructive) { remove(note) }
        } message: { _ in
            Text("It's deleted for good.")
        }
        .errorAlert($error)
    }

    private var signBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sign \(firstName)'s guestbook").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            TextField("You HAVE to read Piranesi next\u{2026}", text: $draft, axis: .vertical)
                .lineLimit(2 ... 5)
                .focused($writing)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surfaceSunken))
                .onChange(of: draft) { _, new in
                    if new.count > ProfileSpaceRules.guestbookMax { draft = String(new.prefix(ProfileSpaceRules.guestbookMax)) }
                }
            HStack {
                Text("\(draft.count)/\(ProfileSpaceRules.guestbookMax)").font(.caption.monospacedDigit()).foregroundStyle(Theme.inkFaint)
                Spacer()
                Button(posting ? "Posting\u{2026}" : "Post note") { post() }
                    .buttonStyle(.pill)
                    .disabled(posting || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .glassPanel()
        .staysAboveKeyboard(while: writing)
    }

    private func row(_ note: GuestbookNote) -> some View {
        let name = note.author?.displayName ?? "Someone"
        let mine = note.author?.id == me
        // Their bookplate signs the note: in the picture's place when it is their picture or they
        // have none, or as a small mark by the name.
        let plate = note.authorBookplate
        let hasPicture = !ProfilePicture.bookplateIsPicture(note.author?.avatarUrl)
        return HStack(alignment: .top, spacing: 12) {
            if let author = note.author {
                NavigationLink(value: PersonRoute(username: author.username)) {
                    if let plate, !hasPicture {
                        BookplateView(plate: plate, decorative: true).frame(width: 36, height: 36)
                    } else {
                        AvatarImage(url: author.avatarUrl, name: name).frame(width: 36, height: 36)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
            } else {
                AvatarImage(url: nil, name: name).frame(width: 36, height: 36)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 6) {
                    Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    if let plate, hasPicture {
                        BookplateView(plate: plate, owner: name).frame(width: 22, height: 22)
                    }
                    Text(ProfileSpaceRules.noteTime(note.createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
                }
                Text(DiscussionCopy.display(note.body, filter: filterProfanity)).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if mine {
                RowAction(title: "Remove") { removing = note }
            } else if isMe {
                Menu {
                    Button("Remove", systemImage: "trash", role: .destructive) { removing = note }
                    Button("Report", systemImage: "flag") { reporting = note }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44)
                }
                .accessibilityLabel("More")
            } else {
                RowAction(title: "Report") { reporting = note }
            }
        }
        .glassPanel(padding: 14)
        // Where a note has a ⋯ (someone's note on your own page), holding it opens the same menu.
        .heldMenu(when: isMe && !mine) {
            Button("Remove", systemImage: "trash", role: .destructive) { removing = note }
            Button("Report", systemImage: "flag") { reporting = note }
        }
    }

    private func load() async {
        async let fresh = api.guestbook(profileId: ownerId)
        async let profile = api.editableProfile()
        async let id = api.currentUserId()
        // A failed reload keeps the notes already showing, rather than reading as none.
        notes = (try? await fresh) ?? notes ?? []
        if let p = try? await profile { filterProfanity = p.filterProfanity }
        me = try? await id
    }

    private func post() {
        posting = true
        Task {
            await perform($error) { try await api.signGuestbook(profileId: ownerId, body: draft) }
            if error == nil {
                draft = ""
                writing = false
            }
            posting = false
            await load()
        }
    }

    private func remove(_ note: GuestbookNote) {
        Task {
            await perform($error) { try await api.deleteGuestbookNote(note.id) }
            await load()
        }
    }
}

// MARK: - Customize your page

/// Status line, theme and theme book, Top 8, favorites, questions, a featured review and
/// shelf, and the order of the page's panels, saved together. The sheet opens on a short list of
/// steps, each saying what's chosen now; a step opens its own page of choices. (It used to be
/// one long form, with Arrange your page at the very bottom.) The website's Customize page
/// lists the same steps in the same order (src/app/(app)/profile/customize/page-editor.tsx).
struct CustomizePageSheet: View {
    let api: AuroraAPI
    /// Gets what was saved, so the page behind can show it before it reloads.
    var onSaved: (MyPageSettings) -> Void = { _ in }
    /// Debug layout harness only: show these settings and choices instead of loading yours.
    var preview: Preview? = nil
    /// Show this one step and nothing else: Bookcase look, from the Library's options, "How
    /// others see your bookcase" or a keepsake, Theme, from Settings and Search, or the step a
    /// panel's Change on your page is about. The sheet is then that step's page, so closing it goes back to where it was
    /// opened, never to the list of steps (which you didn't come from).
    var startStep: Step? = nil
    /// With the Theme step: start at the theme book, at the bottom of it.
    var startsAtThemeBook = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var settings = MyPageSettings()
    @State private var original = MyPageSettings()
    @State private var library: [SpaceBook] = []
    /// Your reviews and shelves to feature, and the authors and series across your library.
    @State private var reviews: [ReviewChoice] = []
    @State private var shelves: [ShelfChoice] = []
    @State private var authorNames: [String] = []
    @State private var seriesNames: [String] = []
    @State private var loaded = false
    @State private var saving = false
    @State private var error: String?
    @State private var picking: Picking?
    /// The step that's open, if any (the stack is the list, then one step).
    @State private var path: [Step] = []
    /// Custom colors are remembered while you try presets, and saved only when picked.
    @State private var customAccent = AppTheme.defaultCustomAccent
    @State private var customBackdrop = AppTheme.defaultCustomBackdrop
    @State private var customCard = AppTheme.defaultCustomCard

    private enum Picking: String, Identifiable {
        case themeBook, topBook, review
        var id: String { rawValue }
    }

    /// The steps, in the order the list shows them. The raw values are the website's section ids.
    enum Step: String, Hashable, CaseIterable {
        case status, bookplate, theme
        case shelfLook = "shelf-look"
        case topEight = "top8"
        case favorites, questions, featured, arrange

        var title: String {
            switch self {
            case .status: "Status line"
            case .bookplate: "Bookplate"
            case .theme: "Theme"
            case .shelfLook: "Bookcase look"
            case .topEight: "Top 8"
            case .favorites: "Favorites"
            case .questions: "Questions"
            case .featured: "Featured"
            case .arrange: "Arrange your page"
            }
        }
    }

    /// What to open the sheet on: the list of steps, one step, or the theme book in Theme.
    enum Opening: Hashable, Identifiable {
        case list, step(Step), themeBook
        var id: Self { self }

        var step: Step? {
            switch self {
            case .list: nil
            case .step(let step): step
            case .themeBook: .theme
            }
        }
    }

    private static let themeBookAnchor = "theme-book"

    struct Preview {
        var settings: MyPageSettings
        var reviews: [ReviewChoice] = []
        var shelves: [ShelfChoice] = []
        var authorNames: [String] = []
        var seriesNames: [String] = []
        /// The step to open once shown, by its id ("bookplate", "shelf-look", "favorites", "questions", "arrange").
        var scrollTo: String?
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                // Should the account not have the step after all, the list says what it does have.
                if let startStep, !loaded || steps.contains(startStep) {
                    stepPage(startStep)
                } else {
                    stepList
                }
            }
            .sheetCloseToolbarItem()
        }
        // On the stack, not the list: the list comes back into view each time a step is
        // closed, and loading again there threw away the changes made in that step.
        .task { await load() }
        .sheet(item: $picking) { kind in
            LibraryBookPicker(
                books: kind == .review ? reviews.map(\.book) : library,
                exclude: kind == .topBook ? Set(settings.topBooks.map(\.id)) : [],
                title: kind == .topBook ? "Add to your Top 8" : kind == .review ? "Feature a review" : "Pick a theme book"
            ) { book in
                switch kind {
                case .topBook:
                    if settings.topBooks.count < ProfileSpaceRules.topBooksMax { settings.topBooks.append(book) }
                case .themeBook:
                    settings.themeBook = book
                case .review:
                    settings.featuredReviewId = reviews.first { $0.book.id == book.id }?.id
                }
            }
        }
        .errorAlert($error)
        // The sheet's ✕, like every other sheet's; each step's page goes back with iOS's arrow.
        // Leaving with changes asks whether to save them.
        .sheetClose("Close", disabled: saving, unsaved: loaded && settings != original, question: .changes(save: save))
        .modifier(FollowsAppTheme(trying: shownMode))
        .usageScreen("Customize page")
    }

    /// Night or Paper as picked so far. The sheet wears it before you save, so you see your
    /// colors in it; closing without saving leaves the app as it was.
    private var shownMode: String? { settings.look == original.look ? nil : settings.look?.theme }

    /// Save is on the list and on every step, so a change never needs a trip back to save it.
    private var saveToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            ConfirmButton(saving ? "Saving\u{2026}" : "Save") { save() }
                .disabled(!loaded || saving || settings == original)
        }
    }

    private var stepList: some View {
        Form {
            if loaded {
                Section {
                    ForEach(steps, id: \.self) { step in
                        NavigationLink(value: step) {
                            LabeledContent(step.title) {
                                Text(summary(step)).lineLimit(1)
                            }
                        }
                    }
                } footer: {
                    Text("Everything is saved together when you tap Save.")
                }
                .themedRows()
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
        .navigationTitle("Customize your page")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { saveToolbarItem }
        .navigationDestination(for: Step.self) { stepPage($0) }
    }

    /// One step's choices: pushed from the list, or the whole sheet when it was opened for that step.
    private func stepPage(_ step: Step) -> some View {
        ScrollViewReader { proxy in
            Form {
                if loaded { Group { stepSections(step) }.themedRows() } else { ProgressView().frame(maxWidth: .infinity) }
            }
            .task(id: loaded) {
                guard loaded, startsAtThemeBook else { return }
                // Once the form has laid out, or the jump lands short.
                try? await Task.sleep(for: .milliseconds(350))
                Motion.run { proxy.scrollTo(Self.themeBookAnchor, anchor: .center) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
        // Edit mode is what puts the drag handles on the rows.
        .environment(\.editMode, .constant(step == .topEight || step == .arrange ? .active : .inactive))
        .navigationTitle(step.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { saveToolbarItem }
    }

    /// The steps this account has (some wait on a migration being live).
    private var steps: [Step] {
        Step.allCases.filter { step in
            switch step {
            case .bookplate: settings.bookplateReady
            case .shelfLook: settings.shelfLookReady
            case .favorites, .questions, .featured, .arrange: settings.showcaseReady
            default: true
            }
        }
    }

    /// What a step's row says is chosen now.
    private func summary(_ step: Step) -> String {
        switch step {
        case .status:
            let text = settings.statusText.trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? "None" : text
        case .bookplate:
            return settings.bookplate == nil ? "None" : "On"
        case .theme:
            let look = AppTheme.preset(for: settings.theme)?.label ?? "Your own"
            return [settings.look?.mode.label, look, settings.themeBook?.title].compactMap { $0 }.joined(separator: ", ")
        case .shelfLook:
            let out = settings.shelfLook.keepsakes.count
            return out == 0 ? settings.shelfLook.shelf.label : "\(settings.shelfLook.shelf.label), \(out) \(out == 1 ? "keepsake" : "keepsakes")"
        case .topEight:
            return settings.topBooks.isEmpty ? "None" : "\(settings.topBooks.count) of \(ProfileSpaceRules.topBooksMax)"
        case .favorites:
            let picked = settings.favoriteAuthors.count + settings.favoriteSeries.count + settings.favoriteGenres.count
            return picked == 0 ? "None" : "\(picked) picked"
        case .questions:
            return settings.prompts.isEmpty ? "None" : "\(settings.prompts.count) answered"
        case .featured:
            let shown = [reviews.first { $0.id == settings.featuredReviewId }?.book.title, shelves.first { $0.id == settings.featuredShelfId }?.name]
            return shown.contains { $0 != nil } ? shown.compactMap { $0 }.joined(separator: ", ") : "None"
        case .arrange:
            return "\(settings.panels.visible.count) of \(settings.panels.order.count) showing"
        }
    }

    /// A step's own page: the sections that used to sit in the one long form.
    @ViewBuilder
    private func stepSections(_ step: Step) -> some View {
        switch step {
        case .status: statusSection
        case .bookplate: BookplateEditorSection(plate: $settings.bookplate, name: settings.displayName, title: "")
        case .theme:
            themeSection
            themeBookSection
        case .shelfLook: ShelfLookEditorSection(look: $settings.shelfLook, earned: settings.keepsakesEarned, showsTitle: false, backReady: settings.shelfBackReady)
        case .topEight: topEightSection
        case .favorites: favoritesSection
        case .questions: promptsSection
        case .featured:
            featuredReviewSection
            featuredShelfSection
        case .arrange: arrangeSection
        }
    }

    private var statusSection: some View {
        Section {
            TextField("Ch. 32 of Wind and Truth, do not talk to me", text: $settings.statusText, axis: .vertical)
                .lineLimit(1 ... 3)
                .onChange(of: settings.statusText) { _, new in
                    if new.count > ProfileSpaceRules.statusMax { settings.statusText = String(new.prefix(ProfileSpaceRules.statusMax)) }
                }
            Toggle("Pin it so it stays", isOn: $settings.statusPinned)
                .disabled(settings.statusText.trimmingCharacters(in: .whitespaces).isEmpty)
        } footer: {
            let trimmed = settings.statusText.trimmingCharacters(in: .whitespaces)
            let changed = trimmed != original.statusText
            Text(trimmed.isEmpty
                 ? "A line under your name, like an away message. It disappears after 7 days unless you pin it."
                 : settings.statusPinned ? "Stays until you change it. \(settings.statusText.count)/\(ProfileSpaceRules.statusMax)"
                 : "\(ProfileSpaceRules.statusUntil(setAt: changed ? nil : original.statusSetAt)). \(settings.statusText.count)/\(ProfileSpaceRules.statusMax)")
        }
    }

    /// What a "Book cover" backdrop glows with: the theme book, else the first Top 8 book.
    private var coverBook: SpaceBook? { settings.themeBook ?? settings.topBooks.first }

    private var themeSection: some View {
        Section {
            // A small sample of the page: backdrop, heading font, and a card with a button and a link.
            VStack(alignment: .leading, spacing: 12) {
                Text("How your page looks").font(settings.theme.font.font(22)).foregroundStyle(settings.theme.ink)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Circle().fill(settings.theme.tint).frame(width: 9, height: 9)
                        Text(settings.statusText.isEmpty ? "Your status line" : settings.statusText).italic().foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.subheadline)
                    Text("Small text on a card").font(.footnote).foregroundStyle(settings.theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { sampleButton; sampleLink }
                        VStack(alignment: .leading, spacing: 8) { sampleButton; sampleLink }
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassPanel(cornerRadius: 16, padding: 14)
                .environment(\.pageTheme, settings.theme)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(ThemePreviewBackground(theme: settings.theme, cover: coverBook?.coverUrl.flatMap(URL.init(string:))))
            .onPage(side: settings.theme.side)
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            .accessibilityElement(children: .combine)

            if let look = settings.look { modeGrid(look) }

            presetGrid

            colorChoice("Backdrop", hex: shownBackdrop, hint: backdropHint) {
                customBackdrop = $0
                pickBackdrop(.custom)
            }
            if settings.theme.backdrop == .cover {
                Text(coverBook.map { "Your page glows with the colors of \($0.title)." }
                     ?? "Pick a theme book or a Top 8 book and your page glows with its cover.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            if settings.cardsReady { cardsGrid }
            if let look = settings.look { glowGrid(look) }

            colorChoice("Accent", hex: AppTheme.accentTone(settings.theme, .night), hint: accentHint) {
                customAccent = $0
                pickAccent(.custom)
            }
            choiceGrid("Heading font", PageFont.allCases, selected: settings.theme.font, label: \.label) { f in
                Text("Aa").font(f.font(20)).foregroundStyle(Theme.ink)
            } pick: { settings.theme.font = $0 }

            Toggle(isOn: $settings.appWide) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Use these colors across the app")
                    Text("Your Home, Library, Social and You take your backdrop, cards, accent and font too. Only you see them there; friends see them on your page. The reader's buttons and menus match too, and the page you read keeps its own Paper or Night.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            }
        } footer: {
            Text("How Book Worms looks, all in one place. Friends see the backdrop, cards, accent and font on your page. Night or Paper and the cover glow are only for you.")
        }
    }

    private var sampleButton: some View {
        Text("A button")
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .foregroundStyle(settings.theme.primaryInk)
            .background(Capsule().fill(settings.theme.primaryFill))
    }

    private var sampleLink: some View {
        Text("A link").font(.footnote.weight(.semibold)).underline().foregroundStyle(settings.theme.tint)
    }

    /// Night, Paper, or whatever this device is set to.
    private func modeGrid(_ look: AppLook) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            choiceGrid("Night or Paper", AppLook.modes, selected: look.mode, label: \.label) { mode in
                HStack(spacing: 0) {
                    if mode.id != "paper" { ModeSwatch(scheme: .dark) }
                    if mode.id != "night" { ModeSwatch(scheme: .light) }
                }
                .frame(height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line, lineWidth: 1))
            } pick: { settings.look?.theme = $0.id }
            Text(AppLook.modeHint).font(.footnote).foregroundStyle(Theme.inkMuted)
        }
    }

    /// What your cards are made of, each choice drawn as a card on your backdrop.
    private var cardsGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Four choices: two and two on a phone, not three and one.
            choiceGrid("Cards", PageCards.allCases, selected: settings.theme.cards, label: \.label, minWidth: 125) { cards in
                CardSwatch(theme: with(cards: cards))
            } pick: { settings.theme = with(cards: $0) }
            Text(settings.theme.cards.hint).font(.footnote).foregroundStyle(Theme.inkMuted)
            if settings.theme.cards == .custom {
                ColorRow(title: "Card color", hex: customCard) {
                    customCard = $0
                    settings.theme.cardColor = $0
                }
            }
        }
    }

    /// Your theme with these cards.
    private func with(cards: PageCards) -> PageTheme {
        var theme = settings.theme
        theme.cards = cards
        theme.cardColor = cards == .custom ? customCard : nil
        return theme
    }

    /// How much of your books' covers glows behind your app, and how strongly.
    private func glowGrid(_ look: AppLook) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            choiceGrid("Cover glow", AppLook.glows, selected: look.glow, label: \.label) { glow in
                GlowSwatch(theme: settings.theme, style: glow.id, strength: Double(look.backdropIntensity) / 100)
            } pick: { settings.look?.backdropStyle = $0.id }
            Text("\(look.glowDescription) \(AppLook.glowHint)").font(.footnote).foregroundStyle(Theme.inkMuted)
            if look.backdropStyle != "plain" {
                LabeledContent("Glow strength", value: "\(look.backdropIntensity)%")
                    .font(.subheadline)
                    .accessibilityHidden(true)
                Slider(
                    value: Binding(
                        get: { Double(look.backdropIntensity) },
                        set: { settings.look?.backdropIntensity = Int($0.rounded()) }
                    ),
                    in: 0 ... 150,
                    step: 10
                )
                .accessibilityLabel("Glow strength")
                .accessibilityValue("\(look.backdropIntensity)%")
            }
        }
    }

    /// One tap sets backdrop, accent and heading font together, and leaves your cards alone;
    /// "Your own" switches both colors to Custom.
    private var presetGrid: some View {
        let current = AppTheme.preset(for: settings.theme)?.id
        return VStack(alignment: .leading, spacing: 10) {
            gridTitle("Ready-made themes")
            LazyVGrid(columns: tileColumns(100), spacing: 8) {
                ForEach(AppTheme.presets) { preset in
                    presetButton(label: preset.label, selected: current == preset.id,
                                 backdrop: preset.backdrop.gradient, accent: preset.accent.color) {
                        pickBackdrop(preset.backdrop)
                        pickAccent(preset.accent)
                        settings.theme.font = preset.font
                    }
                }
                presetButton(label: "Your own", selected: current == nil,
                             backdrop: AppThemeStore.gradient(AppTheme.customStops(customBackdrop)), accent: Color(UIColor(hex: customAccent))) {
                    pickBackdrop(.custom)
                    pickAccent(.custom)
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// What a grid of choices is for, as on the website.
    private func gridTitle(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private func presetButton(label: String, selected: Bool, backdrop: LinearGradient, accent: Color, action: @escaping () -> Void) -> some View {
        tile(label, selected: selected, action: action) {
            RoundedRectangle(cornerRadius: 8)
                .fill(backdrop)
                .frame(height: 36)
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(accent).frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Theme.surfaceRaised, lineWidth: 2))
                        .padding(6)
                }
        }
    }

    /// A grid's columns: as many as fit, or one at accessibility text sizes, where a name like
    /// "Typewriter" needs the whole width.
    private func tileColumns(_ minWidth: CGFloat) -> [GridItem] {
        typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: minWidth), spacing: 8)]
    }

    /// One choice in a grid: its swatch over its name, or beside it at accessibility text sizes.
    private func tile<Swatch: View>(_ label: String, selected: Bool, action: @escaping () -> Void, @ViewBuilder swatch: () -> Swatch) -> some View {
        let name = Text(label).font(.caption).foregroundStyle(selected ? Theme.ink : Theme.inkMuted)
        return Button(action: action) {
            Group {
                if typeSize.isAccessibilitySize {
                    HStack(spacing: 12) {
                        swatch().frame(width: 72)
                        name.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    VStack(spacing: 6) {
                        swatch()
                        name
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12).stroke(selected ? Theme.ink : Theme.line, lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func pickBackdrop(_ b: PageBackdrop) {
        settings.theme.backdrop = b
        settings.theme.backdropColor = b == .custom ? customBackdrop : nil
    }

    private func pickAccent(_ a: PageAccent) {
        settings.theme.accent = a
        settings.theme.accentColor = a == .custom ? customAccent : nil
    }

    /// The color the backdrop's picker starts on: yours, or the first of the ready-made one's.
    private var shownBackdrop: String {
        settings.theme.backdropColor ?? AppTheme.backdropStops[settings.theme.backdrop]?.first ?? customBackdrop
    }

    private var backdropHint: String {
        settings.theme.backdrop == .custom
            ? "Your own color fills the page, exactly as you picked it. Night or Paper changes the cards."
            : "Now: \(settings.theme.backdrop.label), from the ready-made themes. Pick a color to use your own."
    }

    private var accentHint: String {
        settings.theme.accent == .custom
            ? nudgeNote ?? "The color of buttons, links and little touches."
            : "Now: \(settings.theme.accent.label), from the ready-made themes. Pick a color to use your own."
    }

    /// One color picker and a line about the color; picking one makes it your own.
    private func colorChoice(_ title: String, hex: String, hint: String, pick: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ColorRow(title: title, hex: hex, pick: pick)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.ink)
            Text(hint).font(.footnote).foregroundStyle(Theme.inkMuted)
        }
        .padding(.vertical, 4)
    }

    /// "We made your color a little lighter on Night..." when the picked color had to move.
    private var nudgeNote: String? {
        guard let r = settings.theme.resolvedAccent, let picked = r.picked else { return nil }
        let moved = [
            r.night != picked ? "lighter on Night\(r.page == nil ? "" : " cards")" : nil,
            r.paper != picked ? "darker on Paper\(r.page == nil ? "" : " cards")" : nil,
            r.page.flatMap { $0 != picked ? "\(settings.theme.side == .dark ? "lighter" : "darker") on the page" : nil },
        ].compactMap { $0 }
        guard let last = moved.last else { return nil }
        let places = moved.count > 1 ? "\(moved.dropLast().joined(separator: ", ")) and \(last)" : last
        return "We made your color a little \(places) so buttons and links stay easy to read. The hue stays yours."
    }

    private func choiceGrid<T: Identifiable & Equatable, Swatch: View>(
        _ title: String, _ items: [T], selected: T, label: KeyPath<T, String>, minWidth: CGFloat = 100,
        @ViewBuilder swatch: @escaping (T) -> Swatch, pick: @escaping (T) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            gridTitle(title)
            // The same columns as the ready-made themes, so names like "Match device" stay on one line.
            LazyVGrid(columns: tileColumns(minWidth), spacing: 8) {
                ForEach(items) { item in
                    tile(item[keyPath: label], selected: item == selected) { pick(item) } swatch: { swatch(item) }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var themeBookSection: some View {
        Section {
            if let book = settings.themeBook {
                HStack(spacing: 12) {
                    BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init(string:)), width: 48)
                    Text(book.title).foregroundStyle(Theme.ink)
                    Spacer()
                    DestructiveButton("Remove") { settings.themeBook = nil }
                        .buttonStyle(.borderless)
                }
                .id(Self.themeBookAnchor)
                TextField("I reread it every winter", text: $settings.themeNote, axis: .vertical)
                    .lineLimit(1 ... 3)
                    .onChange(of: settings.themeNote) { _, new in
                        if new.count > ProfileSpaceRules.themeNoteMax { settings.themeNote = String(new.prefix(ProfileSpaceRules.themeNoteMax)) }
                    }
            } else {
                AccentButton("Pick from your library") { picking = .themeBook }
            }
        } header: {
            Text("Theme book")
        } footer: {
            Text("One book that sums you up, shown big near the top of your page, with a line about it.")
        }
    }

    private var topEightSection: some View {
        Section {
            ForEach(Array(settings.topBooks.enumerated()), id: \.element.id) { index, book in
                HStack(spacing: 8) {
                    // The list's own minus asks "Delete", which sounds like the book itself.
                    // This only takes it off the Top 8, and nothing is saved until Save.
                    Button {
                        Motion.run { settings.topBooks.removeAll { $0.id == book.id } }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .red)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove \(book.title)")
                    HStack(spacing: 12) {
                        Text("\(index + 1)").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.inkMuted).frame(width: 20)
                        BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init(string:)), width: 32)
                            .accessibilityHidden(true)
                        Text(book.title).foregroundStyle(Theme.ink).lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    .moveActions(at: index, of: settings.topBooks.count) { settings.topBooks = settings.topBooks.moving(from: index, to: $0) }
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 16))
            }
            .onMove { settings.topBooks.move(fromOffsets: $0, toOffset: $1) }
            if settings.topBooks.count < ProfileSpaceRules.topBooksMax {
                AccentButton("Add a book from your library") { picking = .topBook }
            }
        } footer: {
            Text(settings.topBooks.count >= ProfileSpaceRules.topBooksMax
                 ? "That's all eight. Remove one to swap it out."
                 : "Up to 8 all-time favorites. Drag the handles to put them in order. People who can see your library see them.")
        }
    }

    private var favoritesSection: some View {
        Group {
            Section {
                FavoriteNamesEditor(title: "Authors", placeholder: "Add an author", names: $settings.favoriteAuthors, library: authorNames)
            } header: {
                Text("Favorite authors")
            } footer: {
                Text(settings.favoriteAuthors.count >= ProfileShowcaseRules.favoritesMax
                     ? "That's all five. Remove one to add another."
                     : "Up to 5. Anyone who can see your profile sees your favorites, like your bio.")
            }
            Section {
                FavoriteNamesEditor(title: "Series", placeholder: "Add a series", names: $settings.favoriteSeries, library: seriesNames)
            } header: {
                Text("Favorite series")
            } footer: {
                Text(settings.favoriteSeries.count >= ProfileShowcaseRules.favoritesMax ? "That's all five. Remove one to add another." : "Up to 5.")
            }
            Section {
                NavigationLink {
                    GenrePicker(genres: $settings.favoriteGenres)
                } label: {
                    LabeledContent("Favorite genres") {
                        Text(settings.favoriteGenres.isEmpty ? "None" : settings.favoriteGenres.joined(separator: ", ")).lineLimit(1)
                    }
                }
            }
        }
    }

    private var promptsSection: some View {
        Section {
            ForEach($settings.prompts) { $prompt in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(prompt.key.label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Spacer()
                        Button {
                            settings.prompts.removeAll { $0.key == prompt.key }
                        } label: {
                            Image(systemName: "minus.circle").foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44, alignment: .trailing)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove: \(prompt.key.label)")
                    }
                    TextField("Your answer", text: $prompt.answer, axis: .vertical)
                        .lineLimit(1 ... 3)
                        .onChange(of: prompt.answer) { _, new in
                            if new.count > ProfileShowcaseRules.promptAnswerMax { prompt.answer = String(new.prefix(ProfileShowcaseRules.promptAnswerMax)) }
                        }
                        .accessibilityLabel(prompt.key.label)
                }
            }
            if settings.prompts.count < ProfileShowcaseRules.promptsMax {
                Menu(settings.prompts.isEmpty ? "Pick a question" : "Add another question") {
                    ForEach(ProfilePrompt.allCases.filter { key in !settings.prompts.contains { $0.key == key } }) { key in
                        Button(key.label) { settings.prompts.append(PromptAnswer(key: key, answer: "")) }
                    }
                }
            }
        } footer: {
            Text(settings.prompts.count >= ProfileShowcaseRules.promptsMax
                 ? "That's all three. Remove one to swap it out."
                 : "Pick up to 3 and answer each in a line. Anyone who can see your profile sees your answers.")
        }
    }

    private var featuredReviewSection: some View {
        Section {
            if let picked = reviews.first(where: { $0.id == settings.featuredReviewId }) {
                HStack(alignment: .top, spacing: 12) {
                    BookCoverView(title: picked.book.title, author: picked.book.authors.first, url: picked.book.coverUrl.flatMap(URL.init(string:)), width: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(picked.book.title).foregroundStyle(Theme.ink)
                        if let rating = picked.rating { Stars(rating: rating) }
                        Text(ProfileShowcaseRules.reviewExcerpt(picked.review, max: 160).text)
                            .font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(3)
                    }
                    Spacer(minLength: 0)
                }
                DestructiveButton("Remove") { settings.featuredReviewId = nil }
            } else if reviews.isEmpty {
                Text("Write a review on any book's page and you can feature it here.").foregroundStyle(Theme.inkMuted)
            } else {
                AccentButton("Pick one of your reviews") { picking = .review }
            }
        } header: {
            Text("Featured review")
        } footer: {
            Text("One review you're proud of, shown on your page. People who can see your library see it.")
        }
    }

    private var featuredShelfSection: some View {
        Section {
            if shelves.isEmpty {
                Text("Make a shelf in your Library and you can feature it here.").foregroundStyle(Theme.inkMuted)
            } else {
                Picker("Shelf", selection: $settings.featuredShelfId) {
                    Text("None").tag(UUID?.none)
                    ForEach(shelves) { shelf in
                        Text("\(shelf.name) · \(ProfileShowcaseRules.shelfCount(shelf.count))").tag(UUID?.some(shelf.id))
                    }
                }
            }
        } header: {
            Text("Featured shelf")
        } footer: {
            Text("One of your shelves, covers out, on your page. People who can see your library see it.")
        }
    }

    private var arrangeSection: some View {
        Section {
            ArrangePanelsEditor(panels: $settings.panels)
        } footer: {
            Text("Drag the handles to put the panels in order, and switch off the ones you don't want. Hiding only tidies your page: who can see your library is still in Settings, Privacy.")
        }
    }

    private func load() async {
        // Once only: a second load would replace unsaved changes with what's saved.
        guard !loaded else { return }
        if let preview {
            settings = preview.settings
            original = preview.settings
            rememberCustomColors()
            reviews = preview.reviews
            shelves = preview.shelves
            authorNames = preview.authorNames
            seriesNames = preview.seriesNames
            loaded = true
            if let step = preview.scrollTo.flatMap(Step.init(rawValue:)) { path = [step] }
            return
        }
        async let page = api.myPageSettings()
        async let shelf = api.shelf()
        async let collections = api.myCollections()
        do {
            let fresh = try await page
            settings = fresh
            original = fresh
            rememberCustomColors()
            AppThemeStore.shared.update(theme: fresh.theme, appWide: fresh.appWide)
            if let look = fresh.look { AppearancePrefs.store(look) }
        } catch {
            self.error = "Couldn't load your page. Try again."
        }
        let entries = (try? await shelf) ?? []
        library = entries
            .sorted { $0.updatedAt > $1.updatedAt }
            .map { SpaceBook($0) }
        reviews = entries
            .filter { $0.review?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map { entry in
                ReviewChoice(
                    id: entry.id,
                    book: SpaceBook(entry),
                    rating: entry.rating,
                    review: entry.review ?? ""
                )
            }
        authorNames = entries.flatMap(\.book.authors)
        // The reader's own series fix wins ("" means "not in a series").
        seriesNames = entries.compactMap { $0.seriesName ?? $0.book.seriesName }.filter { !$0.isEmpty }
        shelves = ((try? await collections) ?? []).map { ShelfChoice(id: $0.id, name: $0.name, count: $0.entryIds.count) }
        // A featured shelf or review that's gone since (deleted, review cleared) reads as none.
        if let id = settings.featuredShelfId, !shelves.contains(where: { $0.id == id }) {
            settings.featuredShelfId = nil
            original.featuredShelfId = nil
        }
        if let id = settings.featuredReviewId, !reviews.contains(where: { $0.id == id }) {
            settings.featuredReviewId = nil
            original.featuredReviewId = nil
        }
        loaded = true
    }

    private func rememberCustomColors() {
        if let c = settings.theme.accentColor { customAccent = c }
        if let c = settings.theme.backdropColor { customBackdrop = c }
        if let c = settings.theme.cardColor { customCard = c }
    }

    private func save() {
        saving = true
        Task {
            do {
                try await api.saveMyPage(settings, look: settings.look == original.look ? nil : settings.look)
                AppThemeStore.shared.update(theme: settings.theme, appWide: settings.appWide)
                if let look = settings.look { AppearancePrefs.store(look) }
                // Your Library stands on the same boards: show them there right away.
                if settings.shelfLookReady { UserDefaults.standard.set(settings.shelfLook.stored, forKey: ShelfLook.storageKey) }
                NotificationCenter.default.post(name: .auroraProfileChanged, object: nil)
                onSaved(settings)
                dismiss()
            } catch SocialError.message(let text) {
                // Words meant for the reader, like "Pick different initials."
                self.error = text
            } catch {
                self.error = "Couldn't save your page. Try again."
            }
            saving = false
        }
    }
}

/// A scrap of the page in Night or Paper, in that mode's own colors whatever you're using now.
private struct ModeSwatch: View {
    let scheme: ColorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // At most 24 wide: Match device puts two of these in one tile, which must still fit its column.
            Capsule().fill(Theme.ink).frame(maxWidth: 24).frame(height: 5)
            Capsule().fill(Theme.baseInkFaint).frame(height: 5)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.baseBg)
        .environment(\.colorScheme, scheme)
    }
}

/// A scrap of your page with one card on it, as each choice would look.
private struct CardSwatch: View {
    let theme: PageTheme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let card = RoundedRectangle(cornerRadius: 6)
        ZStack {
            Theme.baseBg
            if let wash = theme.wash {
                wash.gradient
            } else {
                theme.backdropGradient.opacity(AppTheme.glowOpacity(scheme == .dark ? .night : .paper))
            }
            VStack(alignment: .leading, spacing: 4) {
                Capsule().fill(Theme.ink).frame(maxWidth: 36).frame(height: 4)
                Capsule().fill(theme.isWashed ? Theme.Washed.inkFaint : Theme.baseInkFaint).frame(height: 4)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 28)
            .background(card.fill(theme.card ?? Theme.baseSurface))
            .overlay(card.stroke(Theme.lineStrong, lineWidth: 1))
            .padding(.horizontal, 10)
        }
        .frame(height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line, lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// A small screen with the glow each choice gives: over the top, along the bottom too, or none.
private struct GlowSwatch: View {
    let theme: PageTheme
    let style: String
    let strength: Double
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Theme.baseBg
            // A backdrop with colors of its own stays whatever is picked here; the Book Worms look is all glow.
            if let wash = theme.wash {
                wash.gradient
            } else if style == "cover" {
                theme.backdropGradient.opacity(AppTheme.glowOpacity(scheme == .dark ? .night : .paper))
            }
            if style != "plain" {
                Ellipse().fill(theme.tint)
                    .frame(width: 70, height: 34)
                    .blur(radius: 10)
                    .opacity(min(1, (style == "calm" ? 0.45 : 0.9) * strength))
                    .offset(y: -24)
            }
            if style == "cover" {
                HStack(spacing: 6) {
                    ForEach(0 ..< 3, id: \.self) { _ in Circle().fill(theme.tint).frame(maxWidth: 22, maxHeight: 22) }
                }
                .blur(radius: 6)
                .opacity(min(1, 0.6 * strength))
                .offset(y: 24)
            }
        }
        .frame(height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line, lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// Books from your library, filtered as you type.
struct LibraryBookPicker: View {
    let books: [SpaceBook]
    let exclude: Set<UUID>
    let title: String
    let onPick: (SpaceBook) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
                let shown = books.filter { !exclude.contains($0.id) }.filter {
                    needle.isEmpty || $0.title.lowercased().contains(needle) || $0.authors.contains { $0.lowercased().contains(needle) }
                }
                Group {
                    if books.isEmpty {
                        Text("Books you add to your Library show up here to pick from.").foregroundStyle(Theme.inkMuted)
                    } else if shown.isEmpty {
                        Text("No matches in your library.").foregroundStyle(Theme.inkMuted)
                    }
                    ForEach(shown) { book in
                        Button {
                            onPick(book)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init(string:)), width: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(book.title).foregroundStyle(Theme.ink).lineLimit(2)
                                    if !book.authors.isEmpty {
                                        Text(book.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                }
                .themedRows()
            }
            .themedForm()
            // Under the title, always: left to itself iOS puts a round Search button at the foot
            // of the Duo's side column, right where this sheet's Cancel is.
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search your library")
            .searchHint("Search your library", typed: query)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
        }
        .sheetClose("Cancel")
    }
}

/// A color's name and the system's color well showing `hex`; what's picked comes back as
/// "#rrggbb". It looks like SwiftUI's ColorPicker, whose well is only 28 points: this one
/// takes taps across 44.
private struct ColorRow: View {
    let title: String
    let hex: String
    let pick: (String) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title).accessibilityHidden(true)
            Spacer(minLength: 0)
            ColorWell(title: title, hex: hex, pick: pick)
                .frame(width: 44, height: 44)
                // The row stays as tall as the well you see.
                .padding(.vertical, -8)
        }
    }
}

private struct ColorWell: UIViewRepresentable {
    let title: String
    let hex: String
    let pick: (String) -> Void

    /// A 44 point square with the 28 point well at its trailing edge. A tap anywhere in it goes
    /// to the well, and VoiceOver reads it as one button: the title, then the color.
    final class Square: UIView {
        let well = UIColorWell()
        var picked: (String) -> Void = { _ in }

        override init(frame: CGRect) {
            super.init(frame: frame)
            well.supportsAlpha = false
            well.addAction(UIAction { [weak self] _ in self.map { $0.picked($0.hex) } }, for: .valueChanged)
            well.translatesAutoresizingMaskIntoConstraints = false
            addSubview(well)
            NSLayoutConstraint.activate([
                well.trailingAnchor.constraint(equalTo: trailingAnchor),
                well.centerYAnchor.constraint(equalTo: centerYAnchor),
                well.widthAnchor.constraint(equalToConstant: 28),
                well.heightAnchor.constraint(equalToConstant: 28),
            ])
            isAccessibilityElement = true
            accessibilityTraits = .button
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            guard super.hitTest(point, with: event) != nil else { return nil }
            return well.hitTest(CGPoint(x: well.bounds.midX, y: well.bounds.midY), with: event)
        }

        override var accessibilityLabel: String? { get { well.title } set {} }
        override var accessibilityValue: String? { get { well.selectedColor?.accessibilityName } set {} }
        /// VoiceOver's double tap lands here.
        override var accessibilityActivationPoint: CGPoint {
            get {
                let area = UIAccessibility.convertToScreenCoordinates(well.bounds, in: well)
                return CGPoint(x: area.midX, y: area.midY)
            }
            set {}
        }

        var hex: String {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            well.selectedColor?.getRed(&r, green: &g, blue: &b, alpha: &a)
            return AppTheme.toHex([r, g, b].map { Double(max(0, min(1, $0))) * 255 })
        }
    }

    func makeUIView(context: Context) -> Square { Square() }

    func updateUIView(_ square: Square, context: Context) {
        square.well.title = title
        square.picked = pick
        if square.hex != hex.lowercased() { square.well.selectedColor = UIColor(hex: hex) }
    }
}
