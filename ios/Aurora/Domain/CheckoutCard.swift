import Foundation

/// The back of the library card: an old library's checkout card in its pocket, with a line for
/// each of the reader's latest finishes. The website draws it; this holds its words. Mirrors
/// CHECKOUT_CARD in src/domain/checkout-card.ts, whose test checks they match.
enum CheckoutCard {
    /// The two sides of a library card, where the picture is made.
    enum Side: String, CaseIterable, Identifiable {
        case front, back

        var id: String { rawValue }

        var label: String {
            switch self {
            case .front: "Front"
            case .back: "Back"
            }
        }
    }

    static let sides = "Side of the card"

    /// Under the picture.
    static func note(named: Bool) -> String {
        named
            ? "The back shows your name, your page's address and your latest finishes, each with its date and your stars. Private books stay off. Switch off your name to share it without."
            : "The back shows your latest finishes, each with its date and your stars. Private books stay off, and it doesn't name you."
    }

    /// Read out for the picture.
    static let alt = "The back of your library card, with your latest finishes stamped in, on a picture to share"

    static let fileName = "checkout-card.png"
}
