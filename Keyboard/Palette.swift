import UIKit

/// Colors and sizes measured from Apple's keyboard. iOS 26 made every key the
/// same color, rounder, and dropped the shadow.
enum Palette {
    static let isModern = if #available(iOS 26, *) { true } else { false }

    /// The mic button and sound wave. The same blue in light and dark.
    static let accent = UIColor(red: 0.04, green: 0.44, blue: 0.95, alpha: 1)
    static let key = isModern ? dynamic(light: .white, dark: UIColor(white: 0.25, alpha: 1))
        : dynamic(light: .white, dark: UIColor(white: 0.42, alpha: 1))
    static let specialKey = isModern ? key
        : dynamic(light: UIColor(red: 0.67, green: 0.69, blue: 0.73, alpha: 1), dark: UIColor(white: 0.27, alpha: 1))
    static let pressedKey = dynamic(light: UIColor(red: 0.77, green: 0.76, blue: 0.79, alpha: 1), dark: UIColor(white: 0.36, alpha: 1))
    /// Keys while the space bar is a trackpad.
    static let blankKey = dynamic(light: UIColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1), dark: UIColor(white: 0.18, alpha: 1))
    static let popup = isModern ? dynamic(light: .white, dark: UIColor(white: 0.25, alpha: 1)) : dynamic(light: .white, dark: UIColor(white: 0.42, alpha: 1))
    static let returnBlue = UIColor(red: 0, green: 0.478, blue: 1, alpha: 1)
    static let searchField = dynamic(light: UIColor(white: 1, alpha: 0.5), dark: UIColor(white: 1, alpha: 0.12))
    static let corner: CGFloat = isModern ? 8.7 : 5

    static func dynamic(light: UIColor, dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }
}

extension UIFont {
    /// Apple's keyboard uses a narrower font that other apps can't have. The
    /// system font squeezed to 90% is nearly the same.
    static func key(_ size: CGFloat, weight: CGFloat = 400) -> UIFont {
        // The font's own names for its width, weight and optical size.
        let axes: [Int: CGFloat] = [0x77647468: 90, 0x77676874: weight, 0x6F70737A: size]
        let name = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
        return UIFont(descriptor: UIFont.systemFont(ofSize: size).fontDescriptor.addingAttributes([name: axes]), size: size)
    }
}

extension UIImage {
    /// The grinning face on Apple's emoji key, which isn't one of its public icons.
    static func grin(size: CGFloat, line: CGFloat = 1.55) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { context in
            context.cgContext.scaleBy(x: size / 19, y: size / 19)
            let circle = UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: 19, height: 19).insetBy(dx: line / 2, dy: line / 2))
            circle.lineWidth = line
            circle.stroke()
            for x in [6.75, 12.25] { UIBezierPath(ovalIn: CGRect(x: x - 1.12, y: 6, width: 2.24, height: 2.76)).fill() }
            let mouth = UIBezierPath()
            mouth.move(to: CGPoint(x: 3.9, y: 10.6))
            mouth.addQuadCurve(to: CGPoint(x: 15.1, y: 10.6), controlPoint: CGPoint(x: 9.5, y: 12.2))
            mouth.addCurve(to: CGPoint(x: 9.5, y: 15.4), controlPoint1: CGPoint(x: 14.7, y: 13.4), controlPoint2: CGPoint(x: 12.6, y: 15.4))
            mouth.addCurve(to: CGPoint(x: 3.9, y: 10.6), controlPoint1: CGPoint(x: 6.4, y: 15.4), controlPoint2: CGPoint(x: 4.3, y: 13.4))
            mouth.lineWidth = 0.9
            mouth.lineJoinStyle = .round
            mouth.fill()
            mouth.stroke()
            let teeth = UIBezierPath()
            teeth.move(to: CGPoint(x: 4.6, y: 11.3))
            teeth.addQuadCurve(to: CGPoint(x: 14.4, y: 11.3), controlPoint: CGPoint(x: 9.5, y: 12.4))
            teeth.addQuadCurve(to: CGPoint(x: 13.7, y: 12.6), controlPoint: CGPoint(x: 14.2, y: 12.1))
            teeth.addQuadCurve(to: CGPoint(x: 5.3, y: 12.6), controlPoint: CGPoint(x: 9.5, y: 13.4))
            teeth.addQuadCurve(to: CGPoint(x: 4.6, y: 11.3), controlPoint: CGPoint(x: 4.8, y: 12.1))
            teeth.fill(with: .clear, alpha: 1)
        }.withRenderingMode(.alwaysTemplate)
    }
}
