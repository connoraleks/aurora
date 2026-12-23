import SwiftUI

extension View {
    /// Move up, Move down and Move to top for a row that's dragged by its handle, in VoiceOver's
    /// Actions rotor and for Voice Control. Put it on the part of the row that says what it is.
    func moveActions(at index: Int, of count: Int, move: @escaping (_ to: Int) -> Void) -> some View {
        accessibilityActions {
            if index > 0 {
                Button("Move up") { move(index - 1) }
                Button("Move to top") { move(0) }
            }
            if index < count - 1 { Button("Move down") { move(index + 1) } }
        }
    }
}
