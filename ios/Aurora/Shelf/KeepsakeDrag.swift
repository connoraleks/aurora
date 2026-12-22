import SwiftUI
import UniformTypeIdentifiers

// Dragging keepsakes on your own bookcase (your Library and your profile), the way books are
// dragged: hold one and let it go between any two books, on this shelf or another. A bar shows
// where it will stand; on a shelf's title, or a folded shelf, it goes to the end. The website
// does the same (src/components/keepsake-dnd.tsx); where it lands is worked out by
// `ShelfLook.placing`.
//
// A keepsake has a type of its own, not a link like a book's, so nothing outside the bookcase
// takes it. The drop areas inside a shelf (a cover, a stack) sit in front of the shelf's own,
// so each of them passes a keepsake on to the shelf's KeepsakeTarget.

extension UTType {
    /// A keepsake being dragged (declared in Info.plist).
    static let auroraKeepsake = UTType(exportedAs: "com.connoraleks.aurora.keepsake")
}

/// The keepsake being dragged over a bookcase, and where it would land.
@MainActor @Observable
final class KeepsakeCarry {
    struct Mark: Equatable {
        let section: String
        /// The bar between two tiles, in the section's space; nil when it goes to the end of the shelf.
        let bar: CGRect?
    }

    private(set) var mark: Mark?
    /// Picked up last. iOS says when a drag starts but not when it ends, so this only counts
    /// while something of the keepsake's type is over the bookcase.
    @ObservationIgnored private(set) var keepsake: Keepsake?
    /// The drop area the drag is over: one it left can't clear the mark of the one it entered.
    @ObservationIgnored private var zone: AnyHashable?
    /// Where each tile was last drawn, by section, in the section's space.
    @ObservationIgnored var frames: [String: [ShelfLook.Tile: CGRect]] = [:]

    func pickUp(_ keepsake: Keepsake) {
        self.keepsake = keepsake
        show(nil, in: nil)
    }

    func show(_ new: Mark?, in zone: AnyHashable?) {
        self.zone = zone
        guard new != mark else { return }
        if new != nil { UISelectionFeedbackGenerator().selectionChanged() }
        mark = new
    }

    func leave(_ zone: AnyHashable) {
        if self.zone == zone { show(nil, in: nil) }
    }

    func letGo() -> Keepsake? {
        defer { keepsake = nil }
        show(nil, in: nil)
        return keepsake
    }
}

/// One shelf of your own bookcase, for the drop areas on it to hand a keepsake to.
@MainActor
struct KeepsakeTarget {
    let section: String
    /// The shelf as it is drawn, keepsakes among the books.
    let tiles: [ShelfLook.Tile]
    /// The room between two tiles; the bar stands in the middle of it.
    let gap: CGFloat
    /// Folded to its title: anywhere on it is the end of the shelf.
    let folded: Bool
    let look: ShelfLook
    let carry: KeepsakeCarry
    let move: (Keepsake, ShelfLook.Spot) -> Void

    /// The section's own space, which its tiles' frames are measured in.
    nonisolated static func space(_ section: String) -> String { "keepsakes-\(section)" }

    func carries(_ info: DropInfo) -> Bool { info.hasItemsConforming(to: [.auroraKeepsake]) }

    /// Over a tile, or (nil) anywhere else on the shelf.
    func hover(_ info: DropInfo, over tile: ShelfLook.Tile?, width: CGFloat = 0) {
        carry.show(landing(info.location, over: tile, width: width)?.mark, in: zone(tile))
    }

    func leave(_ tile: ShelfLook.Tile?) { carry.leave(zone(tile)) }

    func drop(_ info: DropInfo, over tile: ShelfLook.Tile?, width: CGFloat = 0) -> Bool {
        let landing = landing(info.location, over: tile, width: width)
        guard let keepsake = carry.letGo(), let landing else { return false }
        move(keepsake, landing.spot)
        return true
    }

    private func zone(_ tile: ShelfLook.Tile?) -> AnyHashable { [AnyHashable(section), AnyHashable(tile)] }

