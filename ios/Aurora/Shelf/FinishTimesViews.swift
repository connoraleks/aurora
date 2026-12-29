import SwiftUI

/// Finish times (days, compared with friends and clubs on the same book) and reading speed (pages
/// an hour, only ever the reader's own). The same pieces as src/components/finish-times.tsx.

/// The flag beside anything about finishing.
struct FinishFlag: View {
    var body: some View {
        Image(systemName: "flag").font(.body.weight(.medium)).foregroundStyle(Theme.accent).accessibilityHidden(true)
    }
}

/// "Only you", with a lock, beside anything about your speed.
struct OnlyYou: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "lock").font(.caption2.weight(.medium)).accessibilityHidden(true)
            Text("Only you").font(.caption)
        }
        .foregroundStyle(Theme.inkFaint)
        .lineLimit(1)
        .fixedSize()
    }
}

/// Who finished, by days. Ties share a place.
private struct FinishPlaces: View {
    let times: [FinishTime]
    let me: UUID?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let done = times.filter { $0.days != nil }
        VStack(spacing: 0) {
            ForEach(done) { time in
                row(time)
                if time.id != done.last?.id { RowDivider() }
            }
        }
    }

    private func row(_ time: FinishTime) -> some View {
        let you = time.userId == me
        let days = Text(FinishTimes.daysText(time.days ?? 1)).font(Theme.display(17)).monospacedDigit().foregroundStyle(Theme.ink)
        return PersonLink(username: time.username) {
            HStack(spacing: 12) {
                Text("\(time.place ?? 1)")
                    .font(Theme.display(17))
                    .monospacedDigit()
                    .foregroundStyle(time.place == 1 ? Theme.accent : Theme.inkMuted)
                    .frame(minWidth: 18)
                    .accessibilityLabel("Place \(time.place ?? 1)")
                SmallAvatar(url: time.avatarUrl, name: time.displayName, size: 34)
                    .overlay(Circle().strokeBorder(you ? Theme.accent : .clear, lineWidth: 2))
                VStack(alignment: .leading, spacing: 1) {
                    Text(you ? "You" : time.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    if let format = FinishTimes.formatText(time.format) {
                        Text(format).font(.caption).foregroundStyle(Theme.inkMuted)
                    }
                    // Beside the name there's no room for the days at the largest text sizes.
                    if typeSize.isAccessibilitySize { days }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize { days.fixedSize() }
            }
            .padding(.vertical, 10)
            .frame(minHeight: 44)
        }
    }
}

/// Finish times under "With your people": who finished this book in how many days, then who is
/// reading it now. It folds; the page opens it once you've finished, or from the note above.
struct FinishTimesFold: View {
    let times: [FinishTime]
    let me: UUID?
    @Binding var isOpen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                Motion.run { isOpen.toggle() }
            } label: {
                HStack(spacing: 10) {
                    FinishFlag()
                    Text("Finish times").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.inkFaint)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Finish times")
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            if isOpen {
                if times.contains(where: { $0.days != nil }) { FinishPlaces(times: times, me: me) }
                stillReading
                Text(FinishTimes.note).font(.caption).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var stillReading: some View {
        let reading = times.filter { $0.days == nil && $0.userId != me }
        if !reading.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(reading) { time in
                    PersonLink(username: time.username) {
                        HStack(spacing: 10) {
                            SmallAvatar(url: time.avatarUrl, name: time.displayName, size: 28)
                            (Text(Words.firstName(time.displayName)).fontWeight(.semibold) + Text(" " + FinishTimes.readingLine(day: time.day, percent: time.progressPercent)))
                                .font(.subheadline)
                                .foregroundStyle(Theme.ink)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accentSoft))
        }
    }
}

/// While you read: how quickly the others got through it. Opens Finish times.
struct PaceNoteRow: View {
    let text: String
    let who: FinishTime
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                SmallAvatar(url: who.avatarUrl, name: who.displayName, size: 28)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accentSoft))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows finish times")
    }
}

/// A club's finish times, once it has met. Nothing with fewer than two people to compare.
struct ClubFinishTimesCard: View {
    let times: [FinishTime]
    let me: UUID?

    var body: some View {
        if let fastest = FinishTimes.fastestFinish(times, me: me) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    FinishFlag()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fastest.title).font(Theme.display(20)).foregroundStyle(Theme.ink)
                        Text(fastest.detail).font(.subheadline).foregroundStyle(Theme.inkMuted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                FinishPlaces(times: times, me: me)
                Text(FinishTimes.clubNote).font(.caption).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
        }
    }
}

