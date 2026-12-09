import ReadiumNavigator
import ReadiumShared
import SwiftUI
import UIKit

/// Hosts Readium's EPUB navigator inside SwiftUI and reports locations back to the model.
struct NavigatorContainer: UIViewControllerRepresentable {
    let publication: Publication
    let model: ReaderModel
    var onTapCenter: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, onTapCenter: onTapCenter)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        do {
            let navigator = try EPUBNavigatorViewController(
                publication: publication,
                initialLocation: model.initialLocation,
                config: .init(preferences: model.epubPreferences)
            )
            navigator.delegate = context.coordinator
            model.navigator = navigator
            context.coordinator.attach(to: navigator)
            return navigator
        } catch {
            let fallback = UIViewController()
            let label = UILabel()
            label.text = "This book couldn't be displayed."
            label.textAlignment = .center
            label.numberOfLines = 0
            fallback.view = label
            return fallback
        }
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, EPUBNavigatorDelegate {
        private let model: ReaderModel
        private let onTapCenter: () -> Void
        private let pageTurner = DirectionalNavigationAdapter()
        private var tapToken: InputObservableToken?

        init(model: ReaderModel, onTapCenter: @escaping () -> Void) {
            self.model = model
            self.onTapCenter = onTapCenter
        }

        func attach(to navigator: EPUBNavigatorViewController) {
            // Edge taps and arrow keys turn pages; a tap anywhere else toggles the controls.
            pageTurner.bind(to: navigator)
            tapToken = navigator.addObserver(.tap { [weak self] _ in
                self?.onTapCenter()
                return true
            })
        }

        func navigator(_ navigator: Navigator, locationDidChange locator: Locator) {
            model.locationChanged(locator)
        }

        func navigator(_ navigator: Navigator, presentError error: NavigatorError) {}
    }
}
