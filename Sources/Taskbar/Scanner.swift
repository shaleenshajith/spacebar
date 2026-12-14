import AppKit
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers
import Vision

// MARK: - Codes

/// One code the scanner found, with every place it was seen: the same code
/// printed twice is one row, with a marker on each.
struct ScannedCode: Identifiable, Equatable {
    /// 1, 2, 3…, as numbered on the picture, in reading order.
    let id: Int
    /// Vision's name for the kind of code, such as VNBarcodeSymbologyQR.
    let symbology: String
    let payload: String
    var places: [Place]

    struct Place: Equatable {
        let picture: Int
        /// Where in the picture: 0 to 1, from the bottom left, as Vision gives it.
        let box: CGRect

        /// The same spot, found twice, say in two overlapping tiles.
        func overlaps(_ other: Place) -> Bool {
            guard picture == other.picture else { return false }
            let shared = box.intersection(other.box)
            guard !shared.isNull else { return false }
            let smaller = min(box.width * box.height, other.box.width * other.box.height)
            return smaller > 0 && shared.width * shared.height > smaller * 0.3
        }
    }

    var kind: String { CodeScanner.symbologyName(symbology) }
    var meaning: CodeMeaning { CodeMeaning(payload) }
}

/// What a code's text means, from the formats phones understand: a link, a
/// Wi-Fi network, a contact card and so on. Anything else is text.
enum CodeMeaning: Equatable {
    case link(URL)
    case wifi(network: String, password: String?, security: String?, hidden: Bool)
    case email(address: String, subject: String?, body: String?)
    case phone(String)
    case message(number: String, body: String?)
    case contact(name: String?)
    case place(latitude: Double, longitude: Double)
    case event(title: String?)
    case twoFactor(account: String)
    case text(String)

    init(_ payload: String) {
        self = Self.parse(payload)
    }

