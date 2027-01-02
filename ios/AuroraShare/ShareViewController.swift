import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WidgetKit

/// Book Worms in the Share sheet: share a screenshot of Audible's player (from the screenshot
/// preview, or later from Photos) and Book Worms saves your place in that audiobook. The picture
/// is read on the phone (Vision) and never uploaded or kept; only the place is saved.
/// Replaces the Shortcuts route for most people (Connor, 2026-12-18): no shortcut to build, and
/// no flash or Audible share pop-up from a screenshot taken by Shortcuts.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        model.close = { [weak self] in self?.close() }
        let host = UIHostingController(rootView: ShareView(model: model))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        Task { @MainActor in await model.run(image: await Self.loadImage(from: providers)) }
    }

    private var closed = false

    private func close() {
        guard !closed else { return }
        closed = true
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }

    /// The shared picture, however the sharing app hands it over (data, a file, or an image).
    private static func loadImage(from providers: [NSItemProvider]) async -> CGImage? {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) else { return nil }
        let data: Data? = await withCheckedContinuation { done in
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in done.resume(returning: data) }
        }
        if let data, let image = UIImage(data: data)?.cgImage { return image }
        guard let item = try? await provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) else { return nil }
        if let image = item as? UIImage { return image.cgImage }
        if let url = item as? URL, let data = try? Data(contentsOf: url) { return UIImage(data: data)?.cgImage }
        if let data = item as? Data { return UIImage(data: data)?.cgImage }
        return nil
    }
}

@MainActor
final class ShareModel: ObservableObject {
    @Published private(set) var screen = AudibleShareView.Screen.reading
    @Published private(set) var cover: UIImage?
    var close: () -> Void = {}

    /// The log just saved, for its Undo, and the book a question is about.
    private var saved: WidgetLog?
    private var asking: (entryId: UUID, place: AudibleLog.Place)?
    private var closing: Task<Void, Never>?

    func run(image: CGImage?) async {
        guard let image else {
            show(.init(kind: .problem, title: "No picture came through",
                       message: "Share a screenshot of Audible's player to Book Worms."))
            return
        }
        let text = await ScreenText.recognize(in: image)
        await follow(AudibleShare.plan(text: text, snapshot: WidgetStore.read()))
    }

    func act(_ action: AudibleShareView.Action) {
        closing?.cancel()
        switch action {
        case .done:
            close()
        case .pick(let choice):
            guard let snapshot = WidgetStore.read() else { return show(AudibleShare.gone) }
            screen = .saving
            Task { await follow(AudibleShare.picked(choice, snapshot: snapshot)) }
        case .moveBack:
            guard let asking else { return }
            screen = .saving
            Task { await save(asking.place, to: asking.entryId) }
        case .keep:
            guard let asking, let book = book(asking.entryId) else { return close() }
            show(AudibleShare.kept(title: book.title, percent: book.percent, entryId: book.id))
        case .undo:
            guard let saved else { return }
            self.saved = nil
            guard WidgetActions.takeBack(saved.id), let book = book(saved.shelfEntryId) else { return show(AudibleShare.gone) }
            show(AudibleShare.undone(title: book.title, percent: book.percent, entryId: book.id), closes: false)
            Task {
                // Off the server too before the sheet goes; offline it waits for the app.
                await WidgetActions.flush()
                closes(after: 1.8)
            }
        }
    }

    private func follow(_ plan: AudibleShare.Plan) async {
        switch plan {
        case .show(let result):
            show(result)
        case .which(let choices):
            screen = .which(choices.compactMap { choice in
                book(choice.id).map { .init(choice: choice, title: $0.title, cover: WidgetStore.coverImage($0.coverFile, maxPixels: 200)) }
            })
        case .earlier(let entryId, let place):
            guard let book = book(entryId) else { return show(AudibleShare.gone) }
            asking = (entryId, place)
            cover = WidgetStore.coverImage(book.coverFile, maxPixels: 400)
            screen = .earlier(title: book.title, place: place, percent: book.percent)
        case .log(let entryId, let place):
            await save(place, to: entryId)
        }
    }

    private func save(_ place: AudibleLog.Place, to entryId: UUID) async {
        guard var snapshot = WidgetStore.read(), let log = AudibleShare.apply(place, to: entryId, in: &snapshot) else {
            return show(AudibleShare.gone)
        }
        let title = snapshot.reading.first { $0.id == entryId }?.title ?? "Book Worms"
        WidgetStore.write(snapshot, force: true)
        WidgetStore.writePending(WidgetStore.readPending() + [log])
        WidgetCenter.shared.reloadAllTimelines()
        WidgetActions.freshAuth = { await ShareSession.freshAuth() }
        await WidgetActions.flush()
        let waiting = WidgetStore.readPending().contains { $0.id == log.id }
        saved = log
        show(AudibleShare.saved(place, title: title, entryId: entryId, waiting: waiting))
    }

    private func show(_ result: AudibleShare.Result, closes: Bool = true) {
        cover = result.entryId.flatMap(book).flatMap { WidgetStore.coverImage($0.coverFile, maxPixels: 400) }
        screen = .result(result, canUndo: result.kind == .saved && saved != nil)
        guard closes else { return }
        switch result.kind {
        // Long enough to read it and reach Undo.
        case .saved: self.closes(after: 5)
        case .alreadyThere: self.closes(after: 1.8)
        case .problem: break
        }
    }

    /// The sheet goes by itself, unless VoiceOver is still reading it out.
    private func closes(after seconds: Double) {
        guard !UIAccessibility.isVoiceOverRunning else { return }
        closing?.cancel()
        closing = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { close() }
        }
    }

    private func book(_ id: UUID) -> WidgetSnapshot.Book? { WidgetStore.read()?.reading.first { $0.id == id } }
}

struct ShareView: View {
    @ObservedObject var model: ShareModel

    var body: some View {
        AudibleShareView(screen: model.screen, cover: model.cover, act: model.act)
    }
}
