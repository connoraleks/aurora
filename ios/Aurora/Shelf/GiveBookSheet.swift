import SwiftUI

/// "Give to Priya": the stores that can send a friend a book from their want-to-read list,
/// opened from the menu on their bookcase. The same choices as the website's page
/// (src/app/(app)/books/[bookId]/give/[username]/page.tsx). Nobody is told it was opened.
struct GiveBookSheet: View {
    /// The book as their bookcase shows it, and who it's for.
    struct Gift: Hashable {
        let bookId: UUID
        let title: String
        let author: String?
        let coverURL: URL?
        let friend: GiftFriend
    }

    let api: AuroraAPI
    let gift: Gift

    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var ways: BookGift?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if let ways {
                        card(ways)
                    } else if failed {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Couldn't load the stores. Check your connection and try again.")
                                .font(.subheadline).foregroundStyle(Theme.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                            Button("Try again") { Task { await load() } }.buttonStyle(.smallPill)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassPanel()
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(20)
            }
            .ambientBackground()
            .scrollContentBackground(.hidden)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .task { await load() }
        }
        .sheetClose()
        .presentationDetents([.large])
        .usageScreen("Give a book")
    }

    private var header: some View {
        // At accessibility sizes the title runs long, so the cover stays beside its first line.
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 16) {
            BookCoverView(title: gift.title, author: gift.author, url: gift.coverURL, width: 64)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Give to \(gift.friend.firstName)".uppercased())
                    .font(.caption.weight(.semibold)).tracking(2)
                    .foregroundStyle(Theme.inkFaint)
                    .accessibilityLabel("Give to \(gift.friend.firstName)")
                Text(gift.title)
                    .font(Theme.display(24)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text([gift.author, "\(gift.friend.firstName) wants to read this"].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func card(_ ways: BookGift) -> some View {
        BookPageCard(title: "Pick how to give it") {
            VStack(spacing: 0) {
                ForEach(Array(ways.choices.enumerated()), id: \.element.id) { index, choice in
                    if index > 0 { RowDivider() }
                    row(choice)
                }
            }
            RowDivider()
            Text(ways.footnote)
                .font(.caption)
                .foregroundStyle(Theme.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ choice: BookGift.Choice) -> some View {
        Button {
            if let url = choice.destination {
                UsageStats.storeOpened(choice.id)
                openURL(url)
            }
        } label: {
            StoreRowLabel(monogram: choice.monogram,
                          name: Text(choice.kind) + Text((typeSize.isAccessibilitySize ? "\n" : " · ") + choice.store).fontWeight(.regular).foregroundStyle(Theme.inkMuted),
                          detail: choice.detail) {}
        }
        .buttonStyle(.plain)
        .disabled(choice.destination == nil)
        .accessibilityLabel("\(choice.kind), \(choice.store). \(choice.detail).")
        .accessibilityHint("Opens in your browser")
        .accessibilityAddTraits(.isLink)
    }

    private func load() async {
        failed = false
        do {
            ways = try await api.bookGift(bookId: gift.bookId, to: gift.friend.username)
        } catch is CancellationError {
        } catch {
            failed = true
        }
    }
}