    private static func parse(_ payload: String) -> CodeMeaning {
        let text = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        func after(_ prefix: String) -> String { String(text.dropFirst(prefix.count)) }

        if lower.hasPrefix("http://") || lower.hasPrefix("https://"), let url = link(text) {
            return .link(url)
        }
        if lower.hasPrefix("www."), !text.contains(where: \.isWhitespace), let url = link("https://" + text) {
            return .link(url)
        }
        if lower.hasPrefix("wifi:") {
            let fields = fields(after("wifi:"))
            if let network = fields["S"].map(unquoted), !network.isEmpty {
                let type = fields["T"]?.uppercased() ?? ""
                let password = fields["P"].map(unquoted).flatMap { $0.isEmpty ? nil : $0 }
                return .wifi(network: network, password: password,
                             security: type.isEmpty || type == "NOPASS" ? nil : type,
                             hidden: fields["H"]?.lowercased() == "true")
            }
        }
        if lower.hasPrefix("mailto:"), let parts = URLComponents(string: text) {
            let address = parts.path.removingPercentEncoding ?? parts.path
            if !address.isEmpty {
                return .email(address: address, subject: query("subject", in: parts), body: query("body", in: parts))
            }
        }
        if lower.hasPrefix("matmsg:") {
            let fields = fields(after("matmsg:"))
            if let address = fields["TO"], !address.isEmpty {
                return .email(address: address, subject: fields["SUB"].nonEmpty, body: fields["BODY"].nonEmpty)
            }
        }
        if lower.hasPrefix("tel:") {
            let number = after("tel:").removingPercentEncoding ?? after("tel:")
            if !dialable(number).isEmpty { return .phone(number.trimmingCharacters(in: .whitespaces)) }
        }
        if lower.hasPrefix("smsto:") || lower.hasPrefix("mmsto:") || lower.hasPrefix("sms:") {
            var rest = lower.hasPrefix("sms:") ? after("sms:") : after("smsto:")
            var body: String?
            if let question = rest.firstIndex(of: "?") {
                body = URLComponents(string: "sms:" + rest[question...]).flatMap { query("body", in: $0) }
                rest = String(rest[..<question])
            } else if let colon = rest.firstIndex(of: ":") {
                body = String(rest[rest.index(after: colon)...]).nonEmpty
                rest = String(rest[..<colon])
            }
            let number = rest.removingPercentEncoding ?? rest
            if !dialable(number).isEmpty { return .message(number: number, body: body) }
        }
        if lower.hasPrefix("geo:") {
            let spot = after("geo:").prefix { $0 != ";" && $0 != "?" }
            let numbers = spot.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if numbers.count >= 2, abs(numbers[0]) <= 90, abs(numbers[1]) <= 180 {
                return .place(latitude: numbers[0], longitude: numbers[1])
            }
        }
        if lower.hasPrefix("begin:vcard") {
            if let name = cardLine("FN", in: text) { return .contact(name: name) }
            // N is Family;Given;Middle;Prefix;Suffix.
            let parts = cardLine("N", in: text, unescaping: false)?.split(separator: ";", omittingEmptySubsequences: false) ?? []
            let name = [parts.count > 1 ? parts[1] : "", parts.first ?? ""]
                .map { $0.replacingOccurrences(of: "\\", with: "").trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.joined(separator: " ")
            return .contact(name: name.nonEmpty)
        }
        if lower.hasPrefix("mecard:") {
            // N is Family,Given.
            let parts = fields(after("mecard:"))["N"]?.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
            return .contact(name: parts.reversed().joined(separator: " ").nonEmpty)
        }
        if lower.hasPrefix("begin:vevent") || lower.hasPrefix("begin:vcalendar") {
            return .event(title: cardLine("SUMMARY", in: text))
        }
        if lower.hasPrefix("otpauth://"), let parts = URLComponents(string: text) {
            let label = String((parts.path.removingPercentEncoding ?? parts.path).drop { $0 == "/" })
            return .twoFactor(account: label.nonEmpty ?? query("issuer", in: parts) ?? "an account")
        }
        return .text(payload)
    }

    /// A web address, with its scheme and host in small letters: printed codes
    /// often use capitals, which make a smaller QR code.
    static func link(_ text: String) -> URL? {
        guard var parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = parts.percentEncodedHost, !host.isEmpty else { return nil }
        parts.scheme = scheme
        parts.percentEncodedHost = host.lowercased()
        return parts.url
    }

    /// `K:value;K:value;;`, as Wi-Fi codes, MECARDs and MATMSGs write them, where
    /// a backslash keeps a ; : , or \ as it is. Keys in capitals; the first of each.
    static func fields(_ body: String) -> [String: String] {
        var fields: [String: String] = [:]
        var current = "", escaped = false
        func finish() {
            if let colon = current.firstIndex(of: ":") {
                let key = current[..<colon].uppercased()
                if fields[key] == nil { fields[key] = String(current[current.index(after: colon)...]) }
            }
            current = ""
        }
        for character in body {
            if escaped {
                current.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == ";" {
                finish()
            } else {
                current.append(character)
            }
        }
        finish()
        return fields
    }

    /// A Wi-Fi name or password that could pass for hex comes in quotes.
    private static func unquoted(_ text: String) -> String {
        text.count >= 2 && text.hasPrefix("\"") && text.hasSuffix("\"") ? String(text.dropFirst().dropLast()) : text
    }

    private static func query(_ name: String, in parts: URLComponents) -> String? {
        parts.queryItems?.first { $0.name.lowercased() == name }?.value.nonEmpty
    }

    /// A vCard or calendar line's value, as in `FN;CHARSET=UTF-8:Ada Lovelace`.
    private static func cardLine(_ key: String, in text: String, unescaping: Bool = true) -> String? {
        for line in text.components(separatedBy: .newlines) {
            let upper = line.uppercased()
            guard upper.hasPrefix(key + ":") || upper.hasPrefix(key + ";"), let colon = line.firstIndex(of: ":") else { continue }
            var value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if unescaping {
                value = value.replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\\", with: "")
            }
            return value.nonEmpty
        }
        return nil
    }

    /// The digits and signs a phone dials: "+61 (3) 6200-0000" is "+61362000000".
    static func dialable(_ number: String) -> String {
        number.filter { "+0123456789*#,;".contains($0) }
    }

    var title: String {
        switch self {
        case .link: return "Link"
        case .wifi: return "Wi-Fi network"
        case .email: return "Email"
        case .phone: return "Phone number"
        case .message: return "Text message"
        case .contact: return "Contact"
        case .place: return "Place"
        case .event: return "Event"
        case .twoFactor: return "Two-factor setup"
        case .text(let text): return !text.isEmpty && text.allSatisfy(\.isNumber) ? "Number" : "Text"
        }
    }

    /// The line a row shows.
    var summary: String {
        switch self {
        case .link(let url): return url.absoluteString
        case .wifi(let network, _, _, _): return network
        case .email(let address, _, _): return address
        case .phone(let number): return number
        case .message(let number, _): return number
        case .contact(let name): return name ?? "A contact card"
        case .place(let latitude, let longitude): return "\(latitude), \(longitude)"
        case .event(let title): return title ?? "A calendar event"
        case .twoFactor(let account): return account
        case .text(let text): return CopyNote.describe(text, limit: 300)?.title ?? text
        }
    }

    /// A smaller line under it, if there's more to say.
    var detail: String? {
        switch self {
        case .wifi(_, let password, let security, let hidden):
            let kind = password == nil ? "No password" : "\(security ?? "Secured"), with a password"
            return hidden ? kind + " · Hidden network" : kind
        case .email(_, let subject, _): return subject
        case .message(_, let body): return body
        case .twoFactor: return "A secret key for an authenticator app"
        default: return nil
        }
    }

    var password: String? {
        if case .wifi(_, let password, _, _) = self { return password }
        return nil
    }

    /// A Wi-Fi password, or a two-factor secret, somewhere in the code's text.
    var holdsSecret: Bool {
        switch self {
        case .wifi(_, let password, _, _): return password != nil
        case .twoFactor: return true
        default: return false
        }
    }

    /// Whether what Copy copies is the secret: a two-factor code's whole text is.
    var copyIsSecret: Bool {
        if case .twoFactor = self { return true }
        return false
    }

    /// What Open opens, if anything: a page in your browser, a new email, a call,
    /// a message or a map. Only ever when you click it.
    var openURL: URL? {
        switch self {
        case .link(let url):
            return url
        case .email(let address, let subject, let body):
            var parts = URLComponents()
            parts.scheme = "mailto"
            parts.path = address
            let items = [subject.map { URLQueryItem(name: "subject", value: $0) },
                         body.map { URLQueryItem(name: "body", value: $0) }].compactMap { $0 }
            parts.queryItems = items.isEmpty ? nil : items
            return parts.url
        case .phone(let number):
            return URL(string: "tel:" + Self.dialable(number))
        case .message(let number, _):
            return URL(string: "sms:" + Self.dialable(number))
        case .place(let latitude, let longitude):
            return URL(string: "https://maps.apple.com/?ll=\(latitude),\(longitude)&q=\(latitude),\(longitude)")
        default:
            return nil
        }
    }

    /// The Open button's name, and for a contact or event, adding it.
    var openTitle: String? {
        switch self {
        case .link: return "Open Link"
        case .email: return "Write Email"
        case .phone: return "Call"
        case .message: return "Send Message"
        case .place: return "Show in Maps"
        case .contact: return "Add to Contacts"
        case .event: return "Add to Calendar"
        default: return nil
        }
    }

    /// What Copy copies: the part a row shows, ready to paste.
    func copyText(payload: String) -> String {
        switch self {
        case .link, .wifi, .email, .phone, .message, .place: return summary
        default: return payload
        }
    }
}

private extension Optional where Wrapped == String {
    var nonEmpty: String? { self.flatMap { $0.isEmpty ? nil : $0 } }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Scanner

/// The Code Scanner widget: every QR code and barcode on your screens, in an
/// area you drag over, or in a picture you've copied, read by macOS's own
/// Vision on this Mac. Nothing is kept: results last until the next scan, or
/// until Spacebar quits.
@MainActor
final class CodeScanner: ObservableObject {
    static let shared = CodeScanner()

    enum Source: String, CaseIterable {
        case screen, area, clipboard

        var title: String {
            switch self {
            case .screen: return "Screen"
            case .area: return "Area"
            case .clipboard: return "Clipboard"
            }
        }

        var icon: Lucide {
            switch self {
            case .screen: return .monitor
            case .area: return .squareDashedMousePointer
            case .clipboard: return .clipboardPaste
            }
        }

        var help: String {
            switch self {
            case .screen: return "Scan everything on your screens"
            case .area: return "Drag over the part of the screen with the code, or press Space and click a window"
            case .clipboard: return "Scan a picture you've copied, or picture files copied in Finder"
            }
        }
    }

    enum State: Equatable {
        case ready, scanning, found, nothing, noPicture, needsPermission
        case failed(String)
    }

    struct Picture {
        let image: CGImage
        /// The screen or file it came from.
        let name: String?
    }

    @Published private(set) var state: State = .ready
    @Published private(set) var source: Source?
    @Published private(set) var pictures: [Picture] = []
    @Published private(set) var codes: [ScannedCode] = []
    /// What was just copied, for a moment's tick: "3", "3-password" or "all".
    @Published private(set) var copied: String?
    /// Picking an area: the flyout is out of the way until it's done.
    private var isPicking = false

    func scan(_ source: Source) {
        guard state != .scanning, !isPicking else { return }
        if source != .clipboard, !CGPreflightScreenCaptureAccess() {
            self.source = source
            finish(.needsPermission)
            return
        }
        switch source {
        case .clipboard:
            let pictures = Self.clipboardPictures(NSPasteboard.general)
            guard !pictures.isEmpty else {
                self.source = source
                finish(.noPicture)
                return
            }
            detect(in: pictures, from: source)
        case .screen:
            begin(source)
            Task {
                do {
                    detect(in: try await Self.captureScreens(), from: source)
                } catch {
                    finish(.failed("Couldn't see the screen. \(error.localizedDescription)"))
                }
            }
        case .area:
            // Out of the way while you drag, then back with what it found.
            let wasPinned = FlyoutPins.shared.isPinned(.scanner)
            FlyoutController.shared.close(.scanner)
            isPicking = true
            Task {
                let picture = await Self.captureArea()
                isPicking = false
                if let picture { detect(in: [picture], from: source) }
                FlyoutController.shared.show(.scanner)
                if wasPinned, !FlyoutPins.shared.isPinned(.scanner) { FlyoutPins.shared.toggle(.scanner) }
            }
        }
    }

    private func begin(_ source: Source) {
        self.source = source
        state = .scanning
        resize()
    }

    private func detect(in pictures: [Picture], from source: Source) {
        begin(source)
        let images = pictures.map(\.image)
        Task {
            // Only a small copy of each picture is kept, for the flyout.
            let (found, small) = await Task.detached(priority: .userInitiated) {
                (Self.detect(in: images), images.map { Self.thumbnail(of: $0) })
            }.value
            self.pictures = zip(small, pictures).map { Picture(image: $0, name: $1.name) }
            codes = found
            finish(found.isEmpty ? .nothing : .found)
        }
    }

    private func finish(_ state: State) {
        if state != .found {
            pictures = []
            codes = []
        }
        self.state = state
        resize()
    }

    private func resize() {
        FlyoutController.shared.setHeight(ScannerFlyoutView.height(state: state, codes: codes.count), for: .scanner)
    }

    // MARK: Acting on codes

    func copy(_ code: ScannedCode) {
        let meaning = code.meaning
        copy(meaning.copyText(payload: code.payload), secret: meaning.copyIsSecret)
        flash("\(code.id)")
    }

    /// What the code says, exactly as it says it.
    func copyText(_ code: ScannedCode) {
        copy(code.payload, secret: code.meaning.holdsSecret)
    }

    func copyAll() {
        copy(codes.map(\.payload).joined(separator: "\n"), secret: codes.contains { $0.meaning.holdsSecret })
        flash("all")
    }

    func copyPassword(_ code: ScannedCode) {
        guard let password = code.meaning.password else { return }
        copy(password, secret: true)
        flash("\(code.id)-password")
    }

    /// A secret is marked as a password, so Clipboard History and the copy note leave it out.
    private func copy(_ text: String, secret: Bool) {
        guard secret else { return copyToPasteboard(text) }
        let pasteboard = NSPasteboard.general
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        pasteboard.declareTypes([.string, concealed], owner: nil)
        pasteboard.setString(text, forType: .string)
        pasteboard.setString("", forType: concealed)
    }

    func open(_ code: ScannedCode) {
        let meaning = code.meaning
        if let url = meaning.openURL {
            NSWorkspace.shared.open(url)
            return
        }
        // A contact or event: as a file, which Contacts or Calendar asks to add.
        var text = code.payload
        let name: String
        switch meaning {
        case .contact:
            guard text.lowercased().hasPrefix("begin:vcard") else { return }
            name = "Contact.vcf"
        case .event:
            if !text.lowercased().hasPrefix("begin:vcalendar") {
                text = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\n\(text)\r\nEND:VCALENDAR\r\n"
            }
            name = "Event.ics"
        default:
            return
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Spacebar-\(UUID().uuidString)")
        let file = folder.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
            NSWorkspace.shared.open(file)
        } catch {
            TaskbarLog.write("Scanner: couldn't write \(name): \(error.localizedDescription)")
        }
    }

    private func flash(_ what: String) {
        copied = what
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            if CodeScanner.shared.copied == what { CodeScanner.shared.copied = nil }
        }
    }

    // MARK: Pictures

    /// Every screen, the one with the pointer first, without Spacebar's own
    /// windows: the taskbar and this flyout.
    private static func captureScreens() async throws -> [Picture] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let me = ProcessInfo.processInfo.processIdentifier
        let own = content.applications.filter { $0.processID == me }
        let screens = NSScreen.screens.map { (id: displayID(of: $0), name: $0.localizedName) }
        let pointer = NSScreen.underMouse.map(displayID(of:))
        let displays = content.displays.sorted { ($0.displayID == pointer ? 0 : 1) < ($1.displayID == pointer ? 0 : 1) }
        var pictures: [Picture] = []
        for display in displays {
            let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
            let configuration = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            configuration.width = Int(filter.contentRect.width * scale)
            configuration.height = Int(filter.contentRect.height * scale)
            configuration.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            pictures.append(Picture(image: image, name: screens.first { $0.id == display.displayID }?.name))
        }
        return pictures
    }

    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// macOS's own picker, as with ⇧⌘4: drag over an area, or press Space and
    /// click a window. Nil if you press Esc.
    private static func captureArea() async -> Picture? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Spacebar-scan-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", "-o", file.path]   // pick; no sound; no window shadow
        let ran: Bool = await withCheckedContinuation { continuation in
            process.terminationHandler = { _ in continuation.resume(returning: true) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(returning: false)
            }
        }
        guard ran, let image = loadImage(file) else { return nil }
        return Picture(image: image, name: nil)
    }

