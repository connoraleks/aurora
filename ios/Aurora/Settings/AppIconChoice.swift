import SwiftUI

/// The icons the app can wear on the Home Screen (Settings → Appearance → App icon). Shelf is
/// the app's own icon (what a new install shows); the others are alternate icon sets in the
/// asset catalog, drawn by scripts/app-icons.mjs (Night, the icon Book Worms launched with,
/// is kept as it was). iPhone only: a website has no icon to swap. The list, the script
/// and ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES in the Xcode project name the same
/// icons (src/domain/app-icons.test.ts checks).
enum AppIconChoice: String, CaseIterable, Identifiable {
    case shelf, springShelf, summerShelf, autumnShelf, winterShelf, night, paper, aurora, bookplate, bookworm, winter, autumn

    var id: String { rawValue }

    var name: String {
        switch self {
        case .shelf: "Shelf"
        case .springShelf: "Spring Shelf"
        case .summerShelf: "Summer Shelf"
        case .autumnShelf: "Autumn Shelf"
        case .winterShelf: "Winter Shelf"
        case .night: "Night"
        case .paper: "Paper"
        case .aurora: "Aurora"
        case .bookplate: "Bookplate"
        case .bookworm: "Bookworm"
        case .winter: "Winter"
        case .autumn: "Autumn"
        }
    }

    /// Its name in the asset catalog, where names have no spaces ("WinterShelf").
    private var assetName: String { name.replacingOccurrences(of: " ", with: "") }

    /// What iOS calls it: nil for the app's own icon, else the alternate icon set's name.
    var iconName: String? { self == .shelf ? nil : "AppIcon-\(assetName)" }

    /// A small picture of it in the asset catalog, for the picker (an icon set can't be
    /// loaded as an image).
    var previewName: String { "AppIconPreview-\(assetName)" }

    /// The choice iOS reports (`UIApplication.alternateIconName`); the app's own icon for
    /// nil or a name this version doesn't know (such as "AppIcon-Shelf", from before Shelf
    /// became the app's own icon).
    init(iconName: String?) {
        self = Self.allCases.first { $0.iconName == iconName } ?? .shelf
    }
}

/// The App icon row of Settings → Appearance: every icon as a small tile, the one in use
/// outlined. A tap changes the Home Screen icon at once (iOS confirms it with its own alert).
struct AppIconPickerRow: View {
    /// Off where the page's own title says it (Make it yours).
    var showsTitle = true
    @State private var current = AppIconChoice.shelf
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsTitle { Text("App icon") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10, alignment: .top)], spacing: 12) {
                ForEach(AppIconChoice.allCases) { choice in
                    Button { pick(choice) } label: { tile(choice) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(choice.name) app icon")
                        .accessibilityAddTraits(choice == current ? .isSelected : [])
                }
            }
            if failed {
                Text("Couldn't change the icon. Try again.").font(.footnote).foregroundStyle(Theme.danger)
            }
        }
        .padding(.vertical, 4)
        .task { current = AppIconChoice(iconName: UIApplication.shared.alternateIconName) }
    }

    private func tile(_ choice: AppIconChoice) -> some View {
        let picked = choice == current
        return VStack(spacing: 5) {
            Image(choice.previewName)
                .resizable()
                .aspectRatio(1, contentMode: .fit)
                .frame(width: 56, height: 56)
                // The Home Screen's own corner shape, near enough at this size.
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                .padding(3)
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(picked ? Theme.ink : .clear, lineWidth: 2))
            Text(choice.name)
                .font(.caption2)
                .fontWeight(picked ? .semibold : .regular)
                .foregroundStyle(picked ? Theme.ink : Theme.inkMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }

    private func pick(_ choice: AppIconChoice) {
        guard choice != current else { return }
        failed = false
        UIApplication.shared.setAlternateIconName(choice.iconName) { error in
            Task { @MainActor in
                if error == nil { current = choice } else { failed = true }
            }
        }
    }
}
