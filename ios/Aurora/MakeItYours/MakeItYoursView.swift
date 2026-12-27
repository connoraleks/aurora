import SwiftUI

/// The Make it yours sheet: one step at a time, each pick saved as it's made. ✕ closes it on any
/// step, and Settings, under Appearance, opens it again. See MakeItYoursStep.
struct MakeItYoursView: View {
    let api: AuroraAPI
    /// Nobody asked for it: the first step says why it's here.
    let byItself: Bool
    /// Gets what was saved, for a screen behind that keeps its own copy (Settings).
    var onSaved: (MyPageSettings) -> Void = { _ in }
    /// Gets a new picture's address once it's saved.
    var onPicture: (String?) -> Void
    @State private var model: MakeItYoursModel
    @State private var step: MakeItYoursStep
    @State private var closing = false
    @State private var opened: Opened?
    /// You, for the picture step. Nil until read, or when it couldn't be.
    @State private var me: ProfileSummary?
    @State private var choosing: Choosing?
    @State private var findingFavorites = false
    @State private var customAccent = AppTheme.defaultCustomAccent
    @State private var customBackdrop = AppTheme.defaultCustomBackdrop
    /// Library's Covers or Spines, on this device. The same key ShelfView keeps.
    @AppStorage("shelf.layout") private var layout: BookcaseLayout = .covers
    @AppStorage(HomeArrangement.storageKey) private var arrangementCache = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    @AccessibilityFocusState private var titleFocused: Bool

    /// What a row of the last step opens over this sheet.
    private enum Opened: String, Identifiable {
        case page, keepsakes, home
        var id: String { rawValue }
    }

    /// The picture sheet, on a drawing if that's what was tapped.
    private struct Choosing: Identifiable {
        let id = UUID()
        var first: ProfilePicture?
    }

    private struct FinishMomentRoute: Hashable {}

    /// `model` and `step` are for the layout harness and tests.
    init(api: AuroraAPI, byItself: Bool = false, model: MakeItYoursModel? = nil, step: MakeItYoursStep = .genres,
         onPicture: @escaping (String?) -> Void = { _ in SettingsView.announceChange() },
         onSaved: @escaping (MyPageSettings) -> Void = { _ in }) {
        self.api = api
        self.byItself = byItself
        self.onSaved = onSaved
        self.onPicture = onPicture
        _model = State(initialValue: model ?? MakeItYoursModel(api: api))
        _step = State(initialValue: step)
    }

    private var steps: [MakeItYoursStep] {
        MakeItYoursStep.steps(genres: model.settings.showcaseReady, shelfLook: model.settings.shelfLookReady, icons: UIApplication.shared.supportsAlternateIcons)
    }

    private var at: Int { steps.firstIndex(of: step) ?? 0 }