    /// Picture files copied in Finder, or a copied picture.
    static func clipboardPictures(_ pasteboard: NSPasteboard) -> [Picture] {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            return urls.prefix(20).compactMap { url in
                guard let type = UTType(filenameExtension: url.pathExtension),
                      type.conforms(to: .image) || type.conforms(to: .pdf),
                      let image = loadImage(url) else { return nil }
                return Picture(image: flattened(image), name: url.lastPathComponent)
            }
        }
        guard let image = NSImage(pasteboard: pasteboard), let picture = cgImage(from: image) else { return [] }
        return [Picture(image: flattened(picture), name: nil)]
    }

    /// Read now, not when first drawn: the picker's file is gone by then.
    nonisolated static func loadImage(_ url: URL) -> CGImage? {
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        if let data = try? Data(contentsOf: url), let source = CGImageSourceCreateWithData(data as CFData, nil),
           CGImageSourceGetCount(source) > 0, let image = CGImageSourceCreateImageAtIndex(source, 0, options) {
            return image
        }
        return NSImage(contentsOf: url).flatMap(cgImage(from:))
    }

    /// The largest bitmap in it, or for a drawing such as a PDF, drawn at twice its size.
    nonisolated static func cgImage(from image: NSImage) -> CGImage? {
        let bitmaps = image.representations.compactMap { $0 as? NSBitmapImageRep }
        if let largest = bitmaps.max(by: { $0.pixelsWide < $1.pixelsWide }), let picture = largest.cgImage {
            return picture
        }
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(2, 4000 / max(size.width, size.height))
        return drawn(width: Int(size.width * scale), height: Int(size.height * scale)) { context, rect in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            image.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// On white: a code drawn on a see-through background is otherwise black on black.
    nonisolated static func flattened(_ image: CGImage) -> CGImage {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return image
        default: break
        }
        return drawn(width: image.width, height: image.height) { $0.draw(image, in: $1) } ?? image
    }

    /// Small enough to keep: the flyout shows it at most 292 × 120 points.
    nonisolated static func thumbnail(of image: CGImage, longest: Int = 720) -> CGImage {
        let scale = CGFloat(longest) / CGFloat(max(image.width, image.height, 1))
        guard scale < 1 else { return image }
        return drawn(width: max(1, Int(CGFloat(image.width) * scale)), height: max(1, Int(CGFloat(image.height) * scale))) { context, rect in
            context.interpolationQuality = .high
            context.draw(image, in: rect)
        } ?? image
    }

    private nonisolated static func drawn(width: Int, height: Int, _ draw: (CGContext, CGRect) -> Void) -> CGImage? {
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(.white)
        context.fill(rect)
        draw(context, rect)
        return context.makeImage()
    }

    // MARK: Finding codes

    struct Detection {
        let symbology: String
        let payload: String
        let picture: Int
        let box: CGRect
    }

    /// Every code in the pictures. Each is scanned whole, then if it's big, in
    /// overlapping tiles: Vision shrinks a big picture first, and a small code
    /// on a big screen is then too few pixels to read.
    nonisolated static func detect(in images: [CGImage]) -> [ScannedCode] {
        var found: [Detection] = []
        for (index, image) in images.enumerated() {
            let size = CGSize(width: image.width, height: image.height)
            for tile in tiles(for: size) {
                guard let part = tile.size == size ? image : image.cropping(to: tile) else { continue }
                let request = VNDetectBarcodesRequest()
                do {
                    try VNImageRequestHandler(cgImage: part).perform([request])
                } catch {
                    continue
                }
                for observation in request.results ?? [] {
                    guard let payload = observation.payloadStringValue, !payload.isEmpty else { continue }
                    found.append(Detection(symbology: observation.symbology.rawValue, payload: payload,
                                           picture: index, box: place(observation.boundingBox, in: tile, of: size)))
                }
            }
        }
        return group(found)
    }

    /// The whole picture, then overlapping tiles of it if it's bigger than one,
    /// the last in each row and column flush with the edge.
    /// Vision reads a code down to about 35 pixels across in a tile of 1000.
    nonisolated static func tiles(for size: CGSize, tile: CGFloat = 1000, overlap: CGFloat = 0.25) -> [CGRect] {
        let whole = CGRect(origin: .zero, size: size)
        guard size.width > tile || size.height > tile else { return [whole] }
        func starts(_ length: CGFloat) -> [CGFloat] {
            guard length > tile else { return [0] }
            var result: [CGFloat] = []
            var at: CGFloat = 0
            while at + tile < length {
                result.append(at)
                at += tile * (1 - overlap)
            }
            return result + [length - tile]
        }
        var result = [whole]
        for y in starts(size.height) {
            for x in starts(size.width) {
                result.append(CGRect(x: x, y: y, width: min(tile, size.width), height: min(tile, size.height)))
            }
        }
        return result
    }

    /// A box Vision found in a tile (0 to 1 from the tile's bottom left) as a box
    /// in the whole picture. Tiles are cut from the top left, as CGImage counts.
    nonisolated static func place(_ box: CGRect, in tile: CGRect, of size: CGSize) -> CGRect {
        let left = tile.minX + box.minX * tile.width
        let top = tile.minY + (1 - box.maxY) * tile.height
        let width = box.width * tile.width, height = box.height * tile.height
        return CGRect(x: left / size.width, y: 1 - (top + height) / size.height,
                      width: width / size.width, height: height / size.height)
    }

    /// One row per code, however many times it was found, numbered in reading
    /// order: picture by picture, then down in bands by their top edges, and across.
    nonisolated static func group(_ detections: [Detection]) -> [ScannedCode] {
        func band(_ detection: Detection) -> Int { Int(((1 - detection.box.maxY) * 12).rounded(.down)) }
        let sorted = detections.sorted { a, b in
            if a.picture != b.picture { return a.picture < b.picture }
            if band(a) != band(b) { return band(a) < band(b) }
            return a.box.midX < b.box.midX
        }
        var codes: [ScannedCode] = []
        for detection in sorted {
            let place = ScannedCode.Place(picture: detection.picture, box: detection.box)
            let kind = symbologyName(detection.symbology)
            if let index = codes.firstIndex(where: { $0.payload == detection.payload && $0.kind == kind }) {
                if !codes[index].places.contains(where: { $0.overlaps(place) }) { codes[index].places.append(place) }
            } else {
                codes.append(ScannedCode(id: codes.count + 1, symbology: detection.symbology,
                                         payload: detection.payload, places: [place]))
            }
        }
        return codes
    }

    /// "QR code", "EAN-13" and so on, from Vision's names.
    nonisolated static func symbologyName(_ raw: String) -> String {
        let prefix = "VNBarcodeSymbology"
        let name = raw.hasPrefix(prefix) ? String(raw.dropFirst(prefix.count)) : raw
        switch name {
        case "QR": return "QR code"
        case "MicroQR": return "Micro QR code"
        case "Aztec": return "Aztec code"
        case "DataMatrix": return "Data Matrix"
        case "PDF417", "MicroPDF417": return name
        case "EAN13": return "EAN-13"
        case "EAN8": return "EAN-8"
        case "UPCE": return "UPC-E"
        case "Code39", "Code39Checksum", "Code39FullASCII", "Code39FullASCIIChecksum": return "Code 39"
        case "Code93", "Code93i": return "Code 93"
        case "Code128": return "Code 128"
        case "ITF14": return "ITF-14"
        case "I2of5", "I2of5Checksum": return "Interleaved 2 of 5"
        case "Codabar": return "Codabar"
        case "GS1DataBar", "GS1DataBarExpanded", "GS1DataBarLimited": return "GS1 DataBar"
        case "MSIPlessey": return "MSI Plessey"
        default: return name
        }
    }

    /// "2 codes on the screen", "1 code in the picture".
    static func foundText(codes: Int, source: Source?, pictures: Int) -> String {
        let count = codes == 1 ? "1 code" : "\(codes) codes"
        switch source {
        case .screen: return count + (pictures > 1 ? " on \(pictures) screens" : " on the screen")
        case .area: return count + " in the area"
        case .clipboard: return count + (pictures > 1 ? " in \(pictures) pictures" : " in the picture")
        case nil: return count
        }
    }
}