    private func landing(_ point: CGPoint, over tile: ShelfLook.Tile?, width: CGFloat) -> (spot: ShelfLook.Spot, mark: KeepsakeCarry.Mark)? {
        guard let keepsake = carry.keepsake else { return nil }
        let frames = carry.frames[section] ?? [:]
        var beside: (index: Int, after: Bool)?
        if let tile, let index = tiles.firstIndex(of: tile) {
            beside = (index, point.x >= width / 2)
        } else if !folded {
            // Between tiles, or in the empty end of a row: the nearest one. Above them is the title.
            let drawn = tiles.indices.filter { frames[tiles[$0]] != nil }
            let boxes = drawn.map { frames[tiles[$0]]! }
            if let top = boxes.map(\.minY).min(), point.y >= top - 8, let near = ShelfLook.nearestTile(boxes, to: point) {
                beside = (drawn[near.index], near.after)
            }
        }
        let at = beside.map { $0.index + ($0.after ? 1 : 0) } ?? tiles.count
        guard let spot = look.placing(keepsake, in: section, tiles: tiles, at: at) else { return nil }
        let bar = beside.flatMap { beside in
            frames[tiles[beside.index]].map { box in
                CGRect(x: (beside.after ? box.maxX + gap / 2 : box.minX - gap / 2) - 2, y: box.minY, width: 4, height: box.height)
            }
        }
        return (spot, KeepsakeCarry.Mark(section: section, bar: bar))
    }
}

extension View {
    /// Lets a keepsake of your own bookcase be picked up (nil: someone else's, it stays put).
    @ViewBuilder
    func keepsakeDrag(_ keepsake: Keepsake, carry: KeepsakeCarry?) -> some View {
        if let carry {
            onDrag {
                carry.pickUp(keepsake)
                let provider = NSItemProvider()
                provider.registerDataRepresentation(forTypeIdentifier: UTType.auroraKeepsake.identifier, visibility: .ownProcess) { done in
                    done(Data(keepsake.rawValue.utf8), nil)
                    return nil
                }
                return provider
            } preview: {
                KeepsakeView(keepsake: keepsake, decorative: true)
                    .frame(width: 76, height: 76 * max(keepsake.height, 0.6))
                    .padding(8)
            }
        } else {
            self
        }
    }

    /// Remembers where a tile stands on its shelf, for a keepsake let go beside it.
    @ViewBuilder
    func keepsakeFrame(_ tile: ShelfLook.Tile, on target: KeepsakeTarget?) -> some View {
        if let target {
            let section = target.section, carry = target.carry
            onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(KeepsakeTarget.space(section))) }) { frame in
                carry.frames[section, default: [:]][tile] = frame
            }
        } else {
            self
        }
    }

    /// A tile that takes nothing but keepsakes: another keepsake, or an empty series slot.
    func keepsakeNeighbor(_ tile: ShelfLook.Tile, on target: KeepsakeTarget?) -> some View {
        modifier(KeepsakeNeighbor(tile: tile, target: target))
    }
}

private struct KeepsakeNeighbor: ViewModifier {
    let tile: ShelfLook.Tile
    let target: KeepsakeTarget?
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        if let target {
            content
                .keepsakeFrame(tile, on: target)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
                .onDrop(of: [.auroraKeepsake], delegate: KeepsakeDropDelegate(target: target, tile: tile, width: width))
        } else {
            content
        }
    }
}

private struct KeepsakeDropDelegate: DropDelegate {
    let target: KeepsakeTarget
    let tile: ShelfLook.Tile
    let width: CGFloat

    func validateDrop(info: DropInfo) -> Bool { target.carries(info) }
    func dropEntered(info: DropInfo) { target.hover(info, over: tile, width: width) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        target.hover(info, over: tile, width: width)
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { target.leave(tile) }
    func performDrop(info: DropInfo) -> Bool { target.drop(info, over: tile, width: width) }
}

/// A touch area at least 44 points wide that grows to the right, for a keepsake squeezed
/// between a spine and the end of its row (never over the spine).
struct ReachRight: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: max(rect.width, 44), height: rect.height))
    }
}
