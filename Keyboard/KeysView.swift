// The letter, number and symbol keys.
//
// One view handles every touch and picks the nearest key, so taps that land
// in the gaps still type, and fast two-thumb typing doesn't drop letters.

import UIKit

enum Key: Equatable {
    case text(String), shift, delete, letters, numbers, symbols, globe, emoji, space, enter, blank
}

/// What kind of field we're typing in, which changes the bottom row.
enum FieldKind { case normal, email, url, search, handle, numbers, decimal }

@MainActor
protocol KeysViewDelegate: AnyObject {
    /// A finger landed on a key: time for the click.
    func keysViewPressed(_ view: KeysView)
    func keysView(_ view: KeysView, type text: String)
    func keysView(_ view: KeysView, deleteWord: Bool)
    func keysViewReturn(_ view: KeysView)
    func keysViewEmoji(_ view: KeysView)
    func keysViewTrackpad(_ view: KeysView)
    func keysView(_ view: KeysView, moveCursorBy offset: Int)
}

struct ReturnKey: Equatable {
    var title: String
    var symbol: String?
    var isBlue = false
    var isEnabled = true
}

final class KeysView: UIView {
    enum Shift { case off, once, locked }
    enum Page { case letters, numbers, symbols }

    weak var delegate: KeysViewDelegate?
    let globeButton = UIButton(type: .system)
    var showsGlobe = false { didSet { if showsGlobe != oldValue { rebuild() } } }
    var field = FieldKind.normal { didSet { if field != oldValue { page = .letters; rebuild() } } }
    var returnKey = ReturnKey(title: "return", symbol: "return.left") { didSet { if returnKey != oldValue { refreshCaps() } } }
    var shift: Shift = .off { didSet { if shift != oldValue { refreshCaps() } } }
    var allowsCapsLock = true
    var showsPopups = true
    /// Shift is being held, so it applies to every letter until it's let go.
    private(set) var isShiftHeld = false

    private final class Press {
        var cap: KeyCap
        let start: Key
        var timer: Timer?
        var choices: [String]?
        var choice = 0
        init(_ cap: KeyCap) { self.cap = cap; start = cap.key }
    }

    private var page: Page = .letters
    private var rows: [[KeyCap]] = []
    private var presses: [UITouch: Press] = [:]
    private var lastShiftTap = Date.distantPast
    private var typedWithShift = false
    private var deleteTimer: Timer?
    private var deleteCount = 0
    /// Set while the space bar is acting as a trackpad.
    private var trackpadX: CGFloat?
    private let popup = KeyPopup()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        // iOS drops touches on fully clear parts of a keyboard.
        backgroundColor = UIColor(white: 0.5, alpha: 0.01)
        globeButton.setImage(UIImage(systemName: "globe"), for: .normal)
        globeButton.tintColor = .label
        globeButton.accessibilityLabel = "Next keyboard"
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: - Layout

    private func layout(for page: Page) -> [[Key]] {
        func row(_ characters: String) -> [Key] { characters.map { .text(String($0)) } }
        if isPad {
            return [row("123"), row("456"), row("789"), [field == .decimal ? .text(Locale.current.decimalSeparator ?? ".") : .blank, .text("0"), .delete]]
        }
        let extras: [Key] = switch field {
        case .email: [.space, .text("@"), .text(".")]
        case .url: [.text("."), .text("/"), .text(".com")]
        case .search: [.space, .text(".")]
        case .handle: [.space, .text("@"), .text("#")]
        default: [.space]
        }
        let bottom: [Key] = [page == .letters ? .numbers : .letters] + (showsGlobe ? [.globe] : []) + [.emoji] + extras + [.enter]
        switch page {
        case .letters:
            return [row("qwertyuiop"), row("asdfghjkl"), [.shift] + row("zxcvbnm") + [.delete], bottom]
        case .numbers:
            return [row("1234567890"), row("-/:;()$&@\""), [.symbols] + row(".,?!'") + [.delete], bottom]
        case .symbols:
            return [row("[]{}#%^*+="), row("_\\|~<>€£¥•"), [.numbers] + row(".,?!'") + [.delete], bottom]
        }
    }

    /// The big number keys, for codes and phone numbers.
    private var isPad: Bool { field == .numbers || field == .decimal }

    private func rebuild() {
        popup.hide()
        rows.joined().forEach { $0.removeFromSuperview() }
        globeButton.removeFromSuperview()
        rows = layout(for: page).map { row in
            row.map { key in
                let cap = KeyCap(key: key, isPad: isPad)
                cap.onActivate = { [weak self] in self?.activate(key) }
                addSubview(cap)
                if key == .globe { cap.isAccessibilityElement = false; addSubview(globeButton) }
                return cap
            }
        }
        addSubview(popup)
        refreshCaps()
        setNeedsLayout()
    }

