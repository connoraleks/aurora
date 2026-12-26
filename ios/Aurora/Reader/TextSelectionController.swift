import ReaderKit
import SwiftUI
import UIKit

/// Text selection in the paged reader.
///
/// Press and hold a word, then drag: the selection grows word by word from the word first
/// pressed. Lifting without dragging leaves that one word selected, ready to be dragged out to
/// a sentence. A finished selection has a handle at each end to adjust it by the letter, and a
/// menu: Copy, Look Up, Highlight (Unhighlight when every word already is), Share (for one word, Look Up opens the word sheet, with Save
/// word). When one of the reader's clubs is on this book, that menu is a panel with emoji and
/// Comment too (`SelectionPanel`). Tapping a saved highlight selects it, with a menu to
/// recolour or remove it.
///
/// Dragging beyond the last line of the page and holding there turns the page and carries
/// the selection on, so a passage can run over a page break (within a chapter).
///
/// The selection is a range of the chapter's rendered text, drawn in an overlay above the
/// pages (never in them, so page-curl pictures stay clean). The page controller owns the
/// gesture recognizers and calls in here; any page turn that isn't the selection's own
/// clears it.
@MainActor
final class TextSelectionController: NSObject, @MainActor UIEditMenuInteractionDelegate {
    struct Selection: Equatable {
        var chapter: Int
        /// Rendered offsets in the chapter's text.
        var range: NSRange
        /// The saved highlight this selection is showing, when it came from tapping one.
        var highlight: UUID?
        /// The highlight's ends have been dragged since it was tapped.
        var isResized = false
    }

    private enum Drag {
        /// Press and drag: whole words, from the word first pressed.
        case words(anchor: NSRange)
        /// A handle: by the letter, the other end staying put. `offset` is from the finger
        /// to the middle of the handle's line, so the handle doesn't jump under the finger.
        case handle(fixed: Int, movingEnd: Bool, offset: CGPoint)
    }

    private weak var host: PagedReaderController?
    private(set) var selection: Selection?
    /// The layout the selection's offsets belong to.
    private weak var layout: ChapterLayout?
    private let overlay = SelectionOverlayView()
    private lazy var menu = UIEditMenuInteraction(delegate: self)
    private var drag: Drag?
    private var lastTouch = CGPoint.zero
    private var loupe: UITextLoupeSession?
    /// The emoji, Comment and the rest, for a reader whose club is on this book (in place of
    /// the system's menu, which has no room for them).
    private var panel: UIHostingController<SelectionPanel>?

    /// Takes hold of a handle the moment a finger lands on it.
    let handlePress = UILongPressGestureRecognizer()

    // Carrying a selection over a page turn.
    private var edgeTimer: Timer?
    private var edgeDirection = 0
    /// After a turn the finger is still beyond the text; it has to come back onto the page
    /// before another turn, or pages would keep flipping.
    private var edgeArmed = true
    private var isTurning = false
    /// The finger lifted while the page was turning; finish once it lands.
    private var finishesAfterTurn = false

