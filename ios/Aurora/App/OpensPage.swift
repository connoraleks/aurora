import SwiftUI

/// Pages opened from code rather than by a link: a book that is looked up first, a buddy read
/// that was just started.
///
/// They have to go on the stack's path like the pages links open. `navigationDestination(item:)`
/// keeps a page off it, and whatever is opened from that page then goes under it instead of
/// over it (the author's name on a book opened from an author's page did nothing you could see).
///
/// - a tab's stack hands its path down by itself (`popsToRoot`);
/// - a sheet that shows `socialDestinations` starts with `PageStack` in place of `NavigationStack`;
/// - the page says `.opensPage($opened)`, and the route's page is in `socialDestinations`.
extension EnvironmentValues {
    /// The pages open on the stack this view is in.
    @Entry var pagePath: Binding<NavigationPath>?
}

extension View {
    /// Opens the page of `route` when it is set, and clears it.
    func opensPage<Route: Hashable & Codable>(_ route: Binding<Route?>) -> some View {
        modifier(OpensPage(route: route))
    }
}

private struct OpensPage<Route: Hashable & Codable>: ViewModifier {
    @Binding var route: Route?
    @Environment(\.pagePath) private var path

    func body(content: Content) -> some View {
        content.onChange(of: route) { _, next in
            guard let next else { return }
            route = nil
            guard let path else {
                assertionFailure("No path to open \(next) on: start this sheet with PageStack")
                return
            }
            path.wrappedValue.append(next)
        }
    }
}

/// A sheet's navigation stack whose pages lead on to other pages.
struct PageStack<Root: View>: View {
    @State private var path = NavigationPath()
    private let root: Root

    init(@ViewBuilder root: () -> Root) { self.root = root() }

    var body: some View {
        NavigationStack(path: $path) { root }
            .environment(\.pagePath, $path)
    }
}
