import AppKit
import IOKit
import IOKit.ps
import SwiftUI

// MARK: - Model

/// This Mac's details, read from the system the first time the flyout opens.
@MainActor
final class DeviceInfoModel: ObservableObject {
    static let shared = DeviceInfoModel()

    struct Item: Identifiable, Equatable {
        var id: String { label }
        let label: String
        let value: String
    }

    @Published private(set) var model = ""
    @Published private(set) var system = ""
    @Published private(set) var items: [Item] = []
    @Published var copied: String?

    func load() {
        let details = Self.read()
        model = details.model
        system = details.system
        items = details.items
    }

    /// Everything, as text to paste into an email or a support form.
    var allText: String {
        ([model, system] + items.map { "\($0.label): \($0.value)" }).joined(separator: "\n")
    }

    func copy(_ text: String, label: String) {
        copyToPasteboard(text)
        copied = label
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            if DeviceInfoModel.shared.copied == label { DeviceInfoModel.shared.copied = nil }
        }
    }

    // MARK: Reading

    private static func read() -> (model: String, system: String, items: [Item]) {
        var items: [Item] = []
        func add(_ label: String, _ value: String?) {
            if let value, !value.isEmpty { items.append(Item(label: label, value: value)) }
        }

        let identifier = sysctlString("hw.model") ?? "Mac"
        let model = deviceTreeString("IODeviceTree:/product", "product-name") ?? identifier
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let versionText = version.patchVersion > 0
            ? "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
            : "\(version.majorVersion).\(version.minorVersion)"
        let system = "macOS \(macOSName(version.majorVersion).map { "\($0) " } ?? "")\(versionText)"
            + (sysctlString("kern.osversion").map { " (\($0))" } ?? "")

        add("Name", Host.current().localizedName)
        add("Model", model == identifier ? identifier : "\(model) · \(identifier)")
        add("Chip", chip())
        add("Memory", ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory))
        add("Storage", storage())
        add("Graphics", graphics())
        for (index, screen) in NSScreen.screens.enumerated() {
            add(NSScreen.screens.count > 1 ? "Display \(index + 1)" : "Display", display(screen))
        }
        add("Battery", battery())
        add("Serial Number", registryString("IOPlatformExpertDevice", kIOPlatformSerialNumberKey))
        add("Uptime", uptime())
        add("IP Address", ipAddresses())
        add("Host Name", ProcessInfo.processInfo.hostName)
        add("Spacebar", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        return (model, system, items)
    }

    private static func macOSName(_ major: Int) -> String? {
        [13: "Ventura", 14: "Sonoma", 15: "Sequoia", 26: "Tahoe"][major]
    }

    private static func chip() -> String? {
        guard let brand = sysctlString("machdep.cpu.brand_string") else { return nil }
        let total = sysctlInt("hw.physicalcpu") ?? ProcessInfo.processInfo.processorCount
        if let performance = sysctlInt("hw.perflevel0.physicalcpu"), let efficiency = sysctlInt("hw.perflevel1.physicalcpu") {
            return "\(brand), \(total)-core CPU (\(performance) performance, \(efficiency) efficiency)"
        }
        return "\(brand), \(total)-core CPU"
    }

    private static func graphics() -> String? {
        guard let cores = registryNumber("AGXAccelerator", "gpu-core-count") else { return nil }
        return "\(cores)-core GPU"
    }

    private static func storage() -> String? {
        let root = URL(fileURLWithPath: "/")
        guard let values = try? root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeNameKey]),
              let total = values.volumeTotalCapacity else { return nil }
        let size = ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)
        guard let free = values.volumeAvailableCapacityForImportantUsage else { return size }
        return "\(size), \(ByteCountFormatter.string(fromByteCount: free, countStyle: .file)) free"
    }

    private static func display(_ screen: NSScreen) -> String {
        let points = screen.frame.size
        let scale = screen.backingScaleFactor
        let pixels = "\(Int(points.width * scale)) × \(Int(points.height * scale))"
        var text = "\(screen.localizedName), \(pixels)"
        if scale > 1 { text += " (looks like \(Int(points.width)) × \(Int(points.height)))" }
        if screen.maximumFramesPerSecond > 0 { text += ", \(screen.maximumFramesPerSecond) Hz" }
        return text
    }

    private static func battery() -> String? {
        guard let service = matching("AppleSmartBattery") else { return nil }
        defer { IOObjectRelease(service) }
        // Desktop Macs can have the service without a battery.
        guard (IORegistryEntryCreateCFProperty(service, "BatteryInstalled" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool) == true else { return nil }
        func number(_ key: String) -> Int? {
            (IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.intValue
        }
        var parts: [String] = []
        if let current = number("CurrentCapacity"), let maximum = number("MaxCapacity"), maximum > 0, maximum <= 100 {
            parts.append("\(current * 100 / maximum)% charged")
        }
        if let design = number("DesignCapacity"), let raw = number("AppleRawMaxCapacity") ?? number("NominalChargeCapacity"), design > 0 {
            parts.append("\(min(100, raw * 100 / design))% health")
        }
        if let cycles = number("CycleCount") { parts.append("\(cycles) cycles") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private static func uptime() -> String {
        let seconds = Int(ProcessInfo.processInfo.systemUptime)
        let days = seconds / 86_400, hours = seconds / 3600 % 24, minutes = seconds / 60 % 60
        if days > 0 { return "\(days) day\(days == 1 ? "" : "s"), \(hours) h" }
        return hours > 0 ? "\(hours) h \(minutes) min" : "\(minutes) min"
    }

    /// The Mac's own addresses on the local network (IPv4).
    private static func ipAddresses() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var found: [String] = []
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  (interface.ifa_flags & UInt32(IFF_UP)) != 0, (interface.ifa_flags & UInt32(IFF_LOOPBACK)) == 0 else { continue }
            let name = String(cString: interface.ifa_name)
            guard name.hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                found.append(String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
            }
        }
        return found.isEmpty ? nil : found.joined(separator: ", ")
    }

    // MARK: System lookups

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? Int(value) : nil
    }

    private static func matching(_ className: String) -> io_service_t? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(className))
        return service == 0 ? nil : service
    }

    private static func registryString(_ className: String, _ key: String) -> String? {
        guard let service = matching(className) else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
    }

    private static func registryNumber(_ className: String, _ key: String) -> Int? {
        guard let service = matching(className) else { return nil }
        defer { IOObjectRelease(service) }
        return (IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.intValue
    }

    /// Apple silicon Macs keep their marketing name ("Mac mini (2024)") here.
    private static func deviceTreeString(_ path: String, _ key: String) -> String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, path)
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let data = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data else { return nil }
        let text = String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
        return text.isEmpty ? nil : text
    }
}

