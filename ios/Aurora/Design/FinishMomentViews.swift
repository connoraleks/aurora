import SwiftUI

/// The stamp itself: two rings, FINISHED across the middle and the day under it, in the
/// theme's accent on a disc of the page's own color, so it reads over whatever is behind it.
struct FinishStampView: View {
    /// "DEC 17, 2026"
    let date: String
    var size: CGFloat = 184

    var body: some View {
        ZStack {
            Circle().fill(Theme.bg.opacity(0.96))
            Circle().strokeBorder(Theme.accent, lineWidth: size * 0.02).padding(size * 0.03)
            Circle().strokeBorder(Theme.accent, lineWidth: 1.5).padding(size * 0.09)
            VStack(spacing: size * 0.035) {
                Image(systemName: "book")
                    .font(.system(size: size * 0.12, weight: .semibold))
                Rectangle().frame(width: size * 0.62, height: 1.5)
                // A fixed size on purpose: the stamp is a picture, not reading text.
                Text("FINISHED")
                    .font(.system(size: size * 0.14, weight: .heavy))
                    .tracking(size * 0.012)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: size * 0.62)
                Rectangle().frame(width: size * 0.62, height: 1.5)
                Text(date)
                    .font(.system(size: size * 0.065, weight: .bold))
                    .tracking(1.5)
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.accent)
            .offset(y: -size * 0.02)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(-10))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
        .accessibilityHidden(true)
    }
}

/// Confetti falling the height of the screen once `falling` is set: the same pieces every time.
private struct ConfettiShower: View {
    let falling: Bool
    private let pieces = ConfettiPiece.shower()

    private func color(_ tone: Int) -> AnyShapeStyle {
        switch tone {
        case 0: AnyShapeStyle(Theme.accent)
        case 1: AnyShapeStyle(.pagePrimary)
        case 2: AnyShapeStyle(Theme.success)
        default: AnyShapeStyle(Theme.inkMuted)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ForEach(pieces) { piece in
                RoundedRectangle(cornerRadius: 1)
                    .fill(color(piece.tone))
                    .frame(width: piece.size, height: (piece.size * 1.6).rounded())
                    .rotationEffect(.degrees(falling ? piece.turn : 0))
                    .position(
                        x: proxy.size.width * piece.left / 100 + (falling ? piece.drift : 0),
                        y: falling ? proxy.size.height + 40 : -40
                    )
                    .animation(.timingCurve(0.3, 0.5, 0.6, 1, duration: piece.duration).delay(piece.delay), value: falling)
            }
        }
    }
}

/// One playing of the moment: the stamp presses on, holds and fades; confetti falls behind it.
/// With Reduce Motion the stamp fades in and out in place and there is no confetti.
private struct FinishMomentPlaying: View {
    let play: FinishMoment.Play
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed = false
    @State private var leaving = false

    var body: some View {
        ZStack {
            if play.style == .confetti, !reduceMotion { ConfettiShower(falling: pressed) }
            FinishStampView(date: play.date)
                .scaleEffect(reduceMotion || pressed ? 1 : 1.7)
                .rotationEffect(.degrees(reduceMotion || pressed ? 0 : -14))
                .opacity(pressed && !leaving ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.25) : .spring(response: 0.3, dampingFraction: 0.6)) { pressed = true }
            withAnimation(.easeIn(duration: 0.45).delay(play.style.seconds - 0.45)) { leaving = true }
        }
    }
}

/// Draws the finish moment over a screen while one plays. It takes no taps and VoiceOver
/// skips it (the moment is announced in words).
private struct FinishMomentOverlay: ViewModifier {
    /// A sheet in front of the app's root: while it is open it draws the moment and the
    /// root doesn't, so a sheet that leaves the root in view never shows two stamps.
    let inSheet: Bool
    private var moment = FinishMoment.shared

    init(inSheet: Bool) { self.inSheet = inSheet }

    func body(content: Content) -> some View {
        content
            .overlay {
                if let play = moment.playing, inSheet || moment.sheets == 0 {
                    FinishMomentPlaying(play: play)
                        .id(play.id)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onAppear { if inSheet { moment.sheetOpened() } }
            .onDisappear { if inSheet { moment.sheetClosed() } }
    }
}

extension View {
    /// Shows the reader's finish moment over this screen: the app's root, and (with
    /// `inSheet`) a sheet that can play one itself (Settings, for "See it again").
    func showsFinishMoment(inSheet: Bool = false) -> some View { modifier(FinishMomentOverlay(inSheet: inSheet)) }
}
