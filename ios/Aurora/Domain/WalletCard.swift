import Foundation

/// The words around the library card in Apple Wallet. The website makes and signs the card
/// itself (src/domain/wallet-card.ts, whose wording these match).
enum WalletCard {
    /// Under the button.
    static let note = "Adds a copy of your card to Apple Wallet: your name, your books read, your latest finishes as spines, and a code friends can scan to open your page. Private books stay off. Add it again to bring it up to date."
    static let failed = "Your card couldn't be made. Try again."
}
