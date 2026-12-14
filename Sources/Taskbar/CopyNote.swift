import AppKit
import SwiftUI

/// When you copy something, a small note in the bottom-right corner, above the
/// tray, says what: the text, cut short, the files, or the picture. It goes after ten seconds, when you
/// paste with ⌘V, or when you click it; resting the pointer on it keeps it.
/// Passwords and other private copies (see ClipboardModel.privateTypes) never
/// show, and nothing is kept. Turn it off in Settings › General.
@MainActor
final class CopyNote: ObservableObject {
    static let shared = CopyNote()
    static let key = "showsCopyNote"
    private static let showFor: TimeInterval = 10
    static let width: CGFloat = 320

    struct Copied {
        enum Kind { case text, link, files, image }
        var kind: Kind
        /// The text as one line, cut short; the file names; or "Image".
        var title: String
        /// Such as "1,204 characters", "Folder" or "1600 × 900".
        var detail: String?
        /// A thumbnail of the image, or the file's icon.
        var image: NSImage?
        /// A copied hex colour, for a swatch.
        var color: NSColor?
        var app: String?
    }

    @Published var isOn: Bool {
        didSet {
            UserDefaults.standard.set(isOn, forKey: Self.key)
            if isOn { start() } else { stop() }
        }
    }
    @Published private(set) var copied: Copied?

    private var lastChangeCount = NSPasteboard.general.changeCount
    private var watch: Timer?
    private var panel: NotePanel?
    private var hideTimer: Timer?
    private var pasteMonitors: [Any] = []
    /// Bumped by each note, so an old note's fading out doesn't take the new one with it.
    private var generation = 0

    private init() {
        isOn = UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true
    }

