import SwiftUI

/// Book awards: every award with its newest winner, each leading to its own page. The website's
/// /shelf/discover/awards.
struct AwardsView: View {
    let api: AuroraAPI
    @State private var awards: [AwardSummary]?
    @State private var failed = false

    private var groups: [(name: String, awards: [AwardSummary])] {
        var names: [String] = []
        for a in awards ?? [] where !names.contains(a.group) { names.append(a.group) }
        return names.map { name in (name, (awards ?? []).filter { $0.group == name }) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Winners and nominees, year by year. Find one you haven't read.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                if awards != nil {
                    ForEach(groups, id: \.name) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.name).font(Theme.display(22)).foregroundStyle(Theme.ink)
                                .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], spacing: 12) {
                                ForEach(group.awards) { award in
                                    NavigationLink(value: AwardRoute(slug: award.slug, name: award.name)) { AwardCard(award: award) }
                                        .buttonStyle(.plain)
                                }
                            }
                        }
                        .boxed()
                    }
                } else if failed {
                    EmptyNote("Couldn't load the awards", detail: "Pull down to try again.").glassPanel()
                } else {
                    ProgressView("Finding winners…").frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("Book awards")
        .navigationBarTitleDisplayMode(.inline)
        .usageScreen("Awards")
        // Again each time the page comes back, so a book just finished counts.
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            awards = try await api.awards()
            failed = false
        } catch {
            failed = awards == nil
        }
    }
}

private struct AwardCard: View {
    let award: AwardSummary

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if let book = award.latest?.item.candidate {
                BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init), width: 60)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(award.name).font(Theme.display(18)).foregroundStyle(Theme.ink)
                Text(award.about).font(.footnote).foregroundStyle(Theme.inkMuted)
                if let latest = award.latest {
                    (Text(String(latest.year)).foregroundStyle(Theme.accent).fontWeight(.semibold) + Text(" \(latest.item.candidate.title)").foregroundStyle(Theme.ink))
                        .font(.subheadline)
                }
                if award.read > 0 {
                    Text(Awards.readLine(award.read, of: award.total)).font(.caption).foregroundStyle(Theme.inkFaint)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .glassPanel(cornerRadius: 20, padding: 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// One award: what it is, which prize and decade, how many winners you've read, then the books,
/// in Discover's own rows. The website's /shelf/discover/awards/<award>.
struct AwardView: View {
    let api: AuroraAPI
    let route: AwardRoute
    @State private var query: AwardQuery
    @State private var page: AwardPage?

    init(api: AuroraAPI, route: AwardRoute) {
        self.api = api
        self.route = route
        _query = State(initialValue: AwardQuery(slug: route.slug, category: route.category, decade: route.decade))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let page { header(page) }
                // A new choice starts the books afresh; the header above stays.
                DiscoverSection(api: api, award: query, onAwardPage: { page = $0 }).id(query)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle(page?.name ?? route.name)
        .navigationBarTitleDisplayMode(.inline)
        .usageScreen("Awards")
    }

    private func header(_ page: AwardPage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(page.about).font(.subheadline).foregroundStyle(Theme.inkMuted)
                if let site = URL(string: page.site) {
                    Link("Official site", destination: site)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 32)
                }
            }
            Picker("Show", selection: $query.view) {
                ForEach(AwardQuery.Show.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 480)
            if page.categories.count > 1 || (query.view == .years && page.decades.count > 1) {
                FlowLayout(spacing: 8) {
                    if page.categories.count > 1 {
                        pick("Prize", now: page.categories.first { $0.slug == page.category }?.name ?? "", selection: Binding {
                            page.category
                        } set: {
                            // Its newest decade: another prize may not go as far back.
                            query = AwardQuery(slug: query.slug, category: $0, view: query.view)
                        }) {
                            ForEach(page.categories) { Text($0.name).tag($0.slug) }
                        }
                    }
                    if query.view == .years, page.decades.count > 1 {
                        pick("Decade", now: "\(String(page.decade))s", selection: Binding { page.decade } set: { query.decade = $0 }) {
                            ForEach(page.decades, id: \.self) { Text("\(String($0))s").tag($0) }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(Awards.readLine(page.read, of: page.total)).font(.footnote).foregroundStyle(Theme.inkMuted)
                AuroraProgressBar(fraction: Double(page.read) / Double(max(1, page.total)))
                    .frame(maxWidth: 360)
                    .accessibilityHidden(true)
            }
        }
    }

    /// A pill with what's chosen, opening the other choices.
    private func pick<Value: Hashable>(_ what: String, now: String, selection: Binding<Value>, @ViewBuilder choices: () -> some View) -> some View {
        Menu {
            Picker(what, selection: selection, content: choices).pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Text(now)
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
            }
        }
        .buttonStyle(.smallPill)
        .accessibilityLabel("\(what): \(now)")
    }
}

/// What a book won and was up for, in "About this book", each leading to that year's list.
struct BookAwardLines: View {
    let awards: [BookDetails.Award]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(awards) { award in
                NavigationLink(value: AwardRoute(slug: award.award, name: award.name, category: award.category, decade: award.year / 10 * 10)) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: award.won ? "star.fill" : "star")
                            .font(.caption)
                            .foregroundStyle(award.won ? Theme.accent : Theme.inkFaint)
                            .accessibilityHidden(true)
                        Text(award.text).font(.subheadline).foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.inkFaint)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
