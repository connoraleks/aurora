import SwiftUI
import UIKit

/// The next issue of the series, offered once this one is read (Panels' "Next Up").
struct ComicNextUp {
    let title: String
    /// "24 pages", or "Continue at 40%".
    let detail: String
    let cover: UIImage?
    let open: () -> Void
}

/// The card after the last page: the next issue's cover and one tap to read it.
struct ComicNextUpCard: View {
    let next: ComicNextUp

    var body: some View {
        let store = AppThemeStore.shared
        VStack(spacing: 12) {
            Text("NEXT UP")
                .font(.caption.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.6))
            Button(action: next.open) {
                HStack(spacing: 14) {
                    cover
                    VStack(alignment: .leading, spacing: 4) {
                        Text(next.title)
                            .font(Theme.display(18))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(next.detail)
                            .font(.footnote)
                            .foregroundStyle(store.barTint == nil ? .white.opacity(0.65) : Theme.inkMuted)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "play.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(store.accentInk ?? Color(red: 0.11, green: 0.09, blue: 0.07))
                        .frame(width: 44, height: 44)
                        .background(store.accent ?? Color(red: 0.96, green: 0.93, blue: 0.86), in: Circle())
                }
                .padding(14)
                .background(store.barTint ?? Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 0.5))
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next up: \(next.title). \(next.detail)")
            .accessibilityHint("Opens the next issue")
        }
        .frame(maxWidth: 380)
        .padding(.horizontal, 20)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var cover: some View {
        if let image = next.cover {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 62, height: 94)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.white.opacity(0.12))
                .frame(width: 62, height: 94)
                .overlay(Image(systemName: "book.closed").foregroundStyle(.white.opacity(0.5)))
        }
    }
}

/// The Next Up card as a UIKit view, sized to fit a given width.
@MainActor
enum ComicNextUpHost {
    static func make(_ next: ComicNextUp) -> UIHostingController<ComicNextUpCard> {
        let host = UIHostingController(rootView: ComicNextUpCard(next: next))
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []
        return host
    }

    static func height(of host: UIHostingController<ComicNextUpCard>, width: CGFloat) -> CGFloat {
        ceil(host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }
}

/// The page after the last one when turning pages: the Next Up card on black.
final class ComicEndController: UIViewController {
    private let host: UIHostingController<ComicNextUpCard>

    init(next: ComicNextUp) {
        host = ComicNextUpHost.make(next)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = min(view.bounds.width, 420)
        let height = ComicNextUpHost.height(of: host, width: width)
        host.view.frame = CGRect(
            x: (view.bounds.width - width) / 2,
            y: (view.bounds.height - height) / 2,
            width: width,
            height: height
        ).integral
    }

    /// Whether a touch is on the card (its button takes it; the reader's taps stay out).
    func isOnCard(_ touch: UITouch) -> Bool {
        host.view.bounds.contains(touch.location(in: host.view))
    }
}
