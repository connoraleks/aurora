import SwiftUI

/// Settings → Log Audible from a screenshot: how to save your place in Audible by sharing a
/// screenshot of its player to Book Worms (the share extension, AuroraShare). This replaced the
/// Shortcuts setup (Connor, 2026-12-18): friends got the shortcut wrong, Take Screenshot flashed
/// the screen, and Audible pops its own Share sheet on any screenshot of its player anyway. The
/// "Log Audible Screenshot" Shortcuts action still works for anyone who set it up. The website's
/// /audible page gives the same steps (web + iPhone); src/domain/audible-screenshot.test.ts
/// checks they match word for word.
struct AudibleAutoLogView: View {
    var body: some View {
        Form {
            Group {
                Section {
                    Text("Save your place in an Audible audiobook by sharing a screenshot of its player to Book Worms. The screenshot is read on your \(DeviceName.model), and only your place is saved.")
                        .foregroundStyle(Theme.inkMuted)
                }

                Section {
                    step(1, "In Audible, open the player: the screen with the chapter and time left.")
                    step(2, "Take a screenshot. If Audible opens its own Share sheet, close it.")
                    step(3, "Tap the screenshot's preview in the corner, then tap Share.")
                    step(4, "Pick Book Worms. If it's not in the row of apps, swipe to the end and tap More.")
                    step(5, "Book Worms shows the chapter and percent it saved, with an Undo. Then tap Done and Delete Screenshot, so it doesn't stay in Photos.")
                } header: {
                    Text("How")
                } footer: {
                    Text("A screenshot you already took works too: share it from Photos.")
                }

                troubleshooting

                Section {
                    ShareLink(item: AppConfig.webURL.appending(path: AudibleGuide.path),
                              message: Text("Log Audible listening in Book Worms from a screenshot")) {
                        Label("Send these steps to a friend", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .themedRows()
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("Log Audible from a screenshot")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Not working?

    private var troubleshooting: some View {
        Section {
            tip("Book Worms isn't in the Share sheet",
                "Swipe the row of apps to the end and tap More. If it's not there either, update Book Worms.")
            tip("\"That isn't Audible's player\"",
                "Take the screenshot on the player, the screen with the chapter and time left, not your library.")
            tip("\"Open Book Worms first\"",
                "Open Book Worms and sign in, so it knows which books you're reading, and mark the audiobook as reading.")
            tip("\"Which book?\"",
                "Nothing on the screenshot said for sure which of your books it was. Tap the right one, or None of these to save nothing.")
            tip("\"Couldn't place that screenshot\"",
                "Log the audiobook once by hand with its length (Log progress → Audiobook), then sharing can work out the rest.")
            tip("\"Saved on this phone\"",
                "Book Worms couldn't reach your account just then. Your place is kept and saved the next time you're online and open Book Worms.")
        } header: {
            Text("Not working?")
        }
    }

    // MARK: Pieces

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)")
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.accent)
                .frame(minWidth: 18)
                .accessibilityHidden(true)
            Text(text).foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number). \(text)")
    }

    private func tip(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
