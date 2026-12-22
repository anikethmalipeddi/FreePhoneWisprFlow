// The letter, number and symbol keys.
//
// One view handles every touch and picks the nearest key, so taps that land
// in the gaps still type, and fast two-thumb typing doesn't drop letters.

import UIKit

enum Key: Equatable {
    case text(String), shift, delete, letters, numbers, symbols, globe, space, enter
}

@MainActor
protocol KeysViewDelegate: AnyObject {
    func keysView(_ view: KeysView, type text: String)
    func keysViewDelete(_ view: KeysView)
    func keysViewReturn(_ view: KeysView)
    func keysView(_ view: KeysView, moveCursorBy offset: Int)
}

final class KeysView: UIView {
    enum Shift { case off, once, locked }
    private enum Page { case letters, numbers, symbols }

    weak var delegate: KeysViewDelegate?
    let globeButton = UIButton(type: .system)
    var showsGlobe = false { didSet { if showsGlobe != oldValue { rebuild() } } }
    var returnTitle = "return" { didSet { if returnTitle != oldValue { refreshCaps() } } }
    var shift: Shift = .off { didSet { if shift != oldValue { refreshCaps() } } }

    private var page: Page = .letters
    private var rows: [[KeyCap]] = []
    private var pressed: [UITouch: KeyCap] = [:]
    private var lastShiftTap = Date.distantPast
    private var deleteTimer: Timer?
    private var spaceStartX: CGFloat?
    private var movedCursor = false
    private let preview = KeyPreview()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        // iOS drops touches on fully clear parts of a keyboard.
        backgroundColor = UIColor(white: 0.5, alpha: 0.01)
        globeButton.setImage(UIImage(systemName: "globe"), for: .normal)
        globeButton.tintColor = .label
        globeButton.accessibilityLabel = "Next keyboard"
        preview.isHidden = true
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: - Layout

    private func layout(for page: Page) -> [[Key]] {
        func row(_ characters: String) -> [Key] { characters.map { .text(String($0)) } }
        let bottom: [Key] = [page == .letters ? .numbers : .letters] + (showsGlobe ? [.globe] : []) + [.space, .enter]
        switch page {
        case .letters:
            return [row("qwertyuiop"), row("asdfghjkl"), [.shift] + row("zxcvbnm") + [.delete], bottom]
        case .numbers:
            return [row("1234567890"), row("-/:;()$&@\""), [.symbols] + row(".,?!'") + [.delete], bottom]
        case .symbols:
            return [row("[]{}#%^*+="), row("_\\|~<>€£¥•"), [.numbers] + row(".,?!'") + [.delete], bottom]
        }
    }

    private func rebuild() {
        subviews.forEach { $0.removeFromSuperview() }
        pressed.removeAll()
        rows = layout(for: page).map { row in
            row.map { key in
                let cap = KeyCap(key: key)
                cap.onActivate = { [weak self] in self?.activate(key) }
                addSubview(cap)
                if key == .globe { cap.isAccessibilityElement = false; addSubview(globeButton) }
                return cap
            }
        }
        addSubview(preview)
        refreshCaps()
        setNeedsLayout()
    }

