import Foundation
import Observation

/// Sends the place "Set my place here" made to the reader's shelf and says how it went, for a
/// book and a comic alike. One at a time, so an Undo right after can't arrive first.
@MainActor
@Observable
final class PlaceSender {
    /// A short confirmation ("Your place is now Chapter 51"), gone after a moment.
    private(set) var notice: String?

    @ObservationIgnored private var sending: Task<Void, Never>?

    /// `place` is how the notice names it: "Chapter 51", "page 12".
    func send(_ place: String, with syncer: ProgressSyncer?) {
        let earlier = sending
        sending = Task {
            await earlier?.value
            do {
                try await syncer?.setPlace()
                show("Your place is now \(place)")
            } catch {
                show("Couldn't update your place. Try again when you're online.")
            }
        }
    }

    private func show(_ text: String) {
        notice = text
        Task {
            try? await Task.sleep(for: .seconds(3))
            if notice == text { notice = nil }
        }
    }
}
