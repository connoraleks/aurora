import SwiftUI

/// An achievement as a struck metal seal: scalloped rim, inner rings and a symbol, with the
/// light crossing it from the top left.
/// Locked ones are a faint dashed outline. Mirrors src/components/achievement-stamp.tsx.
struct AchievementStamp: View {
    let symbol: String
    let tone: StampTone
    var size: CGFloat = 64

    // Metals are the same in light and dark (src/app/globals.css --stamp-*).
    static let bronze = Color(UIColor.hex(0xC98A5A))
    static let silver = Color(UIColor.hex(0xC9C4BB))
    static let gold = Color(UIColor.hex(0xE8C26A))
    static let ink = Color(UIColor.hex(0x1D1611))
    /// The same gold as a thin frame round a portrait in a club's room (.room-frame on the website).
    static let goldFrame = LinearGradient(stops: [
        .init(color: Color(UIColor.hex(0xF9E5AD)), location: 0), .init(color: gold, location: 0.45), .init(color: Color(UIColor.hex(0xAB7D2C)), location: 1),
    ], startPoint: .topLeading, endPoint: .bottomTrailing)

    /// A bright band crosses the metal, as light does on a coin (--stamp-light, --stamp-dark).
    private static func metal(_ light: UInt32, _ base: Color, _ dark: UInt32) -> AnyShapeStyle {
        let light = Color(UIColor.hex(light)), dark = Color(UIColor.hex(dark))
        return AnyShapeStyle(LinearGradient(stops: [
            .init(color: light, location: 0), .init(color: base, location: 0.4), .init(color: light, location: 0.51),
            .init(color: base, location: 0.62), .init(color: dark, location: 1),
        ], startPoint: UnitPoint(x: 0.05, y: 0), endPoint: UnitPoint(x: 0.95, y: 1)))
    }

    private var fill: AnyShapeStyle {
        switch tone {
        case .bronze: Self.metal(0xEFC3A0, Self.bronze, 0x93592F)
        case .silver: Self.metal(0xF3F2EE, Self.silver, 0x8F8D88)
        case .gold: Self.metal(0xF9E5AD, Self.gold, 0xAB7D2C)
        case .aurora: AnyShapeStyle(LinearGradient(colors: Theme.auroraColors, startPoint: .topLeading, endPoint: .bottomTrailing))
        case .locked: AnyShapeStyle(Theme.lineStrong)
        }
    }

