// The three words above the keys.

import UIKit

final class SuggestionBar: UIView {
    var onChoose: ((Suggestion) -> Void)?
    var suggestions: [Suggestion] = [] { didSet { if suggestions != oldValue { refresh() } } }

    private let buttons = (0..<3).map { _ in UIButton(type: .custom) }
    private let dividers = (0..<2).map { _ in UIView() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        for (index, button) in buttons.enumerated() {
            button.titleLabel?.font = .systemFont(ofSize: 17)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.65
            button.titleLabel?.lineBreakMode = .byTruncatingMiddle
            button.setTitleColor(.label, for: .normal)
            button.layer.cornerRadius = 9
            button.layer.cornerCurve = .continuous
            // Clear parts of a keyboard don't get touches.
            button.backgroundColor = UIColor(white: 0.5, alpha: 0.01)
            button.addAction(UIAction { [weak self] _ in
                guard let self, index < suggestions.count else { return }
                UIDevice.current.playInputClick()
                onChoose?(suggestions[index])
            }, for: .touchUpInside)
            addSubview(button)
        }
        for divider in dividers {
            divider.backgroundColor = .separator
            addSubview(divider)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func refresh() {
        UIView.performWithoutAnimation {
            for (index, button) in buttons.enumerated() {
                let suggestion = index < suggestions.count ? suggestions[index] : nil
                button.setTitle(suggestion.map { $0.kind == .literal ? "“\($0.text)”" : $0.text }, for: .normal)
                button.isEnabled = suggestion != nil
                // The one space will pick for you.
                button.backgroundColor = suggestion?.kind == .correction ? Palette.key.withAlphaComponent(0.7) : UIColor(white: 0.5, alpha: 0.01)
                button.layoutIfNeeded()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width / 3
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: width * CGFloat(index), y: 0, width: width, height: bounds.height).insetBy(dx: 4, dy: 3)
        }
        for (index, divider) in dividers.enumerated() {
            divider.frame = CGRect(x: width * CGFloat(index + 1), y: (bounds.height - 24) / 2, width: 1 / max(traitCollection.displayScale, 1), height: 24)
        }
    }
}
