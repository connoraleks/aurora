import PassKit
import SwiftUI

/// Apple's own "Add to Apple Wallet" button for your library card, and what it does. The
/// website makes and signs the card; the system's sheet shows it and adds it.
struct WalletCardButton: View {
    let api: AuroraAPI
    @State private var card: Card?
    @State private var isMaking = false
    @State private var error: String?

    private struct Card: Identifiable {
        let id = UUID()
        let pass: PKPass
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                AddPassButton { Task { await make() } }
                    .frame(height: 50)
                    .frame(maxWidth: 320)
                    .opacity(isMaking ? 0.4 : 1)
                    .allowsHitTesting(!isMaking)
                if isMaking { ProgressView() }
            }
            .frame(maxWidth: .infinity)
            Text(WalletCard.note)
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(Theme.danger)
            }
        }
        .sheet(item: $card) { AddPassesSheet(pass: $0.pass).ignoresSafeArea() }
    }

    private func make() async {
        guard !isMaking else { return }
        isMaking = true
        error = nil
        do {
            card = Card(pass: try PKPass(data: try await api.walletCard()))
        } catch {
            self.error = WalletCard.failed
            UIAccessibility.post(notification: .announcement, argument: WalletCard.failed)
        }
        isMaking = false
    }
}

/// Apple asks apps to use its button as it is rather than draw one.
private struct AddPassButton: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> PKAddPassButton {
        let button = PKAddPassButton(addPassButtonStyle: .black)
        button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: PKAddPassButton, context: Context) { context.coordinator.action = action }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    @MainActor
    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func tapped() { action() }
    }
}

/// The system's sheet that shows a pass and adds it.
private struct AddPassesSheet: UIViewControllerRepresentable {
    let pass: PKPass
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIViewController {
        // Nil only where passes can't be added, and the button isn't shown there.
        guard let controller = PKAddPassesViewController(pass: pass) else { return UIViewController() }
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator { dismiss() } }

    final class Coordinator: NSObject, PKAddPassesViewControllerDelegate {
        let done: () -> Void
        init(done: @escaping () -> Void) { self.done = done }
        func addPassesViewControllerDidFinish(_ controller: PKAddPassesViewController) { done() }
    }
}
