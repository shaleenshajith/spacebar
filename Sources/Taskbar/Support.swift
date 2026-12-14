import AppKit
import SwiftUI
import Carbon.HIToolbox

// MARK: - Hosting

/// A hosting view that reacts to the first click even when its window is not key,
/// so the taskbar never needs a "focus click" before a button works.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Blur background

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.material = material
        if cornerRadius > 0 { view.maskImage = .roundedRectMask(radius: cornerRadius) }
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

extension NSImage {
    static func roundedRectMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

// MARK: - Mouse handling

/// An AppKit view laid over a SwiftUI view to get reliable first-click, hover,
/// press, tooltip and right-click (context menu built at the moment it opens).
struct MouseCatcher: NSViewRepresentable {
    var tooltip: String? = nil
    /// What VoiceOver says for it; the tooltip if not given.
    var label: String? = nil
    var onClick: ((NSView) -> Void)? = nil
    var onHover: ((Bool) -> Void)? = nil
    var onPress: ((Bool) -> Void)? = nil
    var menu: (() -> NSMenu?)? = nil
    /// Set to handle the scroll wheel here; otherwise scrolling passes through.
    var onScroll: ((NSEvent) -> Void)? = nil
    /// Like onHover, with the view, e.g. to place a popup next to it.
    var onHoverView: ((Bool, NSView) -> Void)? = nil
    /// Set to take files dropped on it; returns whether it used them.
    var onDropFiles: (([URL]) -> Bool)? = nil
    /// Called once files have been held over it for a moment.
    var onDragHold: (() -> Void)? = nil
    /// Files are being dragged over it, or have left.
    var onDragOver: ((Bool) -> Void)? = nil

    func makeNSView(context: Context) -> MouseCatcherView { MouseCatcherView() }

    func updateNSView(_ view: MouseCatcherView, context: Context) {
        view.trayWidget = context.environment.trayWidget
        view.onClick = onClick
        view.onHover = onHover
        view.onPress = onPress
        view.menuProvider = menu
        view.onScroll = onScroll
        view.onHoverView = onHoverView
        view.onDropFiles = onDropFiles
        view.onDragHold = onDragHold
        view.onDragOver = onDragOver
        view.toolTip = tooltip
        view.spokenLabel = label ?? tooltip
        view.updateDragTypes()
    }
}

final class MouseCatcherView: NSView {
    var onClick: ((NSView) -> Void)?
    var onHover: ((Bool) -> Void)?
    var onPress: ((Bool) -> Void)?
    var menuProvider: (() -> NSMenu?)?
    var onScroll: ((NSEvent) -> Void)?
    var onHoverView: ((Bool, NSView) -> Void)?
    var onDropFiles: (([URL]) -> Bool)?
    var onDragHold: (() -> Void)?
    var onDragOver: ((Bool) -> Void)?
    var spokenLabel: String?
    /// Set inside a tray widget's button, so the widget can be dragged (see TrayDrag).
    var trayWidget: TrayWidget?
    private var trackingArea: NSTrackingArea?
    private var holdTimer: Timer?
    private var clickCancelled = false

