import AppKit

/// 盖在图片上的文字层：把识别出的每一行标出来，可以像选文本一样拖选若干行。
/// 截图遮罩和贴图窗口共用。只有落在文字行上的点击归它处理，其余点击穿透给下层视图。
final class OCRLayerView: NSView {
    var lines: [OCRLine] = [] {
        didSet {
            selected.removeAll()
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }

    private(set) var selected: Set<Int> = []
    private var anchor: Int?
    var onSelectionChange: (() -> Void)?

    override var isFlipped: Bool { false }

    private func rect(for line: OCRLine) -> CGRect {
        CGRect(x: line.box.minX * bounds.width, y: line.box.minY * bounds.height,
               width: line.box.width * bounds.width, height: line.box.height * bounds.height)
            .insetBy(dx: -2, dy: -1)
    }

    private func lineIndex(at point: CGPoint) -> Int? {
        lines.indices.first { rect(for: lines[$0]).contains(point) }
    }

    /// 离某点最近的行，拖选时鼠标在行间空隙也能延续选择。
    private func nearestLine(to point: CGPoint) -> Int? {
        lines.indices.min { a, b in
            distance(point, rect(for: lines[a])) < distance(point, rect(for: lines[b]))
        }
    }

    private func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return dx * dx + dy * dy
    }

    /// 选中的文字；没有选中任何行时返回全部。
    var textForCopy: String {
        let indices = selected.isEmpty ? Array(lines.indices) : selected.sorted()
        return indices.map { lines[$0].text }.joined(separator: "\n")
    }

    var allText: String { lines.map(\.text).joined(separator: "\n") }

    func selectAll() {
        selected = Set(lines.indices)
        needsDisplay = true
        onSelectionChange?()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        let local = convert(point, from: superview)
        return lineIndex(at: local) != nil ? self : nil
    }

    override func resetCursorRects() {
        for line in lines { addCursorRect(rect(for: line), cursor: .iBeam) }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let index = lineIndex(at: p) else { return }
        if event.modifierFlags.contains(.shift), let anchor {
            selected = Set(min(anchor, index)...max(anchor, index))
        } else if event.modifierFlags.contains(.command) {
            if selected.contains(index) { selected.remove(index) } else { selected.insert(index) }
            anchor = index
        } else {
            anchor = index
            selected = [index]
        }
        needsDisplay = true
        onSelectionChange?()
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let anchor, let index = nearestLine(to: p) else { return }
        selected = Set(min(anchor, index)...max(anchor, index))
        needsDisplay = true
        onSelectionChange?()
    }

    override func draw(_ dirtyRect: NSRect) {
        let accent = NSColor.controlAccentColor
        for (index, line) in lines.enumerated() {
            let r = rect(for: line)
            let path = NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3)
            if selected.contains(index) {
                accent.withAlphaComponent(0.38).setFill()
                path.fill()
            } else {
                accent.withAlphaComponent(0.13).setFill()
                path.fill()
                accent.withAlphaComponent(0.55).setStroke()
                path.lineWidth = 0.5
                path.stroke()
            }
        }
    }
}
