import SwiftUI

extension View {
    /// Keeps this part of a long page on the heap, so the page holds a pointer to it instead of
    /// the whole thing.
    ///
    /// SwiftUI builds a page as one value with every part of it stored inside, and each function
    /// that puts the page together keeps copies of that value on the stack. An iPhone's main
    /// thread has 1 MB of stack (a Mac's simulator has 8 MB, so it never shows there): the book
    /// page outgrew it on 2026-12-24 and crashed on a real phone. A page made of many cards boxes
    /// each one; `StackUseTests` measures what is left.
    ///
    /// The part keeps its state and still animates, as long as it is always the same type of view.
    func boxed() -> AnyView { AnyView(self) }
}
