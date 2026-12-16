import SwiftUI

/// Every icon size in the app's own chrome, in one place: the tab rail on the iPhone Duo,
/// its sheets' close button, and the bell and gear drawn in a page (Home's brand row).
/// There's one size today; a "big or small icons" setting would add a case here.
///
/// The buttons iOS draws in a navigation bar, or in the Duo's side column, aren't sized
/// here: the system sizes those (see ColumnToolbar.swift).
enum IconMetrics {
    case standard

    static let current = IconMetrics.standard

    // MARK: Bell and gear drawn in a page

    /// The glyph of an icon button that sits in the page (Home's bell and gear).
    var inPageGlyph: CGFloat { 18 }
    /// Its square tap target.
    var inPageTarget: CGFloat { 42 }

    // MARK: The Duo's tab rail (and the close button that matches it)

    /// One tab of the slim rail, icon and label.
    var railTab: CGFloat { 50 }
    /// The shortest a tab may get when the rail makes room for the column's toolbar:
    /// still a full touch target.
    var railTabMinimum: CGFloat { 44 }
    /// Between the rail's capsule and its tabs.
    var railPadding: CGFloat { 4 }
    /// The slim rail's capsule.
    var railWidth: CGFloat { 60 }
    var railIcon: CGFloat { 19 }
    var railIconFrame: CGFloat { 22 }
    var railLabel: CGFloat { 10 }
    var railIconLabelSpacing: CGFloat { 2 }
}
