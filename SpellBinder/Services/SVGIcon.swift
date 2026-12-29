import SwiftUI

/// An SVG image in a single color. Scryfall only has set icons as SVG files, which the system can't load.
///
/// Only reads what those files use: paths, inside of groups or not. Ignores their colors.
nonisolated struct SVGIcon: Sendable {
    struct Layer: Sendable {
        let path: Path
        let fillStyle: FillStyle
    }

    /// The part of the coordinate space that the image shows.
    let viewBox: CGRect
    let layers: [Layer]

    /// `nil` if the file can't be read, or has nothing to show.
    init?(_ data: Data) {
        let reader = SVGReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse(), let viewBox = reader.viewBox, !viewBox.isEmpty, !reader.layers.isEmpty else {
            return nil
        }
        self.viewBox = viewBox
        layers = reader.layers
    }
}

/// Shows an icon in the foreground style, as large as fits.
struct SVGIconView: View {
    let icon: SVGIcon

    var body: some View {
        ZStack {
            ForEach(icon.layers.indices, id: \.self) { index in
                let layer = icon.layers[index]
                LayerShape(path: layer.path, viewBox: icon.viewBox)
                    .fill(style: layer.fillStyle)
            }
        }
        .aspectRatio(icon.viewBox.width / icon.viewBox.height, contentMode: .fit)
    }

    private nonisolated struct LayerShape: Shape {
        let path: Path
        let viewBox: CGRect

        func path(in rect: CGRect) -> Path {
            path.applying(
                CGAffineTransform(translationX: rect.minX, y: rect.minY)
                    .scaledBy(x: rect.width / viewBox.width, y: rect.height / viewBox.height)
                    .translatedBy(x: -viewBox.minX, y: -viewBox.minY)
            )
        }
    }
}