    var body: some View {
        ZStack {
            if tone == .locked {
                Circle()
                    .stroke(Theme.lineStrong, style: StrokeStyle(lineWidth: size * 0.02, dash: [size * 0.04, size * 0.05]))
                    .padding(size * 0.06)
                Image(systemName: symbol)
                    .font(.system(size: size * 0.3, weight: .semibold))
                    .foregroundStyle(Theme.inkFaint)
            } else {
                ScallopedSeal(bumps: 18)
                    .fill(fill)
                    .shadow(color: .black.opacity(0.38), radius: 3, y: 2)
                // The lit lower lip of the ring: it's pressed in, like the symbol.
                Circle()
                    .stroke(.white.opacity(0.45), lineWidth: size * 0.009)
                    .padding(size * 0.16)
                    .offset(y: size * 0.012)
                Circle()
                    .stroke(Self.ink.opacity(0.35), lineWidth: size * 0.015)
                    .padding(size * 0.16)
                Circle()
                    .stroke(Self.ink.opacity(0.2), style: StrokeStyle(lineWidth: size * 0.008, dash: [size * 0.02, size * 0.025]))
                    .padding(size * 0.2)
                Image(systemName: symbol)
                    .font(.system(size: size * 0.3, weight: .semibold))
                    .foregroundStyle(Self.ink.opacity(0.78))
                    .shadow(color: .white.opacity(0.5), radius: 0, y: size * 0.012)
                // The shine keeps to the seal, so none shows between the scallops.
                ScallopedSeal(bumps: 18)
                    .fill(RadialGradient(colors: [.white.opacity(0.45), .white.opacity(0)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: size * 0.6))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A circle with a scalloped (bumpy) rim, like a wax or embossed seal.
struct ScallopedSeal: Shape {
    let bumps: Int

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let unit = min(rect.width, rect.height) / 100
        var path = Path()
        path.addEllipse(in: CGRect(x: c.x - 43 * unit, y: c.y - 43 * unit, width: 86 * unit, height: 86 * unit))
        for i in 0 ..< bumps {
            let a = Double(i) / Double(bumps) * .pi * 2
            let p = CGPoint(x: c.x + cos(a) * 43 * unit, y: c.y + sin(a) * 43 * unit)
            path.addEllipse(in: CGRect(x: p.x - 7 * unit, y: p.y - 7 * unit, width: 14 * unit, height: 14 * unit))
        }
        return path
    }
}

/// The trophy case on a profile: three up front (pinned, then newest), then every
/// achievement with progress toward its next level. Mirrors src/components/trophy-case.tsx.
struct TrophyCaseView: View {
    let api: AuroraAPI
    let entries: [AchievementBoardEntry]
    let isMe: Bool
    let firstName: String
    var onChange: () async -> Void = {}

    @State private var showAll = false
    @State private var selected: AchievementBoardEntry?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var listed: [AchievementBoardEntry] { AchievementBoardEntry.shown(entries, isMe: isMe) }

    var body: some View {
        let front = AchievementBoardEntry.showcase(entries)
        VStack(alignment: .leading, spacing: 16) {
            SectionHeaderRow {
                // One long word: at the largest sizes it shrinks to fit instead of breaking
                // as "Achieveme / nts".
                Text("Achievements").pageHeading(22).foregroundStyle(Theme.ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
            } trailing: {
                Text("\(entries.filter(\.earned).count) earned").font(.footnote).foregroundStyle(Theme.inkFaint)
            }
            if front.isEmpty {
                Text(isMe ? "Log some reading to earn your first stamp." : "\(firstName) hasn't earned any yet.")
                    .font(.subheadline).foregroundStyle(Theme.inkMuted)
            } else {
                // Three across at normal sizes. At accessibility sizes the names would be cut
                // to a few letters, so each stamp gets its own line with the name beside it.
                let ax = typeSize.isAccessibilitySize
                let shelf = ax
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                let stamp = ax
                    ? AnyLayout(HStackLayout(alignment: .center, spacing: 12))
                    : AnyLayout(VStackLayout(spacing: 6))
                shelf {
                    ForEach(front) { entry in
                        Button { selected = entry } label: {
                            stamp {
                                AchievementStamp(symbol: entry.copy.symbol, tone: entry.tone, size: ax ? 56 : 72)
                                VStack(alignment: ax ? .leading : .center, spacing: 6) {
                                    Text(entry.copy.name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                                        .multilineTextAlignment(ax ? .leading : .center).lineLimit(ax ? 4 : 2)
                                    if entry.levelCount > 1 {
                                        Text("Level \(entry.level) of \(entry.levelCount)").font(.caption2).foregroundStyle(Theme.inkFaint)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: ax ? .leading : .center)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(entry.copy.name), \(entry.earnedText ?? "")")
                    }
                }
            }
            if listed.count > front.count {
                Button(showAll ? "Hide" : (isMe ? "See all achievements" : "See all")) {
                    Motion.run { showAll.toggle() }
                }
                .buttonStyle(.smallPill)
                if showAll { AchievementList(entries: listed, isMe: isMe) { selected = $0 } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .achievementDetails($selected, api: api, entries: entries, isMe: isMe, onChange: onChange)
    }
}

/// Achievements by kind, each a row that opens its details: the whole trophy case, on a profile
/// and on the trophies page.
struct AchievementList: View {
    let entries: [AchievementBoardEntry]
    let isMe: Bool
    let onSelect: (AchievementBoardEntry) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ForEach(AchievementCategory.allCases, id: \.self) { category in
            let items = entries.filter { $0.category == category }
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Overline(category.title)
                    ForEach(items) { entry in row(entry) }
                }
            }
        }
    }

    private func row(_ entry: AchievementBoardEntry) -> some View {
        Button { onSelect(entry) } label: {
            HStack(spacing: 12) {
                AchievementStamp(symbol: entry.copy.symbol, tone: entry.tone, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text(entry.copy.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        if entry.levelCount > 1, entry.level > 0 {
                            Text("· Level \(entry.level)").font(.subheadline).foregroundStyle(Theme.inkFaint)
                        }
                    }
                    if isMe, let next = entry.next {
                        Text(next.goal).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(typeSize.isAccessibilitySize ? 4 : 1)
                        ProgressView(value: next.fraction).tint(PageAccentStyle())
                    } else {
                        Text(entry.earnedText ?? entry.next?.goal ?? "").font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(typeSize.isAccessibilitySize ? 4 : 1)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// The sheet with one achievement's details, over a list of them.
    func achievementDetails(_ selected: Binding<AchievementBoardEntry?>, api: AuroraAPI, entries: [AchievementBoardEntry], isMe: Bool, onChange: @escaping () async -> Void) -> some View {
        sheet(item: selected) { entry in
            AchievementDetailSheet(api: api, entry: entry, isMe: isMe, pinnedKeys: entries.pinnedKeys, onChange: onChange)
                // Grows when the text is large or the screen is short (the folded Duo).
                .presentationDetents([.medium, .large])
        }
    }
}

struct AchievementDetailSheet: View {
    let api: AuroraAPI
    let entry: AchievementBoardEntry
    let isMe: Bool
    let pinnedKeys: [String]
    var onChange: () async -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // A top bar with Done, like the app's other sheets: swiping down was the only way out.
        NavigationStack {
            VStack(spacing: 0) {
                AchievementDetails(api: api, entry: entry, isMe: isMe, pinnedKeys: pinnedKeys) {
                    await onChange()
                    dismiss()
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .ambientBackground()
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
        }
        .sheetClose("Done")
    }
}

/// One achievement set big: its stamp, what it took and when, what the next level takes, and on
/// your own its pin and keepsake. The sheet shows it, and the trophies page at its top.
struct AchievementDetails: View {
    let api: AuroraAPI
    let entry: AchievementBoardEntry
    let isMe: Bool
    let pinnedKeys: [String]
    var stampSize: CGFloat = 120
    /// After it was pinned or unpinned.
    var onPinned: () async -> Void
    @State private var saving = false
    @State private var error: String?
    /// Your own: the keepsakes on your shelf now (nil until loaded), for this stamp's keepsake.
    @State private var keepsakesOut: [Keepsake]?

    /// The keepsake this stamp comes with, if any.
    private var keepsake: Keepsake? { Keepsake.comingWith(stamp: entry.key) }

    var body: some View {
        VStack(spacing: 14) {
            AchievementStamp(symbol: entry.copy.symbol, tone: entry.tone, size: stampSize)
                .padding(.top, 4)
            Text(entry.copy.name).font(Theme.display(26)).foregroundStyle(Theme.ink)
            if let text = entry.earnedText {
                Text(text).font(.subheadline).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            }
            if let date = entry.earnedDate {
                Text("Earned \(date.formatted(date: .long, time: .omitted))").font(.caption).foregroundStyle(Theme.inkFaint).multilineTextAlignment(.center)
            }
            if let next = entry.next {
                VStack(spacing: 6) {
                    Text((entry.earned ? "Next: " : "") + next.goal).font(.subheadline).foregroundStyle(Theme.inkMuted)
                    ProgressView(value: next.fraction).tint(PageAccentStyle())
                    Text("\(Words.formatCount(Int(next.value))) of \(Words.formatCount(next.target))")
                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.inkFaint)
                }
                .padding(.horizontal, 32)
            }
            if let keepsake { keepsakeRow(keepsake) }
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
            if isMe, entry.earned {
                Button(entry.pinned ? "Unpin" : "Pin to front") { togglePin() }
                    .buttonStyle(.pillSecondary)
                    .disabled(saving)
            }
        }
        .frame(maxWidth: .infinity)
        .task {
            guard isMe, entry.earned, keepsake != nil else { return }
            keepsakesOut = try? await api.myShelfLookSettings(userId: try await api.currentUserId()).look.keepsakes
        }
    }

    /// Stamps that come with a keepsake say so, and on your own profile set it out from here.
    private func keepsakeRow(_ keepsake: Keepsake) -> some View {
        let out = keepsakesOut?.contains(keepsake) == true
        return HStack(spacing: 12) {
            KeepsakeView(keepsake: keepsake, decorative: true).frame(width: 30, height: 45)
            VStack(alignment: .leading, spacing: 2) {
                Text("Comes with a keepsake: the \(keepsake.name.lowercased())").font(.subheadline).foregroundStyle(Theme.ink)
                Text(!isMe ? "It can stand among the books on a bookcase."
                     : !entry.earned ? "Earn this stamp to set it out among your books."
                     : out ? "It's on your shelf. Tap it there to move it."
                     : "Set it out among the books on your shelf.")
                    .font(.caption).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if isMe, entry.earned, keepsakesOut != nil {
                Button(out ? "Put away" : "Set it out") { setKeepsake(keepsake, on: !out) }
                    .buttonStyle(.smallPill)
                    .disabled(saving)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
        .padding(.horizontal, 24)
    }

    private func setKeepsake(_ keepsake: Keepsake, on: Bool) {
        saving = true
        Task {
            do {
                try await api.setKeepsake(keepsake, on: on)
                var out = keepsakesOut ?? []
                out.removeAll { $0 == keepsake }
                if on { out.append(keepsake) }
                keepsakesOut = out
                // Your Library and your page show it (or stop showing it) right away.
                if let look = try? await api.myShelfLook() { UserDefaults.standard.set(look.stored, forKey: ShelfLook.storageKey) }
                NotificationCenter.default.post(name: .auroraProfileChanged, object: nil)
            } catch SocialError.message(let text) {
                self.error = text
            } catch {
                self.error = "Couldn't change your keepsakes. Try again."
            }
            saving = false
        }
    }

    private func togglePin() {
        var keys = pinnedKeys.filter { $0 != entry.key }
        if !entry.pinned {
            guard keys.count < 3 else { error = "You can pin three. Unpin one first."; return }
            keys.append(entry.key)
        }
        saving = true
        Task {
            do {
                try await api.setPinnedAchievements(keys)
                await onPinned()
            } catch {
                self.error = "Couldn't pin that. Try again."
            }
            saving = false
        }
    }
}

/// Stamps each new achievement on screen as `AchievementCenter` finds it. Everything earned
/// before achievements existed shows as one summary.
struct AchievementUnlockOverlay<Trigger: Equatable>: ViewModifier {
    let api: AuroraAPI
    /// Checks again when this changes (the shelf reloaded after logging progress).
    let trigger: Trigger
    /// Unread notifications: a cheer or a reply that arrives may have earned one too.
    /// Nil until the counts have arrived.
    let unread: Int?
    private var center = AchievementCenter.shared
    private var finish = FinishMoment.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(api: AuroraAPI, trigger: Trigger, unread: Int?) {
        self.api = api
        self.trigger = trigger
        self.unread = unread
    }

    private var queue: [AchievementUnlock] { center.queue }
    private var summary: [AchievementUnlock] { center.summary }
    /// The Finished stamp plays first; the card waits its turn instead of covering it.
    private var showsCard: Bool { center.hasCard && !finish.isPlaying }

    func body(content: Content) -> some View {
        content
            .overlay {
                // The stack holds the animations, so they never touch the page underneath.
                ZStack {
                    if showsCard {
                        ZStack {
                            // Tapping beside the card closes it, the same as its button (and as the website).
                            Rectangle().fill(.ultraThinMaterial)
                                .overlay(AppThemeStore.shared.barTint?.opacity(0.6))
                                .onCard()
                                .ignoresSafeArea()
                                .contentShape(Rectangle())
                                .onTapGesture { center.dismiss() }
                                .accessibilityHidden(true)
                            card.padding(28)
                        }
                        .transition(.opacity)
                    }
                }
                .animation(.default, value: showsCard)
                .animation(.default, value: queue.first?.id)
            }
            .onAppear { center.attach(.init(api: api)) }
            .onDisappear { center.reset() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { center.cameBack() }
            }
            .onChange(of: trigger) { _, _ in center.somethingSaved() }
            .onChange(of: unread) { old, new in
                if Freshness.countRose(from: old, to: new) { center.somethingSaved() }
            }
    }

    @ViewBuilder
    private var card: some View {
        VStack(spacing: 14) {
            if !summary.isEmpty {
                HStack(spacing: -16) {
                    ForEach(summary.prefix(3)) { u in
                        AchievementStamp(symbol: Achievements.copy(for: u.key).symbol, tone: tone(u), size: 76)
                    }
                }
                .scaleEffect(appeared || reduceMotion ? 1 : 1.5)
                .opacity(appeared ? 1 : 0)
                let earned = Set(summary.map(\.key)).count
                Text("You've earned \(earned) \(earned == 1 ? "achievement" : "achievements")")
                    .font(Theme.display(24)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                Text("Book Worms now has achievements, and your reading so far already counts. Find them on your profile.")
                    .font(.subheadline).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
            } else if let u = queue.first {
                let info = center.catalog[u.key]
                let levelCount = info?.thresholds.count ?? 1
                let yearly = info?.yearly ?? false
                AchievementStamp(symbol: Achievements.copy(for: u.key).symbol, tone: tone(u), size: 128)
                    .scaleEffect(appeared || reduceMotion ? 1 : 1.6)
                    .rotationEffect(.degrees(appeared || reduceMotion ? 0 : -14))
                    .opacity(appeared ? 1 : 0)
                Text("ACHIEVEMENT UNLOCKED").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                Text(Achievements.unlockTitle(key: u.key, level: u.level, levelCount: levelCount, yearly: yearly))
                    .font(Theme.display(26)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                Text(Achievements.copy(for: u.key).goal(yearly ? 1 : (info?.thresholds[safe: u.level - 1] ?? 1)))
                    .font(.subheadline).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
            }
            Button(summary.isEmpty && queue.count > 1 ? "Next" : "Nice") { center.dismiss() }
                .buttonStyle(.pill)
                .padding(.top, 4)
        }
        .padding(.vertical, 28)
        .padding(.horizontal, 24)
        .frame(maxWidth: 380)
        .glassPanel(padding: 0)
        // It floats over a blurred page, so on a themed one it needs a fill of its own.
        .background(AppThemeStore.shared.wash?.raised ?? .clear, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onCard()
        .sensoryFeedback(.success, trigger: queue.first?.id ?? (summary.isEmpty ? "" : "summary"))
        .onAppear { stampIn() }
        .onChange(of: queue.first?.id) { _, _ in stampIn() }
    }

    private func tone(_ u: AchievementUnlock) -> StampTone {
        let info = center.catalog[u.key]
        if info?.yearly == true { return .gold }
        return Achievements.tone(level: u.level, of: info?.thresholds.count ?? 1)
    }

    private func stampIn() {
        appeared = false
        // With Reduce Motion the stamp fades in where it lands: no drop, spin or bounce.
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.6)) { appeared = true }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

extension View {
    func achievementUnlocks<T: Equatable>(api: AuroraAPI, trigger: T, unread: Int?) -> some View {
        modifier(AchievementUnlockOverlay(api: api, trigger: trigger, unread: unread))
    }
}

/// "Ana earned Doorstopper" in the friends timeline, with cheers underneath. The stamp and the
/// title open the trophy on their trophies page, the name their profile, as on the website.
struct AchievementActivityRow<Below: View>: View {
    let item: AchievementFeedItem
    @ViewBuilder var below: () -> Below

    @Environment(\.dynamicTypeSize) private var typeSize
    private var trophy: TrophiesRoute {
        TrophiesRoute(reader: .init(id: item.user.id, firstName: Words.firstName(item.user.displayName)), opensOn: item.key)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NavigationLink(value: trophy) {
                AchievementStamp(symbol: Achievements.copy(for: item.key).symbol, tone: item.tone, size: 34)
                    .padding(5).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(-5)
            // The same link as the words beside it.
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                FeedLine(user: item.user, opens: trophy, hint: "Opens the trophy",
                         words: Text("earned ").foregroundColor(Theme.inkMuted)
                             + Text(item.title).fontWeight(.semibold).foregroundColor(Theme.ink))
                if typeSize.isAccessibilitySize {
                    Text(Timestamp.short(item.earnedAt)).font(.caption).foregroundStyle(Theme.inkFaint)
                }
                below()
            }
            // At accessibility sizes the time goes under the words instead of taking a column.
            if !typeSize.isAccessibilitySize {
                Text(Timestamp.short(item.earnedAt)).font(.caption).foregroundStyle(Theme.inkFaint)
            }
        }
        .padding(.vertical, 12)
    }
}

/// Home's nudge: the achievement closest to its next level, once you're halfway there. A row
/// at the foot of the This week card (as on the website), not a card of its own.
struct AlmostThereCard: View {
    let entry: AchievementBoardEntry
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let next = entry.next {
            // At accessibility sizes the stamp sits above the words instead of beside them.
            AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))) {
                AchievementStamp(symbol: entry.copy.symbol, tone: .locked, size: 40)
                VStack(alignment: .leading, spacing: 6) {
                    (Text("Almost there: ").fontWeight(.semibold) + Text(entry.copy.name + (entry.levelCount > 1 && entry.level > 0 ? ", Level \(entry.level + 1)" : "")))
                        .font(.subheadline).foregroundStyle(Theme.ink)
                    Text("\(next.goal) · \(Words.formatCount(Int(next.value))) of \(Words.formatCount(next.target))")
                        .font(.caption).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    ProgressView(value: next.fraction).tint(PageAccentStyle())
                        .accessibilityLabel("\(entry.copy.name) progress")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
    }

    /// The entry closest to its next level, at least halfway; hidden ones never nudge.
    static func pick(_ entries: [AchievementBoardEntry]) -> AchievementBoardEntry? {
        entries
            .filter { $0.category != .hidden }
            .compactMap { e -> (AchievementBoardEntry, Double)? in
                guard let next = e.next, next.fraction >= 0.5, next.fraction < 1 else { return nil }
                return (e, next.fraction)
            }
            .max { $0.1 < $1.1 }?.0
    }
}
