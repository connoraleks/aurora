import SwiftUI

/// "Borrow it", on a book of the club's library: each member's copies and who has them open, a
/// button to open one, and asking to take one offline. On your own: how many you share, and your
/// answer when somebody asks. The same as the website's borrow-card.tsx, which has no reader.
struct BorrowCard: View {
    let model: ClubLibraryModel
    let files: [BookLending.File]
    let open: (LocalBook) -> Void
    let reload: () async -> Void
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    /// The file something is being done with.
    @State private var busy: UUID?
    @State private var stopping: BookLending.File?
    @State private var days = 3
    @State private var error: String?
    private let places = BookPlaces.shared

    init(model: ClubLibraryModel, files: [BookLending.File], open: @escaping (LocalBook) -> Void, reload: @escaping () async -> Void) {
        self.model = model
        self.files = files
        self.open = open
        self.reload = reload
    }

    private var api: AuroraAPI { model.api }
    private var isAllMine: Bool { files.allSatisfy(isMine) }
    private func isMine(_ file: BookLending.File) -> Bool { file.ownerId == model.me }
    private func owner(_ file: BookLending.File) -> String { model.member(file.ownerId)?.name ?? "A member" }

    var body: some View {
        BookPageCard(title: isAllMine ? "Shared with the club" : "Borrow it") {
            VStack(alignment: .leading, spacing: 0) {
                DividedRows(files) { copy($0) }
                Text(isAllMine ? BookLending.myNote : BookLending.note)
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
        }
        .asksFirst("Stop sharing this with the club?", about: $stopping, confirm: "Stop sharing", message: BookLending.stopDetail) { file in
            act(file) { try await api.stopSharing(file: file.id, clubId: model.clubId) }
        }
        .errorAlert($error)
    }

    private func symbol(_ file: BookLending.File) -> String {
        switch file.format {
        case .ebook: "book"
        case .comic: "book.pages"
        case .audiobook: "headphones"
        }
    }

    private func copy(_ file: BookLending.File) -> some View {
        let status = BookLending.copiesText(file, me: model.me)
        // The line under the name says it already when there is one copy.
        let readers = BookLending.otherReaders(file, me: model.me)
            .filter { BookLending.readerText($0, me: model.me) != status || (isMine(file) && $0.offlineUntil != nil) }
        return VStack(alignment: .leading, spacing: 4) {
            CopyRow(symbol: symbol(file), title: BookLending.name(file.format), detail: "\(isMine(file) ? "Yours" : "From \(owner(file))") · \(status)") {
                HStack(spacing: 4) {
                    if !isMine(file), file.free > 0 || BookLending.hasIt(file, me: model.me) != nil {
                        Button(busy == file.id ? "Opening…" : file.format == .audiobook ? "Listen" : "Read") { read(file) }
                            .buttonStyle(.smallPill(selected: true))
                            .accessibilityHint("Opens from \(owner(file))'s iCloud")
                    }
                    if isMine(file) || model.club?.myRole.isAdmin == true { more(file) }
                }
            }
            // Two whose names you don't see are alike.
            ForEach(Array(readers.enumerated()), id: \.offset) { _, reader in
                FileReaderRow(reader: reader, me: model.me, askBack: isMine(file) ? { askBack(reader, for: file) } : nil)
            }
            ForEach(file.requests ?? []) { question($0, about: file) }
            if isMine(file) {
                CopiesStepper(copies: file.copies) { copies in
                    act(file) { try await api.setCopies(copies, file: file.id) }
                }
            } else {
                offline(file)
            }
        }
        .padding(.bottom, 8)
        .disabled(busy == file.id)
    }

    private func more(_ file: BookLending.File) -> some View {
        Menu {
            Button(isMine(file) ? "Stop sharing" : "Stop sharing it here", systemImage: "minus.circle", role: .destructive) { stopping = file }
        } label: {
            Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .foregroundStyle(Theme.inkMuted)
        .accessibilityLabel(isMine(file) ? "More for your \(BookLending.name(file.format).lowercased())" : "More for \(owner(file))'s copy")
    }

    // MARK: Yours: somebody asks

    /// "Leo asks to borrow this for 3 days", with your answer. A no isn't announced.
    private func question(_ request: BookLending.Request, about file: BookLending.File) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(BookLending.requestText(request.name, days: request.days)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            Text(BookLending.yesMeans(copies: file.copies, name: request.name)).font(.footnote).foregroundStyle(Theme.inkMuted)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { answers(request, about: file) }
                VStack(alignment: .leading, spacing: 8) { answers(request, about: file) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func answers(_ request: BookLending.Request, about file: BookLending.File) -> some View {
        Button("Yes, \(BookLending.daysText(request.days))") { act(file) { try await api.answer(request.id, yes: true) } }
            .buttonStyle(.smallPill(selected: true))
            .accessibilityLabel("Yes, \(BookLending.daysText(request.days)) for \(request.name)")
        Button("Not this time") { act(file) { try await api.answer(request.id, yes: false) } }
            .buttonStyle(.smallPill)
            .accessibilityLabel("Not this time for \(request.name)")
    }

    private func askBack(_ reader: BookLending.Reader, for file: BookLending.File) {
        guard let id = reader.userId else { return }
        act(file) { try await api.askBack(file.id, from: id) }
    }

    // MARK: A clubmate's: some days offline

    @ViewBuilder
    private func offline(_ file: BookLending.File) -> some View {
        if let days = places.lending.offline(file.id) {
            saved(file, until: days.until)
        } else if let request = file.myRequest {
            line(BookLending.myRequestText(request, owner: owner(file))) {
                switch request.status {
                case .asked:
                    Button("Never mind") { act(file) { try await api.cancelOfflineRequest(file.id) } }.buttonStyle(.smallPill)
                case .allowed:
                    Button("Save it") { save(file) }.buttonStyle(.smallPill(selected: true))
                case .declined:
                    EmptyView()
                }
            }
        } else if BookLending.hasIt(file, me: model.me)?.offlineUntil == nil {
            line(BookLending.offlineNote) {
                HStack(spacing: 8) {
                    Picker("For how long", selection: $days) {
                        ForEach(BookLending.offlineDays, id: \.self) { Text(BookLending.daysText($0)).tag($0) }
                    }
                    .labelsHidden()
                    .tint(Theme.ink)
                    // Its words line up with the text above them, not the room it keeps around itself.
                    .padding(.leading, -12)
                    Button("Ask") { act(file) { try await api.askForOffline(file.id, days: days) } }
                        .buttonStyle(.smallPill)
                        .accessibilityLabel("Ask \(owner(file)) to take it offline")
                }
            }
        }
    }

    /// Its days run. The file is here, on its way, or still to be saved.
    @ViewBuilder
    private func saved(_ file: BookLending.File, until: String) -> some View {
        let row = library.books.first { $0.borrowedFile == file.id }
        if case .arriving(_, let part)? = row.flatMap(places.mark) {
            line(BookMarkLabel.downloading(part)) {
                Button("Stop") { if let ref = row?.sourceKey { places.stop(ref) } }.buttonStyle(.smallPill)
            }
        } else if row?.isAway == false {
            line("Saved on this \(DeviceName.casual) until \(Timestamp.short(until)).") {
                Button("Return it now") { act(file) { await places.lending.giveBack(file.id) } }.buttonStyle(.smallPill)
            }
        } else {
            line("Yours until \(Timestamp.short(until)). It isn't saved here yet.") {
                HStack(spacing: 8) {
                    Button("Return it now") { act(file) { await places.lending.giveBack(file.id) } }.buttonStyle(.smallPill)
                    Button("Save it") { save(file) }.buttonStyle(.smallPill(selected: true))
                }
            }
        }
    }

    private func line<Action: View>(_ words: String, @ViewBuilder action: () -> Action) -> some View {
        let action = action()
        let text = Text(words).font(.footnote).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                text.frame(minWidth: 150, maxWidth: .infinity, alignment: .leading)
                action.fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                text
                action
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: Doing it

    /// The row that keeps your place in it. It goes with the rest of what you read: a book that is
    /// in your library stays as it is there.
    private func row(_ file: BookLending.File) async throws -> LocalBook {
        if shelf.entry(bookId: file.book.id) == nil {
            _ = try await api.shelve(bookId: file.book.id, via: .club)
            await shelf.refresh()
        }
        places.shelfChanged(shelf.entries)
        guard let row = places.borrowed(file, from: owner(file)) else { throw PlaceProblem.disconnected }
        if row.coverFileName == nil, let cover = file.book.summary.coverURL {
            Task { if let data = try? await URLSession.shared.data(from: cover).0 { library.setCover(data, for: row.id) } }
        }
        return row
    }

    private func read(_ file: BookLending.File) {
        busy = file.id
        Task {
            await perform($error) { open(try await row(file)) }
            busy = nil
        }
    }

    private func save(_ file: BookLending.File) {
        act(file) {
            let row = try await row(file)
            if places.lending.offline(file.id) == nil { try await places.lending.takeOffline(file.id) }
            // It goes on when this is closed, and shows how far it is meanwhile.
            Task {
                await perform($error) {
                    do { _ = try await places.ready(row.id) } catch is CancellationError {}
                }
                await reload()
            }
            Haptics.success()
        }
    }

    private func act(_ file: BookLending.File, _ work: @escaping () async throws -> Void) {
        busy = file.id
        Task {
            await perform($error, work)
            await places.lendingChanged()
            await reload()
            busy = nil
        }
    }
}

/// How many copies of a book its owner has, saved a moment after the last tap.
struct CopiesStepper: View {
    let copies: Int
    let save: (Int) -> Void
    @State private var value: Int

    init(copies: Int, save: @escaping (Int) -> Void) {
        self.copies = copies
        self.save = save
        _value = State(initialValue: copies)
    }

    var body: some View {
        NumberStepper(title: "Copies you own", value: $value, range: 1 ... BookLending.maxCopies)
            .font(.subheadline)
            .foregroundStyle(Theme.ink)
            .task(id: value) {
                let wanted = min(max(value, 1), BookLending.maxCopies)
                guard wanted != copies else { return }
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                if value != wanted { value = wanted }
                save(wanted)
            }
            .onChange(of: copies) { value = copies }
    }
}
