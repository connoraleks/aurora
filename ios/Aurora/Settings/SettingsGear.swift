import SwiftUI

/// The gear at the top right of Home, Library and Social: Settings one tap from any tab,
/// next to Home's bell. You stays your profile, with its own gear menu (Connor, 2026-12-15).
/// Matches the website, whose header has the same gear beside the bell on every page.
struct SettingsGearButton: View {
    var action: () -> Void
    @Environment(\.iconMetrics) private var metrics

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape")
                .font(.system(size: metrics.inPageGlyph, weight: .medium))
                .foregroundStyle(Theme.ink)
                // Same target as the bell beside it on Home.
                .frame(width: metrics.inPageTarget, height: metrics.inPageTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Settings")
    }
}

extension View {
    /// Presents Settings the way the You tab does: a sheet that reloads your books when it
    /// closes (a new photo or name shows straight away) and steps aside for a "What's new"
    /// button so the app can go there. Attach it to the screen, not to a toolbar item: a
    /// toolbar that rebuilds (Library's select mode) would drop the sheet.
    func settingsSheet(isPresented: Binding<Bool>, api: AuroraAPI) -> some View {
        modifier(SettingsSheet(isPresented: isPresented, api: api))
    }
}

private struct SettingsSheet: ViewModifier {
    @Binding var isPresented: Bool
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @Environment(DeepLinks.self) private var links

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresented, onDismiss: {
                Task { await shelf.load(force: true) }
            }) {
                SettingsView(api: api)
            }
            .onChange(of: links.pending) { _, route in
                // A link to Settings itself is what opens it (MainTabView).
                if let route, route != .settings { isPresented = false }
            }
    }
}
