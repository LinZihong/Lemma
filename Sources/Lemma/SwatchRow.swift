import AppKit

/// The colour row of the context menu: solid dots; the one under the pointer shows a highlighter,
/// the note's present colour a check. A click picks the colour and closes the menu.
/// (The system's palette menu shows a plus on the dot under the pointer, and can't be told otherwise.)
final class SwatchRowView: NSView {
    private let colors: [NoteColor]
    private let marked: NoteColor?
    private let pick: (NoteColor) -> Void
    private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }

    static let diameter: CGFloat = 20
    static let gap: CGFloat = 9
    static let inset: CGFloat = 14
    private var span: CGFloat { CGFloat(colors.count) * Self.diameter + CGFloat(colors.count - 1) * Self.gap }

    init(colors: [NoteColor], marked: NoteColor?, pick: @escaping (NoteColor) -> Void) {
        self.colors = colors; self.marked = marked; self.pick = pick
        let w = Self.inset * 2 + CGFloat(colors.count) * Self.diameter + CGFloat(colors.count - 1) * Self.gap
        super.init(frame: NSRect(x: 0, y: 0, width: w, height: Self.diameter + 10))
        // As wide as the menu, the dots centred in it (as the system's palette row is).
        autoresizingMask = [.width]
        setAccessibilityRole(.group)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func dot(_ i: Int) -> NSRect {
        NSRect(x: ((bounds.width - span) / 2).rounded() + CGFloat(i) * (Self.diameter + Self.gap), y: (bounds.height - Self.diameter) / 2,
               width: Self.diameter, height: Self.diameter)
    }
    private func index(at p: NSPoint) -> Int? {
        colors.indices.first { dot($0).insetBy(dx: -Self.gap / 2, dy: -5).contains(p) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with e: NSEvent) { hovered = index(at: convert(e.locationInWindow, from: nil)) }
    override func mouseMoved(with e: NSEvent) { hovered = index(at: convert(e.locationInWindow, from: nil)) }
    override func mouseExited(with e: NSEvent) { hovered = nil }
    override func mouseDown(with e: NSEvent) {}
    override func mouseUp(with e: NSEvent) {
        guard let i = index(at: convert(e.locationInWindow, from: nil)) else { return }
        enclosingMenuItem?.menu?.cancelTracking()
        if colors[i] != marked { pick(colors[i]) }
    }

    /// The symbol at its own proportions, white.
    private static func glyph(_ name: String, size: CGFloat, weight: NSFont.Weight) -> NSImage? {
        let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: weight).applying(.init(paletteColors: [.white]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
    }
    /// The dot under the pointer grows a little, as in the system's palette.
    static let grow: CGFloat = 2
    private static let pen = glyph("highlighter", size: 11, weight: .black)
    private static let check = glyph("checkmark", size: 9, weight: .heavy)

    override func draw(_ dirty: NSRect) {
        for (i, c) in colors.enumerated() {
            let r = i == hovered ? dot(i).insetBy(dx: -Self.grow, dy: -Self.grow) : dot(i)
            c.accent.setFill()
            NSBezierPath(ovalIn: r).fill()
            let g = i == hovered ? Self.pen : (c == marked ? Self.check : nil)
            if let g {
                let s = g.size
                g.draw(in: NSRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height))
            }
        }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityChildren() -> [Any]? {
        colors.enumerated().map { i, c in
            let el = NSAccessibilityElement.element(withRole: .button, frame: NSAccessibility.screenRect(fromView: self, rect: dot(i)),
                                                    label: c.title, parent: self) as! NSAccessibilityElement
            return el
        }
    }
}
