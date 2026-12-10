import SwiftUI

/// Someone's profile: bio, shared clubs, friend actions, their goal and what they're
/// reading (when their privacy settings allow), plus block and report.
struct PersonView: View {
    let api: AuroraAPI
    let username: String
    @Environment(\.dismiss) private var dismiss
    @State private var page: PersonPage?
    @State private var loaded = false
    @State private var error: String?
    @State private var reporting = false
    @State private var confirmBlock = false

    var body: some View {
        ScrollView {
            if let page {
                content(page)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
            } else if loaded {
                ContentUnavailableView("Profile not found", systemImage: "person.slash", description: Text("They may have changed their username."))
                    .padding(.top, 60)
            } else {
                ProgressView().padding(.top, 80)
            }
        }
        .background(AmbientBackground())
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if let page, !page.isMe {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Report", systemImage: "flag") { reporting = true }
                        Button("Block", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                    } label: {
                        Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink)
                    }
                    .accessibilityLabel("More")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $reporting) {
            if let page { ReportSheet(api: api, subject: .user, subjectId: page.person.id, title: "Report \(page.person.displayName)") }
        }
        .confirmationDialog("Block \(page?.person.displayName ?? "")?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) { block() }
        } message: {
            Text("You won't see each other anywhere in Book Worms, and any friendship ends. They aren't told.")
        }
        .errorAlert($error)
    }

    private func content(_ page: PersonPage) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 16) {
                AvatarImage(url: page.person.avatarUrl, name: page.person.displayName)
                    .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 4) {
                    Text(page.person.displayName).font(Theme.display(30)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.7)
                    Text("@\(page.person.username)").font(.subheadline).foregroundStyle(Theme.inkFaint)
                }
            }
            if let bio = page.person.bio, !bio.isEmpty {
                Text(bio).foregroundStyle(Theme.inkMuted)
            }
            if !page.person.favoriteGenres.isEmpty {
                Text("Loves \(page.person.favoriteGenres.joined(separator: " · "))").font(.footnote).foregroundStyle(Theme.inkFaint)
            }
            if !page.sharedClubs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(page.sharedClubs) { club in
                            NavigationLink(value: ClubRoute.club(club.id)) { Chip(text: club.name) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            if !page.isMe { friendActions(page) }

            if let goal = page.goal {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().stroke(Theme.surfaceSunken, lineWidth: 6)
                        Circle()
                            .trim(from: 0, to: min(1, Double(goal.finished) / Double(max(1, goal.books))))
                            .stroke(Theme.aurora, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(goal.finished)").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                    }
                    .frame(width: 52, height: 52)
                    Text("\(goal.finished) of \(goal.books) books toward \(page.isMe ? "your" : "their") \(String(goal.year)) goal")
                        .foregroundStyle(Theme.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassPanel()
            }

            SectionCard(title: "Reading") {
                if !page.canSeeShelf {
                    Text("\(page.person.displayName)'s reading isn't shared with you.").font(.footnote).foregroundStyle(Theme.inkMuted)
                } else if page.reading.isEmpty {
                    Text("Nothing on the shelf yet.").font(.footnote).foregroundStyle(Theme.inkMuted)
                } else {
                    VStack(spacing: 0) {
                        ForEach(page.reading) { entry in
                            HStack(spacing: 14) {
                                BookCoverView(title: entry.book.title, author: entry.book.authors.first, url: entry.book.coverURL, width: 44)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(entry.book.title).font(Theme.display(17)).foregroundStyle(Theme.ink).lineLimit(2)
                                    Text(entry.book.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                                    if entry.status == "reading" {
                                        HStack(spacing: 8) {
                                            AuroraProgressBar(fraction: entry.progressPercent / 100)
                                            Text("\(Int(entry.progressPercent.rounded()))%").font(.caption.monospacedDigit()).foregroundStyle(Theme.inkMuted)
                                        }
                                    } else if let rating = entry.rating {
                                        Stars(rating: rating, size: 11)
                                    } else {
                                        Text("Finished").font(.caption).foregroundStyle(Theme.inkFaint)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 10)
                            if entry.id != page.reading.last?.id { RowDivider() }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func friendActions(_ page: PersonPage) -> some View {
        HStack(spacing: 10) {
            if let f = page.friendship {
                if f.status == "pending" && f.incoming {
                    Button("Accept request") { act { try await api.acceptFriend(friendshipId: f.id) } }
                        .buttonStyle(.pill)
                }
                Button(f.status == "accepted" ? "Unfriend" : f.incoming ? "Decline" : "Cancel request") {
                    act { try await api.removeFriendship(f.id) }
                }
                .buttonStyle(.pillSecondary)
            } else if page.acceptsFriendRequests {
                Button("Add friend") { act { try await api.addFriend(page.person.id) } }
                    .buttonStyle(.pill)
            }
        }
    }

    private func load() async {
        page = try? await api.person(username: username)
        loaded = true
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }

    private func block() {
        guard let id = page?.person.id else { return }
        Task {
            await perform($error) { try await api.block(id) }
            // Their profile is now hidden from the reader too.
            if error == nil { dismiss() }
        }
    }
}