/// Collects the paths in an SVG file.
private nonisolated final class SVGReader: NSObject, XMLParserDelegate {
    private(set) var viewBox: CGRect?
    private(set) var layers: [SVGIcon.Layer] = []
    /// The attributes of each open element, including the ones from the elements around it.
    private var attributes: [[String: String]] = []

    func parser(
        _ parser: XMLParser,
        didStartElement name: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes ownAttributes: [String: String]
    ) {
        let attributes = (attributes.last ?? [:]).merging(ownAttributes) { $1 }
        self.attributes.append(attributes)
        switch name {
        case "svg":
            let numbers = (ownAttributes["viewBox"] ?? "")
                .split { $0 == " " || $0 == "," }
                .compactMap { Double($0) }
            if numbers.count == 4 {
                viewBox = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
            }
        case "path":
            addPath(with: attributes)
        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement name: String,
        namespaceURI: String?,
        qualifiedName: String?
    ) {
        attributes.removeLast()
    }

    private func addPath(with attributes: [String: String]) {
        var pathReader = SVGPathReader(attributes["d"] ?? "")
        let path = pathReader.path()
        guard !path.isEmpty else { return }
        if attributes["fill"] != "none" {
            let isEvenOdd = attributes["fill-rule"] == "evenodd"
            layers.append(SVGIcon.Layer(path: path, fillStyle: FillStyle(eoFill: isEvenOdd)))
        }
        if let stroke = attributes["stroke"], stroke != "none" {
            let width = attributes["stroke-width"].flatMap { Double($0) } ?? 1
            let outline = path.strokedPath(StrokeStyle(lineWidth: width))
            layers.append(SVGIcon.Layer(path: outline, fillStyle: FillStyle()))
        }
    }
}

/// Reads the `d` attribute of an SVG path (https://www.w3.org/TR/SVG11/paths.html#PathData).
private nonisolated struct SVGPathReader {
    private let characters: [UInt8]
    private var index = 0

    init(_ data: String) {
        characters = Array(data.utf8)
    }

    /// Everything up to the first mistake, like browsers do.
    mutating func path() -> Path {
        var path = Path()
        var point = CGPoint.zero
        /// Where the current line started, and where closing it goes back to.
        var start = CGPoint.zero
        /// The last control point, if the last command was the same kind of curve.
        var cubicControl: CGPoint?
        var quadControl: CGPoint?
        var command: UInt8?

        while true {
            skipSeparators()
            guard index < characters.count else { return path }
            if Self.isLetter(characters[index]) {
                command = characters[index]
                index += 1
            } else if command == nil || command == UInt8(ascii: "z") || command == UInt8(ascii: "Z") {
                return path
            }
            guard let currentCommand = command else { return path }
            let isRelative = currentCommand >= UInt8(ascii: "a")
            let origin = isRelative ? point : .zero
            let previousCubicControl = cubicControl
            let previousQuadControl = quadControl
            cubicControl = nil
            quadControl = nil

            switch Character(UnicodeScalar(currentCommand)).lowercased() {
            case "m":
                guard let end = nextPoint(from: origin) else { return path }
                path.move(to: end)
                point = end
                start = end
                // Any more points are lines.
                command = UInt8(ascii: isRelative ? "l" : "L")
            case "l":
                guard let end = nextPoint(from: origin) else { return path }
                path.addLine(to: end)
                point = end
            case "h":
                guard let x = nextNumber() else { return path }
                point.x = origin.x + x
                path.addLine(to: point)
            case "v":
                guard let y = nextNumber() else { return path }
                point.y = origin.y + y
                path.addLine(to: point)
            case "c":
                guard let control1 = nextPoint(from: origin),
                      let control2 = nextPoint(from: origin),
                      let end = nextPoint(from: origin)
                else { return path }
                path.addCurve(to: end, control1: control1, control2: control2)
                cubicControl = control2
                point = end
            case "s":
                guard let control2 = nextPoint(from: origin), let end = nextPoint(from: origin) else { return path }
                let control1 = previousCubicControl.map { Self.mirror($0, at: point) } ?? point
                path.addCurve(to: end, control1: control1, control2: control2)
                cubicControl = control2
                point = end
            case "q":
                guard let control = nextPoint(from: origin), let end = nextPoint(from: origin) else { return path }
                path.addQuadCurve(to: end, control: control)
                quadControl = control
                point = end
            case "t":
                guard let end = nextPoint(from: origin) else { return path }
                let control = previousQuadControl.map { Self.mirror($0, at: point) } ?? point
                path.addQuadCurve(to: end, control: control)
                quadControl = control
                point = end
            case "a":
                guard let radiusX = nextNumber(),
                      let radiusY = nextNumber(),
                      let rotation = nextNumber(),
                      let isLarge = nextFlag(),
                      let isClockwise = nextFlag(),
                      let end = nextPoint(from: origin)
                else { return path }
                path.addSVGArc(
                    from: point,
                    to: end,
                    radii: CGSize(width: abs(radiusX), height: abs(radiusY)),
                    rotation: rotation * .pi / 180,
                    isLarge: isLarge,
                    isClockwise: isClockwise
                )
                point = end
            case "z":
                path.closeSubpath()
                point = start
            default:
                return path
            }
        }
    }

    private static func isLetter(_ character: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(character | 0x20)
    }

    private static func isDigit(_ character: UInt8) -> Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(character)
    }

    private static func mirror(_ point: CGPoint, at center: CGPoint) -> CGPoint {
        CGPoint(x: 2 * center.x - point.x, y: 2 * center.y - point.y)
    }

    private mutating func skipSeparators() {
        while index < characters.count, characters[index] <= UInt8(ascii: " ") || characters[index] == UInt8(ascii: ",") {
            index += 1
        }
    }

    private mutating func nextPoint(from origin: CGPoint) -> CGPoint? {
        guard let x = nextNumber(), let y = nextNumber() else { return nil }
        return CGPoint(x: origin.x + x, y: origin.y + y)
    }

    /// Either 0 or 1, which can be right in front of the next number.
    private mutating func nextFlag() -> Bool? {
        skipSeparators()
        guard index < characters.count else { return nil }
        defer { index += 1 }
        switch characters[index] {
        case UInt8(ascii: "0"): return false
        case UInt8(ascii: "1"): return true
        default: return nil
        }
    }

    /// Numbers only have something between them if they need it: `1.5.5-2` is three of them.
    private mutating func nextNumber() -> Double? {
        skipSeparators()
        let start = index
        skipSign()
        skipDigits()
        if index < characters.count, characters[index] == UInt8(ascii: ".") {
            index += 1
            skipDigits()
        }
        if index < characters.count, characters[index] | 0x20 == UInt8(ascii: "e") {
            index += 1
            skipSign()
            skipDigits()
        }
        return Double(String(decoding: characters[start..<index], as: UTF8.self))
    }

    private mutating func skipSign() {
        if index < characters.count, [UInt8(ascii: "-"), UInt8(ascii: "+")].contains(characters[index]) {
            index += 1
        }
    }

    private mutating func skipDigits() {
        while index < characters.count, Self.isDigit(characters[index]) {
            index += 1
        }
    }
}

