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
    case chevronUp = "chevron-up"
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
    case chartNoAxesColumn = "chart-no-axes-column"
    case clipboardList = "clipboard-list"
    case clock
    case coffee
    case copy
    case gamepad2 = "gamepad-2"
    case hourglass
    case info
    case laptop
    case minus
    case moon
    case music
    case octagonX = "octagon-x"
    case rotateCcw = "rotate-ccw"
    case search
    case settings
    case skipBack = "skip-back"
    case skipForward = "skip-forward"
    case sun
    case sunMoon = "sun-moon"
    case cloud
    case cloudSun = "cloud-sun"
    case cloudMoon = "cloud-moon"
    case cloudFog = "cloud-fog"
    case cloudDrizzle = "cloud-drizzle"
    case cloudRain = "cloud-rain"
    case cloudSnow = "cloud-snow"
    case cloudLightning = "cloud-lightning"
    case cloudOff = "cloud-off"
    case wind
    case droplet
    case mapPin = "map-pin"
    case sunrise
    case sunset
    case scanQrCode = "scan-qr-code"
    case monitor
    case squareDashedMousePointer = "square-dashed-mouse-pointer"
    case clipboardPaste = "clipboard-paste"
    case externalLink = "external-link"
    case check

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
        case .chevronUp: return #"<path d="m18 15-6-6-6 6" />"#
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
        case .chartNoAxesColumn: return """
            <path d="M5 21v-6" />
            <path d="M12 21V3" />
            <path d="M19 21V9" />
            """
        case .clipboardList: return """
            <rect width="8" height="4" x="8" y="2" rx="1" ry="1" />
            <path d="M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2" />
            <path d="M12 11h4" />
            <path d="M12 16h4" />
            <path d="M8 11h.01" />
            <path d="M8 16h.01" />
            """
        case .clock: return """
            <circle cx="12" cy="12" r="10" />
            <path d="M12 6v6l4 2" />
            """
        case .coffee: return """
            <path d="M10 2v2" />
            <path d="M14 2v2" />
            <path d="M16 8a1 1 0 0 1 1 1v8a4 4 0 0 1-4 4H7a4 4 0 0 1-4-4V9a1 1 0 0 1 1-1h14a4 4 0 1 1 0 8h-1" />
            <path d="M6 2v2" />
            """
        case .copy: return """
            <rect width="14" height="14" x="8" y="8" rx="2" ry="2" />
            <path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2" />
            """
        case .gamepad2: return """
            <line x1="6" x2="10" y1="11" y2="11" />
            <line x1="8" x2="8" y1="9" y2="13" />
            <line x1="15" x2="15.01" y1="12" y2="12" />
            <line x1="18" x2="18.01" y1="10" y2="10" />
            <path d="M17.32 5H6.68a4 4 0 0 0-3.978 3.59l-.017.152C2.604 9.416 2 14.456 2 16a3 3 0 0 0 3 3c1 0 1.5-.5 2-1l1.414-1.414A2 2 0 0 1 9.828 16h4.344a2 2 0 0 1 1.414.586L17 18c.5.5 1 1 2 1a3 3 0 0 0 3-3c0-1.545-.604-6.584-.685-7.258q-.01-.075-.017-.151A4 4 0 0 0 17.32 5" />
            """
        case .hourglass: return """
            <path d="M5 22h14" />
            <path d="M5 2h14" />
            <path d="M17 22v-4.172a2 2 0 0 0-.586-1.414L12 12l-4.414 4.414A2 2 0 0 0 7 17.828V22" />
            <path d="M7 2v4.172a2 2 0 0 0 .586 1.414L12 12l4.414-4.414A2 2 0 0 0 17 6.172V2" />
            """
        case .info: return """
            <circle cx="12" cy="12" r="10" />
            <path d="M12 16v-4" />
            <path d="M12 8h.01" />
            """
        case .laptop: return """
            <path d="M18 5a2 2 0 0 1 2 2v8.526a2 2 0 0 0 .212.897l1.068 2.127a1 1 0 0 1-.9 1.45H3.62a1 1 0 0 1-.9-1.45l1.068-2.127A2 2 0 0 0 4 15.526V7a2 2 0 0 1 2-2z" />
            <path d="M20.054 15.987H3.946" />
            """
        case .minus: return #"<path d="M5 12h14" />"#
        case .moon: return #"<path d="M20.985 12.486a9 9 0 1 1-9.473-9.472c.405-.022.617.46.402.803a6 6 0 0 0 8.268 8.268c.344-.215.825-.004.803.401" />"#
        case .music: return """
            <path d="M21 16V3a1 1 0 0 0-1.28-.96l-10 2.917a1 1 0 0 0-.72.96V19" />
            <circle cx="18" cy="16" r="3" />
            <circle cx="6" cy="19" r="3" />
            """
        case .octagonX: return """
            <path d="m15 9-6 6" />
            <path d="M2.586 16.726A2 2 0 0 1 2 15.312V8.688a2 2 0 0 1 .586-1.414l4.688-4.688A2 2 0 0 1 8.688 2h6.624a2 2 0 0 1 1.414.586l4.688 4.688A2 2 0 0 1 22 8.688v6.624a2 2 0 0 1-.586 1.414l-4.688 4.688a2 2 0 0 1-1.414.586H8.688a2 2 0 0 1-1.414-.586z" />
            <path d="m9 9 6 6" />
            """
        case .rotateCcw: return """
            <path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8" />
            <path d="M3 3v5h5" />
            """
        case .search: return """
            <path d="m21 21-4.34-4.34" />
            <circle cx="11" cy="11" r="8" />
            """
        case .settings: return """
            <path d="M9.671 4.136a2.34 2.34 0 0 1 4.659 0 2.34 2.34 0 0 0 3.319 1.915 2.34 2.34 0 0 1 2.33 4.033 2.34 2.34 0 0 0 0 3.831 2.34 2.34 0 0 1-2.33 4.033 2.34 2.34 0 0 0-3.319 1.915 2.34 2.34 0 0 1-4.659 0 2.34 2.34 0 0 0-3.32-1.915 2.34 2.34 0 0 1-2.33-4.033 2.34 2.34 0 0 0 0-3.831A2.34 2.34 0 0 1 6.35 6.051a2.34 2.34 0 0 0 3.319-1.915" />
            <circle cx="12" cy="12" r="3" />
            """
        case .skipBack: return """
            <path d="M17.971 4.285A2 2 0 0 1 21 6v12a2 2 0 0 1-3.029 1.715l-9.997-5.998a2 2 0 0 1-.003-3.432z" />
            <path d="M3 20V4" />
            """
        case .skipForward: return """
            <path d="M21 4v16" />
            <path d="M6.029 4.285A2 2 0 0 0 3 6v12a2 2 0 0 0 3.029 1.715l9.997-5.998a2 2 0 0 0 .003-3.432z" />
            """
        case .sun: return """
            <circle cx="12" cy="12" r="4" />
            <path d="M12 2v2" />
            <path d="M12 20v2" />
            <path d="m4.93 4.93 1.41 1.41" />
            <path d="m17.66 17.66 1.41 1.41" />
            <path d="M2 12h2" />
            <path d="M20 12h2" />
            <path d="m6.34 17.66-1.41 1.41" />
            <path d="m19.07 4.93-1.41 1.41" />
            """
        case .sunMoon: return """
            <path d="M12 2v2" />
            <path d="M14.837 16.385a6 6 0 1 1-7.223-7.222c.624-.147.97.66.715 1.248a4 4 0 0 0 5.26 5.259c.589-.255 1.396.09 1.248.715" />
            <path d="M16 12a4 4 0 0 0-4-4" />
            <path d="m19 5-1.256 1.256" />
            <path d="M20 12h2" />
            """
        case .cloud: return #"<path d="M17.5 19H9a7 7 0 1 1 6.71-9h1.79a4.5 4.5 0 1 1 0 9" />"#
        case .cloudSun: return """
            <path d="M12 2v2" />
            <path d="m4.93 4.93 1.41 1.41" />
            <path d="M20 12h2" />
            <path d="m19.07 4.93-1.41 1.41" />
            <path d="M15.947 12.65a4 4 0 0 0-5.925-4.128" />
            <path d="M13 22H7a5 5 0 1 1 4.9-6H13a3 3 0 0 1 0 6" />
            """
        case .cloudMoon: return """
            <path d="M13 16a3 3 0 0 1 0 6H7a5 5 0 1 1 4.9-6z" />
            <path d="M18.376 14.512a6 6 0 0 0 3.461-4.127c.148-.625-.659-.97-1.248-.714a4 4 0 0 1-5.259-5.26c.255-.589-.09-1.395-.716-1.248a6 6 0 0 0-4.594 5.36" />
            """
        case .cloudFog: return """
            <path d="M4 14.899A7 7 0 1 1 15.71 8h1.79a4.5 4.5 0 0 1 2.5 8.242" />
            <path d="M16 17H7" />
            <path d="M17 21H9" />
            """
        case .cloudDrizzle: return """
            <path d="M4 14.899A7 7 0 1 1 15.71 8h1.79a4.5 4.5 0 0 1 2.5 8.242" />
            <path d="M8 19v1" />
            <path d="M8 14v1" />
            <path d="M16 19v1" />
            <path d="M16 14v1" />
            <path d="M12 21v1" />
            <path d="M12 16v1" />
            """
        case .cloudRain: return """
            <path d="M4 14.899A7 7 0 1 1 15.71 8h1.79a4.5 4.5 0 0 1 2.5 8.242" />
            <path d="M16 14v6" />
            <path d="M8 14v6" />
            <path d="M12 16v6" />
            """
        case .cloudSnow: return """
            <path d="M4 14.899A7 7 0 1 1 15.71 8h1.79a4.5 4.5 0 0 1 2.5 8.242" />
            <path d="M8 15h.01" />
            <path d="M8 19h.01" />
            <path d="M12 17h.01" />
            <path d="M12 21h.01" />
            <path d="M16 15h.01" />
            <path d="M16 19h.01" />
            """
        case .cloudLightning: return """
            <path d="M6 16.326A7 7 0 1 1 15.71 8h1.79a4.5 4.5 0 0 1 .5 8.973" />
            <path d="m13 12-3 5h4l-3 5" />
            """
        case .cloudOff: return """
            <path d="M10.94 5.274A7 7 0 0 1 15.71 10h1.79a4.5 4.5 0 0 1 4.222 6.057" />
            <path d="M18.796 18.81A4.5 4.5 0 0 1 17.5 19H9A7 7 0 0 1 5.79 5.78" />
            <path d="m2 2 20 20" />
            """
        case .wind: return """
            <path d="M12.8 19.6A2 2 0 1 0 14 16H2" />
            <path d="M17.5 8a2.5 2.5 0 1 1 2 4H2" />
            <path d="M9.8 4.4A2 2 0 1 1 11 8H2" />
            """
        case .droplet: return #"<path d="M12 22a7 7 0 0 0 7-7c0-2-1-3.9-3-5.5s-3.5-4-4-6.5c-.5 2.5-2 4.9-4 6.5S5 13 5 15a7 7 0 0 0 7 7" />"#
        case .mapPin: return """
            <path d="M20 10c0 4.993-5.539 10.193-7.399 11.799a1 1 0 0 1-1.202 0C9.539 20.193 4 14.993 4 10a8 8 0 0 1 16 0" />
            <circle cx="12" cy="10" r="3" />
            """
        case .sunrise: return """
            <path d="M12 3v6" />
            <path d="M16 17a4 4 0 0 0-8 0" />
            <path d="m19.07 9.93-1.41 1.41" />
            <path d="M2 17h2" />
            <path d="M20 17h2" />
            <path d="M22 21H2" />
            <path d="m4.93 9.93 1.41 1.41" />
            <path d="m9 6 3-3 3 3" />
            """
        case .sunset: return """
            <path d="M12 9V3" />
            <path d="m15 6-3 3-3-3" />
            <path d="M16 17a4 4 0 0 0-8 0" />
            <path d="m19.07 9.93-1.41 1.41" />
            <path d="M2 17h2" />
            <path d="M20 17h2" />
            <path d="M22 21H2" />
            <path d="m4.93 9.93 1.41 1.41" />
            """
        case .scanQrCode: return """
            <path d="M17 12v4a1 1 0 0 1-1 1h-4" />
            <path d="M17 3h2a2 2 0 0 1 2 2v2" />
            <path d="M17 8V7" />
            <path d="M21 17v2a2 2 0 0 1-2 2h-2" />
            <path d="M3 7V5a2 2 0 0 1 2-2h2" />
            <path d="M7 17h.01" />
            <path d="M7 21H5a2 2 0 0 1-2-2v-2" />
            <rect x="7" y="7" width="5" height="5" rx="1" />
            """
        case .monitor: return """
            <rect width="20" height="14" x="2" y="3" rx="2" />
            <line x1="8" x2="16" y1="21" y2="21" />
            <line x1="12" x2="12" y1="17" y2="21" />
            """
        case .squareDashedMousePointer: return """
            <path d="M12.034 12.681a.498.498 0 0 1 .647-.647l9 3.5a.5.5 0 0 1-.033.943l-3.444 1.068a1 1 0 0 0-.66.66l-1.067 3.443a.5.5 0 0 1-.943.033z" />
            <path d="M5 3a2 2 0 0 0-2 2" />
            <path d="M19 3a2 2 0 0 1 2 2" />
            <path d="M5 21a2 2 0 0 1-2-2" />
            <path d="M9 3h1" />
            <path d="M9 21h2" />
            <path d="M14 3h1" />
            <path d="M3 9v1" />
            <path d="M21 9v2" />
            <path d="M3 14v1" />
            """
        case .clipboardPaste: return """
            <path d="M12 14h8" />
            <path d="M16 4h2a2 2 0 0 1 2 2v2.37" />
            <path d="m17 17 3-3-3-3" />
            <path d="M8 4H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-.37" />
            <rect x="8" y="2" width="8" height="4" rx="1" />
            """
        case .externalLink: return """
            <path d="M15 3h6v6" />
            <path d="M10 14 21 3" />
            <path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6" />
            """
        case .check: return #"<path d="M20 6 9 17l-5-5" />"#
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

extension Lucide {
    /// Every shape of the icon on its 24-unit grid, as one path (used by the tests).
    var outline: CGPath { SVGShapes.of(self).all }
}
