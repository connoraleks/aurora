import UIKit

/// The camera in the iPhone Duo's outer (folded) screen, and how the reader keeps out from
/// under it.
///
/// Folded, the Duo has no top safe area. Its status bar is an 84pt column down the right
/// edge with the camera at the top, and iOS only counts that column as unsafe while the
/// status bar shows. The reader hides the status bar while you read, so the safe area then
/// says the whole screen is free, and the first line of a page ran under the camera
/// (Connor, 2026-12-16).
///
/// iOS doesn't say where the camera is (as with the Dynamic Island), so the corner comes
/// from the Duo itself: the camera sits about 48pt down and about 47pt in from the right
/// edge (the clock under it is centred about 104pt down). `-showFrontCamera` in a debug
/// build tints the corner, to check it against the real camera on the phone.
enum DuoFrontCamera {
    /// The side of the square corner to keep clear: the camera's centre plus its housing,
    /// with room to spare for a measurement that came from screenshots.
    static let reach: CGFloat = 74
    /// Between the camera's corner and the nearest line of text.
    static let gap: CGFloat = 6

    /// The corner of a full-screen window the camera takes, in the window's coordinates.
    /// nil unless the phone is folded.
    static func corner(window: CGSize, fold: FoldState, orientation: UIInterfaceOrientation) -> CGRect? {
        guard fold == .folded else { return nil }
        let size = CGSize(width: reach, height: reach)
        switch orientation {
        case .landscapeRight:
            // The top of the phone points left: its top-right corner is the screen's top left.
            return CGRect(origin: .zero, size: size)
        case .landscapeLeft:
            // The top of the phone points right: the corner is the screen's bottom right.
            return CGRect(origin: CGPoint(x: window.width - reach, y: window.height - reach), size: size)
        case .portraitUpsideDown:
            return CGRect(origin: CGPoint(x: 0, y: window.height - reach), size: size)
        default:
            return CGRect(origin: CGPoint(x: window.width - reach, y: 0), size: size)
        }
    }

    /// The page's top and bottom margins, grown where needed so no line of text sits level
    /// with the camera. `side` is the margin either side of the text; a page whose side
    /// margins already clear the camera keeps its margins.
    static func margins(
        top: CGFloat,
        bottom: CGFloat,
        side: CGFloat,
        bounds: CGSize,
        camera: CGRect?
    ) -> (top: CGFloat, bottom: CGFloat) {
        guard let camera, camera.maxX > side, camera.minX < bounds.width - side else { return (top, bottom) }
        if camera.midY < bounds.height / 2 {
            return (max(top, (camera.maxY + gap).rounded()), bottom)
        }
        return (top, max(bottom, (bounds.height - camera.minY + gap).rounded()))
    }

    /// How far in from the trailing edge something pinned to the top-right corner (the
    /// bookmark ribbon) goes, so it sits beside the camera instead of under it.
    static func topTrailingInset(_ natural: CGFloat, bounds: CGSize, camera: CGRect?) -> CGFloat {
        guard let camera, camera.minY < reach, camera.maxX > bounds.width - reach else { return natural }
        return max(natural, bounds.width - camera.minX + gap)
    }

    /// The camera's corner right now, in the coordinates of the app's key window.
    @MainActor
    static func current() -> (corner: CGRect, window: CGSize)? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first else { return nil }
        return current(in: window)
    }

    /// The camera's corner right now, in this window's coordinates.
    @MainActor
    static func current(in window: UIWindow) -> (corner: CGRect, window: CGSize)? {
        guard let scene = window.windowScene else { return nil }
        let size = window.bounds.size
        let fold = FoldDetector.state(
            window: size,
            screen: scene.screen.bounds.size,
            isPhone: UIDevice.current.userInterfaceIdiom == .phone,
            deviceFolds: FoldDetector.deviceFolds
        )
        guard let corner = corner(window: size, fold: fold, orientation: scene.effectiveGeometry.interfaceOrientation) else {
            return nil
        }
        return (corner, size)
    }

    #if DEBUG
    /// `-showFrontCamera`: tint the corner the reader keeps clear.
    static let showsCorner = ProcessInfo.processInfo.arguments.contains("-showFrontCamera")
    #endif
}