    private func refreshCaps() {
        for cap in rows.joined() { cap.update(shift: shift, returnTitle: returnTitle) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side: CGFloat = 3, gap: CGFloat = 6
        let rowHeight = bounds.height / CGFloat(rows.count)
        let letter = (bounds.width - side * 2 - gap * 9) / 10
        for (index, row) in rows.enumerated() {
            let widths = row.map { key -> CGFloat? in
                switch key.key {
                case .text: page != .letters && index == 2 ? nil : letter
                case .shift, .delete, .symbols: letter * 1.3
                case .numbers, .letters: index == 2 ? letter * 1.3 : letter * 2.4
                case .globe: letter * 1.2
                case .enter: letter * 2.4
                case .space: nil
                }
            }
            let fixed = widths.compactMap { $0 }.reduce(0, +)
            let flexible = widths.filter { $0 == nil }.count
            let free = bounds.width - side * 2 - gap * CGFloat(row.count - 1) - fixed
            // The third letter row pushes shift and delete out to the edges.
            let edgePadding = flexible == 0 && index == 2 ? free / 2 : 0
            var x = side + (flexible == 0 && index != 2 ? free / 2 : 0)
            for (cap, width) in zip(row, widths) {
                if edgePadding > 0, cap === row.last { x += edgePadding }
                let w = width ?? free / CGFloat(flexible)
                cap.frame = CGRect(x: x, y: CGFloat(index) * rowHeight + 5, width: w, height: rowHeight - 11)
                if cap.key == .globe { globeButton.frame = cap.frame }
                x += w + gap
                if edgePadding > 0, cap === row.first { x += edgePadding }
            }
        }
    }

    private func cap(near point: CGPoint) -> KeyCap? {
        guard !rows.isEmpty else { return nil }
        let index = min(max(Int(point.y / (bounds.height / CGFloat(rows.count))), 0), rows.count - 1)
        return rows[index].min { distance($0, point.x) < distance($1, point.x) }
    }

    private func distance(_ cap: KeyCap, _ x: CGFloat) -> CGFloat {
        max(cap.frame.minX - x, x - cap.frame.maxX, 0)
    }

    // MARK: - Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            // A second thumb landing types the first thumb's letter now.
            for (other, cap) in pressed { if case .text = cap.key { release(other, typing: true) } }
            guard let cap = cap(near: touch.location(in: self)), cap.key != .globe else { continue }
            pressed[touch] = cap
            cap.isPressed = true
            switch cap.key {
            case .text: showPreview(cap)
            case .delete: startDeleting()
            case .shift: tapShift()
            case .space:
                spaceStartX = touch.location(in: self).x
                movedCursor = false
            default: break
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let current = pressed[touch] else { continue }
            let point = touch.location(in: self)
            if current.key == .space, let start = spaceStartX {
                // Slide along the space bar to move the cursor.
                let steps = Int((point.x - start) / 9)
                if steps != 0 {
                    movedCursor = true
                    spaceStartX = start + CGFloat(steps) * 9
                    delegate?.keysView(self, moveCursorBy: steps)
                }
            } else if case .text = current.key, let next = cap(near: point), next !== current, case .text = next.key {
                current.isPressed = false
                next.isPressed = true
                pressed[touch] = next
                showPreview(next)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        touches.forEach { release($0, typing: true) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touches.forEach { release($0, typing: false) }
    }

    private func release(_ touch: UITouch, typing: Bool) {
        guard let cap = pressed.removeValue(forKey: touch) else { return }
        cap.isPressed = false
        preview.isHidden = true
        switch cap.key {
        case .delete: stopDeleting()
        case .shift: break  // handled on touch down
        case .space where movedCursor: movedCursor = false
        default: if typing { activate(cap.key) }
        }
    }

    /// Also what VoiceOver runs when a key is double-tapped.
    private func activate(_ key: Key) {
        switch key {
        case .text(let character):
            delegate?.keysView(self, type: shift == .off ? character : character.uppercased())
        case .space:
            delegate?.keysView(self, type: " ")
            if page != .letters { show(.letters) }
        case .enter: delegate?.keysViewReturn(self)
        case .delete: delegate?.keysViewDelete(self)
        case .shift: tapShift()
        case .letters: show(.letters)
        case .numbers: show(.numbers)
        case .symbols: show(.symbols)
        case .globe: break
        }
    }

    private func show(_ page: Page) {
        self.page = page
        rebuild()
    }

    private func tapShift() {
        let doubleTap = Date().timeIntervalSince(lastShiftTap) < 0.35
        lastShiftTap = Date()
        shift = doubleTap ? .locked : (shift == .off ? .once : .off)
    }

    private func startDeleting() {
        delegate?.keysViewDelete(self)
        deleteTimer?.invalidate()
        deleteTimer = .scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.deleteTimer = .scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
                    MainActor.assumeIsolated { if let self { self.delegate?.keysViewDelete(self) } }
                }
            }
        }
    }

    /// Lets go of everything, for when the keys are hidden mid-press.
    func releaseAll() {
        Array(pressed.keys).forEach { release($0, typing: false) }
        stopDeleting()
    }

