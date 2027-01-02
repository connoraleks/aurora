import SwiftUI

/// Sets a year's reading goal. Given two years (this one and, in December, the next), it
/// starts with a switch between them.
struct GoalEditor: View {
    let api: AuroraAPI
    let years: [GoalYear]
    var onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var year: Int
    /// Each year's number is kept while you look at the other.
    @State private var drafts: [Int: GoalDraft]
    @State private var isSaving = false
    @State private var error: FormError?

    /// `startUnit`: what it opens on, for somebody who asked for another one than books.
    init(api: AuroraAPI, years: [GoalYear], startUnit: GoalUnit? = nil, onSaved: @escaping () async -> Void) {
        self.api = api
        self.years = years
        self.onSaved = onSaved
        _year = State(initialValue: years.firstShown?.year ?? Calendar.current.component(.year, from: Date()))
        _drafts = State(initialValue: Dictionary(uniqueKeysWithValues: years.map { year in
            var draft = GoalDraft(year.goal)
            if let startUnit { draft.count(in: startUnit) }
            return (year.year, draft)
        }))
    }

    private var shown: GoalYear? { years.first { $0.year == year } }
    private var draft: GoalDraft { drafts[year] ?? GoalDraft(nil) }
    private var unit: GoalUnit { draft.unit }
    private var unitBinding: Binding<GoalUnit> {
        Binding(get: { draft.unit }, set: { drafts[year, default: GoalDraft(nil)].count(in: $0) })
    }

    private var target: Binding<Int> {
        Binding(get: { draft.target }, set: { drafts[year, default: GoalDraft(nil)].target = $0 })
    }

    /// "About 2.5 a month." (whole pages for a pages goal; "1", not "1.0", for a round number).
    private var perMonth: String {
        let each = Double(draft.choice.target) / 12
        if unit == .pages { return Words.formatCount(Int(each.rounded())) }
        let tenths = (each * 10).rounded() / 10
        return tenths == tenths.rounded() ? String(Int(tenths)) : String(format: "%.1f", tenths)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if years.count > 1 {
                        Picker("Year", selection: $year) {
                            ForEach(years) { Text(String($0.year)).tag($0.year) }
                        }
                        .pickerStyle(.segmented)
                    }
                    Picker("Count the goal in", selection: unitBinding) {
                        ForEach(GoalUnit.allCases) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)
                    NumberStepper(title: "\(unit.label) in \(String(year))", value: target, range: 1 ... unit.max, step: unit.step)
                } footer: {
                    Text(shown?.startsLater == true ? "Starts January 1. About \(perMonth) a month." : "\(unit.hint) About \(perMonth) a month.")
                }
                if shown?.goal != nil {
                    Section {
                        DestructiveButton("Remove goal") { save(removing: true) }
                    }
                }
                FormErrorSection(error)
            }
            .themedForm()
            .showsFormError(error)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Reading goal")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton("Save") { save() }.disabled(isSaving)
                }
            }
        }
        .sheetClose("Cancel")
        .presentationDetents([.medium, .large])
    }

    /// Saves what was changed in either year (`GoalDraft.yearsToSave`), or removes the goal of the one on screen.
    private func save(removing: Bool = false) {
        isSaving = true
        Task {
            do {
                for changed in GoalDraft.yearsToSave(drafts, shown: year) where !(removing && changed == year) {
                    try await api.setYearlyGoal(year: changed, goal: drafts[changed]?.choice)
                }
                if removing { try await api.setYearlyGoal(year: year, goal: nil) }
                await onSaved()
                dismiss()
            } catch {
                self.error = FormError("Couldn't save your goal. Check your connection and try again.")
            }
            isSaving = false
        }
    }
}