    private func refreshCaps() {
        for cap in rows.joined() { cap.update(shift: shift, returnKey: returnKey) }
    }

    func show(_ page: Page) {
        guard page != self.page else { return }
        self.page = page
        rebuild()
        layoutIfNeeded()
    }

    // Sizes are Apple's, measured on a 402-point-wide iPhone.
    override func layoutSubviews() {
        super.layoutSubviews()
        let side: CGFloat = 6.7, gap: CGFloat = 6
        let rowHeight = bounds.height / CGFloat(rows.count)
        let keyHeight = rowHeight - (isPad ? 6 : rowHeight > 48 ? 11 : 7)
        let letter = (bounds.width - side * 2 - gap * 9) / 10
        let small = letter * 1.3, wide = letter * 2.78
        for (index, row) in rows.enumerated() {
            let widths = row.map { key -> CGFloat? in
                if isPad { return nil }
                switch key.key {
                case .text:
                    if index == 2 && page != .letters { return nil }
                    // The extra keys beside the space bar.
                    if index == 3 { return field == .url ? nil : field == .search ? letter : small }
                    return letter
                case .shift, .delete, .symbols: return letter * 1.36
                case .numbers, .letters: return index == 2 ? letter * 1.36 : small
                case .globe, .emoji: return small
                case .enter: return field == .search || field == .handle ? letter * 1.92 : wide
                case .space, .blank: return nil
                }
            }
            // Row three pushes shift and delete out to the edges.
            let outer: CGFloat = index == 2 && !isPad ? letter * 0.254 : 0
            let fixed = widths.compactMap { $0 }.reduce(0, +)
            let flexible = widths.filter { $0 == nil }.count
            let free = bounds.width - side * 2 - gap * CGFloat(row.count - 1) - fixed
            let spread = outer > 0 && flexible == 0 ? free / 2 : outer
            var x = side + (flexible == 0 && outer == 0 ? free / 2 : 0)
            for (cap, width) in zip(row, widths) {
                if outer > 0, cap === row.last { x += spread }
                let w = width ?? (free - (flexible > 0 ? spread * 2 : 0)) / CGFloat(flexible)
                cap.frame = CGRect(x: x, y: CGFloat(index) * rowHeight + (rowHeight - keyHeight) / 2, width: w, height: keyHeight)
                if cap.key == .globe { globeButton.frame = cap.frame }
                x += w + gap
                if outer > 0, cap === row.first { x += spread }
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
        guard trackpadX == nil else { return }
        for touch in touches {
            // A second thumb landing types the first thumb's letter now.
            for (other, press) in presses {
                if case .text = press.cap.key { release(other, typing: true) } else if press.cap.key == .space { release(other, typing: true) }
            }
            guard let cap = cap(near: touch.location(in: self)), cap.key != .globe, cap.key != .blank else { continue }
            delegate?.keysViewPressed(self)
            let press = Press(cap)
            presses[touch] = press
            cap.isPressed = true
            switch cap.key {
            case .text:
                // Holding shift means capitals, even if tapping it just turned them off.
                if isShiftHeld, shift == .off { shift = .once }
                touchLetter(press)
            case .delete: startDeleting()
            case .shift:
                isShiftHeld = true
                typedWithShift = false
                tapShift()
            case .space:
                press.timer = after(0.45) { [weak self] in self?.startTrackpad(touch) }
            // These switch right away, so you can slide to a symbol and let go.
            case .numbers, .letters, .symbols:
                show(cap.key == .numbers ? .numbers : cap.key == .letters ? .letters : .symbols)
                if let now = self.cap(near: touch.location(in: self)) { press.cap = now; now.isPressed = true }
            default: break
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let press = presses[touch] else { continue }
            let point = touch.location(in: self)
            if let start = trackpadX, press.cap.key == .space {
                let steps = Int((point.x - start) / 9)
                if steps != 0 {
                    trackpadX = start + CGFloat(steps) * 9
                    delegate?.keysView(self, moveCursorBy: steps)
                }
            } else if press.choices != nil {
                if let choice = popup.choice(at: point.x), choice != press.choice {
                    press.choice = choice
                    popup.select(choice)
                }
            } else if canSlide(press), let next = cap(near: point), next !== press.cap {
                guard case .text = next.key else { continue }
                press.cap.isPressed = false
                next.isPressed = true
                press.cap = next
                touchLetter(press)
            }
        }
    }

    private func canSlide(_ press: Press) -> Bool {
        switch press.start {
        case .text, .numbers, .letters, .symbols: true
        default: false
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        touches.forEach { release($0, typing: true) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touches.forEach { release($0, typing: false) }
    }

    private func release(_ touch: UITouch, typing: Bool) {
        guard let press = presses.removeValue(forKey: touch) else { return }
        press.timer?.invalidate()
        press.cap.isPressed = false
        switch press.cap.key {
        case .text(let character):
            popup.hide()
            guard typing else { break }
            if let choices = press.choices { type(choices[press.choice]) } else { type(cased(character)) }
            // Slid here from 123: go back to letters, like Apple's.
            if press.start == .numbers || press.start == .symbols || press.start == .letters { show(.letters) }
        case .delete: stopDeleting()
        case .shift:
            isShiftHeld = false
            if typedWithShift, shift == .once { shift = .off }
        case .space where trackpadX != nil:
            trackpadX = nil
            rows.joined().forEach { $0.isBlank = false }
        case .numbers, .letters, .symbols: break  // handled on touch down
        default: if typing { activate(press.cap.key) }
        }
    }

    /// Also what VoiceOver runs when a key is double-tapped.
    private func activate(_ key: Key) {
        switch key {
        case .text(let character): type(cased(character))
        case .space:
            delegate?.keysView(self, type: " ")
            show(.letters)
        case .enter: if returnKey.isEnabled { delegate?.keysViewReturn(self) }
        case .delete: delegate?.keysView(self, deleteWord: false)
        case .shift: tapShift()
        case .letters: show(.letters)
        case .numbers: show(.numbers)
        case .symbols: show(.symbols)
        case .emoji: delegate?.keysViewEmoji(self)
        case .globe, .blank: break
        }
    }

    private func cased(_ character: String) -> String {
        shift == .off || character.count > 1 ? character : character.uppercased()
    }

    private func type(_ text: String) {
        typedWithShift = true
        delegate?.keysView(self, type: text)
        if text == "'" { show(.letters) }
    }

    // MARK: - Popups

    private func touchLetter(_ press: Press) {
        guard case .text(let character) = press.cap.key else { return }
        if showsPopups, character.count == 1, field != .numbers, field != .decimal {
            popup.show(press.cap.title, over: press.cap.frame, in: bounds.width)
            bringSubviewToFront(popup)
        }
        press.timer?.invalidate()
        press.timer = after(0.45) { [weak self, weak press] in
            guard let self, let press, field != .numbers, field != .decimal,
                  let choices = Accents.choices(for: character, uppercase: shift != .off, key: press.cap.frame, width: bounds.width) else { return }
            press.choices = choices.all
            press.choice = choices.base
            // The top row has only the suggestion bar's height above it.
            popup.showChoices(choices.all, base: choices.base, over: press.cap.frame, in: bounds.width, room: press.cap.frame.minY + frame.minY)
            bringSubviewToFront(popup)
        }
    }

    // MARK: - Shift, delete, trackpad

    private func tapShift() {
        let doubleTap = shift != .locked && Date().timeIntervalSince(lastShiftTap) < 0.35
        lastShiftTap = Date()
        shift = doubleTap && allowsCapsLock ? .locked : (shift == .off ? .once : .off)
    }

    private func startDeleting() {
        delegate?.keysView(self, deleteWord: false)
        deleteCount = 0
        deleteTimer?.invalidate()
        deleteTimer = after(0.5) { [weak self] in self?.keepDeleting() }
    }

    /// Letters first, then whole words once you've held it a couple of seconds.
    private func keepDeleting() {
        deleteCount += 1
        let byWord = deleteCount > 20
        delegate?.keysViewPressed(self)
        delegate?.keysView(self, deleteWord: byWord)
        deleteTimer = after(byWord ? 0.32 : 0.09) { [weak self] in self?.keepDeleting() }
    }

    private func stopDeleting() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }

    private func startTrackpad(_ touch: UITouch) {
        guard presses[touch] != nil else { return }
        trackpadX = touch.location(in: self).x
        rows.joined().forEach { $0.isBlank = true }
        delegate?.keysViewTrackpad(self)
    }

    /// Lets go of everything, for when the keys are hidden mid-press.
    func releaseAll() {
        Array(presses.keys).forEach { release($0, typing: false) }
        isShiftHeld = false
        stopDeleting()
    }

    private func after(_ seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) -> Timer {
        .scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated { action() } }
    }
}

/// One key. Drawing only; KeysView handles touches.
final class KeyCap: UIView {
    let key: Key
    var onActivate: (() -> Void)?
    var title: String { label.text ?? "" }
    var isPressed = false { didSet { recolor() } }
    /// No label, dimmed: the space bar is a trackpad.
    var isBlank = false {
        didSet {
            UIView.animate(withDuration: 0.15) { [self] in
                label.alpha = isBlank ? 0 : 1
                icon.alpha = isBlank ? 0 : 1
                recolor()
            }
        }
    }

    private let label = UILabel()
    private let icon = UIImageView()
    private var isHighlighted = false
    private var returnKey: ReturnKey?
    private let isPad: Bool
    private let letters = UILabel()

    init(key: Key, isPad: Bool) {
        self.key = key
        self.isPad = isPad
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerRadius = Palette.corner
        layer.cornerCurve = .continuous
        if !Palette.isModern {
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = 0.3
            layer.shadowRadius = 0
            layer.shadowOffset = CGSize(width: 0, height: 1)
        }
        label.textAlignment = .center
        label.textColor = .label
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        icon.contentMode = .center
        icon.tintColor = .label
        addSubview(label)
        addSubview(icon)
        if isPad, case .text(let digit) = key, let text = Self.padLetters[digit] {
            letters.attributedText = NSAttributedString(string: text, attributes: [.kern: 2, .font: UIFont.systemFont(ofSize: 10, weight: .semibold)])
            letters.textAlignment = .center
            addSubview(letters)
        }
        isHidden = key == .blank
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
        recolor()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private static let padLetters = ["2": "ABC", "3": "DEF", "4": "GHI", "5": "JKL", "6": "MNO", "7": "PQRS", "8": "TUV", "9": "WXYZ"]

    func update(shift: KeysView.Shift, returnKey: ReturnKey) {
        var symbol: String?
        label.font = .key(18, weight: 430)
        switch key {
        case .text(let character):
            label.text = shift == .off || character.count > 1 ? character : character.uppercased()
            let isLower = character.first!.isLetter && shift == .off
            label.font = character.count > 1 ? .key(16) : isLower ? .key(25) : .key(22, weight: 460)
        case .space, .blank: label.text = nil
        case .enter:
            self.returnKey = returnKey
            symbol = returnKey.symbol
            label.text = symbol == nil ? returnKey.title : nil
        case .letters: label.text = "ABC"
        case .numbers: label.text = "123"
        case .symbols: label.text = "#+="
        case .delete: symbol = "delete.left"
        case .shift: symbol = ["shift", "shift.fill", "capslock.fill"][shift == .off ? 0 : shift == .once ? 1 : 2]
        case .emoji: break
        case .globe: break
        }
        if key == .symbols { label.font = .key(16, weight: 430) }
        if isPad { label.font = .key(26) }
        isHighlighted = key == .shift && shift != .off
        icon.image = key == .emoji ? .grin(size: 19) : symbol.flatMap { UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .regular)) }
        recolor()
        accessibilityLabel = switch key {
        case .shift: shift == .locked ? "Caps lock" : "Shift"
        case .delete: "Delete"
        case .space: "Space"
        case .emoji: "Emoji"
        case .enter: returnKey.title
        default: label.text
        }
    }

    private func recolor() {
        let isBlue = key == .enter && returnKey?.isBlue == true && returnKey?.isEnabled == true
        let rest: UIColor = isHighlighted && !Palette.isModern ? .white : isBlue ? Palette.returnBlue : isPad && (key == .delete || !isDigit) ? .clear : isLetterLike ? Palette.key : Palette.specialKey
        // Letters keep their color and show a popup instead.
        backgroundColor = isBlank ? Palette.blankKey : isPressed && (isPad || !isPlainLetter) ? Palette.pressedKey : rest
        let ink: UIColor = isBlue && !isPressed ? .white : isHighlighted && !Palette.isModern ? .black
            : key == .enter && returnKey?.isEnabled == false ? .tertiaryLabel : .label
        icon.tintColor = ink
        label.textColor = ink
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 2, dy: 0).offsetBy(dx: 0, dy: isPad ? -5 : -0.6)
        letters.frame = CGRect(x: 0, y: bounds.height - 15, width: bounds.width, height: 12)
        icon.frame = bounds
        if !Palette.isModern { layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: Palette.corner).cgPath }
    }

    override func accessibilityActivate() -> Bool {
        onActivate?()
        return true
    }

    private var isDigit: Bool {
        if case .text(let text) = key { text.first?.isNumber == true } else { false }
    }
    private var isPlainLetter: Bool {
        if case .text = key { true } else { false }
    }
    private var isLetterLike: Bool { isPlainLetter || key == .space }
}
