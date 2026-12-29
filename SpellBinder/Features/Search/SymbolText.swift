import SwiftUI

/// Text from a card, with symbols in place of the codes in braces, like `{T}: Add {G}.`
struct SymbolText: View {
    enum Style {
        /// Symbols in the middle of text.
        case body
        /// Symbols for what a card costs, on a line above its name in the `title` font.
        case titleCost
        /// The same, but next to its name in the `headline` font.
        case headlineCost
    }

    let text: String

    @ScaledMetric private var symbolSize: CGFloat
    /// How far the symbols go below the bottom of the letters, to be centered on the capital ones.
    @ScaledMetric private var symbolDescent: CGFloat

    init(_ text: String, style: Style = .body) {
        self.text = text
        switch style {
        case .body:
            _symbolSize = ScaledMetric(wrappedValue: 14, relativeTo: .body)
            _symbolDescent = ScaledMetric(wrappedValue: 1.25, relativeTo: .body)
        case .titleCost:
            _symbolSize = ScaledMetric(wrappedValue: 18, relativeTo: .title)
            _symbolDescent = ScaledMetric(wrappedValue: 0, relativeTo: .title)
        case .headlineCost:
            _symbolSize = ScaledMetric(wrappedValue: 15, relativeTo: .headline)
            _symbolDescent = ScaledMetric(wrappedValue: 1.5, relativeTo: .headline)
        }
    }

    var body: some View {
        parts.reduce(Text(verbatim: "")) { text, part in
            switch part {
            case .text(let string): Text("\(text)\(Text(verbatim: string))")
            case .symbol(let code): Text("\(text)\(symbol(code))")
            }
        }
        .accessibilityLabel(spokenText)
    }

    private enum Part {
        case text(String)
        /// Without the braces.
        case symbol(String)
    }

    private var parts: [Part] {
        var parts: [Part] = []
        var rest = text[...]
        while let match = rest.firstMatch(of: /\{([^{}]+)\}/) {
            if match.range.lowerBound > rest.startIndex {
                parts.append(.text(String(rest[..<match.range.lowerBound])))
            }
            parts.append(.symbol(String(match.output.1)))
            rest = rest[match.range.upperBound...]
        }
        if !rest.isEmpty {
            parts.append(.text(String(rest)))
        }
        return parts
    }

    private func symbol(_ code: String) -> Text {
        guard let image = ManaSymbol.image(code: code, height: symbolSize) else {
            // One that's newer than the app.
            return Text(verbatim: "{\(code)}")
        }
        // The word joiner keeps the period after it on the same line.
        return Text("\(Text(Image(uiImage: image)).baselineOffset(-symbolDescent))\(Text(verbatim: "\u{2060}"))")
    }

    private var spokenText: String {
        parts.map { part in
            switch part {
            case .text(let string): string
            case .symbol(let code): "\(ManaSymbol.name(code: code)) "
            }
        }
        .joined()
    }
}

/// The symbols that are used on cards. The images are Scryfall's (https://scryfall.com/docs/api/card-symbols).
enum ManaSymbol {
    /// By code and height, because making one takes a moment.
    private static let images = NSCache<NSString, UIImage>()

    /// An image to use inside of text, which can't resize it. `nil` if there's no symbol with this code.
    static func image(code: String, height: CGFloat) -> UIImage? {
        let key = "\(code) \(height)" as NSString
        if let image = images.object(forKey: key) {
            return image
        }
        guard let symbol = UIImage(named: "Mana Symbols/\(assetName(code: code))") else { return nil }

        let size = CGSize(width: height * symbol.size.width / symbol.size.height, height: height)
        // Has some space on both sides, so that symbols next to each other don't touch.
        let padding = height * 0.06
        let paddedSize = CGSize(width: size.width + 2 * padding, height: height)
        let image = UIGraphicsImageRenderer(size: paddedSize).image { _ in
            symbol.draw(in: CGRect(origin: CGPoint(x: padding, y: 0), size: size))
        }
        // The ones without a background have to be in the color of the text to be visible.
        let isTemplate = symbol.renderingMode == .alwaysTemplate
        let result = image.withRenderingMode(isTemplate ? .alwaysTemplate : .alwaysOriginal)
        images.setObject(result, forKey: key)
        return result
    }

    private static func assetName(code: String) -> String {
        switch code {
        case "½": "HALF"
        case "∞": "INFINITY"
        default: code.replacing("/", with: "")
        }
    }

    /// What VoiceOver calls the symbol.
    static func name(code: String) -> String {
        switch code {
        case "T": return String(localized: "Tap")
        case "Q": return String(localized: "Untap")
        case "C": return String(localized: "Colorless")
        case "E": return String(localized: "Energy")
        case "P": return String(localized: "Phyrexian")
        case "S": return String(localized: "Snow")
        default: break
        }
        if let color = ManaColor.allCases.first(where: { $0.code == code }) {
            return String(localized: color.name)
        }
        // Either half can be paid.
        let halves = code.split(separator: "/")
        guard halves.count > 1 else { return code }
        return halves.map { name(code: String($0)) }.formatted(.list(type: .or))
    }
}
