import SwiftUI

/// One of the three daily rings, computed by the server (src/domain/rings.ts).
struct DailyRing: Codable, Identifiable, Equatable {
    let key: String
    let label: String
    let value: Int
    let target: Int
    let fraction: Double
    let closed: Bool
    let caption: String
    /// The Today ring's unit: "minutes" when it counts time read (older servers send none: pages).
    var unit: String? = nil
    var id: String { key }

    var color: Color {
        switch key {
        case "today": return Theme.accent
        case "week": return Color(red: 0.36, green: 0.69, blue: 0.45)
        // Streak: amber on Paper, coral on Night, where amber is already Today's accent
        // (the website's --ring-streak).
        default: return Theme.dynamic(light: .hex(0xB9781F), dark: .hex(0xF28B7D))  // --ring-streak
        }
    }
}

extension AuroraAPI {
    /// The daily target the Today ring fills toward, in pages.
    func setDailyGoal(pages: Int) async throws {
        let userId = try await currentUserId()
        struct Row: Encodable { let user_id: UUID; let daily_goal_pages: Int }
        try await client
            .from("user_settings")
            .upsert(Row(user_id: userId, daily_goal_pages: min(500, max(1, pages))), onConflict: "user_id")
            .execute()
    }

    /// What the Today ring counts (pages or minutes) and the minutes a day it fills toward.
    func setDailyGoal(unit: DailyGoalUnit, minutes: Int) async throws {
        let userId = try await currentUserId()
        struct Row: Encodable { let user_id: UUID; let daily_goal_unit: String; let daily_goal_minutes: Int }
        let value = min(DailyGoalUnit.minutesRange.upperBound, max(DailyGoalUnit.minutesRange.lowerBound, minutes))
        try await client
            .from("user_settings")
            .upsert(Row(user_id: userId, daily_goal_unit: unit.rawValue, daily_goal_minutes: value), onConflict: "user_id")
            .execute()
    }
}

/// What the Today ring counts. Mirrors src/domain/rings.ts.
enum DailyGoalUnit: String, CaseIterable, Identifiable {
    case pages, minutes
    var id: String { rawValue }
    static let defaultMinutes = 30
    static let minutesRange = 1...1440

    init(_ raw: String?) { self = raw == "minutes" ? .minutes : .pages }
}

/// Concentric rings, outermost first.
struct RingStackView: View {
    let rings: [DailyRing]
    var size: CGFloat = 112
    var lineWidth: CGFloat?

    var body: some View {
        let width = lineWidth ?? max(6, (size / 9).rounded())
        let gap = max(2, (width / 4).rounded())
        ZStack {
            ForEach(Array(rings.enumerated()), id: \.element.id) { index, ring in
                let inset = CGFloat(index) * (width + gap) + width / 2
                if size / 2 - inset > width / 2 {
                    Circle()
                        .stroke(ring.color.opacity(0.18), lineWidth: width)
                        .padding(inset)
                    Circle()
                        .trim(from: 0, to: max(0, min(1, ring.fraction)))
                        .stroke(ring.color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(inset)
                        .fills(ring.fraction)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(rings.map { "\($0.label): \($0.caption)" }.joined(separator: ". "))
    }
}

/// The rings with a legend, and a way to change the daily goal.
struct DailyRingsPanel: View {
    let api: AuroraAPI
    let rings: [DailyRing]
    let dailyGoal: Int
    /// What the Today ring counts, and its minutes a day; nil from a server that can't count time.
    var dailyGoalUnit: String? = nil
    var dailyGoalMinutes: Int? = nil
    /// Reading days a week that close the week ring; nil from a server that can't change it.
    var weekDaysGoal: Int? = nil
    let onChange: () async -> Void
    @State private var editing = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout())) {
                Text("Daily rings").font(Theme.display(20)).foregroundStyle(Theme.ink)
                if !typeSize.isAccessibilitySize { Spacer() }
                Button(weekDaysGoal == nil ? "Daily goal" : "Ring goals") { editing = true }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            // At the largest text sizes the legend goes under the rings, so its words have the full width.
            AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 18))) {
                RingStackView(rings: rings, size: 104)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(rings) { ring in
                        AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Circle().fill(ring.color).frame(width: 9, height: 9)
                                Text(ring.label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            }
                            Text(ring.caption + (ring.closed ? " ✓" : ""))
                                .font(.subheadline).foregroundStyle(Theme.inkMuted)
                        }
                    }
                }
            }
        }
        .glassPanel()
        .sheet(isPresented: $editing) {
            RingGoalsSheet(api: api, dailyGoal: dailyGoal, unit: dailyGoalUnit, minutes: dailyGoalMinutes, weekDaysGoal: weekDaysGoal, onChange: onChange)
        }
    }
}

