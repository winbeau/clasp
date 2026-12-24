import AppKit

/// 盖在图片上的文字层：识别出的文字可以像普通文本一样按字符拖选。
/// 截图遮罩和贴图窗口共用。只有落在文字行上的点击归它处理，其余点击穿透给下层视图。
final class OCRLayerView: NSView {
    var lines: [OCRLine] = [] {
        didSet {
            anchor = nil
            focus = nil
            needsDisplay = true
        }
    }

    /// true：每一行都画出底色，一眼能看到哪些地方识别出了文字（截图时按 ⌘E 的模式）。
    /// false：平时什么都不画，只画选中的部分（贴图上常驻的文字层）。
    var showsLineBoxes = true { didSet { needsDisplay = true } }

    /// 由本视图负责切换光标：文字上是 I 形，其余是箭头。贴图窗口不是当前窗口时也要生效，
    /// 所以用始终有效的跟踪区域，而不是只在当前窗口里起作用的 cursor rect。
    /// 截图遮罩自己管光标，不开这个。
    var managesCursor = false { didSet { updateTrackingAreas() } }

    var onSelectionChange: (() -> Void)?

    /// 文字里的一个插入点：第几行、第几个字符之前。
    private struct Position: Comparable {
        var line: Int
        var char: Int
        static func < (a: Position, b: Position) -> Bool { (a.line, a.char) < (b.line, b.char) }
    }

    private var anchor: Position?
    private var focus: Position?

    private var range: (start: Position, end: Position)? {
        guard let anchor, let focus, anchor != focus else { return nil }
        return anchor < focus ? (anchor, focus) : (focus, anchor)
    }

    var hasSelection: Bool { range != nil }

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - 几何

    private func rect(for line: OCRLine) -> CGRect {
        CGRect(x: line.box.minX * bounds.width, y: line.box.minY * bounds.height,
               width: line.box.width * bounds.width, height: line.box.height * bounds.height)
            .insetBy(dx: -2, dy: -1)
    }

    /// 一行里每个字符的左边界，再加上行尾：count + 1 个 x 坐标，保证不递减。
    private func edges(of index: Int) -> [CGFloat] {
        let line = lines[index]
        let count = line.text.count
        let r = rect(for: line)
        guard count > 0 else { return [r.minX] }
        guard line.charBoxes.count == count, !line.charBoxes.contains(where: \.isNull) else {
            // 拿不到逐字位置时按等宽估算。
            return (0...count).map { r.minX + r.width * CGFloat($0) / CGFloat(count) }
        }
        var result: [CGFloat] = []
        var previous = r.minX
        for box in line.charBoxes {
            previous = max(previous, min(box.minX * bounds.width, r.maxX))
            result.append(previous)
        }
        result[0] = r.minX
        result.append(r.maxX)
        return result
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

    private func position(at point: CGPoint) -> Position? {
        guard let line = lineIndex(at: point) ?? nearestLine(to: point) else { return nil }
        let xs = edges(of: line)
        let char = xs.indices.min { abs(xs[$0] - point.x) < abs(xs[$1] - point.x) } ?? 0
        return Position(line: line, char: char)
    }

    /// 选区在每一行上覆盖的字符范围。
    private func selectedSpans() -> [(line: Int, chars: Range<Int>)] {
        guard let range else { return [] }
        return (range.start.line...range.end.line).compactMap { index in
            let from = index == range.start.line ? range.start.char : 0
            let to = index == range.end.line ? range.end.char : lines[index].text.count
            return from < to ? (index, from..<to) : nil
        }
    }

    // MARK: - 选择

    /// 选中的文字；没有选中时返回全部。
    var textForCopy: String {
        let spans = selectedSpans()
        guard !spans.isEmpty else { return allText }
        return spans.map { span in
            String(Array(lines[span.line].text)[span.chars])
        }.joined(separator: "\n")
    }

    var allText: String { lines.map(\.text).joined(separator: "\n") }

    func selectAll() {
        guard let last = lines.indices.last else { return }
        anchor = Position(line: 0, char: 0)
        focus = Position(line: last, char: lines[last].text.count)
        selectionChanged()
    }

    func clearSelection() {
        anchor = nil
        focus = nil
        selectionChanged()
    }

    private func selectionChanged() {
        needsDisplay = true
        onSelectionChange?()
    }

    #if DEBUG
    var debugLineRects: String {
        lines.prefix(4).map { "\"\($0.text.prefix(24))\"@\(NSStringFromRect(convert(rect(for: $0), to: nil)))" }.joined(separator: " | ")
    }
    #endif

    // MARK: - 鼠标

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        let local = convert(point, from: superview)
        return lineIndex(at: local) != nil ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let line = lineIndex(at: p), let here = position(at: p) else { return }
        // 键盘焦点留给上层视图（⌘C、Esc 都由它处理），这里只管选择。
        window?.makeKey()
        if event.clickCount >= 2 {
            anchor = Position(line: line, char: 0)
            focus = Position(line: line, char: lines[line].text.count)
        } else if event.modifierFlags.contains(.shift), anchor != nil {
            focus = here
        } else {
            anchor = here
            focus = here
        }
        selectionChanged()
    }

    override func mouseDragged(with event: NSEvent) {
        guard anchor != nil, let here = position(at: convert(event.locationInWindow, from: nil)) else { return }
        focus = here
        selectionChanged()
    }

    // MARK: - 光标

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        guard managesCursor else { return }
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    private func updateCursor(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        (lineIndex(at: p) != nil ? NSCursor.iBeam : NSCursor.arrow).set()
    }

    override func mouseMoved(with event: NSEvent) { updateCursor(with: event) }
    override func mouseEntered(with event: NSEvent) { updateCursor(with: event) }
    override func cursorUpdate(with event: NSEvent) { updateCursor(with: event) }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        let accent = NSColor.controlAccentColor
        if showsLineBoxes {
            for line in lines {
                let path = NSBezierPath(roundedRect: rect(for: line), xRadius: 3, yRadius: 3)
                accent.withAlphaComponent(0.13).setFill()
                path.fill()
                accent.withAlphaComponent(0.55).setStroke()
                path.lineWidth = 0.5
                path.stroke()
            }
        }
        accent.withAlphaComponent(0.4).setFill()
        for span in selectedSpans() {
            let xs = edges(of: span.line)
            let r = rect(for: lines[span.line])
            let segment = CGRect(x: xs[span.chars.lowerBound], y: r.minY,
                                 width: xs[span.chars.upperBound] - xs[span.chars.lowerBound], height: r.height)
            NSBezierPath(roundedRect: segment, xRadius: 2, yRadius: 2).fill()
        }
    }
}
