import SwiftUI
import UIKit
import UserNotifications

/// Settings → Log Audible automatically: how to have Shortcuts run "Log Audible Screenshot"
/// (LogAudibleScreenshotIntent) so listening in Audible is logged without opening Book Worms.
/// iOS doesn't let an app set up an automation for you, so this keeps it to two short parts:
/// add the ready-made shortcut with one tap (or build it, when no link is set), then make the
/// automation run it. A status line says whether it has worked, and Not working? covers the
/// mistakes friends actually made. The website's /audible page says the same (web + iPhone).
struct AudibleAutoLogView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var shortcutURL: URL?
    @State private var loadedLink = false
    @State private var status: AudibleLogStatus? = AudibleLogStatus.load()
    @State private var notifications = PushRegistration.shared
    @State private var buildOpen = false

    var body: some View {
        Form {
            Section {
                Text("Book Worms can save your place from Audible's player screen without you opening the app. The screen is read on your \(DeviceName.model) and nothing is uploaded.")
                    .foregroundStyle(Theme.inkMuted)
                statusRow
            }

            addShortcutSection
            automationSection

            Section {
                step(1, "Settings → Accessibility → Touch → Back Tap → Double Tap, then pick Log Audible.")
                step(2, "Or Settings → Action Button → Shortcut, then pick Log Audible.")
            } header: {
                Text("Or run it with a tap")
            } footer: {
                Text("Tap while Audible's player is on screen.")
            }

            troubleshooting

            Section {
                ShareLink(item: AppConfig.webURL.appending(path: AudibleShortcutLink.guidePath),
                          message: Text("Log Audible listening in Book Worms automatically")) {
                    Label("Send these steps to a friend", systemImage: "square.and.arrow.up")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("Log Audible automatically")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadLink() }
        .task { await notifications.refreshStatus() }
        // Back from Shortcuts or Audible after a test run: show what happened.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                status = AudibleLogStatus.load()
                Task { await notifications.refreshStatus() }
            }
        }
    }

    // MARK: Status

    @ViewBuilder private var statusRow: some View {
        if let status {
            Label {
                Text(status.summary()).foregroundStyle(Theme.ink)
            } icon: {
                Image(systemName: status.isProblem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(status.isProblem ? Theme.danger : Theme.success)
            }
        } else {
            Label {
                Text("Not set up yet, or it hasn't run. Once it runs, this says whether it worked.")
                    .foregroundStyle(Theme.inkMuted)
            } icon: {
                Image(systemName: "circle.dashed").foregroundStyle(Theme.inkMuted)
            }
        }
    }

    // MARK: 1. The shortcut

    @ViewBuilder private var addShortcutSection: some View {
        Section {
            if let shortcutURL {
                Button {
                    openURL(shortcutURL)
                } label: {
                    Label("Add the Log Audible shortcut", systemImage: "plus.circle.fill")
                        .font(.body.weight(.semibold))
                }
                DisclosureGroup("Or build it yourself", isExpanded: $buildOpen) { buildSteps }
            } else if loadedLink {
                buildSteps
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } header: {
            Text("1. Add the shortcut")
        } footer: {
            if shortcutURL != nil {
                Text("Shortcuts opens. Tap Add Shortcut. It waits 2 seconds for Audible's player, takes a screenshot and hands it to Book Worms.")
            } else {
                Text("The order matters: Wait, then Take Screenshot, then Log Audible Screenshot.")
            }
        }
    }

    @ViewBuilder private var buildSteps: some View {
        step(1, "In Shortcuts, tap + to make a new shortcut and name it Log Audible.")
        step(2, "Add Wait and set it to 2 seconds.")
        step(3, "Add Take Screenshot under it.")
        step(4, "Add Book Worms' Log Audible Screenshot last. The word Screenshot in it should turn blue. If it's gray, tap it and pick Screenshot.")
        Button {
            if let url = URL(string: "shortcuts://") { openURL(url) }
        } label: {
            Label("Open Shortcuts", systemImage: "square.2.layers.3d")
        }
    }

    // MARK: 2. The automation

    private var automationSection: some View {
        Section {
            step(1, "In Shortcuts, open Automation and tap +.")
            step(2, "Choose App, tap Choose, pick Audible and tap Done.")
            step(3, "Keep Is Opened, pick Run Immediately, and tap Next.")
            step(4, "Under My Shortcuts, pick Log Audible. That's it.")
            Button {
                if let url = URL(string: "shortcuts://") { openURL(url) }
            } label: {
                Label("Open Shortcuts", systemImage: "square.2.layers.3d")
            }
        } header: {
            Text("2. Run it when you open Audible")
        } footer: {
            Text("You open Audible to play or pause, so your place keeps up by itself. If Audible opens on your library instead of the player, that time is skipped.")
        }
    }

    // MARK: Not working?

    private var troubleshooting: some View {
        Section {
            tip("Nothing happens",
                "Check the automation says Run Immediately, not Run After Confirmation, and that the audiobook is marked as reading in Book Worms.")
            tip("\"No screenshot reached Book Worms\"",
                "In your shortcut, Wait comes first, then Take Screenshot, then Log Audible Screenshot. Nothing goes between the last two. Tap the word Screenshot in Log Audible Screenshot and pick Screenshot if it's gray.")
            tip("\"The screenshot wasn't Audible's player\"",
                "Audible was still loading or opened on your library. Make the Wait 3 seconds, or open the player before you leave Audible.")
            tip("\"Couldn't place that screenshot\"",
                "Log the audiobook once by hand with its length (Log progress → Audiobook), then the shortcut can work out the rest.")
            if notifications.status == .denied || notifications.status == .notDetermined {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No notifications").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("Each save shows a notification with the chapter and percent. Turn notifications on to see them.")
                        .font(.subheadline).foregroundStyle(Theme.inkMuted)
                    Button("Turn on notifications") {
                        Task {
                            if notifications.status == .notDetermined {
                                await notifications.request()
                            } else if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                openURL(url)
                            }
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .padding(.vertical, 2)
            }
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

    /// The ready-made shortcut's iCloud link, from the website (so it can change without a build).
    private func loadLink() async {
        defer { loadedLink = true }
        struct Response: Decodable { let url: String? }
        var request = URLRequest(url: AppConfig.webURL.appending(path: "api/v1/audible-shortcut"))
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let body = try? JSONDecoder().decode(Response.self, from: data),
              let url = body.url.flatMap(URL.init(string:)), AudibleShortcutLink.accepts(url)
        else { return }
        shortcutURL = url
    }
}
