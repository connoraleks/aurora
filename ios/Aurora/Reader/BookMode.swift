import SwiftUI
import UIKit

/// Book mode on a foldable (the iPhone Duo): a book opened folded shows its cover, unfolding
/// opens it to the reader's page, and folding mid-read closes it again (saving the place and
/// the sitting), like a paper book.
enum FoldState: Equatable {
    case folded
    case unfolded
    /// Not a foldable, or a window this can't read (a window sharing the screen, say).
    case unknown
}

enum FoldDetector {
    private static let foldsKey = "reader.deviceFolds"

    /// Model identifiers known to fold, so book mode works the first time, before the phone
    /// has been seen unfolded. (iPhone19,4 is the Duo this was built on.)
    private static let foldingModels: Set<String> = ["iPhone19,4"]

    /// Whether this phone folds: a known model, or seen unfolded before.
    static var deviceFolds: Bool {
        UserDefaults.standard.bool(forKey: foldsKey) || foldingModels.contains(modelIdentifier)
    }

    /// Reads the fold from the window and the screen it's on.
    ///
    /// No iPhone screen is 500 pt across its short side except the Duo's inner one (the
    /// biggest phones are 440), so a window that big is unfolded. Folded means a phone that
    /// folds, showing a full-screen window smaller than that. Anything else is `.unknown`,
    /// so a narrow window beside another app never reads as folded.
    static func state(window: CGSize, screen: CGSize, isPhone: Bool, deviceFolds: Bool) -> FoldState {
        guard isPhone, window.width > 0, window.height > 0 else { return .unknown }
        if min(window.width, window.height) >= 500 { return .unfolded }
        let fills = (abs(window.width - screen.width) < 2 && abs(window.height - screen.height) < 2)
            || (abs(window.width - screen.height) < 2 && abs(window.height - screen.width) < 2)
        guard fills, deviceFolds else { return .unknown }
        return .folded
    }

    /// The fold right now, from the app's key window.
    @MainActor
    static func current() -> FoldState {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first,
              let scene = window.windowScene else { return .unknown }
        let state = state(
            window: window.bounds.size,
            screen: scene.screen.bounds.size,
            isPhone: UIDevice.current.userInterfaceIdiom == .phone,
            deviceFolds: deviceFolds
        )
        if state == .unfolded { UserDefaults.standard.set(true, forKey: foldsKey) }
        return state
    }

    private static let modelIdentifier: String = {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }()
}

/// What book mode shows over the pages.
enum BookCoverState: Equatable {
    /// The book was opened folded.
    case opened
    /// Folded mid-read: the book closed on this sitting.
    case closed(ReadingSession?)
    /// Unfolding: the cover swings open onto the page.
    case opening
}

enum BookModeText {
    /// "Chapter 14 · page 212 of 480 · 44%", leaving out what isn't known yet.
    static func place(chapter: String?, bookPage: Int?, bookPageCount: Int?, percent: Double) -> String {
        var parts: [String] = []
        if let chapter, !chapter.isEmpty { parts.append(chapter) }
        if let bookPage, let bookPageCount, bookPageCount > 0 {
            parts.append("page \(min(bookPage + 1, bookPageCount)) of \(bookPageCount)")
        }
        parts.append("\(Int(min(100, max(0, percent)).rounded(.down)))%")
        return parts.joined(separator: " · ")
    }

    /// What the closed book says about the sitting it just ended.
    static func sitting(_ sitting: ReadingSession?, bookPageCount: Int?) -> String {
        guard let sitting, sitting.seconds >= 30 || sitting.percentRead > 0 else { return "Your place is saved" }
        let minutes = max(1, Int((sitting.seconds / 60).rounded()))
        if let bookPageCount, bookPageCount > 0 {
            let pages = Int((sitting.percentRead / 100 * Double(bookPageCount)).rounded())
            if pages > 0 {
                return "Saved · \(pages) \(pages == 1 ? "page" : "pages") in \(minutes) min"
            }
        }
        return "Saved · \(minutes) min reading"
    }
}

/// The closed book: its cover, where the reader is, and how to open it.
struct BookCoverScreen: View {
    let title: String
    let author: String?
    let cover: UIImage?
    let place: String
    let percent: Double
    /// Set when the book closed on a sitting (folded mid-read).
    let sittingText: String?
    let onReadHere: () -> Void
    let onClose: () -> Void

    var body: some View {
        GeometryReader { geo in
            let coverWidth = min(geo.size.width * 0.62, (geo.size.height - 230) / 1.5, 300)
            VStack(spacing: 0) {
                Spacer(minLength: 12)
                BookCoverView(title: title, author: author, image: cover, width: max(120, coverWidth))
                    .shadow(color: .black.opacity(0.55), radius: 24, y: 16)
                    .accessibilityHidden(true)
                Text(title)
                    .font(Theme.display(21))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.top, 20)
                Text(place)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.top, 4)
                ProgressView(value: min(100, max(0, percent)), total: 100)
                    .tint(Theme.accent)
                    .frame(width: 200)
                    .padding(.top, 10)
                    .accessibilityHidden(true)
                if let sittingText {
                    Label(sittingText, systemImage: "checkmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.success)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Theme.success.opacity(0.14), in: Capsule())
                        .padding(.top, 16)
                }
                HStack(spacing: 10) {
                    if sittingText == nil {
                        Label("Unfold to read", systemImage: "book")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.primaryInk)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(Theme.primary, in: Capsule())
                            .accessibilityHidden(true)
                        Button("Read here", action: onReadHere)
                            .buttonStyle(.pillSecondary)
                    } else {
                        Button("Keep reading here", action: onReadHere)
                            .buttonStyle(.pillSecondary)
                        Button("Done", action: onClose)
                            .buttonStyle(.pillSecondary)
                    }
                }
                .padding(.top, 18)
                Spacer(minLength: 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 16)
        }
        .foregroundStyle(Theme.ink)
        .background(AmbientBackground(cover: cover).ignoresSafeArea())
        .contentShape(Rectangle())
        // Swiping the cover aside opens the book here, like turning it over.
        .gesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                if value.translation.width < -60, abs(value.translation.height) < 80 { onReadHere() }
            }
        )
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Read here", onReadHere)
    }
}

/// Unfolding: the cover swings open on the hinge, showing the page under it. Unfolded and
/// sideways the cover is the right-hand page, hinged in the middle; held upright it covers
/// the screen, hinged at the left edge.
struct BookCoverSwing: View {
    let cover: UIImage?
    let title: String
    let author: String?
    let onFinished: () -> Void
    @State private var open = false

    static let duration: TimeInterval = 0.7

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let pageWidth = wide ? geo.size.width / 2 : geo.size.width
            let height = geo.size.height
            ZStack(alignment: .topLeading) {
                Color.black.opacity(open ? 0 : 0.35)
                BookCoverView(title: title, author: author, image: cover, width: pageWidth)
                    .frame(width: pageWidth, height: height)
                    .clipped()
                    .overlay(Color.black.opacity(open ? 0.45 : 0))
                    .rotation3DEffect(
                        .degrees(open ? -100 : 0),
                        axis: (x: 0, y: 1, z: 0),
                        anchor: .leading,
                        perspective: 0.45
                    )
                    .opacity(open ? 0 : 1)
                    .offset(x: wide ? pageWidth : 0)
            }
            .frame(width: geo.size.width, height: height, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.easeInOut(duration: Self.duration)) { open = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration) { onFinished() }
        }
    }
}
