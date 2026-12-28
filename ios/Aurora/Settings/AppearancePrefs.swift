import SwiftUI

/// Appearance settings cached on the device (UserDefaults), so the app looks right before the
/// network answers. Customize your page writes Night or Paper and the cover glow, `SettingsView`
/// the rest; the server copy keeps the website in step.
enum AppearancePrefs {
    static let themeKey = "aurora.theme"
    static let backdropStyleKey = "aurora.backdropStyle"
    static let backdropIntensityKey = "aurora.backdropIntensity"
    /// The account's "Picked for you" switch, so Discover can say when it is off.
    static let weeklyPicksKey = "aurora.weeklyPicks"

    /// "night" → dark, "paper" → light, "system" → follow the phone.
    static func colorScheme(for theme: String) -> ColorScheme? {
        switch theme {
        case "night": .dark
        case "paper": .light
        default: nil
        }
    }

    /// Whether the app looks dark right now: its own theme, or the phone's when the theme is
    /// "Match device". Not read from a view's environment, which a screen that sets its own
    /// `preferredColorScheme` (the reader) changes by itself.
    @MainActor
    static func appIsDark(theme: String? = nil) -> Bool {
        let theme = theme ?? UserDefaults.standard.string(forKey: themeKey) ?? "system"
        return (colorScheme(for: theme) ?? FollowsAppTheme.deviceScheme) == .dark
    }

    static func store(_ settings: AccountSettings) {
        let defaults = UserDefaults.standard
        store(settings.look)
        // Read live by `iconSizeFromSettings()` at the root. An unknown value (a newer app
        // saved it) falls back to standard there.
        defaults.set(settings.iconSize, forKey: IconSize.storageKey)
        // Not appearance, but the same job: the account's usage-stats switch, kept on the device.
        UsageStats.mirrorAccountSwitch(on: settings.shareUsageStats)
        defaults.set(settings.weeklyPicks, forKey: weeklyPicksKey)
    }

    /// Night or Paper and the cover glow: every screen that reads these keys follows at once.
    static func store(_ look: AppLook) {
        let defaults = UserDefaults.standard
        defaults.set(look.theme, forKey: themeKey)
        defaults.set(look.backdropStyle, forKey: backdropStyleKey)
        defaults.set(look.backdropIntensity, forKey: backdropIntensityKey)
    }

    /// What this device shows now, for an account that never saved its own.
    static var deviceLook: AppLook {
        let defaults = UserDefaults.standard
        return AppLook(
            theme: defaults.string(forKey: themeKey) ?? "system",
            backdropStyle: defaults.string(forKey: backdropStyleKey) ?? "cover",
            backdropIntensity: defaults.object(forKey: backdropIntensityKey) as? Int ?? 100
        )
    }

    /// Sets the theme on every window, so sheets that are already open (Settings, your
    /// profile) switch at once. `preferredColorScheme` at the root only reached the main
    /// screen; open sheets kept the old theme until they were closed. `onPage` is for what a
    /// screen's own `onPage()` can't reach: its toolbar, and pages opened from it.
    @MainActor
    static func applyToWindows(_ scheme: ColorScheme?, onPage: Bool) {
        let style: UIUserInterfaceStyle = switch scheme {
        case .dark: .dark
        case .light: .light
        default: .unspecified
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                if window.overrideUserInterfaceStyle != style { window.overrideUserInterfaceStyle = style }
                if window.traitCollection[OnPageTrait.self] != onPage { window.traitOverrides[OnPageTrait.self] = onPage }
            }
        }
    }
}

/// Gives a sheet the app's theme and keeps it in step while the sheet is open. A sheet's
/// colour scheme is fixed when it is presented, so the root's `preferredColorScheme` (and
/// the window override) never reached an open Settings sheet or the profile under it.
/// "Match device" resolves to the screen's own style: a nil preference doesn't undo an
/// earlier light or dark one inside a sheet. On a color you picked the sheet wears that page's
/// side, and its cards the theme (PageGround.swift).
struct FollowsAppTheme: ViewModifier {
    /// Night or Paper picked in this sheet but not saved yet (Customize your page).
    var trying: String?
    @AppStorage(AppearancePrefs.themeKey) private var saved = "system"

    func body(content: Content) -> some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-noSheetTheme") { return AnyView(content) }
        #endif
        let mode = AppearancePrefs.colorScheme(for: trying ?? saved) ?? DeviceScheme.shared.current
        return AnyView(content.environment(\.followsAppTheme, true).environment(\.cardScheme, mode).preferredColorScheme(AppThemeStore.shared.shownSide ?? mode))
    }

    @MainActor static var deviceScheme: ColorScheme {
        UIScreen.main.traitCollection.userInterfaceStyle == .dark ? .dark : .light
    }
}

extension EnvironmentValues {
    /// Inside a sheet that already keeps the app's theme itself (`followsAppTheme`).
    @Entry var followsAppTheme = false
}

extension View {
    func followsAppTheme() -> some View { modifier(FollowsAppTheme()) }
}
