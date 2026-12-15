import SwiftUI

/// Settings → Log Audible automatically: how to have Shortcuts run "Log Audible Screenshot"
/// (LogAudibleScreenshotIntent) so listening in Audible is logged without opening Book Worms.
/// iOS doesn't let an app set up an automation for you, so these are the steps, once.
struct AudibleAutoLogView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                Text("Book Worms can save your place from Audible's player screen without you opening the app. Pick when it runs. The screen is read on your \(DeviceName.model) and nothing is uploaded.")
                    .foregroundStyle(Theme.inkMuted)
                Button {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                } label: {
                    Label("Open Shortcuts", systemImage: "square.2.layers.3d")
                }
            }

            Section {
                step(1, "In Shortcuts, go to Automation and add a new one.")
                step(2, "Choose App, pick Audible, keep Is Opened, and choose Run Immediately.")
                step(3, "Add Wait (2 seconds), then Take Screenshot, then Book Worms' Log Audible Screenshot.")
            } header: {
                Text("When you open Audible (recommended)")
            } footer: {
                Text("You open Audible to play or pause, so your place keeps up by itself. If Audible opens on your library instead of the player, that time is skipped.")
            }

            Section {
                step(1, "In Shortcuts, add an automation, choose Screenshot, and choose Run Immediately.")
                step(2, "Add Get Latest Screenshots (1 screenshot), then Log Audible Screenshot.")
            } header: {
                Text("When you take a screenshot")
            } footer: {
                Text("Any screenshot of Audible's player is logged. Screenshots of anything else are ignored.")
            }

            Section {
                step(1, "In Shortcuts, make a shortcut with Take Screenshot, then Log Audible Screenshot.")
                step(2, "In Settings, go to Accessibility, Touch, Back Tap, and set Double Tap to that shortcut. Or pick it for your Action button.")
            } header: {
                Text("With a tap on the back of your phone")
            } footer: {
                Text("Tap while Audible's player is on screen.")
            }

            Section {
                Text("Each time it saves, a notification shows the chapter and percent. Tap it to open the book. Keep the audiobook marked as reading, and log it once by hand with the audiobook's length if Book Worms doesn't know it yet.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
            }
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("Log Audible automatically")
        .navigationBarTitleDisplayMode(.inline)
    }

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
}