/// "43", or "about 62" with the word small, for an estimate.
private struct SpeedNumber: View {
    let speed: BookSpeed
    var size: CGFloat = 26

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if speed.estimated { Text("about").font(Theme.display(size * 0.6)) }
            Text(Words.formatCount(FinishTimes.pagesAnHour(speed))).font(Theme.display(size)).monospacedDigit()
        }
        .foregroundStyle(Theme.ink)
        .lineLimit(1)
        .fixedSize()
    }
}

/// Pages an hour on a book you finished, by eye and by ear when you did both.
struct BookSpeedLines: View {
    let speeds: [BookSpeed]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let ax = typeSize.isAccessibilitySize
        let layout = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(speeds) { line($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            OnlyYou().padding(.top, ax ? 0 : 8)
        }
    }

    private func line(_ speed: BookSpeed) -> some View {
        let words = speed.listening || speeds.count > 1 ? FinishTimes.speedLabel(listening: speed.listening, speed: speed.speed) : "pages an hour"
        let label = Text(words).font(.subheadline).foregroundStyle(Theme.ink)
        return VStack(alignment: .leading, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    SpeedNumber(speed: speed)
                    label.fixedSize()
                }
                VStack(alignment: .leading, spacing: 0) {
                    SpeedNumber(speed: speed)
                    label.fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(FinishTimes.speedDetail(speed)).font(.caption).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Your speed" on Stats: over all your books, then book by book.
struct YourSpeedCard: View {
    let speeds: [BookSpeed]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let overall = FinishTimes.overall(speeds)
        let top = [overall.reading, overall.listening].compactMap(\.self)
        BookPageCard(title: "Your speed") {
            OnlyYou()
        } content: {
            if top.isEmpty {
                Text(FinishTimes.noSpeedYet).font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            } else {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                layout {
                    ForEach(top) { speed in
                        VStack(alignment: .leading, spacing: 4) {
                            SpeedNumber(speed: speed, size: 34)
                            Text(FinishTimes.speedLabel(listening: speed.listening, speed: speed.speed))
                                .font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
                byBook("By book, reading", speeds.filter { !$0.listening })
                byBook("By book, listening", speeds.filter(\.listening))
            }
        }
    }

    @ViewBuilder private func byBook(_ title: String, _ all: [BookSpeed]) -> some View {
        let rows = Array(all.prefix(FinishTimes.speedBooks))
        // One scale for both lists, so a bar means the same in each.
        let most = max(1, speeds.map(FinishTimes.pagesAnHour).max() ?? 1)
        if !rows.isEmpty {
            RowDivider()
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.inkMuted).accessibilityAddTraits(.isHeader)
                ForEach(rows) { speed in
                    bookRow(speed, most: most)
                    if speed.id != rows.last?.id { RowDivider() }
                }
            }
        }
    }

    private func bookRow(_ speed: BookSpeed, most: Int) -> some View {
        BookPageLink(bookId: speed.bookId) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(speed.title).font(.subheadline.weight(.medium)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text(FinishTimes.speedValue(speed)).font(Theme.display(16)).monospacedDigit().fixedSize()
                }
                .foregroundStyle(Theme.ink)
                AuroraProgressBar(fraction: Double(FinishTimes.pagesAnHour(speed)) / Double(most), height: 6, fill: AnyShapeStyle(Theme.accent))
                    .accessibilityHidden(true)
                Text(FinishTimes.speedDetail(speed)).font(.caption).foregroundStyle(Theme.inkMuted)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 10)
        }
    }
}

/// "Quickest reads" on Stats: your own finished books by pages a day.
struct QuickestReadsCard: View {
    let reads: [QuickRead]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        BookPageCard(title: "Quickest reads") {
            Text(FinishTimes.quickestNote).font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(reads) { read in
                    row(read)
                    if read.id != reads.last?.id { RowDivider() }
                }
            }
        }
    }

    private func row(_ read: QuickRead) -> some View {
        let cover = read.coverUrl.flatMap(URL.init(string:))
        let pace = Text(FinishTimes.pagesADay(pages: read.pages, days: read.days)).font(Theme.display(16)).monospacedDigit().foregroundStyle(Theme.ink)
        return HStack(spacing: 12) {
            // The title beside it says the book and opens the same page, so VoiceOver skips the cover.
            BookPageLink(bookId: read.bookId, fromCover: true) {
                BookCoverView(title: read.title, url: cover, width: 32)
            }
            .bookMenu(bookId: read.bookId, title: read.title, coverURL: cover)
            .accessibilityHidden(true)
            BookPageLink(bookId: read.bookId) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(read.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                        Text(FinishTimes.quickDetail(pages: read.pages, days: read.days)).font(.caption).foregroundStyle(Theme.inkMuted)
                        if typeSize.isAccessibilitySize { pace }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !typeSize.isAccessibilitySize { pace.fixedSize() }
                }
                .frame(minHeight: 44)
            }
        }
        .padding(.vertical, 8)
    }
}