    var body: some View {
        NavigationStack {
            Group {
                if model.loaded { walkthrough } else { waiting }
            }
            .ambientBackground()
            .navigationTitle("Make it yours")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .navigationDestination(for: FinishMomentRoute.self) { _ in
                Form { FinishMomentSection(api: api).themedRows() }
                    .themedForm()
                    .navigationTitle("When you finish a book")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task {
            await model.start()
            begin()
        }
        .task { me = try? await api.myProfile() }
        // Not tied to the sheet, which may close before the account has heard.
        .onAppear { Task { await MakeItYoursOnce(api: api)?.opened() } }
        // Leaving the app: don't wait out the pause.
        .onChange(of: scenePhase) { _, phase in if phase == .background { Task { await model.save() } } }
        .sheet(item: $opened) { place in
            switch place {
            case .page: CustomizePageSheet(api: api, onSaved: adopt)
            case .keepsakes: CustomizePageSheet(api: api, onSaved: adopt, startStep: .shelfLook)
            case .home:
                ArrangeHomeSheet(api: api, current: HomeArrangement(cached: arrangementCache)) { saved in
                    arrangementCache = saved.cached
                }
                .followsAppTheme()
            }
        }
        .sheet(isPresented: $findingFavorites) {
            FavoriteBookSheet(api: api, library: Bookcase.byRecentActivity(shelf.entries).map { SpaceBook($0) }, books: topBooks)
        }
        .sheet(item: $choosing) { choosing in
            ProfilePictureSheet(api: api, name: me?.displayName ?? "", url: me?.avatarUrl, first: choosing.first) { url in
                me?.avatarUrl = url
                onPicture(url)
            }
        }
        // A pick that couldn't be saved asks before it's dropped; anything else is saved on the way out.
        .sheetClose("Close", disabled: closing, unsaved: model.error != nil && model.isUnsaved, question: .changes(save: close)) {
            if model.error != nil { model.revert() }
            close()
        }
        .onDisappear(perform: tellTheApp)
        .followsAppTheme()
        // "See it again" plays the finish moment over this sheet.
        .showsFinishMoment(inSheet: true)
        .usageScreen("Make it yours")
    }

    // MARK: The frame

    @ViewBuilder private var waiting: some View {
        if let error = model.error {
            VStack(spacing: 14) {
                Text(error).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                Button("Try again") {
                    Task {
                        await model.start()
                        begin()
                    }
                }
                .buttonStyle(.pill)
            }
            .padding(24)
        } else {
            ProgressView()
        }
    }

    private var walkthrough: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                content
                if model.error != nil { problem }
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        // Each step starts at its top.
        .id(step)
        .bottomActionBar { bar }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if byItself, at == 0 {
                Text(typeSize.isAccessibilitySize ? MakeItYours.introShort : MakeItYours.intro).font(.body).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 14)
            }
            Text("Step \(at + 1) of \(steps.count)").font(.footnote).foregroundStyle(Theme.inkMuted)
            Text(step.title).font(Theme.display(30)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
            Text(detail).font(.subheadline).foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var detail: String {
        if step == .theme, !model.settings.appWide {
            return "Friends see it on your page. Your own app stays as it is: \u{201C}Use these colors across the app\u{201D} is off."
        }
        return step.detail
    }

    private var problem: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.error ?? "").font(.subheadline).foregroundStyle(Theme.danger)
                .fixedSize(horizontal: false, vertical: true)
            Button("Try again") { Task { await model.save() } }.buttonStyle(.smallPill)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    /// Back, where you are, and on. The same place on every step, on a solid pill so the step
    /// scrolling under it doesn't show through.
    private var bar: some View {
        HStack(spacing: 12) {
            // On the first step it only holds its place, so the dots don't jump on the second.
            if at > 0 || !typeSize.isAccessibilitySize {
                Button("Back") { go(to: at - 1) }
                    .buttonStyle(.pillSecondary)
                    .opacity(at == 0 ? 0 : 1)
                    .disabled(at == 0)
                    .accessibilityHidden(at == 0)
            }
            Spacer(minLength: 0)
            // At the largest text sizes the buttons need the room, and the step is written above.
            if !typeSize.isAccessibilitySize {
                HStack(spacing: 7) {
                    ForEach(steps) { s in
                        Capsule().fill(s == step ? Theme.accent : Theme.inkFaint).frame(width: s == step ? 18 : 7, height: 7)
                    }
                }
                .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            Button(at == steps.count - 1 ? "Finish" : "Next") {
                if at == steps.count - 1 { close() } else { go(to: at + 1) }
            }
            .buttonStyle(.pill)
            .disabled(closing)
        }
        .padding(6)
        .background(Theme.surfaceRaised, in: Capsule())
        .overlay { Capsule().strokeBorder(Theme.line) }
        .onCard()
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
        .settles(on: step)
    }

    private func go(to index: Int) {
        guard steps.indices.contains(index) else { return }
        Task { await model.save() }
        Motion.run { step = steps[index] }
        // Once the new step is there, VoiceOver starts at its title.
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            titleFocused = true
        }
    }

    /// Saves what's still waiting, then closes. When that fails the sheet stays, saying so.
    private func close() {
        guard !closing else { return }
        closing = true
        Task {
            if await model.save() { dismiss() }
            closing = false
        }
    }

    /// Closed, by the ✕ or a swipe down: whatever the swipe left waiting is saved, and open profile
    /// pages, Home and Settings hear about it.
    private func tellTheApp() {
        Task {
            if !(await model.save()) { model.revert() }
            guard model.hasSaved else { return }
            onSaved(model.settings)
            NotificationCenter.default.post(name: .auroraProfileChanged, object: nil)
        }
    }

    private func adopt(_ saved: MyPageSettings) {
        model.adopt(saved)
        rememberCustomColors()
        // An edited bookplate redraws your picture when it is your picture.
        Task { if let now = try? await api.myProfile() { me = now } }
    }

    /// The choices are in: starts on a step this account has.
    private func begin() {
        rememberCustomColors()
        if !steps.contains(step), let first = steps.first { step = first }
    }

    private func rememberCustomColors() {
        if let c = model.settings.theme.accentColor { customAccent = c }
        if let c = model.settings.theme.backdropColor { customBackdrop = c }
    }

    // MARK: The steps

    @ViewBuilder private var content: some View {
        switch step {
        case .genres: GenreChoices(genres: favoriteGenres).frame(maxWidth: .infinity, alignment: .leading).glassPanel()
        case .books: booksStep
        case .theme: themeStep
        case .picture: pictureStep
        case .bookcase: bookcaseStep
        case .icon: AppIconPickerRow(showsTitle: false).glassPanel()
        case .widgets: WidgetGallery()
        case .more: moreStep
        }
    }

    // MARK: Genres and books

    private var favoriteGenres: Binding<[String]> {
        Binding(get: { model.settings.favoriteGenres }, set: { genres in model.change { $0.favoriteGenres = genres } })
    }

    private var topBooks: Binding<[SpaceBook]> {
        Binding(get: { model.settings.topBooks }, set: { books in model.change { $0.topBooks = books } })
    }

    private var booksStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            FavoriteCovers(books: topBooks) { findingFavorites = true }
            if model.settings.topBooks.count < ProfileSpaceRules.topBooksMax {
                Button("Find a book") { findingFavorites = true }.buttonStyle(.pillSecondary)
            } else {
                Text("That's all eight. Tap one to swap it out.").font(.footnote).foregroundStyle(Theme.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    // MARK: Theme

    private var themeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 16) {
                if let look = model.settings.look {
                    ThemeModeGrid(look: look) { mode in model.change { $0.look?.theme = mode.id } }
                }
                ThemePresetGrid(theme: model.settings.theme, customAccent: customAccent, customBackdrop: customBackdrop, pick: pickTheme)
                if AppTheme.preset(for: model.settings.theme) == nil { ownColors }
            }
            .glassPanel()
            .settles(on: AppTheme.preset(for: model.settings.theme) == nil)
            .boxed()
            ThemeSample(theme: model.settings.theme, statusText: model.settings.statusText,
                        cover: (model.settings.themeBook ?? model.settings.topBooks.first)?.coverUrl.flatMap(URL.init(string:)))
                .boxed()
        }
    }