// MARK: - View

struct DeviceFlyoutView: View {
    @ObservedObject var model: DeviceInfoModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlyoutHeader(title: "About This Mac", kind: .device) {
                FlyoutIconButton(icon: .copy, help: "Copy all of it") { model.copy(model.allText, label: "all") }
            }
            Divider().opacity(0.6)

            HStack(spacing: 10) {
                LucideIcon(.laptop, size: 26)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.model)
                        .font(.system(size: 15, weight: .semibold))
                    Text(model.system)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if model.copied == "all" {
                    Text("Copied")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().opacity(0.6)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.items) { item in
                        DeviceRow(item: item, model: model)
                    }
                }
                .padding(6)
            }

            Divider().opacity(0.6)
            Text("Click a line to copy it.")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
        }
        .animation(.easeOut(duration: 0.15), value: model.copied)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
        .onAppear { model.load() }
    }
}

private struct DeviceRow: View {
    let item: DeviceInfoModel.Item
    @ObservedObject var model: DeviceInfoModel
    @State private var hover = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(item.label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(width: 86, alignment: .leading)
            Text(model.copied == item.label ? "Copied" : item.value)
                .font(.system(size: 11.5))
                .foregroundStyle(model.copied == item.label ? Color.accentColor : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.primary.opacity(hover ? 0.07 : 0))
        )
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { model.copy(item.value, label: item.label) }
        .help("Copy \(item.label.lowercased())")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Copies it")
    }
}
