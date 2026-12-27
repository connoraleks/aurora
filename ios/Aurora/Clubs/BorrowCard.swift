import SwiftUI

/// "Borrow it", on a book of the club's library: each member's copies, with a button to borrow one,
/// read the one you have, or return it. Your own says who has yours, and how many you share.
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
    @State private var error: String?

    private var api: AuroraAPI { model.api }

    var body: some View {
        BookPageCard(title: files.allSatisfy { $0.ownerId == model.me } ? "Shared with the club" : "Borrow it") {
            VStack(alignment: .leading, spacing: 0) {
                DividedRows(files) { file in
                    if file.ownerId == model.me { mine(file) } else { theirs(file) }
                }
                Text(BookLending.note)
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
        }
        .asksFirst("Stop sharing this with the club?", about: $stopping, confirm: "Stop sharing",
                   message: "Anyone who has it loses it the next time they're online.") { file in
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

    // MARK: A clubmate's

    @ViewBuilder
    private func theirs(_ file: BookLending.File) -> some View {
        let owner = model.member(file.ownerId)?.name ?? "A member"
        CopyRow(symbol: symbol(file), title: BookLending.name(file.format), detail: "From \(owner) · \(detail(file))") {
            HStack(spacing: 8) {
                if let loan = file.myLoan {
                    if loan.isOpen {
                        Button("Return") { giveBack(loan.id, file) }
                            .buttonStyle(.smallPill)
                            .accessibilityHint("Takes it off this \(DeviceName.casual)")
                        Button(file.format == .audiobook ? "Listen" : "Read") { read(loan.id) }
                            .buttonStyle(.smallPill(selected: true))
                    }
                } else if file.free > 0 {
                    Button(busy == file.id ? "Borrowing…" : "Borrow") { borrow(file) }
                        .buttonStyle(.smallPill(selected: true))
                        .accessibilityLabel("Borrow the \(BookLending.name(file.format).lowercased()) from \(owner)")
                }
                if model.club?.myRole.isAdmin == true {
                    Menu {
                        Button("Stop sharing it here", systemImage: "minus.circle", role: .destructive) { stopping = file }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .foregroundStyle(Theme.inkMuted)
                    .accessibilityLabel("More for \(owner)'s copy")
                }
            }
            .disabled(busy == file.id)
        }
    }

    private func detail(_ file: BookLending.File) -> String {
        guard let loan = file.myLoan else { return BookLending.copiesText(file) }
        return loan.isOpen ? "yours until \(Timestamp.short(loan.dueAt))" : "on its way back"
    }

    // MARK: Yours

    private func mine(_ file: BookLending.File) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            CopyRow(symbol: symbol(file), title: BookLending.name(file.format), detail: "Yours · \(BookLending.myCopiesText(copies: file.copies, free: file.free, backBy: file.backBy))") {
                Button("Stop sharing") { stopping = file }.buttonStyle(.smallPill).disabled(busy == file.id)
            }
            CopiesStepper(copies: file.copies) { copies in
                act(file) { try await api.setCopies(copies, file: file.id) }
            }
            ForEach(file.loans ?? []) { borrower in
                BorrowerRow(borrower: borrower, isAsking: busy == file.id) {
                    act(file) { try await api.askBack(loan: borrower.id) }
                }
            }
        }
    }

    // MARK: Doing it

    private func borrow(_ file: BookLending.File) {
        act(file) {
            let loan = try await api.borrow(file: file.id, clubId: model.clubId)
            // It goes with the rest of what you read. A book that is in your library stays as it is.
            if shelf.entry(bookId: file.book.id) == nil { _ = try await api.shelve(bookId: file.book.id, via: .club) }
            await shelf.refresh()
            BookPlaces.shared.shelfChanged(shelf.entries)
            await BookPlaces.shared.lendingChanged()
            Haptics.success()
            read(loan)
        }
    }

    private func read(_ loan: UUID) {
        guard let book = library.books.first(where: { $0.loanId == loan }) else {
            // Given back on this device, or not heard of yet.
            Task { await BookPlaces.shared.lendingChanged(); await reload() }
            return
        }
        open(book)
    }

    private func giveBack(_ loan: UUID, _ file: BookLending.File) {
        act(file) {
            if let book = library.books.first(where: { $0.loanId == loan }) {
                BookPlaces.shared.stop(book.sourceKey ?? "")
            }
            await BookPlaces.shared.lending.giveBack(loan)
        }
    }

    private func act(_ file: BookLending.File, _ work: @escaping () async throws -> Void) {
        busy = file.id
        Task {
            await perform($error, work)
            await BookPlaces.shared.lendingChanged()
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
