// The enlarged letter above your finger, and the row of accents you get by
// holding a key.

import UIKit

final class KeyPopup: UIView {
    private let shape = CAShapeLayer()
    private let label = UILabel()
    private let highlight = UIView()
    private var cells: [UILabel] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 5
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.addSublayer(shape)
        label.font = .systemFont(ofSize: 37, weight: .light)
        label.textAlignment = .center
        label.textColor = .label
        addSubview(label)
        highlight.backgroundColor = .systemBlue
        highlight.layer.cornerRadius = 8
        highlight.layer.cornerCurve = .continuous
        addSubview(highlight)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// One letter in a balloon that flows down into its key. All frames are in
    /// the superview's coordinates.
    func show(_ text: String, over key: CGRect, in width: CGFloat) {
        clear()
        let flare: CGFloat = 11, rise: CGFloat = 56
        let left = key.minX - flare < 4 ? 0 : flare
        let right = key.maxX + flare > width - 4 ? 0 : flare
        // An edge key leans inward, all of the flare on one side.
        let balloon = CGRect(x: key.minX - (right == 0 ? flare * 2 : left), y: key.minY - rise, width: key.width + flare * 2, height: rise - 10)
        frame = CGRect(x: balloon.minX, y: balloon.minY, width: balloon.width, height: key.maxY - balloon.minY)

        let stem = key.offsetBy(dx: -balloon.minX, dy: -balloon.minY)
        let top = balloon.height - 8, neck = stem.minY + 6, r: CGFloat = 12, c = Palette.corner
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 0, y: r))
        path.addArc(withCenter: CGPoint(x: r, y: r), radius: r, startAngle: .pi, endAngle: .pi * 1.5, clockwise: true)
        path.addArc(withCenter: CGPoint(x: bounds.width - r, y: r), radius: r, startAngle: .pi * 1.5, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: bounds.width, y: top - 6))
        path.addCurve(to: CGPoint(x: stem.maxX, y: neck), controlPoint1: CGPoint(x: bounds.width, y: top + 8), controlPoint2: CGPoint(x: stem.maxX, y: top + 2))
        path.addArc(withCenter: CGPoint(x: stem.maxX - c, y: stem.maxY - c), radius: c, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addArc(withCenter: CGPoint(x: stem.minX + c, y: stem.maxY - c), radius: c, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: stem.minX, y: neck))
        path.addCurve(to: CGPoint(x: 0, y: top - 6), controlPoint1: CGPoint(x: stem.minX, y: top + 2), controlPoint2: CGPoint(x: 0, y: top + 8))
        path.close()
        draw(path)
        label.text = text
        label.frame = CGRect(x: 0, y: stem.minY - 54, width: bounds.width, height: 46)
        label.isHidden = false
        isHidden = false
    }

    /// A row of choices. `top` is how high above the key there's room to go.
    func showChoices(_ choices: [String], base: Int, over key: CGRect, in width: CGFloat, room: CGFloat) {
        clear()
        let cell = min(37.7, (width - 18) / CGFloat(choices.count))
        let height = min(65, room - 5)
        let panelWidth = cell * CGFloat(choices.count) + 10
        let x = min(max(key.midX - cell * (CGFloat(base) + 0.5) - 5, 4), width - panelWidth - 4)
        frame = CGRect(x: x, y: key.minY - 5 - height, width: panelWidth, height: height)
        draw(UIBezierPath(roundedRect: bounds, cornerRadius: 12))
        cells = choices.enumerated().map { index, text in
            let label = UILabel(frame: CGRect(x: 5 + cell * CGFloat(index), y: 4, width: cell, height: height - 8))
            label.text = text
            label.font = .key(24)
            label.adjustsFontSizeToFitWidth = true
            label.textAlignment = .center
            addSubview(label)
            return label
        }
        highlight.isHidden = false
        isHidden = false
        select(base)
    }

    /// Which choice is nearest a finger at `x`, in the superview.
    func choice(at x: CGFloat) -> Int? {
        cells.indices.min { abs(cells[$0].center.x + frame.minX - x) < abs(cells[$1].center.x + frame.minX - x) }
    }

    func select(_ index: Int) {
        for (i, cell) in cells.enumerated() { cell.textColor = i == index ? .white : .label }
        highlight.frame = cells[index].frame.insetBy(dx: 0, dy: max((bounds.height - 56) / 2, 0))
    }

    func hide() {
        clear()
        isHidden = true
    }

    private func clear() {
        cells.forEach { $0.removeFromSuperview() }
        cells = []
        highlight.isHidden = true
        label.isHidden = true
    }

    private func draw(_ path: UIBezierPath) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.path = path.cgPath
        shape.fillColor = Palette.popup.resolvedColor(with: traitCollection).cgColor
        layer.shadowPath = path.cgPath
        CATransaction.commit()
    }
}

/// What holding a key offers, in Apple's order.
enum Accents {
    private static let table: [String: String] = [
        "a": "àáâäǎæãåāăą", "c": "çćčċ", "d": "ďð", "e": "èéêëěẽēėę", "g": "ğġ", "h": "ħ", "i": "ìíîïǐĩīıį",
        "k": "ķ", "l": "łļľ", "n": "ñńņň", "o": "òóôöǒœøõō", "r": "ř", "s": "ßśšşș", "t": "þțť", "u": "ùúûüǔũūűů",
        "w": "ŵ", "y": "ýŷÿ", "z": "źžż",
        "0": "°", "-": "–—•", "/": "\\", "$": "₽¥€¢£₩", "&": "§", "\"": "„“”«»", ".": "…", "?": "¿", "!": "¡", "'": "‘’`",
        "%": "‰", "=": "≠≈",
    ]

    /// The choices left to right, and which one is the key itself. The key sits
    /// under your finger; the rest fan out right, then left, as space allows.
    static func choices(for character: String, uppercase: Bool, key: CGRect, width: CGFloat) -> (all: [String], base: Int)? {
        guard let extras = table[character.lowercased()] else { return nil }
        let shown = extras.map { uppercase && $0 != "ß" ? $0.uppercased() : String($0) }
        let cell = min(37.7, (width - 18) / CGFloat(shown.count + 1))
        let roomRight = max(Int((width - 9 - key.midX - cell / 2) / cell + 0.3), 0)
        let roomLeft = max(Int((key.midX - cell / 2 - 9) / cell + 0.3), 0)
        var left: [String] = [], right: [String] = []
        var needLeft = min(max(shown.count - roomRight, 0), roomLeft)
        for choice in shown {
            if needLeft > left.count, right.count > left.count || right.count >= roomRight { left.append(choice) }
            else if right.count < roomRight { right.append(choice) }
            else { left.append(choice); needLeft += 1 }
        }
        return (left.reversed() + [uppercase ? character.uppercased() : character] + right, left.count)
    }
}
