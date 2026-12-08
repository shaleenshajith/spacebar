import AppKit
import ApplicationServices

/// Sends windows to another desktop ("Send to" in an app's right-click menu).
///
/// macOS 26 keeps the window-server calls that move windows between desktops
/// for itself (tested: SLSMoveWindowsToManagedSpace, the compat-ID workaround
/// and add/remove all leave the window where it was). What still works is what
/// you'd do by hand: hold the window by its title bar and press ⌃→. So Spacebar
/// does exactly that, then steps back, so you stay on the desktop you were on.
///
/// To be safe it only grabs an empty part of the title bar or toolbar, checked
/// with Accessibility first, never a tab, a button or Finder's folder icon. If it
/// can't find one, it leaves the window alone. Needs Accessibility.
@MainActor
enum DesktopMover {
    private(set) static var isBusy = false

    /// Desktops a window on `source` could go to: the other desktops on its display.
    static func targets(from source: SpaceInfo) -> [SpaceInfo] {
        Spaces.all().filter { $0.displayUUID == source.displayUUID && !$0.isFullScreen && $0.id != source.id }
    }

    static func send(_ windowIDs: [CGWindowID], of app: NSRunningApplication, from source: SpaceInfo, to target: SpaceInfo) {
        guard !isBusy, !windowIDs.isEmpty else { return }
        guard WindowManager.isTrusted, CGPreflightPostEventAccess() else {
            WindowManager.requestAccess()
            return
        }
        isBusy = true
        Task { @MainActor in
            defer { isBusy = false }
            let cursor = CGEvent(source: nil)?.location
            // The window must be on screen to be picked up.
            if !source.isCurrent {
                let display = Spaces.all().filter { $0.displayUUID == source.displayUUID }
                guard let here = display.firstIndex(where: \.isCurrent),
                      let there = display.firstIndex(where: { $0.id == source.id }),
                      Spaces.step(by: there - here) else { return }
                try? await Task.sleep(for: .seconds(0.4 + 0.3 * Double(abs(there - here))))
            }
            var moved = 0
            for windowID in windowIDs {
                if await carry(windowID, of: app, from: source, to: target) { moved += 1 }
            }
            if let cursor { CGWarpMouseCursorPosition(cursor) }
            TaskbarLog.write("Send to desktop \(target.number ?? 0): moved \(moved) of \(windowIDs.count) window(s) of \(app.localizedName ?? "app")")
            TaskbarModel.shared.scheduleRefresh()
        }
    }

    /// Moves one window: grab, step across, let go, step back.
    private static func carry(_ windowID: CGWindowID, of app: NSRunningApplication, from source: SpaceInfo, to target: SpaceInfo) async -> Bool {
        let display = Spaces.all().filter { $0.displayUUID == source.displayUUID }
        guard let from = display.firstIndex(where: { $0.id == source.id }),
              let to = display.firstIndex(where: { $0.id == target.id }) else { return false }
        let steps = to - from

        // Bring it to the front so nothing covers the spot we grab.
        Spaces.focus(windowID: windowID, pid: app.processIdentifier)
        WindowManager.raise(windowID: windowID, of: app)
        app.activate(options: [])
        try? await Task.sleep(for: .seconds(0.25))

        guard let point = grabPoint(windowID, of: app) else {
            TaskbarLog.write("Send to: no safe place to hold window \(windowID)")
            return false
        }
        let events = CGEventSource(stateID: .hidSystemState)
        func mouse(_ type: CGEventType, _ at: CGPoint) {
            CGEvent(mouseEventSource: events, mouseType: type, mouseCursorPosition: at, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }
        mouse(.mouseMoved, point)
        mouse(.leftMouseDown, point)
        try? await Task.sleep(for: .seconds(0.12))
        // A small drag, so macOS treats the window as picked up.
        mouse(.leftMouseDragged, CGPoint(x: point.x + 1, y: point.y))
        try? await Task.sleep(for: .seconds(0.12))
        _ = Spaces.step(by: steps)
        try? await Task.sleep(for: .seconds(0.45 + 0.3 * Double(abs(steps))))
        mouse(.leftMouseUp, CGPoint(x: point.x + 1, y: point.y))
        try? await Task.sleep(for: .seconds(0.2))
        _ = Spaces.step(by: -steps)
        try? await Task.sleep(for: .seconds(0.45 + 0.3 * Double(abs(steps))))

        let now = Spaces.windows(of: [app.processIdentifier]).first { $0.id == windowID }
        return now?.spaces.contains(target.id) ?? false
    }

    /// A point on the window's title bar or toolbar with nothing clickable under it.
    private static func grabPoint(_ windowID: CGWindowID, of app: NSRunningApplication) -> CGPoint? {
        guard let window = WindowManager.element(for: windowID, of: app),
              let frame = frame(of: window) else { return nil }
        // Past the close, minimize and zoom buttons.
        var left = frame.minX + 76
        for attribute in [kAXCloseButtonAttribute, kAXMinimizeButtonAttribute, kAXZoomButtonAttribute] {
            if let button = WindowManager.value(of: window, attribute), let buttonFrame = Self.frame(of: button as! AXUIElement) {
                left = max(left, buttonFrame.maxX + 10)
            }
        }
        let safeRoles: Set<String> = [kAXWindowRole, kAXToolbarRole, kAXGroupRole, kAXTabGroupRole, kAXSplitGroupRole, "AXTitlebar"]
        let systemWide = AXUIElementCreateSystemWide()
        // The top few points are the resize edge, so start a little below it.
        for dy in [9.0, 13.0, 6.0] {
            var x = left
            while x < frame.maxX - 16 {
                let point = CGPoint(x: x, y: frame.minY + dy)
                var hit: AXUIElement?
                if AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &hit) == .success, let hit {
                    var pid: pid_t = 0
                    AXUIElementGetPid(hit, &pid)
                    let role = WindowManager.value(of: hit, kAXRoleAttribute) as? String ?? ""
                    let owner = WindowManager.value(of: hit, kAXWindowAttribute)
                    let sameWindow = role == kAXWindowRole ? CFEqual(hit, window) : owner.map { CFEqual($0, window) } ?? false
                    if pid == app.processIdentifier, sameWindow, safeRoles.contains(role) { return point }
                }
                x += 14
            }
        }
        return nil
    }

    /// Top-left-origin frame, as Accessibility and Core Graphics events use.
    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let positionValue = WindowManager.value(of: element, kAXPositionAttribute),
              let sizeValue = WindowManager.value(of: element, kAXSizeAttribute) else { return nil }
        var position = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &position)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        return CGRect(origin: position, size: size)
    }
}