    init(host: PagedReaderController) {
        self.host = host
        super.init()
        handlePress.minimumPressDuration = 0
        handlePress.addTarget(self, action: #selector(handlePressed(_:)))
    }

    /// Adds the overlay and the menu to the reader's view (once it has loaded).
    func attach(to view: UIView, below curlView: UIView?) {
        overlay.frame = view.bounds
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if let curlView {
            view.insertSubview(overlay, belowSubview: curlView)
        } else {
            view.addSubview(overlay)
        }
        view.addInteraction(menu)
        view.addGestureRecognizer(handlePress)
    }

    var isActive: Bool { selection != nil }
    /// A finger is selecting right now: nothing else may take the touch.
    var isDragging: Bool { drag != nil }

    // MARK: - Pages

    /// The pages on screen that show the selection's chapter (any text page when nothing
    /// is selected), left to right.
    private var pages: [PageViewController] {
        guard let host else { return [] }
        return host.shownPages.filter { page in
            guard page.isViewLoaded, page.view.window != nil, !page.isBlank else { return false }
            return layout == nil || page.layout === layout
        }
    }

    /// The page a point (in the reader's view) is over, else the nearest one sideways.
    private func page(near point: CGPoint) -> PageViewController? {
        guard let view = host?.view else { return nil }
        let candidates = pages
        if let inside = candidates.first(where: { $0.view.convert($0.view.bounds, to: view).contains(point) }) {
            return inside
        }
        return candidates.min { a, b in
            abs(a.view.convert(a.view.bounds, to: view).midX - point.x) < abs(b.view.convert(b.view.bounds, to: view).midX - point.x)
        }
    }

    // MARK: - Press and drag

    /// The reader's long press. `began` fires after the hold, `changed` as the finger moves.
    func longPress(_ gesture: UILongPressGestureRecognizer) {
        guard let view = host?.view else { return }
        let point = gesture.location(in: view)
        switch gesture.state {
        case .began:
            clear()
            for page in pages {
                guard let hit = page.wordHit(at: view.convert(point, to: page.view)) else { continue }
                layout = page.layout
                selection = Selection(chapter: page.ref.chapter, range: hit.rendered)
                drag = .words(anchor: hit.rendered)
                lastTouch = point
                edgeArmed = true
                UISelectionFeedbackGenerator().selectionChanged()
                refresh()
                beginLoupe(at: point)
                return
            }
        case .changed:
            guard case .words = drag else { return }
            lastTouch = point
            applyDrag()
        case .ended:
            guard case .words = drag else { return }
            finishDrag()
        case .cancelled, .failed:
            if case .words = drag { clear() }
        default:
            break
        }
    }

    // MARK: - Handles

    /// Whether a finger landing here takes hold of a handle.
    func canGrabHandle(at point: CGPoint) -> Bool {
        selection != nil && drag == nil && !isTurning && grabbedHandle(at: point) != nil
    }

    /// The handle under a point: true for the end handle. Where both are in reach (a short
    /// selection), the nearer one.
    private func grabbedHandle(at point: CGPoint) -> Bool? {
        func distance(_ end: Bool) -> CGFloat? {
            guard let zone = overlay.grabZone(end: end), zone.contains(point) else { return nil }
            return hypot(zone.midX - point.x, zone.midY - point.y)
        }
        switch (distance(false), distance(true)) {
        case (nil, nil): return nil
        case (_?, nil): return false
        case (nil, _?): return true
        case (let start?, let end?): return end <= start
        }
    }

    @objc private func handlePressed(_ gesture: UILongPressGestureRecognizer) {
        guard let view = host?.view else { return }
        let point = gesture.location(in: view)
        switch gesture.state {
        case .began:
            guard let selection, let movingEnd = grabbedHandle(at: point),
                  let bar = movingEnd ? overlay.endBar : overlay.startBar else { return }
            menu.dismissMenu()
            dismissPanel()
            let fixed = movingEnd ? selection.range.location : NSMaxRange(selection.range)
            drag = .handle(fixed: fixed, movingEnd: movingEnd, offset: CGPoint(x: bar.midX - point.x, y: bar.midY - point.y))
            lastTouch = point
            edgeArmed = true
            UISelectionFeedbackGenerator().selectionChanged()
            beginLoupe(at: CGPoint(x: bar.midX, y: bar.midY))
        case .changed:
            guard case .handle = drag else { return }
            lastTouch = point
            applyDrag()
        case .ended, .cancelled, .failed:
            guard case .handle = drag else { return }
            finishDrag()
        default:
            break
        }
    }

    // MARK: - Dragging

    /// Where the selection is being measured from: the finger, or the handle it holds.
    private var probe: CGPoint {
        if case .handle(_, _, let offset) = drag {
            return CGPoint(x: lastTouch.x + offset.x, y: lastTouch.y + offset.y)
        }
        return lastTouch
    }

    /// Moves the selection to follow the finger.
    private func applyDrag() {
        guard let drag, var selection, let layout, !isTurning, let view = host?.view else { return }
        let probe = probe
        guard let page = page(near: probe) else { return }
        let local = view.convert(probe, to: page.view)
        switch drag {
        case .words(let anchor):
            guard let focus = page.wordRange(near: local) else { return }
            selection.range = SelectionMath.extend(anchor: anchor, to: focus)
        case .handle(let fixed, let movingEnd, _):
            guard let index = page.insertionIndex(at: local) else { return }
            selection.range = SelectionMath.drag(fixed: fixed, to: index, movingEnd: movingEnd, length: layout.text.attributed.length)
        }
        if selection.range != self.selection?.range {
            // A tapped highlight whose ends have moved is offered "Update Highlight".
            if case .handle = drag, selection.highlight != nil { selection.isResized = true }
            self.selection = selection
            refresh()
        }
        moveLoupe(to: probe)
        watchEdge()
    }

    /// The finger lifted: tidy the ends and offer the menu.
    private func finishDrag() {
        guard !isTurning else {
            finishesAfterTurn = true
            return
        }
        drag = nil
        endLoupe()
        cancelEdgeTimer()
        guard var selection, let layout else { return }
        selection.range = SelectionMath.trimmed(selection.range, in: layout.text.attributed.string as NSString)
        guard selection.range.length > 0 else {
            clear()
            return
        }
        self.selection = selection
        refresh()
        presentMenu()
    }

    // MARK: - Over the page

    /// Which way the finger is asking to go: +1 below the last line of the last page, -1
    /// above the first line of the first, 0 on the text.
    private func edgeAsked() -> Int {
        guard let view = host?.view else { return 0 }
        let shown = pages
        let probe = probe
        if let last = shown.last, let text = last.textFrame {
            let frame = last.view.convert(text, to: view)
            let pageFrame = last.view.convert(last.view.bounds, to: view)
            if probe.y > frame.maxY + 6, probe.x >= pageFrame.minX { return 1 }
        }
        if let first = shown.first, let text = first.textFrame {
            let frame = first.view.convert(text, to: view)
            let pageFrame = first.view.convert(first.view.bounds, to: view)
            if probe.y < frame.minY - 6, probe.x <= pageFrame.maxX { return -1 }
        }
        return 0
    }

    /// Holding beyond the text for a moment turns the page and carries the selection on.
    private func watchEdge() {
        let asked = edgeAsked()
        guard asked != 0 else {
            edgeArmed = true
            cancelEdgeTimer()
            return
        }
        guard edgeArmed, host?.canTurnForSelection(forward: asked > 0) == true else {
            cancelEdgeTimer()
            return
        }
        if edgeTimer != nil, edgeDirection == asked { return }
        cancelEdgeTimer()
        edgeDirection = asked
        edgeTimer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.edgeTimerFired() }
        }
    }

    private func cancelEdgeTimer() {
        edgeTimer?.invalidate()
        edgeTimer = nil
    }

    private func edgeTimerFired() {
        edgeTimer = nil
        guard drag != nil, !isTurning, edgeAsked() == edgeDirection, let host else { return }
        edgeArmed = false
        isTurning = true
        overlay.isHidden = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if !host.turnForSelection(forward: edgeDirection > 0) {
            isTurning = false
            overlay.isHidden = false
        }
    }

    /// The selection's own page turn finished (or was put back).
    func turnEnded() {
        guard isTurning else { return }
        isTurning = false
        overlay.isHidden = false
        if finishesAfterTurn {
            finishesAfterTurn = false
            // Follow the finger's last place on the new page, then finish.
            applyDrag()
            finishDrag()
        } else if drag != nil {
            applyDrag()
            refresh()
        } else {
            refresh()
        }
    }

    // MARK: - Taps, highlights, clearing

    /// A tap while text is selected: on the selection it brings the menu back, anywhere
    /// else it lets the selection go.
    func tapped(at point: CGPoint) {
        if overlay.rects.contains(where: { $0.insetBy(dx: -4, dy: -6).contains(point) }) {
            presentMenu()
        } else {
            clear()
        }
    }

    /// Selects a saved highlight (it was tapped), with its own menu.
    func select(_ highlight: PageHighlight, on page: PageViewController) {
        clear()
        layout = page.layout
        selection = Selection(chapter: page.ref.chapter, range: highlight.range, highlight: highlight.id)
        UISelectionFeedbackGenerator().selectionChanged()
        refresh()
        presentMenu()
    }

    /// Selects a word the word sheet was showing ("Select text"), ready to stretch.
    func select(_ word: PickedWord) {
        clear()
        guard let page = pages.first(where: { $0.ref.chapter == word.chapter }) else { return }
        let map = page.layout.text.offsetMap
        let start = map.rendered(fromCanonical: word.offset)
        let end = map.rendered(fromCanonical: word.offset + max(1, word.length) - 1) + 1
        let range = NSRange(location: start, length: max(1, end - start))
        guard NSIntersectionRange(range, page.renderedRange).length > 0 else { return }
        layout = page.layout
        selection = Selection(chapter: word.chapter, range: range)
        refresh()
        // The word sheet is still sliding away; the menu waits for it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.selection?.range == range, self.drag == nil else { return }
            self.presentMenu()
        }
    }

    /// Lets the selection go (a tap elsewhere, a page turn, a new layout).
    func clear() {
        guard selection != nil || drag != nil || isTurning else { return }
        cancelEdgeTimer()
        endLoupe()
        drag = nil
        selection = nil
        layout = nil
        isTurning = false
        finishesAfterTurn = false
        overlay.isHidden = false
        overlay.show(rects: [], startLine: nil, endLine: nil)
        menu.dismissMenu()
        dismissPanel()
    }

    /// The colours follow the page and your theme's accent.
    func themeChanged() {
        guard let host else { return }
        overlay.tint = ReaderAccent.mark(on: host.theme)
        overlay.washAlpha = host.theme.isDark ? 0.3 : 0.22
    }

    // MARK: - Drawing

    /// Redraws the selection from the pages on screen.
    private func refresh() {
        guard let selection, let view = host?.view else {
            overlay.show(rects: [], startLine: nil, endLine: nil)
            return
        }
        themeChanged()
        var rects: [CGRect] = []
        var startLine: CGRect?
        var endLine: CGRect?
        for page in pages {
            let lines = page.textRects(forRendered: selection.range).map { page.view.convert($0, to: view) }
            guard let first = lines.first, let last = lines.last else { continue }
            rects += lines
            let shown = page.renderedRange
            // A handle shows only where its end of the selection is on this page.
            if startLine == nil, selection.range.location >= shown.location { startLine = first }
            if NSMaxRange(selection.range) <= NSMaxRange(shown) { endLine = last }
        }
        overlay.show(rects: rects, startLine: startLine, endLine: endLine)
    }

    // MARK: - Loupe

    private func beginLoupe(at point: CGPoint) {
        guard let view = host?.view else { return }
        loupe?.invalidate()
        loupe = UITextLoupeSession.begin(at: point, fromSelectionWidgetView: nil, in: view)
    }

    private func moveLoupe(to point: CGPoint) {
        let moving: CGRect?
        if case .handle(let fixed, _, _) = drag, let selection {
            moving = selection.range.location == fixed ? overlay.endBar : overlay.startBar
        } else {
            moving = nil
        }
        let caret = moving ?? CGRect(x: point.x - 1, y: point.y - 10, width: 2, height: 20)
        loupe?.move(to: point, withCaretRect: caret, trackingCaret: moving != nil)
    }

    private func endLoupe() {
        loupe?.invalidate()
        loupe = nil
    }

    // MARK: - The selected words

    /// The selection as text with its place in the chapter.
    func selectedText() -> SelectedText? {
        guard let selection, let layout else { return nil }
        let string = layout.text.attributed.string as NSString
        let range = NSIntersectionRange(selection.range, NSRange(location: 0, length: string.length))
        guard range.length > 0 else { return nil }
        let map = layout.text.offsetMap
        let start = map.canonical(fromRendered: range.location)
        let end = max(start, map.canonical(fromRendered: NSMaxRange(range) - 1) + 1)
        let text = QuoteText.clean(string.substring(with: range))
        guard !text.isEmpty else { return nil }
        return SelectedText(chapter: selection.chapter, offset: start, length: end - start, text: text)
    }

    /// Every word selected is highlighted already, so Highlight takes the highlight off.
    private var isHighlighted: Bool { selectedText().map { host?.isHighlighted?($0) ?? false } ?? false }

    private var selectsOneWord: Bool { selectedText().flatMap { QuoteText.singleWord($0.text) } != nil }

    // MARK: - Menu

    private func presentMenu() {
        guard let selection, drag == nil, let box = overlay.bounding, host?.view.window != nil else { return }
        // A saved highlight keeps its own menu (color, note, remove), with Comment in it.
        if selection.highlight == nil, host?.offersClubPanel?() == true { return showPanel(by: box) }
        let configuration = UIEditMenuConfiguration(identifier: nil, sourcePoint: CGPoint(x: box.midX, y: box.minY))
        menu.presentEditMenu(with: configuration)
    }

    // MARK: - The club's panel

    private func showPanel(by box: CGRect) {
        guard let host, let view = host.view else { return }
        dismissPanel()
        host.onClubPanel?()
        let isWord = selectsOneWord
        let shown = UIHostingController(rootView: SelectionPanel(
            isWord: isWord,
            isHighlighted: isHighlighted,
            isDarkPage: host.theme.isDark,
            canSharePicture: host.canShareCard?() == true,
            act: { [weak self] in self?.perform($0) }
        ))
        shown.view.backgroundColor = .clear
        shown.safeAreaRegions = []
        shown.overrideUserInterfaceStyle = host.theme.isDark ? .dark : .light
        host.addChild(shown)
        view.addSubview(shown.view)
        let room = CGSize(width: min(SelectionPanelPlace.width, view.bounds.width - 2 * SelectionPanelPlace.margin), height: view.bounds.height)
        let size = CGSize(width: room.width, height: shown.sizeThatFits(in: room).height)
        shown.view.frame = SelectionPanelPlace.frame(size: size, selection: box, isWord: isWord, in: view.bounds, insets: view.safeAreaInsets)
        shown.didMove(toParent: host)
        panel = shown
        if !UIAccessibility.isReduceMotionEnabled {
            shown.view.alpha = 0
            UIView.animate(withDuration: 0.15, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) { shown.view.alpha = 1 }
        }
        UIAccessibility.post(notification: .screenChanged, argument: shown.view)
    }

    private func dismissPanel() {
        guard let gone = panel else { return }
        panel = nil
        gone.presentedViewController?.dismiss(animated: true)
        gone.willMove(toParent: nil)
        gone.view.removeFromSuperview()
        gone.removeFromParent()
    }

    /// Whether a touch landed on the panel rather than the page under it.
    func isInPanel(_ view: UIView?) -> Bool {
        guard let panel, let view else { return false }
        return view.isDescendant(of: panel.view)
    }

    private func perform(_ choice: SelectionPanel.Choice) {
        switch choice {
        case .copy: return copy()
        case .lookUp: return lookUp()
        case .shareText: return share()
        default: break
        }
        guard let text = selectedText() else { return clear() }
        switch choice {
        case .react(let kind): send(.react(text, kind))
        case .comment: send(.comment(text))
        case .highlight(let colour): send(.highlight(text, colour ?? HighlightColour.lastUsed))
        case .unhighlight: send(.unhighlight(text))
        case .quote: send(.saveQuote(text))
        case .sharePicture: send(.shareCard(text))
        case .copy, .lookUp, .shareText: break
        }
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
        overlay.bounding ?? CGRect(origin: configuration.sourcePoint, size: .zero)
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let selection else { return nil }
        let copy = UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in self?.copy() }
        let shareText = UIAction(title: "Share Text", image: UIImage(systemName: "text.quote")) { [weak self] _ in self?.share() }
        let sharePicture = UIAction(title: "Share as Picture", image: UIImage(systemName: "photo")) { [weak self] _ in
            guard let self, let text = self.selectedText() else { return }
            self.send(.shareCard(text))
        }
        // The picture is drawn by the website, so it's only offered when the reader is signed in.
        let share: UIMenuElement = host?.canShareCard?() == true
            ? UIMenu(title: "Share", image: UIImage(systemName: "square.and.arrow.up"), children: [shareText, sharePicture])
            : UIAction(title: "Share", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.share() }
        let lookUp = UIAction(title: "Look Up", image: UIImage(systemName: "character.book.closed")) { [weak self] _ in self?.lookUp() }
        let saveQuote = UIAction(title: "Save Quote", image: UIImage(systemName: "quote.opening")) { [weak self] _ in
            guard let self, let text = self.selectedText() else { return }
            self.send(.saveQuote(text))
        }

        let comment: [UIMenuElement] = host?.offersClubPanel?() != true ? [] : [
            UIAction(title: "Comment", image: UIImage(systemName: "bubble.left")) { [weak self] _ in
                guard let self, let text = self.selectedText() else { return }
                self.send(.comment(text))
            },
        ]

        if let id = selection.highlight, !selection.isResized {
            let current = host?.highlightColour(id)
            let colours = HighlightColour.allCases.map { colour in
                UIAction(title: colour.label, image: Self.dot(colour), state: colour == current ? .on : .off) { [weak self] _ in
                    self?.send(.recolour(id, colour))
                }
            }
            let remove = UIAction(title: "Remove Highlight", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.send(.removeHighlight(id))
            }
            let colour = UIMenu(title: "Color", image: UIImage(systemName: "paintpalette"), children: colours)
            let note = UIAction(title: "Note", image: UIImage(systemName: "note.text")) { [weak self] _ in
                self?.send(.note(id))
            }
            return UIMenu(children: [copy] + comment + [colour, note, saveQuote, share, remove])
        }
        if let id = selection.highlight {
            let update = UIAction(title: "Update Highlight", image: UIImage(systemName: "highlighter")) { [weak self] _ in
                guard let self, let text = self.selectedText() else { return }
                self.send(.resize(id, text))
            }
            return UIMenu(children: [copy, update] + comment + [saveQuote, share])
        }
        let isHighlighted = isHighlighted
        let highlight = UIAction(
            title: isHighlighted ? "Unhighlight" : "Highlight",
            image: UIImage(systemName: isHighlighted ? "eraser" : "highlighter")
        ) { [weak self] _ in
            guard let self, let text = self.selectedText() else { return }
            self.send(isHighlighted ? .unhighlight(text) : .highlight(text, HighlightColour.lastUsed))
        }
        return UIMenu(children: (selectsOneWord ? [lookUp, copy] : [copy, lookUp]) + [highlight, saveQuote, share])
    }

    private static func dot(_ colour: HighlightColour) -> UIImage? {
        UIImage(systemName: "circle.fill")?.withTintColor(colour.swatch, renderingMode: .alwaysOriginal)
    }

    private func send(_ action: SelectionAction) {
        let handler = host?.onSelectionAction
        let asksFirst = host?.losesNote?(action) == true
        clear()
        guard asksFirst, let host else {
            handler?(action)
            return
        }
        let alert = UIAlertController(title: "Remove the highlight and its note?", message: "The note you wrote on it is deleted too.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Remove", style: .destructive) { _ in handler?(action) })
        host.present(alert, animated: true)
    }

    private func copy() {
        guard let text = selectedText() else { return }
        UIPasteboard.general.string = text.text
        clear()
    }

    /// One word opens the word sheet (Look Up, Save word); a passage goes to the dictionary.
    private func lookUp() {
        guard let host, let selection, let text = selectedText() else { return }
        let page = pages.first { NSLocationInRange(selection.range.location, $0.renderedRange) }
        clear()
        if QuoteText.singleWord(text.text) != nil, var picked = page?.pickedWord(atRendered: selection.range.location) {
            if let page { picked.rectInView = page.view.convert(picked.rectInView, to: host.view) }
            host.onPickWord?(picked)
        } else {
            host.present(UIReferenceLibraryViewController(term: text.text), animated: true)
        }
    }

    /// Shares the passage as a quote: in quotation marks, with the author and title.
    private func share() {
        guard let host, let text = selectedText() else { return }
        let box = overlay.bounding ?? CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1, height: 1)
        let source = host.quoteSource?()
        let quote = QuoteText.quote(text.text, title: source?.title ?? "", author: source?.author)
        clear()
        let sheet = UIActivityViewController(activityItems: [quote], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = host.view
        sheet.popoverPresentationController?.sourceRect = box
        host.present(sheet, animated: true)
    }
}