// MARK: - Flyout

struct ScannerFlyoutView: View {
    @ObservedObject var model: CodeScanner
    @State private var hovered: Int?

    static let width: CGFloat = 320
    static let rowHeight: CGFloat = 54
    static let visibleRows = 4
    static let pictureHeight: CGFloat = 120
    /// The header, then the three ways to scan.
    private static let top: CGFloat = 36 + 1 + 76 + 1

    static func height(state: CodeScanner.State, codes: Int) -> CGFloat {
        guard state == .found else { return top + 96 }
        return top + pictureHeight + 20 + CGFloat(min(max(codes, 1), visibleRows)) * rowHeight + 8 + 1 + 32
    }

    var body: some View {
        VStack(spacing: 0) {
            FlyoutHeader(title: "Code Scanner", kind: .scanner)
            Divider().opacity(0.6)
            HStack(spacing: 8) {
                ForEach(CodeScanner.Source.allCases, id: \.self) { source in
                    ScanSourceButton(source: source, isBusy: model.state == .scanning) { model.scan(source) }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 76)
            Divider().opacity(0.6)
            if model.state == .found {
                results
            } else {
                message
                    .frame(maxWidth: .infinity)
                    .frame(height: 96)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
    }

    private var results: some View {
        let shown = model.pictures.indices.filter { index in
            model.codes.contains { $0.places.contains { $0.picture == index } }
        }
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(shown, id: \.self) { index in
                    ScanPictureView(picture: model.pictures[index], index: index, codes: model.codes, highlighted: hovered)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.pictureHeight)
            .padding(.vertical, 10)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.codes) { code in
                        ScannedCodeRow(model: model, code: code, hovered: $hovered)
                            .frame(height: Self.rowHeight)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 8)
            }
            .scrollIndicators(model.codes.count > Self.visibleRows ? .automatic : .never)
            Divider().opacity(0.6)
            HStack {
                Text(CodeScanner.foundText(codes: model.codes.count, source: model.source, pictures: shown.count))
                    .foregroundStyle(.secondary)
                Spacer()
                if model.codes.count > 1 {
                    Button(model.copied == "all" ? "Copied" : "Copy All") { model.copyAll() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                        .help("Copy what every code says, one to a line")
                }
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 14)
            .frame(height: 32)
        }
    }

    @ViewBuilder private var message: some View {
        switch model.state {
        case .scanning:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Looking for codes…").foregroundStyle(.secondary)
            }
            .font(.system(size: 12))
        case .nothing:
            note(title: noneTitle, text: noneTip)
        case .noPicture:
            note(title: "No picture on the clipboard",
                 text: "Copy a picture, or picture files in Finder, then choose Clipboard.")
        case .needsPermission:
            VStack(spacing: 8) {
                Text("To see the screen, Spacebar needs Screen Recording, in Privacy & Security.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                AccentButton(title: "Open Privacy & Security") {
                    if !CGRequestScreenCaptureAccess() { Permissions.open("Privacy_ScreenCapture") }
                }
            }
            .padding(.horizontal, 20)
        case .failed(let reason):
            note(title: "Couldn't scan", text: reason)
        case .ready, .found:
            note(title: nil, text: "Finds every QR code and barcode on your screens, in an area you drag over, or in a picture you've copied.")
        }
    }

