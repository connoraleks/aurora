import SwiftUI

/// What a club's page shows in the place of the club: a spinner until it's here, or that it can't be found.
struct ClubPlaceholder: View {
    let loaded: Bool

    var body: some View {
        if loaded {
            ContentUnavailableView("Club not found", systemImage: "person.3", description: Text("You may have left this club.").foregroundStyle(Theme.secondaryText))
                .padding(.top, 60)
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
        }
    }
}
