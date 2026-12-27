import SwiftUI

/// What sharing covers, before iOS first asks about it: its own prompt says "screen", and
/// not that every sound comes along or what this app does with it.
struct SharingExplainer: View {
    let onContinue: () -> Void

    var body: some View {
        Form {
            Section {
                Label("iOS shares your whole screen and the sound of every app, not only your audiobook.", systemImage: "iphone.radiowaves.left.and.right")
                Label("Book Worms uses the sound to find your place in this book. The pictures are thrown away without being looked at.", systemImage: "text.magnifyingglass")
                Label("It all happens on this device. Nothing is saved or sent.", systemImage: "lock")
                Label("It goes on when you leave the book or the app. iOS shows when sharing is on, and you can stop at any time.", systemImage: "stop.circle")
            }
            Section {
                Button("Continue", action: onContinue)
                    .fontWeight(.semibold)
            } footer: {
                Text("Next, iOS asks what to share. Choose your whole screen.")
            }
        }
        .themedForm()
        .navigationTitle("Before you share")
        .navigationBarTitleDisplayMode(.inline)
    }
}
