import AppKit

/// A Mission Control desktop (a "Space").
struct SpaceInfo {
    let id: UInt64
    /// The display the Space belongs to; nil when all displays share Spaces.
    let displayUUID: String?
    /// "Desktop N" as Mission Control numbers it; nil for a full-screen app's Space.
    let number: Int?
    let isFullScreen: Bool
    let isCurrent: Bool
}

/// A normal app window and the Spaces it is on.
struct SpaceWindow {
    let id: CGWindowID
    let pid: pid_t
    /// Empty for minimized windows and windows of hidden apps.
    let spaces: [UInt64]
    /// The window's title, e.g. a browser's current tab. Needs Screen Recording access.
    let title: String?
    /// Position and size, top-left origin, as AppleScript reports windows.
    var bounds: CGRect = .zero
}

/// macOS has no public API for Spaces. This uses the same private window-server
/// calls as yabai, AltTab and Hammerspoon. They need no permissions, and every
/// caller checks `isAvailable` so the taskbar falls back to one plain list if
/// a future macOS removes them.
@MainActor
enum Spaces {
    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias CopyDisplaySpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopySpacesForWindowsFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias GetProcessForPIDFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias SetFrontProcessFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> Int32
    private typealias PostEventRecordFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> Int32

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)

    private static func function<T>(_ names: String..., as type: T.Type) -> T? {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        for name in names {
            if let pointer = dlsym(skyLight, name) ?? dlsym(everywhere, name) {
                return unsafeBitCast(pointer, to: type)
            }
        }
        return nil
    }

    private static let mainConnection = function("SLSMainConnectionID", "CGSMainConnectionID", as: MainConnectionFn.self)
    private static let copyDisplaySpaces = function("SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces", as: CopyDisplaySpacesFn.self)
    private static let copySpacesForWindows = function("SLSCopySpacesForWindows", "CGSCopySpacesForWindows", as: CopySpacesForWindowsFn.self)
    private static let getProcessForPID = function("GetProcessForPID", as: GetProcessForPIDFn.self)
    private static let setFrontProcess = function("_SLPSSetFrontProcessWithOptions", as: SetFrontProcessFn.self)
    private static let postEventRecord = function("SLPSPostEventRecordTo", as: PostEventRecordFn.self)

    static var isAvailable: Bool {
        mainConnection != nil && copyDisplaySpaces != nil && copySpacesForWindows != nil
    }

    /// Every desktop and full-screen Space, display by display, in Mission Control order.
    static func all() -> [SpaceInfo] {
        guard let mainConnection, let copyDisplaySpaces,
              let displays = copyDisplaySpaces(mainConnection())?.takeRetainedValue() as? [[String: Any]]
        else { return [] }

        var result: [SpaceInfo] = []
        for display in displays {
            let identifier = display["Display Identifier"] as? String
            let displayUUID = (identifier == nil || identifier == "Main") ? nil : identifier
            let current = (display["Current Space"] as? [String: Any]).flatMap(spaceID)
            var desktopNumber = 0
            for space in display["Spaces"] as? [[String: Any]] ?? [] {
                guard let id = spaceID(space) else { continue }
                let type = (space["type"] as? NSNumber)?.intValue ?? 0
                // 0 = desktop, 4 = full-screen app; anything else is system-only.
                guard type == 0 || type == 4 else { continue }
                if type == 0 { desktopNumber += 1 }
                result.append(SpaceInfo(
                    id: id,
                    displayUUID: displayUUID,
                    number: type == 0 ? desktopNumber : nil,
                    isFullScreen: type == 4,
                    isCurrent: id == current
                ))
            }
        }
        return result
    }

    /// Whether window titles can be read (Screen Recording permission).
    static var canReadTitles: Bool { CGPreflightScreenCaptureAccess() }

    /// Apps with a floating window showing here, such as a browser's picture in
    /// picture. Those float over every desktop, so activating the app brings it
    /// forward here instead of switching to the desktop with its other windows.
    static func appsFloatingHere() -> Set<pid_t> {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var pids = Set<pid_t>()
        for info in list {
            // Above normal windows, below the Dock (20) and the menu bar.
            guard let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue, (1..<20).contains(layer),
                  let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
            else { continue }
            if let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue, alpha <= 0 { continue }
            let rect = (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
            if rect.width < 60 || rect.height < 60 { continue }
            pids.insert(pid)
        }
        return pids
    }

    /// Normal windows of the given apps across all Spaces, front to back.
    /// Minimized windows and windows of hidden apps come back with no Spaces.
    static func windows(of pids: Set<pid_t>) -> [SpaceWindow] {
        guard let mainConnection, let copySpacesForWindows else { return [] }
        let connection = mainConnection()
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []

        var result: [SpaceWindow] = []
        for info in list {
            guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  pids.contains(pid),
                  (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value
            else { continue }
            if let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue, alpha <= 0 { continue }
            let rect = (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
            if rect.width < 60 || rect.height < 60 { continue }

            let ids = [NSNumber(value: id)] as CFArray
            let spaces = (copySpacesForWindows(connection, 0x7, ids)?.takeRetainedValue() as? [NSNumber])?
                .map(\.uint64Value) ?? []
            result.append(SpaceWindow(id: id, pid: pid, spaces: spaces, title: info[kCGWindowName as String] as? String, bounds: rect))
        }
        return result
    }

    /// Moves one desktop left or right per step with the system's ⌃← / ⌃→ shortcuts.
    /// Posting keys needs Accessibility permission; returns false without it.
    static func step(by steps: Int) -> Bool {
        guard steps != 0, CGPreflightPostEventAccess() else { return false }
        let source = CGEventSource(stateID: .hidSystemState)
        let key: CGKeyCode = steps > 0 ? 124 : 123 // → or ←
        for _ in 0..<abs(steps) {
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return false }
                // Real arrow keys carry the fn and keypad flags, and the shortcut expects them.
                event.flags = [.maskControl, .maskSecondaryFn, .maskNumericPad]
                event.post(tap: .cghidEventTap)
            }
        }
        return true
    }

    /// Makes one window its app's key window and the app frontmost. Within the
    /// current desktop only: it does not switch desktops (tested on macOS 26).
    @discardableResult
    static func focus(windowID: CGWindowID, pid: pid_t) -> Bool {
        guard let getProcessForPID, let setFrontProcess, let postEventRecord else { return false }
        var psn = ProcessSerialNumber()
        guard getProcessForPID(pid, &psn) == noErr else { return false }
        guard setFrontProcess(&psn, windowID, 0x200) == 0 else { return false } // 0x200: user generated

        // Make that window the key window of its app.
        var bytes = [UInt8](repeating: 0, count: 0xf8)
        bytes[0x04] = 0xf8
        bytes[0x3a] = 0x10
        withUnsafeBytes(of: windowID.littleEndian) { raw in
            for (offset, byte) in raw.enumerated() { bytes[0x3c + offset] = byte }
        }
        for index in 0x20..<0x30 { bytes[index] = 0xff }
        bytes[0x08] = 0x01
        _ = postEventRecord(&psn, &bytes)
        bytes[0x08] = 0x02
        _ = postEventRecord(&psn, &bytes)
        return true
    }

    private static func spaceID(_ space: [String: Any]) -> UInt64? {
        (space["id64"] as? NSNumber)?.uint64Value ?? (space["ManagedSpaceID"] as? NSNumber)?.uint64Value
    }
}

extension NSScreen {
    /// The display's UUID, as the window server uses it for Spaces.
    var displayUUID: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
