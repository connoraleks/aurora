import SwiftUI

/// How things move, in one place, so the app moves the same way everywhere.
///
/// Five kinds of motion, and nothing else:
/// - `settle`: something arrives, leaves or changes place (a card closing, a row going away).
/// - `fill`: an amount grows or shrinks (a progress bar, a ring).
/// - a number rolls to its new value (`rollsNumber`).
/// - an icon changes into another in place (`swapsSymbol`): play into pause, plus into a check.
/// - `pulse`: a page's loading shapes breathe until the page arrives (`LoadingPanels`).
///
/// All of them stand still with Reduce Motion on: the new state just shows.
enum Motion {
    static let settle: Animation = .snappy(duration: 0.3)
    static let fill: Animation = .easeOut(duration: 0.5)
    /// The website's `animate-pulse`: two seconds there and back.
    static let pulse: Animation = .easeInOut(duration: 1).repeatForever(autoreverses: true)

    /// Runs a change with the settle motion, or at once with Reduce Motion on. The change has to
    /// happen inside `change`: an `inout` argument is only written back after this returns, and
    /// then nothing moves.
    @discardableResult
    @MainActor static func run<Result>(_ change: () -> Result) -> Result {
        UIAccessibility.isReduceMotionEnabled ? change() : withAnimation(settle, change)
    }

    /// The same, for a change something waits on (a sheet that opens once a row has slid shut):
    /// `completion` runs when the change has settled, or right after it with Reduce Motion on.
    @MainActor static func run(_ change: () -> Void, completion: @escaping () -> Void) {
        if UIAccessibility.isReduceMotionEnabled {
            change()
            completion()
        } else {
            withAnimation(settle, change, completion: completion)
        }
    }
}

private struct RollsNumber<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : Motion.settle, value: value)
    }
}

private struct Settles<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : Motion.settle, value: value)
    }
}

private struct Fills<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : Motion.fill, value: value)
    }
}

/// The icon draws out and the new one draws in, as the system's own play and pause buttons do.
private struct SwapsSymbol<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            .animation(reduceMotion ? nil : Motion.settle, value: value)
    }
}

/// A small pop each time `trigger` changes, for a mark the reader just gave (a cheer, a reaction).
private struct Pops<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.phaseAnimator([0, 1, 2], trigger: trigger) { view, phase in
                view.scaleEffect(phase == 1 ? 1.3 : 1)
            } animation: { _ in
                .spring(duration: 0.22, bounce: 0.45)
            }
        }
    }
}

extension View {
    /// The digits of a number roll to the new value instead of snapping. Put it on the `Text`.
    func rollsNumber<Value: Equatable>(_ value: Value) -> some View { modifier(RollsNumber(value: value)) }

    /// Whatever arrives, leaves or changes place when `value` changes settles there (a bar
    /// coming up over the tabs, a step of a form). `Motion.run` for a change made in code.
    func settles<Value: Equatable>(on value: Value) -> some View { modifier(Settles(value: value)) }

    /// An amount (a bar's width, a ring's arc) grows or shrinks to its new value.
    func fills<Value: Equatable>(_ value: Value) -> some View { modifier(Fills(value: value)) }

    /// An icon that changes in place morphs into the new one. Put it on the `Image`, with what
    /// decides the icon (its name will do).
    func swapsSymbol<Value: Equatable>(_ value: Value) -> some View { modifier(SwapsSymbol(value: value)) }

    /// A small pop each time `trigger` changes.
    func pops<Trigger: Equatable>(on trigger: Trigger) -> some View { modifier(Pops(trigger: trigger)) }
}