/// The sheet behind "Ring goals": pages or minutes a day, and reading days a week. A view of its
/// own so its steppers start from the goals as they are now each time it opens (state set by the
/// button that opened it used to reach the sheet one redraw late, so it showed the default).
private struct RingGoalsSheet: View {
    let api: AuroraAPI
    let weekDaysGoal: Int?
    /// Nil from a server that can't count time: pages only.
    let originalUnit: DailyGoalUnit?
    let originalMinutes: Int
    let onChange: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Int
    @State private var unit: DailyGoalUnit
    @State private var minutesDraft: Int
    @State private var weekDraft: Int
    @State private var isSaving = false
    @State private var saveFailed = false

    init(api: AuroraAPI, dailyGoal: Int, unit: String?, minutes: Int?, weekDaysGoal: Int?, onChange: @escaping () async -> Void) {
        self.api = api
        self.weekDaysGoal = weekDaysGoal
        self.onChange = onChange
        originalUnit = unit.map { DailyGoalUnit($0) }
        originalMinutes = minutes ?? DailyGoalUnit.defaultMinutes
        _draft = State(initialValue: dailyGoal)
        _unit = State(initialValue: DailyGoalUnit(unit))
        _minutesDraft = State(initialValue: minutes ?? DailyGoalUnit.defaultMinutes)
        _weekDraft = State(initialValue: weekDaysGoal ?? WeekDaysGoal.standard)
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if originalUnit != nil {
                        Picker("Today ring counts", selection: $unit) {
                            Text("Pages").tag(DailyGoalUnit.pages)
                            Text("Minutes").tag(DailyGoalUnit.minutes)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityLabel("Today ring counts")
                    }
                    if unit == .minutes {
                        Stepper(value: $minutesDraft, in: DailyGoalUnit.minutesRange, step: 5) {
                            Text("\(minutesDraft) minutes a day")
                        }
                        Text("Counts the time you log with the reading timer or by hand, and audiobook listening.").font(.footnote).foregroundStyle(Theme.secondaryText)
                    } else {
                        Stepper(value: $draft, in: 1...500, step: 5) {
                            Text("\(draft) pages a day")
                        }
                        Text("Listening counts as the pages you heard: half of a 400-page audiobook is 200 pages.").font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                    if weekDaysGoal != nil {
                        Stepper(value: $weekDraft, in: WeekDaysGoal.range) {
                            Text("\(weekDraft) reading \(weekDraft == 1 ? "day" : "days") a week")
                        }
                        Text("The week ring closes when you read on that many days.").font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                    if saveFailed {
                        Text("Couldn't save that. Check your connection and try again.").font(.footnote).foregroundStyle(Theme.danger)
                    }
                }
                .themedRows()
            }
            .themedForm()
            .navigationTitle(weekDaysGoal == nil ? "Daily goal" : "Ring goals")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        isSaving = true
                        saveFailed = false
                        Task {
                            do {
                                if unit == .pages { try await api.setDailyGoal(pages: draft) }
                                if let originalUnit, originalUnit != unit || (unit == .minutes && minutesDraft != originalMinutes) {
                                    try await api.setDailyGoal(unit: unit, minutes: minutesDraft)
                                }
                                if let weekDaysGoal, weekDraft != weekDaysGoal { try await api.setWeekDaysGoal(weekDraft) }
                                dismiss()
                                await onChange()
                            } catch {
                                // Stay open, so the goal isn't lost without a word.
                                saveFailed = true
                                isSaving = false
                            }
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
        .sheetClose("Cancel")
        .presentationDetents([.height((weekDaysGoal == nil ? 240 : 360) + (originalUnit == nil ? 0 : 56) + (saveFailed ? 44 : 0))])
    }
}
