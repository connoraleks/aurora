import SwiftUI
import os

/// How the iPhone Duo is held when its hinge is part-way open, so screens can lay out around
/// the crease instead of across it.
/// - `book`: the crease runs top to bottom (held sideways, like an open book). Two columns,
///   with the gap between them on the crease.
/// - `laptop`: the crease runs side to side (held upright and propped open). Content on the
///   top half, controls on the bottom half.
/// - `flat`: closed, fully open, or a device without a hinge. Nothing changes.
///
/// From the hinge APIs in iOS 27.1 (`onHingeChange` and the `.division` reserved region). Older
/// systems are always `flat`. In DEBUG, `-foldPosture book|laptop|flat` forces one, with the
/// crease across the middle of the window, for devices and simulators that can't fold.
enum FoldPosture: Equatable {
    case flat
    case book(crease: CGRect)
    case laptop(crease: CGRect)

    /// The crease in the window's coordinates (global), when part-way open.
    var crease: CGRect? {
        switch self {
        case .flat: nil
        case .book(let c), .laptop(let c): c
        }
    }

    var isBook: Bool { if case .book = self { true } else { false } }
    var isLaptop: Bool { if case .laptop = self { true } else { false } }

    /// The posture for a crease rect: taller than wide is a book's spine.
    static func from(crease: CGRect?) -> FoldPosture {
        guard let crease, !crease.isNull else { return .flat }
        return crease.height > crease.width ? .book(crease: crease) : .laptop(crease: crease)
    }

    #if DEBUG
    /// `-foldPosture book|laptop`: a 24pt crease across the middle of a window this size.
    static func forced(in size: CGSize) -> FoldPosture? {
        switch UserDefaults.standard.string(forKey: "foldPosture") {
        case "book": .book(crease: CGRect(x: size.width / 2 - 12, y: 0, width: 24, height: size.height))
        case "laptop": .laptop(crease: CGRect(x: 0, y: size.height / 2 - 12, width: size.width, height: 24))
        case "flat": .flat
        default: nil
        }
    }
    #endif
}

private struct FoldPostureKey: EnvironmentKey {
    static let defaultValue = FoldPosture.flat
}

private struct CreaseSidesKey: EnvironmentKey {
    static let defaultValue = SideStatusColumn.Sides()
}

extension EnvironmentValues {
    /// Sides of the current pane that meet the crease (see `CreaseSplit`). A `PageRow` fades
    /// its last few points there, as it does beside the Duo's status column, instead of
    /// cutting the item at the fold.
    var creaseSides: SideStatusColumn.Sides {
        get { self[CreaseSidesKey.self] }
        set { self[CreaseSidesKey.self] = newValue }
    }

    /// See `FoldPosture`. Set once at the root with `tracksFoldPosture()`.
    var foldPosture: FoldPosture {
        get { self[FoldPostureKey.self] }
        set { self[FoldPostureKey.self] = newValue }
    }
}

extension View {
    /// Reads the hinge and puts the posture in the environment for everything below.
    func tracksFoldPosture() -> some View { modifier(TracksFoldPosture()) }
}

private struct TracksFoldPosture: ViewModifier {
    @State private var posture = FoldPosture.flat

    func body(content: Content) -> some View {
        content
            .environment(\.foldPosture, posture)
            .background {
                if #available(iOS 27.1, *) {
                    HingeReader(posture: $posture)
                } else {
                    #if DEBUG
                    GeometryReader { proxy in
                        Color.clear.onAppear { posture = FoldPosture.forced(in: proxy.size) ?? .flat }
                    }
                    .ignoresSafeArea()
                    #endif
                }
            }
    }
}

@available(iOS 27.1, *)
private struct HingeReader: View {
    @Binding var posture: FoldPosture
    @State private var partlyOpen = false
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "aurora", category: "fold")

    var body: some View {
        GeometryReader { proxy in
            let crease = proxy.reservedRegions(kind: .division).first(where: \.isActive)?.frame
            let found = resolve(crease: crease, size: proxy.size)
            Color.clear
                .onChange(of: found, initial: true) { _, new in
                    if new != posture {
                        Self.log.debug("posture \(String(describing: new), privacy: .public) open=\(partlyOpen) crease=\(String(describing: crease), privacy: .public)")
                        posture = new
                    }
                }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onHingeChange { _, new in
            partlyOpen = new.hinge?.status == .partiallyOpen
        }
    }

    private func resolve(crease: CGRect?, size: CGSize) -> FoldPosture {
        #if DEBUG
        if let forced = FoldPosture.forced(in: size) { return forced }
        #endif
        return partlyOpen ? FoldPosture.from(crease: crease) : .flat
    }
}

/// Two panes either side of the crease: side by side for a book, one above the other for a
/// laptop. Each pane ends at the crease; nothing is drawn on it.
struct CreaseSplit<First: View, Second: View>: View {
    let crease: CGRect
    @ViewBuilder var first: First
    @ViewBuilder var second: Second

    var body: some View {
        GeometryReader { geo in
            let frame = geo.frame(in: .global)
            if crease.height > crease.width {
                HStack(spacing: 0) {
                    first.frame(width: max(0, crease.minX - frame.minX))
                    Color.clear.frame(width: crease.width)
                    second.frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    first.frame(height: max(0, crease.minY - frame.minY))
                    Color.clear.frame(height: crease.height)
                    second.frame(maxHeight: .infinity)
                }
            }
        }
    }
}
