import SwiftUI

/// Settings: what plays when you finish a book (a quiet stamp, confetti or nothing), a
/// switch for the buzz on this phone, and a button to see it again. The choice is saved to the
/// account as it's picked; the same choice is in Settings → Appearance on the website.
struct FinishMomentSection: View {
    let api: AuroraAPI
    @State private var failed = false
    private var moment = FinishMoment.shared

    init(api: AuroraAPI) { self.api = api }

    private var style: Binding<FinishMomentStyle> {
        Binding(get: { moment.style }, set: { pick($0) })
    }

    var body: some View {
        Section {
            // Short, so the choice stays on the label's line: a longer label pushed it underneath,
            // indented. The section's heading already says "Finishing a book".
            Picker("Celebrate with", selection: style) {
                ForEach(FinishMomentStyle.allCases) { Text($0.label).tag($0) }
            }
            // Same words as the website (FINISH_MOMENT_HINTS in src/domain/finish-moment.ts).
            Text(moment.style.hint)
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
            if moment.style != .nothing {
                Toggle("Buzz as it lands", isOn: Binding(get: { moment.buzzes }, set: { moment.buzzes = $0 }))
                AccentButton("See it again") { moment.preview(moment.style) }
            }
            if failed {
                Text("Couldn't save that. Check your connection and pick it again.")
                    .font(.footnote)
                    .foregroundStyle(Theme.danger)
            }
        } header: {
            Text("Finishing a book")
        } footer: {
            Text(moment.style == .nothing
                ? "Saved to your account, so the website matches."
                : "Plays when you finish a book today. Saved to your account, so the website matches. The buzz is for this device only.")
        }
        // The website may have changed it since the app last looked.
        .task {
            if let saved = try? await api.finishMoment() { moment.store(saved) }
        }
    }

    private func pick(_ new: FinishMomentStyle) {
        let before = moment.style
        guard new != before else { return }
        moment.store(new)
        failed = false
        moment.preview(new)
        Task {
            do {
                try await api.saveFinishMoment(new)
            } catch {
                // Still the old choice on the account: show that, not one that didn't save.
                if moment.style == new { moment.store(before) }
                failed = true
            }
        }
    }
}
