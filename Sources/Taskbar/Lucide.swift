import AppKit
import SwiftUI

// MARK: - Icons

/// Icons from Lucide (https://lucide.dev), copied from lucide-static 1.88.0. Each is
/// the shapes from the icon's SVG, on Lucide's 24×24 grid. Lucide is under the ISC
/// licence, and the icons it took from Feather under MIT: see
/// Resources/Lucide-LICENSE.txt, which ships inside the app.
/// To add one, copy the shapes from its SVG on lucide.dev into a new case.
enum Lucide: String, CaseIterable {
    case appWindowMac = "app-window-mac"
    case calculator
    case chevronLeft = "chevron-left"
    case chevronRight = "chevron-right"
    case circle
    case circleCheck = "circle-check"
    case circleDot = "circle-dot"
    case globe
    case grip
    case house
    case lock
    case pause
    case pin
    case play
    case plus
    case square
    case squareMinus = "square-minus"
    case timer
    case trash2 = "trash-2"
    case volume
    case volume1 = "volume-1"
    case volume2 = "volume-2"
    case volumeX = "volume-x"
    case x

    private static let speaker = """
        <path d="M11 4.702a.705.705 0 0 0-1.203-.498L6.413 7.587A1.4 1.4 0 0 1 5.416 8H3a1 1 0 0 0-1 1v6a1 1 0 0 0 1 1h2.416a1.4 1.4 0 0 1 .997.413l3.383 3.384A.705.705 0 0 0 11 19.298z" />
        """

    fileprivate var svg: String {
        switch self {
        case .appWindowMac: return """
            <rect width="20" height="16" x="2" y="4" rx="2" />
            <path d="M6 8h.01" />
            <path d="M10 8h.01" />
            <path d="M14 8h.01" />
            """
        case .calculator: return """
            <rect width="16" height="20" x="4" y="2" rx="2" />
            <line x1="8" x2="16" y1="6" y2="6" />
            <line x1="16" x2="16" y1="14" y2="18" />
            <path d="M16 10h.01" />
            <path d="M12 10h.01" />
            <path d="M8 10h.01" />
            <path d="M12 14h.01" />
            <path d="M8 14h.01" />
            <path d="M12 18h.01" />
            <path d="M8 18h.01" />
            """
        case .chevronLeft: return #"<path d="m15 18-6-6 6-6" />"#
        case .chevronRight: return #"<path d="m9 18 6-6-6-6" />"#
        case .circle: return #"<circle cx="12" cy="12" r="10" />"#
        case .circleCheck: return """
            <circle cx="12" cy="12" r="10" />
            <path d="m16 9-5.5 5.5L8 12" />
            """
        case .circleDot: return """
            <circle cx="12" cy="12" r="1" />
            <circle cx="12" cy="12" r="10" />
            """
        case .globe: return """
            <circle cx="12" cy="12" r="10" />
            <path d="M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20" />
            <path d="M2 12h20" />
            """
        case .grip: return """
            <circle cx="12" cy="5" r="1" />
            <circle cx="19" cy="5" r="1" />
            <circle cx="5" cy="5" r="1" />
            <circle cx="12" cy="12" r="1" />
            <circle cx="19" cy="12" r="1" />
            <circle cx="5" cy="12" r="1" />
            <circle cx="12" cy="19" r="1" />
            <circle cx="19" cy="19" r="1" />
            <circle cx="5" cy="19" r="1" />
            """
        case .house: return """
            <path d="M15 21v-8a1 1 0 0 0-1-1h-4a1 1 0 0 0-1 1v8" />
            <path d="M3 10a2 2 0 0 1 .709-1.528l7-6a2 2 0 0 1 2.582 0l7 6A2 2 0 0 1 21 10v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" />
            """
        case .lock: return """
            <rect width="18" height="11" x="3" y="11" rx="2" ry="2" />
            <path d="M7 11V7a5 5 0 0 1 10 0v4" />
            """
        case .pause: return """
            <rect x="14" y="3" width="5" height="18" rx="1" />
            <rect x="5" y="3" width="5" height="18" rx="1" />
            """
        case .pin: return """
            <path d="M12 17v5" />
            <path d="M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1z" />
            """
        case .play: return """
            <path d="M5 5a2 2 0 0 1 3.008-1.728l11.997 6.998a2 2 0 0 1 .003 3.458l-12 7A2 2 0 0 1 5 19z" />
            """
        case .plus: return """
            <path d="M5 12h14" />
            <path d="M12 5v14" />
            """
        case .square: return #"<rect width="18" height="18" x="3" y="3" rx="2" />"#
        case .squareMinus: return """
            <rect width="18" height="18" x="3" y="3" rx="2" />
            <path d="M8 12h8" />
            """
        case .timer: return """
            <line x1="10" x2="14" y1="2" y2="2" />
            <line x1="12" x2="15" y1="14" y2="11" />
            <circle cx="12" cy="14" r="8" />
            """
        case .trash2: return """
            <path d="M10 11v6" />
            <path d="M14 11v6" />
            <path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6" />
            <path d="M3 6h18" />
            <path d="M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2" />
            """
        case .volume: return Self.speaker
        case .volume1: return Self.speaker + #"<path d="M16 9a5 5 0 0 1 0 6" />"#
        case .volume2: return Self.speaker + """
            <path d="M16 9a5 5 0 0 1 0 6" />
            <path d="M19.364 18.364a9 9 0 0 0 0-12.728" />
            """
        case .volumeX: return """
            <path d="M11 4.702a.7.7 0 0 0-1.203-.498L6.413 7.587A1.4 1.4 0 0 1 5.416 8H3a1 1 0 0 0-1 1v6a1 1 0 0 0 1 1h2.416a1.4 1.4 0 0 1 .997.413l3.383 3.384A.7.7 0 0 0 11 19.298z" />
            <path d="m16.5 14.5 5-5" />
            <path d="m16.5 9.5 5 5" />
            """
        case .x: return """
            <path d="M18 6 6 18" />
            <path d="m6 6 12 12" />
            """
        }
    }
}

