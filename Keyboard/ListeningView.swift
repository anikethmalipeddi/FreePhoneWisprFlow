// Covers the keys while you talk: a live sound wave, and one big tap target.

import UIKit

final class ListeningView: UIControl {
    enum Mode { case starting, listening, working }

    var mode: Mode = .starting { didSet { refresh() } }
    var hint = "" { didSet { label.text = hint; accessibilityLabel = hint } }

    private var levels = [CGFloat](repeating: 0, count: 36)
    private let label = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0.5, alpha: 0.01)  // clear areas ignore touches
        contentMode = .redraw
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.maximumContentSizeCategory = .accessibilityMedium
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 2
        addSubview(label)
        addSubview(spinner)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func begin() {
        levels = levels.map { _ in 0 }
        mode = .starting
    }

    func push(level: Float) {
        // Speech sits around 0.01-0.2 RMS; the square root lifts quiet voices.
        levels.removeFirst()
        levels.append(min(1, CGFloat(level * 6).squareRoot()))
        setNeedsDisplay()
    }

    private func refresh() {
        mode == .working ? spinner.startAnimating() : spinner.stopAnimating()
        setNeedsDisplay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = CGRect(x: 24, y: bounds.height - 62, width: bounds.width - 48, height: 44)
        spinner.center = CGPoint(x: bounds.midX, y: bounds.midY - 20)
    }

    override func draw(_ rect: CGRect) {
        guard mode != .working else { return }
        (mode == .listening ? Palette.accent : .tertiaryLabel).setFill()
        let area = bounds.insetBy(dx: 28, dy: 0)
        let step = area.width / CGFloat(levels.count)
        let width: CGFloat = 4, tallest = bounds.height - 96
        for (index, level) in levels.enumerated() {
            let height = max(width, level * tallest)
            let bar = CGRect(x: area.minX + (CGFloat(index) + 0.5) * step - width / 2,
                             y: bounds.midY - 20 - height / 2, width: width, height: height)
            UIBezierPath(roundedRect: bar, cornerRadius: width / 2).fill()
        }
    }
}