    private var noneTitle: String {
        switch model.source {
        case .screen: return "No codes on the screen"
        case .area: return "No codes in that area"
        case .clipboard, nil: return "No codes in the picture"
        }
    }

    private var noneTip: String {
        switch model.source {
        case .screen: return "A code that's small or blurry may need Area, dragged over just the code."
        case .area: return "Try zooming in on the code first, then drag closely around it."
        case .clipboard, nil: return "A code that's small or blurry may not read. Try a bigger picture."
        }
    }

    private func note(title: String?, text: String) -> some View {
        VStack(spacing: 4) {
            if let title {
                Text(title).font(.system(size: 12.5, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 22)
    }
}

/// One of the three ways to scan: an icon over its name.
private struct ScanSourceButton: View {
    let source: CodeScanner.Source
    let isBusy: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                LucideIcon(source.icon, size: 19)
                Text(source.title).font(.system(size: 11.5))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(hover && !isBusy ? 0.1 : 0.05))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .opacity(isBusy ? 0.5 : 1)
        .onHover { hover = $0 }
        .help(source.help)
        .accessibilityLabel("Scan \(source.title)")
        .accessibilityHint(source.help)
    }
}

/// A scanned picture, small, with each code's number on it.
private struct ScanPictureView: View {
    let picture: CodeScanner.Picture
    let index: Int
    let codes: [ScannedCode]
    let highlighted: Int?