    /// The press became a drag: let go without clicking.
    func cancelClick() {
        clickCancelled = true
        onPress?(false)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // VoiceOver: a button with a name, that clicks and opens its menu.
    override func isAccessibilityElement() -> Bool { spokenLabel != nil && (onClick != nil || menuProvider != nil) }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { spokenLabel }

    override func accessibilityPerformPress() -> Bool {
        guard let onClick else { return false }
        onClick(self)
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        guard let menu = menuProvider?() else { return false }
        menu.popUp(positioning: nil, at: NSPoint(x: bounds.midX, y: bounds.midY), in: self)
        return true
    }

    // Let scroll events reach whatever scrolls underneath (e.g. a list).
    override func hitTest(_ point: NSPoint) -> NSView? {
        if onScroll == nil, NSApp.currentEvent?.type == .scrollWheel { return nil }
        return super.hitTest(point)
    }

    override func scrollWheel(with event: NSEvent) {
        if let onScroll { onScroll(event) } else { super.scrollWheel(with: event) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHover?(true)
        onHoverView?(true, self)
    }

    override func mouseExited(with event: NSEvent) {
        onHover?(false)
        onPress?(false)
        onHoverView?(false, self)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            showMenu(for: event)
            return
        }
        clickCancelled = false
        onPress?(true)
    }

    override func mouseUp(with event: NSEvent) {
        onPress?(false)
        if clickCancelled {
            clickCancelled = false
            return
        }
        guard !event.modifierFlags.contains(.control) else { return }
        if bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick?(self)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        showMenu(for: event)
    }

    private func showMenu(for event: NSEvent) {
        guard let menu = menuProvider?() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    // MARK: Dropping files

    func updateDragTypes() {
        let wanted = onDropFiles != nil || onDragHold != nil
        if wanted, registeredDraggedTypes.isEmpty {
            registerForDraggedTypes([.fileURL])
        } else if !wanted, !registeredDraggedTypes.isEmpty {
            unregisterDraggedTypes()
        }
    }

    private func files(in info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !files(in: sender).isEmpty else { return [] }
        onDragOver?(true)
        holdTimer?.invalidate()
        if let onDragHold {
            holdTimer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: false) { _ in
                MainActor.assumeIsolated { onDragHold() }
            }
        }
        // Generic, not copy or move: the files stay where they are, and the
        // app or the Trash deals with them.
        return onDropFiles != nil ? .generic : []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDropFiles != nil && !files(in: sender).isEmpty ? .generic : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { endDrag() }

    override func draggingEnded(_ sender: NSDraggingInfo) { endDrag() }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        endDrag()
        guard let onDropFiles else { return false }
        let urls = files(in: sender)
        return !urls.isEmpty && onDropFiles(urls)
    }

    private func endDrag() {
        holdTimer?.invalidate()
        holdTimer = nil
        onDragOver?(false)
    }
}

// MARK: - Menus built from closures

final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, symbol: String?, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func fire() { handler() }
}

extension NSMenu {
    @discardableResult
    func addAction(
        _ title: String,
        symbol: String? = nil,
        checked: Bool = false,
        _ handler: @escaping () -> Void
    ) -> NSMenuItem {
        let item = ActionMenuItem(title: title, symbol: symbol, handler: handler)
        item.state = checked ? .on : .off
        addItem(item)
        return item
    }

    /// Opens the menu so that it sits just above `view`.
    func popUpAbove(_ view: NSView) {
        popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height + size.height + 4), in: view)
    }
}

// MARK: - Global hot key (Carbon; needs no permissions)

final class GlobalHotKey {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var nextID: UInt32 = 1
    private static var handlerInstalled = false
    private var hotKeyRef: EventHotKeyRef?
    private let id: UInt32

    /// Returns nil if another app already owns the shortcut.
    init?(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        Self.installHandler()
        id = Self.nextID
        Self.nextID += 1
        let hotKeyID = EventHotKeyID(signature: OSType(0x5442_4152), id: id) // 'TBAR'
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard status == noErr else {
            TaskbarLog.write("Couldn't register hot key \(keyCode) (error \(status))")
            return nil
        }
        Self.actions[id] = action
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        Self.actions[id] = nil
    }

    private static func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let id = hotKeyID.id
            DispatchQueue.main.async { GlobalHotKey.actions[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

// MARK: - Small helpers

extension NSScreen {
    /// The screen the mouse pointer is on.
    static var underMouse: NSScreen? {
        let point = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(point, $0.frame, false) } ?? main
    }
}

@MainActor
enum IconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(for url: URL) -> NSImage {
        if let icon = cache[url.path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache[url.path] = icon
        return icon
    }
}

func appDisplayName(for url: URL) -> String {
    var name = FileManager.default.displayName(atPath: url.path)
    if name.hasSuffix(".app") { name.removeLast(4) }
    return name
}

/// Where Spacebar keeps its data: ~/Library/Application Support/Spacebar, or
/// the folder in SPACEBAR_SUPPORT_DIR (for trying things out without touching it).
enum AppSupport {
    static var folder: URL {
        if let override = ProcessInfo.processInfo.environment["SPACEBAR_SUPPORT_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Spacebar")
    }
}

/// A small log at ~/Library/Logs/Spacebar.log for troubleshooting.
enum TaskbarLog {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Spacebar.log")

    static func write(_ message: String) {
        let line = "\(Date().formatted(.iso8601.time(includingFractionalSeconds: true))) \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attributes[.size] as? Int, size > 256_000 {
            try? FileManager.default.removeItem(at: url)
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }
}

func runProcess(_ path: String, _ arguments: [String], wait: Bool = false) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    do {
        try process.run()
        if wait { process.waitUntilExit() }
    } catch {
        NSLog("Spacebar: could not run \(path): \(error.localizedDescription)")
    }
}
