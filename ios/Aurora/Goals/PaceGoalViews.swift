import SwiftUI

/// The Goals page's "Read a little more" card: an average day of each of the last four weeks,
/// and the goal above it. The website has the same card (src/components/pace-goal.tsx).
struct PaceGoalPanel: View {
    let api: AuroraAPI
    let stats: ReadingStats
    let weeks: [PaceGoal.Week]
    let onChange: () async -> Void
    @State private var editing = false

    var body: some View {
        let goal = stats.paceGoal
        let average = stats.dailyAverage ?? DailyAverage(pages: 0, minutes: 0)
        let usual: PaceGoal.Unit = DailyGoalUnit(stats.dailyGoalUnit) == .minutes ? .minutes : .pages
        let unit = goal?.unit ?? PaceGoal.startingUnit(usual: usual, average: average)
        let progress = goal?.progress(now: weeks.last?.amount(unit) ?? 0, today: stats.today)
        // A goal that is reached or over makes way for a new one, from what you read now.
        let fresh = progress.map { $0.reached || $0.over } ?? true
        let start = fresh ? average.amount(unit) : (goal?.from ?? 0)

        VStack(alignment: .leading, spacing: 14) {
            SectionHeaderRow {
                Text("Read a little more").font(Theme.display(20)).foregroundStyle(Theme.ink)
            } trailing: {
                if goal != nil || start > 0 {
                    PanelButton(goal == nil ? "Set a goal" : fresh ? "Set a new goal" : "Change") { editing = true }
                        .accessibilityLabel(goal != nil && !fresh ? "Change how much you read a day" : fresh && goal != nil ? "Set a new goal" : "Set a goal to read a little more")
                }
            }
            if let goal, let progress {
                VStack(alignment: .leading, spacing: 4) {
                    Text(progress.headline).font(Theme.display(17)).foregroundStyle(Theme.ink)
                    Text(progress.detail).font(.footnote).foregroundStyle(progress.reached ? Theme.success : Theme.inkMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                PaceWeekBars(weeks: weeks, unit: unit, target: goal.target, today: stats.today)
            } else {
                Text(start > 0
                    ? "You read about \(FinishPlan.amount(start, unit.plan)) on an average day now. Aim a little higher and watch it climb, week by week."
                    : "Log some reading first. This goal starts from what you read on an average day.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .sheet(isPresented: $editing) {
            PaceGoalSheet(api: api, goal: goal, fresh: fresh, start: start, unit: unit, today: stats.today, onSaved: onChange)
        }
    }
}

/// One bar a week, this one in the accent color, with a line at the goal.
private struct PaceWeekBars: View {
    let weeks: [PaceGoal.Week]
    let unit: PaceGoal.Unit
    let target: Int
    let today: String

    /// How tall the tallest of the bars and the goal's line is.
    private static let height: CGFloat = 88

    var body: some View {
        let top = CGFloat(max(target, weeks.map { $0.amount(unit) }.max() ?? 0, 1))
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(weeks) { week in
                    let amount = week.amount(unit)
                    let isNow = week.id == weeks.last?.id
                    VStack(spacing: 4) {
                        Text(Words.formatCount(amount))
                            .font(.footnote.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(isNow ? Theme.ink : Theme.inkMuted)
                            .rollsNumber(amount)
                            .padding(.horizontal, 4)
                            // Clears the goal's line behind the number, so it never runs through it.
                            .background { Rectangle().blendMode(.destinationOut) }
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isNow ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.lineStrong))
                            .frame(width: 36, height: max(3, CGFloat(amount) / top * Self.height))
                            .fills(amount)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            // Room for the line when every bar is well below it.
            .frame(minHeight: Self.height, alignment: .bottom)
            .background(alignment: .bottom) {
                GoalLine()
                    .stroke(Theme.fieldEdge, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .frame(height: 1)
                    .padding(.bottom, CGFloat(target) / top * Self.height)
            }
            .compositingGroup()
            HStack(spacing: 0) {
                ForEach(weeks) { week in
                    Text(week.label(today: today)).font(.caption).foregroundStyle(Theme.inkMuted).frame(maxWidth: .infinity)
                }
            }
        }
        // Four columns have no room for more; the words above say how it's going at any size.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement()
        .accessibilityLabel(
            "\(unit == .pages ? "Pages" : "Minutes") a day by week: "
                + weeks.map { "\($0.label(today: today)) \(Words.formatCount($0.amount(unit)))" }.joined(separator: ", ")
        )
    }
}

/// A flat line across the middle, to draw dashed.
private struct GoalLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// How much a day, and by when.
struct PaceGoalSheet: View {
    let api: AuroraAPI
    let goal: PaceGoal?
    /// A new goal, not a change to the one running.
    let fresh: Bool
    /// Where it starts: an average day now, or when the running goal was set.
    let start: Int
    let unit: PaceGoal.Unit
    let today: String
    let onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var target: Int
    @State private var day: Date
    @State private var isSaving = false
    @State private var error: FormError?

    init(api: AuroraAPI, goal: PaceGoal?, fresh: Bool, start: Int, unit: PaceGoal.Unit, today: String, onSaved: @escaping () async -> Void) {
        self.api = api
        self.goal = goal
        self.fresh = fresh
        // The number has to go up from here, and there is nowhere up from the most there is.
        self.start = min(start, unit.max - 1)
        self.unit = unit
        self.today = today
        self.onSaved = onSaved
        let running = fresh ? nil : goal
        _target = State(initialValue: running?.target ?? PaceGoal.suggestTarget(average: start, unit: unit))
        _day = State(initialValue: Self.local(running?.endsOn ?? PaceGoal.suggestEnd(today: today)))
    }

    /// The picker works in the phone's zone, so its days are read and written there too.
    private static func local(_ day: String) -> Date { FinishDateSheet.localDay.date(from: day) ?? .now }

    private var range: ClosedRange<Int> { start + 1 ... unit.max }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NumberStepper(title: unit == .pages ? "Pages a day" : "Minutes a day", value: $target, range: range)
                    DatePicker(
                        "By", selection: $day,
                        in: Self.local(today) ... Self.local(FinishPlan.latest(today: today)),
                        displayedComponents: .date
                    )
                } footer: {
                    Text(range.contains(target)
                        ? fresh ? "You read about \(Words.formatCount(start)) a day now." : "You started at \(Words.formatCount(start)) a day."
                        : target > unit.max ? "Pick \(Words.formatCount(unit.max)) or fewer." : "Pick more than the \(Words.formatCount(start)) you read \(fresh ? "now" : "when you started").")
                }
                // Above the red button: under it, the sheet at half height hides it.
                FormErrorSection(error)
                if goal != nil {
                    Section {
                        DestructiveButton("Remove the goal") { save(removing: true) }
                    }
                }
            }
            .themedForm()
            .showsFormError(error)
            .disabled(isSaving)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Read a little more")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton("Save") { save() }.disabled(isSaving || !range.contains(target))
                }
            }
        }
        .sheetClose("Cancel")
        .presentationDetents([.medium, .large])
    }

    private func save(removing: Bool = false) {
        isSaving = true
        error = nil
        Task {
            do {
                if removing {
                    try await api.removePaceGoal()
                } else {
                    try await api.savePaceGoal(PaceGoal(unit: unit, from: start, target: target, endsOn: FinishDateSheet.localDay.string(from: day)))
                    Haptics.success()
                }
                await onSaved()
                dismiss()
            } catch {
                self.error = FormError("Couldn't \(removing ? "remove" : "save") the goal. \(ErrorText.reason(error))")
            }
            isSaving = false
        }
    }
}
