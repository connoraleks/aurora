import SwiftUI

/// Appearance settings cached on the device (UserDefaults), so the app looks right before the
/// network answers. `SettingsView` writes them; the server copy keeps the website in step.
enum AppearancePrefs {
    static let themeKey = "aurora.theme"
    static let backdropStyleKey = "aurora.backdropStyle"
    static let backdropIntensityKey = "aurora.backdropIntensity"

    /// "night" → dark, "paper" → light, "system" → follow the phone.
    static func colorScheme(for theme: String) -> ColorScheme? {
        switch theme {
        case "night": .dark
        case "paper": .light
        default: nil
        }
    }

    static func store(_ settings: AccountSettings) {
        let defaults = UserDefaults.standard
        defaults.set(settings.theme, forKey: themeKey)
        defaults.set(settings.backdropStyle, forKey: backdropStyleKey)
        defaults.set(settings.backdropIntensity, forKey: backdropIntensityKey)
    }

    /// Sets the theme on every window, so sheets that are already open (Settings, your
    /// profile) switch at once. `preferredColorScheme` at the root only reached the main
    /// screen; open sheets kept the old theme until they were closed.
    @MainActor
    static func applyToWindows(theme: String) {
        let style: UIUserInterfaceStyle = switch theme {
        case "night": .dark
        case "paper": .light
        default: .unspecified
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.overrideUserInterfaceStyle != style {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
}