private nonisolated extension Path {
    /// Adds an arc that's described by its ends, like in an SVG file, instead of by its center.
    ///
    /// See https://www.w3.org/TR/SVG11/implnote.html#ArcConversionEndpointToCenter.
    mutating func addSVGArc(
        from start: CGPoint,
        to end: CGPoint,
        radii: CGSize,
        rotation: Double,
        isLarge: Bool,
        isClockwise: Bool
    ) {
        guard start != end else { return }
        guard radii.width > 0, radii.height > 0 else {
            addLine(to: end)
            return
        }
        // Where the start is from the middle between both ends, without the rotation.
        let middle = CGPoint(x: (start.x - end.x) / 2, y: (start.y - end.y) / 2)
            .applying(CGAffineTransform(rotationAngle: -rotation))
        // Ellipses that are too small to reach both ends grow until they do.
        let reach = pow(middle.x / radii.width, 2) + pow(middle.y / radii.height, 2)
        let growth = max(1, reach.squareRoot())
        let radiusX = radii.width * growth
        let radiusY = radii.height * growth

        // From here on, everything is scaled so that the ellipse is a circle with a radius of 1.
        let unitStart = CGPoint(x: middle.x / radiusX, y: middle.y / radiusY)
        let distance = pow(unitStart.x, 2) + pow(unitStart.y, 2)
        let offset = max(0, 1 / distance - 1).squareRoot() * (isLarge == isClockwise ? -1 : 1)
        let unitCenter = CGPoint(x: offset * unitStart.y, y: -offset * unitStart.x)
        let startAngle = atan2(unitStart.y - unitCenter.y, unitStart.x - unitCenter.x)
        let endAngle = atan2(-unitStart.y - unitCenter.y, -unitStart.x - unitCenter.x)
        var sweep = endAngle - startAngle
        if isClockwise, sweep < 0 {
            sweep += 2 * .pi
        } else if !isClockwise, sweep > 0 {
            sweep -= 2 * .pi
        }

        let transform = CGAffineTransform(
            translationX: (start.x + end.x) / 2,
            y: (start.y + end.y) / 2
        )
        .rotated(by: rotation)
        .scaledBy(x: radiusX, y: radiusY)
        // Each curve covers at most a quarter of the circle, which is close enough to look perfect.
        let curveCount = max(1, Int((abs(sweep) / (.pi / 2)).rounded(.up)))
        let step = sweep / Double(curveCount)
        let handle = 4 / 3 * tan(step / 4)
        for index in 0..<curveCount {
            let angle1 = startAngle + Double(index) * step
            let angle2 = angle1 + step
            let point1 = CGPoint(x: unitCenter.x + cos(angle1), y: unitCenter.y + sin(angle1))
            let point2 = CGPoint(x: unitCenter.x + cos(angle2), y: unitCenter.y + sin(angle2))
            let control1 = CGPoint(x: point1.x - handle * sin(angle1), y: point1.y + handle * cos(angle1))
            let control2 = CGPoint(x: point2.x + handle * sin(angle2), y: point2.y - handle * cos(angle2))
            addCurve(
                to: index == curveCount - 1 ? end : point2.applying(transform),
                control1: control1.applying(transform),
                control2: control2.applying(transform)
            )
        }
    }
}
