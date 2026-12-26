import SwiftUI

// The parts of the Theme step (Customize your page) that the Make it yours walkthrough shows too,
// as src/app/(app)/profile/customize/theme-picker.tsx has them for the website.

/// What a grid of choices is for, as on the website.
struct ChoiceTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One choice in a grid: its swatch over its name, or beside it at accessibility text sizes.
struct ChoiceTile<Swatch: View>: View {
    let label: String
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let swatch: Swatch
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let name = Text(label).font(.caption).foregroundStyle(selected ? Theme.ink : Theme.inkMuted)
        Button(action: action) {
            Group {
                if typeSize.isAccessibilitySize {
                    HStack(spacing: 12) {
                        swatch.frame(width: 72)
                        name.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    VStack(spacing: 6) {
                        swatch
                        name
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12).stroke(selected ? Theme.ink : Theme.line, lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A titled grid of tiles. Its columns: as many as fit, or one at accessibility text sizes, where
/// a name like "Typewriter" needs the whole width.
struct ChoiceTileGrid<Tiles: View>: View {
    let title: String
    var minWidth: CGFloat = 100
    @ViewBuilder let tiles: Tiles
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ChoiceTitle(title)
            LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: minWidth), spacing: 8)], spacing: 8) {
                tiles
            }
        }
        .padding(.vertical, 4)
    }
}

/// The ready-made themes and "Your own", which wears the two colors remembered from before.
struct ThemePresetGrid: View {
    let theme: PageTheme
    let customAccent: String
    let customBackdrop: String
    /// The font comes with a ready-made theme; "Your own" keeps the one you have.
    let pick: (PageBackdrop, PageAccent, PageFont?) -> Void

    var body: some View {
        let current = AppTheme.preset(for: theme)?.id
        ChoiceTileGrid(title: "Ready-made themes") {
            ForEach(AppTheme.presets) { preset in
                ChoiceTile(label: preset.label, selected: current == preset.id, action: { pick(preset.backdrop, preset.accent, preset.font) }) {
                    ThemeSwatch(backdrop: preset.backdrop.gradient, accent: preset.accent.color)
                }
            }
            ChoiceTile(label: "Your own", selected: current == nil, action: { pick(.custom, .custom, nil) }) {
                ThemeSwatch(backdrop: AppThemeStore.gradient(AppTheme.customStops(customBackdrop)), accent: Color(UIColor(hex: customAccent)))
            }
        }
    }
}

/// A theme as two colors: its backdrop, with a dot of its accent.
struct ThemeSwatch: View {
    let backdrop: LinearGradient
    let accent: Color
    var height: CGFloat = 36

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(backdrop)
            .frame(height: height)
            .overlay(alignment: .bottomTrailing) {
                Circle().fill(accent).frame(width: 14, height: 14)
                    .overlay(Circle().stroke(Theme.surfaceRaised, lineWidth: 2))
                    .padding(6)
            }
    }
}

/// Night, Paper, or whatever this device is set to.
struct ThemeModeGrid: View {
    let look: AppLook
    let pick: (AppLook.Choice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ChoiceTileGrid(title: "Night or Paper") {
                ForEach(AppLook.modes) { mode in
                    ChoiceTile(label: mode.label, selected: mode == look.mode, action: { pick(mode) }) {
                        HStack(spacing: 0) {
                            if mode.id != "paper" { ModeSwatch(scheme: .dark) }
                            if mode.id != "night" { ModeSwatch(scheme: .light) }
                        }
                        .frame(height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line, lineWidth: 1))
                    }
                }
            }
            Text(AppLook.modeHint).font(.footnote).foregroundStyle(Theme.inkMuted)
        }
    }
}

/// A scrap of the page in Night or Paper, in that mode's own colors whatever you're using now.
private struct ModeSwatch: View {
    let scheme: ColorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // At most 24 wide: Match device puts two of these in one tile, which must still fit its column.
            Capsule().fill(Theme.ink).frame(maxWidth: 24).frame(height: 5)
            Capsule().fill(Theme.baseInkFaint).frame(height: 5)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.baseBg)
        .environment(\.colorScheme, scheme)
    }
}

/// A small sample of the page: backdrop, heading font, and a card with a button and a link.
struct ThemeSample: View {
    let theme: PageTheme
    let statusText: String
    let cover: URL?
    var look: AppLook?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How your page looks").font(theme.font.font(22)).foregroundStyle(theme.ink)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Circle().fill(theme.tint).frame(width: 9, height: 9)
                    Text(statusText.isEmpty ? "Your status line" : statusText).italic().foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline)
                Text("Small text on a card").font(.footnote).foregroundStyle(theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { button; link }
                    VStack(alignment: .leading, spacing: 8) { button; link }
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel(cornerRadius: 16, padding: 14)
            .environment(\.pageTheme, theme)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(ThemePreviewBackground(theme: theme, cover: cover, look: look))
        .onPage(side: theme.side)
        .accessibilityElement(children: .combine)
    }

    private var button: some View {
        Text("A button")
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .foregroundStyle(theme.primaryInk)
            .background(Capsule().fill(theme.primaryFill))
    }

    private var link: some View {
        Text("A link").font(.footnote.weight(.semibold)).underline().foregroundStyle(theme.tint)
    }
}