/// A Lucide icon, drawn as Lucide draws it: strokes with round ends and corners, in
/// the foreground style, so it takes the text color the way SF Symbols do.
struct LucideIcon: View {
    let icon: Lucide
    var size: CGFloat
    /// Stroke width on the 24-unit grid. Lucide's own is 2.
    var weight: CGFloat
    /// Also fill the closed shapes, like an SF Symbol's ".fill" form.
    var filled: Bool

    init(_ icon: Lucide, size: CGFloat = 16, weight: CGFloat = 2, filled: Bool = false) {
        self.icon = icon
        self.size = size
        self.weight = weight
        self.filled = filled
    }

    var body: some View {
        ZStack {
            if filled {
                LucideShape(icon: icon, closedOnly: true).fill()
            }
            LucideShape(icon: icon, closedOnly: false)
                .stroke(style: StrokeStyle(lineWidth: weight * size / 24, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
    }
}

/// An icon's shapes, scaled from the 24-unit grid to fill the frame.
private struct LucideShape: Shape {
    let icon: Lucide
    let closedOnly: Bool

    func path(in rect: CGRect) -> Path {
        let shapes = SVGShapes.of(icon)
        let scale = min(rect.width, rect.height) / 24
        let fit = CGAffineTransform(translationX: rect.midX - 12 * scale, y: rect.midY - 12 * scale)
            .scaledBy(x: scale, y: scale)
        return Path(closedOnly ? shapes.closed : shapes.all).applying(fit)
    }
}

// MARK: - Reading the SVG

/// Reads the SVG shapes Lucide uses: path, circle, ellipse, rect, line, polyline and
/// polygon. Each icon is read once.
private struct SVGShapes {
    /// Everything, for the stroke.
    let all: CGPath
    /// Only the closed shapes, for the fill of a filled icon.
    let closed: CGPath

    private static let cache: [Lucide: SVGShapes] = Dictionary(
        uniqueKeysWithValues: Lucide.allCases.map { ($0, SVGShapes(markup: $0.svg)) }
    )

    static func of(_ icon: Lucide) -> SVGShapes { cache[icon]! }

    private init(markup: String) {
        let all = CGMutablePath(), closed = CGMutablePath()
        let tags = try! NSRegularExpression(pattern: #"<(\w+)\s([^>]*?)/?>"#)
        let attributes = try! NSRegularExpression(pattern: #"([\w-]+)\s*=\s*"([^"]*)""#)
        let text = markup as NSString

        for tag in tags.matches(in: markup, range: NSRange(location: 0, length: text.length)) {
            let name = text.substring(with: tag.range(at: 1))
            var values: [String: String] = [:]
            for attribute in attributes.matches(in: markup, range: tag.range(at: 2)) {
                values[text.substring(with: attribute.range(at: 1))] = text.substring(with: attribute.range(at: 2))
            }
            func number(_ key: String) -> CGFloat { CGFloat(Double(values[key] ?? "") ?? 0) }
            func addClosed(_ path: CGPath) { all.addPath(path); closed.addPath(path) }

            switch name {
            case "path":
                var reader = PathReader(all: all, closed: closed)
                reader.read(values["d"] ?? "")
            case "circle":
                let r = number("r")
                addClosed(CGPath(ellipseIn: CGRect(x: number("cx") - r, y: number("cy") - r, width: 2 * r, height: 2 * r),
                                 transform: nil))
            case "ellipse":
                let rx = number("rx"), ry = number("ry")
                addClosed(CGPath(ellipseIn: CGRect(x: number("cx") - rx, y: number("cy") - ry, width: 2 * rx, height: 2 * ry),
                                 transform: nil))
            case "rect":
                let box = CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
                // One corner radius given stands for both.
                var rx = values["rx"] != nil ? number("rx") : number("ry")
                var ry = values["ry"] != nil ? number("ry") : rx
                rx = min(rx, box.width / 2)
                ry = min(ry, box.height / 2)
                addClosed(CGPath(roundedRect: box, cornerWidth: rx, cornerHeight: ry, transform: nil))
            case "line":
                all.move(to: CGPoint(x: number("x1"), y: number("y1")))
                all.addLine(to: CGPoint(x: number("x2"), y: number("y2")))
            case "polyline", "polygon":
                var scanner = PathScanner(values["points"] ?? "")
                var points: [CGPoint] = []
                while let x = scanner.number(), let y = scanner.number() { points.append(CGPoint(x: x, y: y)) }
                guard !points.isEmpty else { continue }
                let path = CGMutablePath()
                path.addLines(between: points)
                if name == "polygon" { path.closeSubpath(); addClosed(path) } else { all.addPath(path) }
            default:
                break
            }
        }
        self.all = all
        self.closed = closed
    }
}

/// Reads an SVG path's "d" text: every command, absolute and relative.
private struct PathReader {
    let all: CGMutablePath
    let closed: CGMutablePath
    private var subpath = CGMutablePath()
    private var subpathIsClosed = false
    private var current = CGPoint.zero
    private var subpathStart = CGPoint.zero
    /// The last curve's second control point, which S and T reflect.
    private var lastCubicControl: CGPoint?
    private var lastQuadControl: CGPoint?

    init(all: CGMutablePath, closed: CGMutablePath) {
        self.all = all
        self.closed = closed
    }

    mutating func read(_ d: String) {
        var scanner = PathScanner(d)
        var command: UInt8 = 0

        reading: while true {
            if let next = scanner.command() {
                command = next
            } else if command == 0 || !scanner.hasNumber() {
                break   // the end, or text that isn't a path
            }
            let relative = command >= UInt8(ascii: "a")
            let origin = relative ? current : .zero
            func point() -> CGPoint? {
                guard let x = scanner.number(), let y = scanner.number() else { return nil }
                return CGPoint(x: origin.x + x, y: origin.y + y)
            }
            var cubicControl: CGPoint?
            var quadControl: CGPoint?

            switch command | 0x20 {   // lowercased
            case UInt8(ascii: "m"):
                guard let p = point() else { break reading }
                flush()
                subpath.move(to: p)
                current = p
                subpathStart = p
                // Pairs after a move are lines.
                command = relative ? UInt8(ascii: "l") : UInt8(ascii: "L")
            case UInt8(ascii: "l"):
                guard let p = point() else { break reading }
                line(to: p)
            case UInt8(ascii: "h"):
                guard let x = scanner.number() else { break reading }
                line(to: CGPoint(x: relative ? current.x + x : x, y: current.y))
            case UInt8(ascii: "v"):
                guard let y = scanner.number() else { break reading }
                line(to: CGPoint(x: current.x, y: relative ? current.y + y : y))
            case UInt8(ascii: "c"):
                guard let c1 = point(), let c2 = point(), let p = point() else { break reading }
                begin()
                subpath.addCurve(to: p, control1: c1, control2: c2)
                current = p
                cubicControl = c2
            case UInt8(ascii: "s"):
                let c1 = reflected(lastCubicControl)
                guard let c2 = point(), let p = point() else { break reading }
                begin()
                subpath.addCurve(to: p, control1: c1, control2: c2)
                current = p
                cubicControl = c2
            case UInt8(ascii: "q"):
                guard let c = point(), let p = point() else { break reading }
                begin()
                subpath.addQuadCurve(to: p, control: c)
                current = p
                quadControl = c
            case UInt8(ascii: "t"):
                let c = reflected(lastQuadControl)
                guard let p = point() else { break reading }
                begin()
                subpath.addQuadCurve(to: p, control: c)
                current = p
                quadControl = c
            case UInt8(ascii: "a"):
                guard let rx = scanner.number(), let ry = scanner.number(), let rotation = scanner.number(),
                      let large = scanner.flag(), let sweep = scanner.flag(), let p = point()
                else { break reading }
                arc(rx: rx, ry: ry, rotation: rotation, large: large, sweep: sweep, to: p)
            case UInt8(ascii: "z"):
                if !subpath.isEmpty {
                    subpath.closeSubpath()
                    subpathIsClosed = true
                }
                current = subpathStart
                flush()
                command = 0   // nothing repeats a close: the next command must be named
            default:
                break reading
            }
            lastCubicControl = cubicControl
            lastQuadControl = quadControl
        }
        flush()
    }

    /// Moves the finished subpath into the icon's paths.
    private mutating func flush() {
        if !subpath.isEmpty {
            all.addPath(subpath)
            if subpathIsClosed { closed.addPath(subpath) }
        }
        subpath = CGMutablePath()
        subpathIsClosed = false
    }

    /// After a close, drawing carries on from the closed subpath's start.
    private mutating func begin() {
        if subpath.isEmpty { subpath.move(to: current) }
    }

    private mutating func line(to p: CGPoint) {
        begin()
        subpath.addLine(to: p)
        current = p
    }

    private func reflected(_ control: CGPoint?) -> CGPoint {
        guard let control else { return current }
        return CGPoint(x: 2 * current.x - control.x, y: 2 * current.y - control.y)
    }

    /// An elliptical arc, turned from SVG's endpoints form into a centre and angles
    /// (SVG 1.1, appendix F.6.5), then drawn as a unit circle stretched onto it.
    private mutating func arc(rx: CGFloat, ry: CGFloat, rotation: CGFloat, large: Bool, sweep: Bool, to end: CGPoint) {
        begin()
        let start = current
        current = end
        guard start != end else { return }
        var rx = abs(rx), ry = abs(ry)
        guard rx > 0, ry > 0 else { subpath.addLine(to: end); return }

        let phi = rotation * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)
        let dx = (start.x - end.x) / 2, dy = (start.y - end.y) / 2
        let x1 = cosPhi * dx + sinPhi * dy
        let y1 = -sinPhi * dx + cosPhi * dy

        // Radii too small to reach are scaled up until they just do.
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 { rx *= sqrt(lambda); ry *= sqrt(lambda) }

        let numerator = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var coefficient = denominator == 0 ? 0 : sqrt(max(0, numerator / denominator))
        if large == sweep { coefficient = -coefficient }
        let cx1 = coefficient * rx * y1 / ry
        let cy1 = -coefficient * ry * x1 / rx
        let center = CGPoint(x: cosPhi * cx1 - sinPhi * cy1 + (start.x + end.x) / 2,
                             y: sinPhi * cx1 + cosPhi * cy1 + (start.y + end.y) / 2)

        let startAngle = atan2((y1 - cy1) / ry, (x1 - cx1) / rx)
        let endAngle = atan2((-y1 - cy1) / ry, (-x1 - cx1) / rx)
        var delta = endAngle - startAngle
        if sweep && delta < 0 { delta += 2 * .pi }
        if !sweep && delta > 0 { delta -= 2 * .pi }

        let ellipse = CGAffineTransform(translationX: center.x, y: center.y)
            .rotated(by: phi)
            .scaledBy(x: rx, y: ry)
        subpath.addArc(center: .zero, radius: 1, startAngle: startAngle, endAngle: startAngle + delta,
                       clockwise: delta < 0, transform: ellipse)
    }
}

/// Splits path text into commands, numbers and arc flags.
private struct PathScanner {
    private let bytes: [UInt8]
    private var index = 0

    init(_ text: String) { bytes = Array(text.utf8) }

    private static let commands = Set("MmLlHhVvCcSsQqTtAaZz".utf8)

    private mutating func skipSeparators() {
        while index < bytes.count, [0x20, 0x2C, 0x09, 0x0A, 0x0D].contains(bytes[index]) { index += 1 }
    }

    private func isDigit(_ byte: UInt8) -> Bool { byte >= 0x30 && byte <= 0x39 }

    mutating func command() -> UInt8? {
        skipSeparators()
        guard index < bytes.count, Self.commands.contains(bytes[index]) else { return nil }
        defer { index += 1 }
        return bytes[index]
    }

    mutating func hasNumber() -> Bool {
        skipSeparators()
        guard index < bytes.count else { return false }
        let byte = bytes[index]
        return isDigit(byte) || byte == UInt8(ascii: "-") || byte == UInt8(ascii: "+") || byte == UInt8(ascii: ".")
    }

    /// A number such as -1.5, .705 or 1e-3. "0.5.5" is two numbers, as SVG allows.
    mutating func number() -> CGFloat? {
        skipSeparators()
        let start = index
        if index < bytes.count, bytes[index] == UInt8(ascii: "-") || bytes[index] == UInt8(ascii: "+") { index += 1 }
        var digits = false
        while index < bytes.count, isDigit(bytes[index]) { index += 1; digits = true }
        if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
            index += 1
            while index < bytes.count, isDigit(bytes[index]) { index += 1; digits = true }
        }
        guard digits else { index = start; return nil }
        if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
            let mark = index
            index += 1
            if index < bytes.count, bytes[index] == UInt8(ascii: "-") || bytes[index] == UInt8(ascii: "+") { index += 1 }
            var exponent = false
            while index < bytes.count, isDigit(bytes[index]) { index += 1; exponent = true }
            if !exponent { index = mark }
        }
        return Double(String(decoding: bytes[start..<index], as: UTF8.self)).map { CGFloat($0) }
    }

    /// An arc flag: a single 0 or 1, which may run straight into the next number.
    mutating func flag() -> Bool? {
        skipSeparators()
        guard index < bytes.count, bytes[index] == UInt8(ascii: "0") || bytes[index] == UInt8(ascii: "1") else { return nil }
        defer { index += 1 }
        return bytes[index] == UInt8(ascii: "1")
    }
}
