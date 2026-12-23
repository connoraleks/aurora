import SwiftUI

/// The one thing to do with a row (take a note back, report it), said in a word at the row's
/// end. A ••• menu is for two or more.
struct RowAction: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.inkMuted)
            .buttonStyle(.plain)
            .fixedSize()
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
    }
}