    var body: some View {
        let image = picture.image
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.medium)
            .aspectRatio(CGFloat(image.width) / CGFloat(max(image.height, 1)), contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    ForEach(marks(in: geometry.size), id: \.key) { mark in
                        let dimmed = highlighted != nil && highlighted != mark.number
                        RoundedRectangle(cornerRadius: 2)
                            .stroke(Color.accentColor, lineWidth: 1.5)
                            .frame(width: max(mark.rect.width, 3), height: max(mark.rect.height, 3))
                            .position(x: mark.rect.midX, y: mark.rect.midY)
                            .opacity(dimmed ? 0.3 : 1)
                        CodeNumber(number: mark.number, ringed: true)
                            .position(x: mark.rect.midX, y: mark.rect.midY)
                            .opacity(dimmed ? 0.35 : 1)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
            .help(picture.name ?? "")
            .accessibilityHidden(true)
    }

    private struct Mark {
        let key: String
        let number: Int
        let rect: CGRect
    }

    /// Each place a code was found on this picture, in view points from the top left.
    private func marks(in size: CGSize) -> [Mark] {
        codes.flatMap { code in
            code.places.enumerated().filter { $0.element.picture == index }.map { offset, place in
                Mark(key: "\(code.id)-\(offset)", number: code.id,
                     rect: CGRect(x: place.box.minX * size.width, y: (1 - place.box.maxY) * size.height,
                                  width: place.box.width * size.width, height: place.box.height * size.height))
            }
        }
    }
}

/// A code's number, as on the picture and beside its row.
private struct CodeNumber: View {
    let number: Int
    var ringed = false

