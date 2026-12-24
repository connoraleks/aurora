import SwiftUI

/// "Books in 2027   [24]  − +": a number to type or step, in a form. The one row for picking a
/// goal's number. At the largest text sizes the number goes under its words, which keeps them whole.
struct NumberStepper: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    /// What VoiceOver calls the number, when the title alone doesn't say it.
    var label: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacks = typeSize.isAccessibilitySize
        let row = stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        Stepper(value: $value, in: range, step: step) {
            row {
                // Side by side the words keep their width and the number takes what is left.
                Text(title)
                    .lineLimit(stacks ? nil : 1)
                    .fixedSize(horizontal: !stacks, vertical: stacks)
                    .layoutPriority(1)
                if !stacks { Spacer(minLength: 4) }
                SwiftUI.TextField("", value: $value, format: .number.locale(Locale(identifier: "en_US")))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(stacks ? .leading : .trailing)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkMuted)
                    .frame(minWidth: 44, maxWidth: stacks ? .infinity : 110)
                    .accessibilityLabel(label ?? title)
            }
        }
    }
}