    private func stopDeleting() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }

    private func showPreview(_ cap: KeyCap) {
        guard case .text = cap.key else { return }
        preview.label.text = cap.title
        let width = cap.frame.width + 16
        let x = min(max(cap.frame.midX - width / 2, 2), bounds.width - width - 2)
        preview.frame = CGRect(x: x, y: cap.frame.minY - 50, width: width, height: 48)
        preview.isHidden = false
        bringSubviewToFront(preview)
    }
}

/// One key. Drawing only; KeysView handles touches.
final class KeyCap: UIView {
    let key: Key
    var onActivate: (() -> Void)?
    var title: String { label.text ?? "" }
    var isPressed = false { didSet { backgroundColor = isPressed ? Palette.pressedKey : restColor } }

    private let label = UILabel()
    private let icon = UIImageView()
    private var highlighted = false

    init(key: Key) {
        self.key = key
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = restColor
        layer.cornerRadius = Palette.corner
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 0
        layer.shadowOffset = CGSize(width: 0, height: 1)
        label.textAlignment = .center
        label.textColor = .label
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        icon.contentMode = .center
        icon.tintColor = .label
        icon.preferredSymbolConfiguration = .init(pointSize: 17, weight: .regular)
        addSubview(label)
        addSubview(icon)
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func update(shift: KeysView.Shift, returnTitle: String) {
        var symbol: String?
        label.font = .systemFont(ofSize: 16)
        switch key {
        case .text(let character):
            label.text = shift == .off ? character : character.uppercased()
            label.font = .systemFont(ofSize: 23)
        case .space: label.text = "space"
        case .enter:
            label.text = returnTitle == "return" ? nil : returnTitle
            symbol = returnTitle == "return" ? "return.left" : nil
        case .letters: label.text = "ABC"
        case .numbers: label.text = "123"
        case .symbols: label.text = "#+="
        case .delete: symbol = "delete.left"
        case .shift: symbol = ["shift", "shift.fill", "capslock.fill"][shift == .off ? 0 : shift == .once ? 1 : 2]
        case .globe: break
        }
        highlighted = key == .shift && shift != .off
        icon.image = symbol.flatMap { UIImage(systemName: $0) }
        icon.tintColor = highlighted ? .black : .label
        backgroundColor = restColor
        accessibilityLabel = switch key {
        case .shift: shift == .locked ? "Caps lock" : "Shift"
        case .delete: "Delete"
        case .enter: returnTitle
        default: label.text
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 2, dy: 0)
        icon.frame = bounds
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: Palette.corner).cgPath
    }

    override func accessibilityActivate() -> Bool {
        onActivate?()
        return true
    }

    private var isLetterLike: Bool {
        switch key {
        case .text, .space: true
        default: false
        }
    }
    private var restColor: UIColor { highlighted ? .white : isLetterLike ? Palette.key : Palette.specialKey }
}

/// The enlarged letter above your finger.
private final class KeyPreview: UIView {
    let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Palette.preview
        layer.cornerRadius = 9
        layer.cornerCurve = .continuous
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 1)
        label.font = .systemFont(ofSize: 31)
        label.textAlignment = .center
        label.textColor = .label
        addSubview(label)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func layoutSubviews() { label.frame = bounds }
}

enum Palette {
    /// The mic button and sound wave. The same blue in light and dark.
    static let accent = UIColor(red: 0.04, green: 0.44, blue: 0.95, alpha: 1)
    static let key: UIColor = if #available(iOS 26, *) { dynamic(light: .white, dark: UIColor(white: 0.25, alpha: 1)) } else {
        dynamic(light: .white, dark: UIColor(white: 0.42, alpha: 1))
    }
    /// Shift, delete and so on. iOS 26 made these the same color as letters.
    static let specialKey: UIColor = if #available(iOS 26, *) { key } else {
        dynamic(light: UIColor(red: 0.67, green: 0.69, blue: 0.73, alpha: 1), dark: UIColor(white: 0.27, alpha: 1))
    }
    static let pressedKey = dynamic(light: UIColor(white: 0.8, alpha: 1), dark: UIColor(white: 0.45, alpha: 1))
    static let corner: CGFloat = if #available(iOS 26, *) { 8.5 } else { 6 }
    static let preview = dynamic(light: .white, dark: UIColor(white: 0.42, alpha: 1))

    private static func dynamic(light: UIColor, dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }
}