    private var ownColors: some View {
        VStack(alignment: .leading, spacing: 14) {
            ColorRow(title: "Backdrop", hex: customBackdrop) { hex in
                customBackdrop = hex
                pickTheme(.custom, model.settings.theme.accent, nil)
            }
            ColorRow(title: "Accent", hex: customAccent) { hex in
                customAccent = hex
                pickTheme(model.settings.theme.backdrop, .custom, nil)
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Theme.ink)
    }

    private func pickTheme(_ backdrop: PageBackdrop, _ accent: PageAccent, _ font: PageFont?) {
        model.change { settings in
            settings.theme.backdrop = backdrop
            settings.theme.backdropColor = backdrop == .custom ? customBackdrop : nil
            settings.theme.accent = accent
            settings.theme.accentColor = accent == .custom ? customAccent : nil
            if let font { settings.theme.font = font }
        }
    }

    // MARK: Picture

    /// Your picture now, and the drawings. Everything opens the one picture sheet, which has its
    /// own Save: a tap here never replaces a photo by itself.
    private var pictureStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                AvatarImage(url: me?.avatarUrl, name: me?.displayName ?? "", outlined: true)
                    .frame(width: 64, height: 64)
                Button(me?.avatarUrl == nil ? "Add a picture" : "Change picture") { choosing = Choosing() }
                    .buttonStyle(.pillSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
            .boxed()
            VStack(alignment: .leading, spacing: 14) {
                Text("Ready-made pictures, in any of eight colors")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                // Twelve pictures in even rows, like the sheet they open: six across where there's room.
                ViewThatFits(in: .horizontal) {
                    drawings(across: 6).frame(minWidth: 460)
                    drawings(across: 4)
                }
            }
            .glassPanel()
            .boxed()
        }
    }