    /// Looks at the clipboard's change count a few times a second, which costs next to nothing.
    func start() {
        guard isOn, watch == nil else { return }
        lastChangeCount = NSPasteboard.general.changeCount
        let timer = Timer(timeInterval: 0.3, repeats: true) { _ in
            MainActor.assumeIsolated { CopyNote.shared.check() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    func stop() {
        watch?.invalidate()
        watch = nil
        hide()
    }

    /// What Spacebar puts on the clipboard itself to paste, as from Clipboard
    /// History, isn't news.
    func skipCurrent() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    private func check() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        let types = pasteboard.types?.map(\.rawValue) ?? []
        // Copied in one of Spacebar's flyouts or windows, not the app behind it.
        let app = NSApp.keyWindow != nil ? "Spacebar" : NSWorkspace.shared.frontmostApplication?.localizedName
        guard ClipboardModel.shouldRecord(types: types), let copied = Self.read(pasteboard, app: app) else { return }
        show(copied)
    }

    private static func read(_ pasteboard: NSPasteboard, app: String?) -> Copied? {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let first = urls.first {
            var isFolder: ObjCBool = false
            FileManager.default.fileExists(atPath: first.path, isDirectory: &isFolder)
            return Copied(kind: .files, title: fileTitle(urls.map { FileManager.default.displayName(atPath: $0.path) }),
                          detail: urls.count > 1 ? "\(urls.count) items" : isFolder.boolValue ? "Folder" : "File",
                          image: NSWorkspace.shared.icon(forFile: first.path), app: app)
        }
        if let text = pasteboard.string(forType: .string), let described = describe(text) {
            return Copied(kind: described.isLink ? .link : .text, title: described.title, detail: described.detail,
                          color: ClipboardEntry(kind: .text, text: text).color, app: app)
        }
        if let image = NSImage(pasteboard: pasteboard) {
            let pixels = image.representations.first.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? image.size
            return Copied(kind: .image, title: "Image", detail: "\(Int(pixels.width)) × \(Int(pixels.height))", image: image, app: app)
        }
        return nil
    }

    // MARK: Words (tested)

    /// Copied text as the note shows it: on one line, cut short with "…".
    /// The detail gives its length when it's cut. A lone web address is a link.
    nonisolated static func describe(_ text: String, limit: Int = 140) -> (title: String, detail: String?, isLink: Bool)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let oneLine = trimmed.prefix(limit * 4).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let isCut = oneLine.count > limit || trimmed.count > limit * 4
        let title = isCut ? oneLine.prefix(limit).trimmingCharacters(in: .whitespaces) + "…" : oneLine
        let isLink = !trimmed.contains(where: \.isWhitespace)
            && ["http", "https"].contains(URL(string: trimmed)?.scheme?.lowercased() ?? "")
        return (title, isCut ? "\(trimmed.count.formatted()) characters" : nil, isLink)
    }

    /// "Report.pdf", "a.png, b.png" or "a.png, b.png and 3 more".
    nonisolated static func fileTitle(_ names: [String]) -> String {
        names.count <= 2 ? names.joined(separator: ", ") : "\(names[0]), \(names[1]) and \(names.count - 2) more"
    }

    // MARK: Showing

    private func show(_ copied: Copied) {
        self.copied = copied
        generation += 1
        guard let screen = NSScreen.underMouse ?? NSScreen.main else { return }
        let panel = self.panel ?? NotePanel()
        self.panel = panel
        // A new view each time, so its height is known at once. Measured before
        // it's told to leave the window's size alone, after which it reports none.
        let host = FirstMouseHostingView(rootView: CopyNoteView(copied: copied))
        let height = max(host.fittingSize.height, 40)
        host.sizingOptions = []
        panel.contentView = host
        // The bottom-right corner, left of any flyout open there.
        let gap: CGFloat = 6
        let right = FlyoutController.shared.freeRightEdge(on: screen, gap: gap, width: Self.width)
        let target = NSRect(x: right - Self.width,
                            y: screen.frame.minY + TaskbarMetrics.height(for: screen) + gap,
                            width: Self.width, height: height)
        if panel.isVisible, panel.alphaValue > 0.5 {
            panel.setFrame(target, display: true)
        } else {
            panel.setFrame(target.offsetBy(dx: 0, dy: -8), display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(target, display: true)
                panel.animator().alphaValue = 1
            }
        }
        hideLater(after: Self.showFor)
        watchForPaste()
    }

    func hide() {
        hideTimer?.invalidate()
        hideTimer = nil
        pasteMonitors.forEach(NSEvent.removeMonitor)
        pasteMonitors.removeAll()
        guard let panel, panel.isVisible else { return }
        let shown = generation
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                guard CopyNote.shared.generation == shown else { return }
                panel.orderOut(nil)
                CopyNote.shared.copied = nil
            }
        })
    }

    /// Resting the pointer on the note keeps it; it goes soon after the pointer leaves.
    func setHovered(_ hovered: Bool) {
        guard copied != nil else { return }
        if hovered {
            hideTimer?.invalidate()
            hideTimer = nil
        } else {
            hideLater(after: 2)
        }
    }

    private func hideLater(after seconds: TimeInterval) {
        hideTimer?.invalidate()
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in
            MainActor.assumeIsolated { CopyNote.shared.hide() }
        }
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    /// ⌘V (or ⌘⇧V) anywhere closes the note: it's been pasted. Watched only
    /// while a note shows. Seeing other apps' keys needs Accessibility, which
    /// Spacebar has for its window features; without it the note just times out.
    private func watchForPaste() {
        guard pasteMonitors.isEmpty else { return }
        let isPaste: (NSEvent) -> Bool = { event in
            event.modifierFlags.intersection([.command, .control, .option]) == .command
                && (event.keyCode == 9 || event.charactersIgnoringModifiers?.lowercased() == "v")
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { event in
            if isPaste(event) { MainActor.assumeIsolated { CopyNote.shared.hide() } }
        }) {
            pasteMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            if isPaste(event) { MainActor.assumeIsolated { CopyNote.shared.hide() } }
            return event
        }) {
            pasteMonitors.append(local)
        }
    }
}

/// Floats above everything without ever taking the keyboard.
private final class NotePanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct CopyNoteView: View {
    let copied: CopyNote.Copied

    var body: some View {
        HStack(spacing: 10) {
            preview(copied)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(header(copied))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(copied.title)
                    .font(.system(size: 12.5))
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: CopyNote.width)
        .background(PopupBackground())
        .contentShape(Rectangle())
        .onTapGesture { CopyNote.shared.hide() }
        .onHover { CopyNote.shared.setHovered($0) }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func preview(_ copied: CopyNote.Copied) -> some View {
        if let color = copied.color {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: color))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
        } else if let image = copied.image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: copied.kind == .image ? 4 : 0, style: .continuous))
        } else {
            LucideIcon(copied.kind == .link ? .globe : .copy, size: 17)
                .foregroundStyle(.secondary)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.07)))
        }
    }

    /// "Copied from Safari · 1,204 characters".
    private func header(_ copied: CopyNote.Copied) -> String {
        var words = copied.app.map { "Copied from \($0)" } ?? "Copied"
        if let detail = copied.detail { words += " · \(detail)" }
        return words
    }
}