    var body: some View {
        Text("\(number)")
            .font(.system(size: 10, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: 17, height: 17)
            .background(Circle().fill(Color.accentColor))
            .overlay {
                if ringed { Circle().strokeBorder(.white, lineWidth: 1.25) }
            }
            .shadow(color: .black.opacity(ringed ? 0.35 : 0), radius: 1.5, y: 0.5)
    }
}

/// A code: its number, what kind it is and what it says, and buttons to open
/// or copy it.
private struct ScannedCodeRow: View {
    @ObservedObject var model: CodeScanner
    let code: ScannedCode
    @Binding var hovered: Int?

    var body: some View {
        let meaning = code.meaning
        HStack(alignment: .top, spacing: 9) {
            CodeNumber(number: code.id)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(code.kind) · \(meaning.title)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(meaning.summary)
                    .font(.system(size: 12))
                    .lineLimit(meaning.detail == nil ? 2 : 1)
                    .truncationMode(.middle)
                if let detail = meaning.detail {
                    Text(detail)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(meaning.holdsSecret ? meaning.summary : String(code.payload.prefix(500)))
            HStack(spacing: 0) {
                if let title = meaning.openTitle {
                    FlyoutIconButton(icon: openIcon(meaning), help: title) { model.open(code) }
                }
                if meaning.password != nil {
                    let done = model.copied == "\(code.id)-password"
                    FlyoutIconButton(icon: done ? .check : .lock, help: "Copy Password", isOn: done) { model.copyPassword(code) }
                }
                let done = model.copied == "\(code.id)"
                FlyoutIconButton(icon: done ? .check : .copy, help: copyHelp(meaning), isOn: done) { model.copy(code) }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.primary.opacity(hovered == code.id ? 0.07 : 0))
        )
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hovered = code.id } else if hovered == code.id { hovered = nil }
        }
        .contextMenu {
            if let title = meaning.openTitle { Button(title) { model.open(code) } }
            Button(copyHelp(meaning)) { model.copy(code) }
            if meaning.password != nil { Button("Copy Password") { model.copyPassword(code) } }
            if meaning.copyText(payload: code.payload) != code.payload {
                Button("Copy the Code's Text") { model.copyText(code) }
            }
        }
    }

    private func openIcon(_ meaning: CodeMeaning) -> Lucide {
        switch meaning {
        case .place: return .mapPin
        case .contact, .event: return .plus
        default: return .externalLink
        }
    }

    private func copyHelp(_ meaning: CodeMeaning) -> String {
        switch meaning {
        case .link: return "Copy Link"
        case .wifi: return "Copy Network Name"
        case .email: return "Copy Address"
        case .phone, .message: return "Copy Number"
        default: return "Copy"
        }
    }
}

#if TESTING
extension CodeScanner {
    /// For tests and pictures of the flyout.
    func preview(_ state: State, source: Source? = .screen, pictures: [Picture] = [], codes: [ScannedCode] = []) {
        self.state = state
        self.source = source
        self.pictures = pictures
        self.codes = codes
    }
}
#endif