    private func drawings(across columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: columns), spacing: 14) {
            ForEach(ProfilePicture.Drawing.allCases) { drawing in
                let picture = ProfilePicture(drawing: drawing, tint: drawing.shownIn)
                Button { choosing = Choosing(first: picture) } label: {
                    ProfilePictureView(picture: picture, decorative: true).pictureCircle().contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(picture.label)
            }
        }
    }

    // MARK: Bookcase

    private var shelfLook: Binding<ShelfLook> {
        Binding(get: { model.settings.shelfLook }, set: { look in model.change { $0.shelfLook = look } })
    }

    private var bookcaseStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            shelfSample.boxed()
            VStack(alignment: .leading, spacing: 16) {
                ShelfStyleChoices(look: shelfLook)
                if model.settings.shelfEdgeReady, model.settings.shelfLook.shelf != .plain {
                    ShelfEdgeChoices(look: shelfLook)
                }
                if model.settings.shelfBackReady, model.settings.shelfLook.shelf != .plain {
                    ShelfBackChoices(look: shelfLook)
                }
                ChoiceGroup(title: "Show books as") {
                    HStack(spacing: 8) {
                        ForEach([BookcaseLayout.covers, .spines]) { choice in
                            OutlinedChoice(label: choice.label, selected: layout == choice, action: { layout = choice }) {
                                Text(choice.label).font(.subheadline).foregroundStyle(layout == choice ? Theme.ink : Theme.inkMuted)
                            }
                        }
                    }
                }
            }
            .glassPanel()
            .settles(on: model.settings.shelfLook.shelf == .plain)
            .boxed()
        }
    }

    /// Your own books on the shelf as picked so far, with a keepsake or two you've set out. While
    /// your Library is still empty, the favorites you just picked stand there.
    private var shelfSample: some View {
        let look = model.settings.shelfLook
        return ShelfSample(style: look.shelf, back: model.settings.shelfBackReady ? look.back : .plain, label: ShelfLabel.sample(look)) {
            if layout == .spines || (shelf.entries.isEmpty && model.settings.topBooks.isEmpty) {
                ShelfSpines()
                ShelfSpines()
            } else {
                HStack(alignment: .bottom, spacing: 10) {
                    if shelf.entries.isEmpty {
                        ForEach(model.settings.topBooks.prefix(4)) { book in
                            BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init(string:)), width: 52)
                        }
                    }
                    ForEach(Bookcase.byRecentActivity(shelf.entries).prefix(4)) { entry in
                        BookCoverView(title: entry.book.title, author: entry.book.authors.first, image: library.entryCover(for: entry),
                                      url: entry.coverUrl.flatMap(URL.init(string:)), width: 52)
                    }
                }
                .accessibilityHidden(true)
            }
            ForEach(look.keepsakes.prefix(1)) { keepsake in
                KeepsakeView(keepsake: keepsake).frame(width: 40, height: 60)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .bottom)
        .glassPanel()
    }

    // MARK: More

    private struct Place: Identifiable {
        let title: String
        let detail: String
        let symbol: String
        /// Nil: the finish moment, a page of this sheet.
        let opens: Opened?
        var id: String { title }
    }

    /// The website lists the same places (MORE in make-it-yours/walkthrough.tsx).
    private static let places = [
        Place(title: "Your page", detail: "Your status line, bookplate, favorite authors and more", symbol: "person.crop.rectangle", opens: .page),
        Place(title: "Keepsakes", detail: "Earn them with stamps and set them out among your books", symbol: "gift", opens: .keepsakes),
        Place(title: "Home", detail: "Put its cards in your order, or switch some off", symbol: "house", opens: .home),
        Place(title: "When you finish a book", detail: "A stamp, confetti or nothing", symbol: "checkmark.seal", opens: nil),
    ]

    private var moreStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            DividedRows(Self.places) { place in
                if let opens = place.opens {
                    Button { open(opens) } label: { row(place) }.buttonStyle(.plain)
                } else {
                    NavigationLink(value: FinishMomentRoute()) { row(place) }.buttonStyle(.plain)
                }
            }
            .glassPanel()
            Text("The reader has looks of its own: in a book, tap the page, then Aa.")
                .font(.footnote).foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ place: Place) -> some View {
        HStack(spacing: 14) {
            Image(systemName: place.symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.title).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                Text(place.detail).font(.footnote).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.inkFaint)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }

    /// What this sheet still has to save goes first: the page that opens reads it back.
    private func open(_ place: Opened) {
        Task {
            if await model.save() { opened = place }
        }
    }
}
