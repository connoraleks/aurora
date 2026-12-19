import Supabase
import SwiftUI

/// "Missed a day?": the past week as seven days, read (logged), fixed or missed. A missed day
/// can be marked as read and a fixed one taken back. Fixed days keep the streak going and add
/// nothing else. The same card as the website's Stats page.
struct StreakFixPanel: View {
    let api: AuroraAPI
    let week: StreakFix.Week
    var onChanged: () async -> Void
    @State private var working: String?
    @State private var error: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 2 : 4)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Missed a day?").font(Theme.display(20)).foregroundStyle(Theme.ink)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(week.days) { day in chip(day) }
            }
            Text(StreakFix.note(left: week.left))
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if let error {
                Text(error).font(.subheadline).foregroundStyle(Theme.danger)
            }
        }
        .glassPanel()
    }

    @ViewBuilder private func chip(_ day: StreakFix.Day) -> some View {
        let label = VStack(spacing: 2) {
            Text(StreakFix.short(day.date)).font(.subheadline).foregroundStyle(day.state == .read ? Theme.inkMuted : Theme.ink)
            Text(day.state == .read ? "Read" : day.state == .fixed ? "Fixed · Undo" : "Mark read")
                .font(.caption.weight(.semibold))
                .foregroundStyle(day.state == .read ? Theme.success : day.state == .fixed ? Theme.accent : Theme.inkMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: 56)
        .padding(.horizontal, 4)

        switch day.state {
        case .read:
            label
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surfaceSunken))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(StreakFix.spoken(day))
        case .fixed, .missed:
            let fixed = day.state == .fixed
            Button { toggle(day) } label: { label }
                .buttonStyle(.plain)
                .background(RoundedRectangle(cornerRadius: 12).fill(fixed ? Theme.accent.opacity(0.14) : Color.clear))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(fixed ? Theme.accent : Theme.lineStrong, style: StrokeStyle(lineWidth: 1, dash: fixed ? [] : [4, 3]))
                )
                .opacity(working == day.date ? 0.5 : 1)
                .disabled(working != nil || (!fixed && week.left == 0))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(StreakFix.spoken(day))
                .accessibilityAddTraits(.isButton)
        }
    }

    private func toggle(_ day: StreakFix.Day) {
        working = day.date
        error = nil
        Task {
            do {
                try await api.fixStreakDay(day.date, on: day.state == .missed)
                await onChanged()
            } catch {
                let reason = (error as? PostgrestError).map { "\($0.message) \($0.hint ?? "")" } ?? String(describing: error)
                self.error = StreakFix.errorText(reason)
            }
            working = nil
        }
    }
}
