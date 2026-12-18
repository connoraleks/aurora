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
        let host = UIHostingController(rootView: ShareView(model: model) { [weak self] in self?.close() })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        Task { @MainActor in
            await model.run(image: await Self.loadImage(from: providers))
            // A save needs no reading: close by itself shortly after.
            if model.result?.kind == .saved || model.result?.kind == .alreadyThere {
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                close()
            }
        }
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
    @Published private(set) var result: AudibleShare.Result?
    @Published private(set) var cover: UIImage?

    func run(image: CGImage?) async {
        guard let image else {
            finish(.init(kind: .problem, title: "No picture came through",
                         message: "Share a screenshot of Audible's player to Book Worms."))
            return
        }
        let text = await ScreenText.recognize(in: image)
        switch AudibleShare.plan(text: text, snapshot: WidgetStore.read()) {
        case .show(let result):
            finish(result)
        case .log(let entryId, let place):
            guard var snapshot = WidgetStore.read(),
                  let log = AudibleShare.apply(place, to: entryId, in: &snapshot) else {
                finish(.init(kind: .problem, title: "Couldn't save your place", message: "Open Book Worms and try again."))
                return
            }
            let title = snapshot.reading.first { $0.id == entryId }?.title ?? "Book Worms"
            WidgetStore.write(snapshot, force: true)
            WidgetStore.writePending(WidgetStore.readPending() + [log])
            WidgetCenter.shared.reloadAllTimelines()
            WidgetActions.freshAuth = { await ShareSession.freshAuth() }
            await WidgetActions.flush()
            let waiting = WidgetStore.readPending().contains { $0.id == log.id }
            finish(AudibleShare.saved(place, title: title, entryId: entryId, waiting: waiting))
        }
    }

    private func finish(_ result: AudibleShare.Result) {
        if let id = result.entryId, let file = WidgetStore.read()?.reading.first(where: { $0.id == id })?.coverFile {
            cover = WidgetStore.coverImage(file, maxPixels: 400)
        }
        self.result = result
    }
}

struct ShareView: View {
    @ObservedObject var model: ShareModel
    var done: () -> Void

    /// Book Worms' accent (Theme.accent in the app).
    private let accent = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0xF0 / 255, green: 0xB7 / 255, blue: 0x68 / 255, alpha: 1)
        : UIColor(red: 0xA2 / 255, green: 0x4B / 255, blue: 0x26 / 255, alpha: 1) })

    var body: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 0)
            if let result = model.result {
                resultView(result)
            } else {
                ProgressView()
                    .controlSize(.large)
                Text("Reading your screenshot…")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(action: done) {
                Text("Done")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
        }
        .padding(24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .animation(.easeOut(duration: 0.2), value: model.result)
    }

    @ViewBuilder private func resultView(_ result: AudibleShare.Result) -> some View {
        VStack(spacing: 14) {
            if let cover = model.cover {
                Image(uiImage: cover)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .shadow(radius: 8, y: 4)
                    .accessibilityHidden(true)
            }
            Image(systemName: icon(result.kind))
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(result.kind == .problem ? Color.orange : accent)
                .accessibilityHidden(true)
            Text(result.title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(result.message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func icon(_ kind: AudibleShare.Result.Kind) -> String {
        switch kind {
        case .saved, .alreadyThere: "checkmark.circle.fill"
        case .problem: "exclamationmark.triangle.fill"
        }
    }
}
