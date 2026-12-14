import AppKit
import Darwin
import IOKit
import SwiftUI

// MARK: - Model

/// The System Monitor widget: CPU, memory, disk, GPU and network, and the
/// processes using the most CPU. It reads what Activity Monitor reads, with no
/// permissions. Every 5 seconds while the widget is in the tray (for the ring's
/// colours), every 2 while its flyout is open.
@MainActor
final class SystemMonitorModel: ObservableObject {
    static let shared = SystemMonitorModel()

    /// macOS's memory pressure, as Activity Monitor's graph shows it.
    enum Pressure: Int {
        case normal = 1, warning = 2, critical = 4
    }

    struct Reading: Equatable {
        /// All cores together, 0 to 1.
        var cpu: Double = 0
        var memoryUsed: UInt64 = 0
        var memoryTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
        var pressure: Pressure = .normal
        var diskFree: Int64?
        var diskTotal: Int64?
        /// How busy the graphics processor is, 0 to 1, where macOS says.
        var gpu: Double?
        /// Bytes a second, over Ethernet and Wi-Fi.
        var download: Double = 0
        var upload: Double = 0
    }

    struct TopProcess: Identifiable, Equatable {
        let pid: pid_t
        let name: String
        /// Percent of one core, as Activity Monitor shows it (so it can pass 100).
        let cpu: Double
        /// Resident memory, in bytes.
        let memory: UInt64
        var id: pid_t { pid }
    }

    /// The four quarters of the ring, clockwise from the top right.
    enum Stat: Int, CaseIterable, Identifiable {
        case cpu, memory, disk, gpu

        var id: Int { rawValue }

        var name: String {
            switch self {
            case .cpu: return "CPU"
            case .memory: return "Memory"
            case .disk: return "Disk"
            case .gpu: return "GPU"
            }
        }
    }

    /// How a figure is doing, green to red, in the four status colours. The
    /// colour never stands alone: the flyout and VoiceOver say it in words.
    enum Level: Int, Comparable {
        case good, warning, serious, critical

        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }

        var color: Color {
            switch self {
            case .good: return Color(.sRGB, red: 0x0A / 255, green: 0xAC / 255, blue: 0x23 / 255)
            case .warning: return Color(.sRGB, red: 0xFB / 255, green: 0xB3 / 255, blue: 0x15 / 255)
            case .serious: return Color(.sRGB, red: 0xF1 / 255, green: 0x8A / 255, blue: 0x59 / 255)
            case .critical: return Color(.sRGB, red: 0xDC / 255, green: 0x3C / 255, blue: 0x3D / 255)
            }
        }

        var word: String {
            switch self {
            case .good: return "fine"
            case .warning: return "high"
            case .serious: return "very high"
            case .critical: return "critical"
            }
        }
    }

    @Published private(set) var reading = Reading()
    @Published private(set) var top: [TopProcess] = []

    private static let host = mach_host_self()
    private var timer: Timer?
    /// Its widget is in the tray (see start).
    private var isRunning = false
    private var isOpen = false
    private var lastCPU: CPUTicks?
    private var lastNetwork: (counters: [String: NetworkCounters], at: Date)?
    private var lastDiskCheck = Date.distantPast
    private var readingProcesses = false

    /// While the widget is in the tray.
    func start() {
        guard !isRunning else { return }
        isRunning = true
        sample()
        timer?.invalidate()
        schedule()
    }

    func stop() {
        isRunning = false
        guard !isOpen else { return }
        timer?.invalidate()
        timer = nil
        lastCPU = nil
        lastNetwork = nil
    }

    /// The flyout opened or closed.
    func setOpen(_ open: Bool) {
        isOpen = open
        if open {
            sample()
            readProcesses()
        }
        timer?.invalidate()
        timer = nil
        // Opened from the hidden widgets, it samples only while open.
        if isRunning || open { schedule() }
    }

    private func schedule() {
        let timer = Timer(timeInterval: isOpen ? 2 : 5, repeats: true) { _ in
            MainActor.assumeIsolated {
                let model = SystemMonitorModel.shared
                model.sample()
                if model.isOpen { model.readProcesses() }
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Each quarter's colour; nil when there's nothing to go on (no GPU figure).
    func level(_ stat: Stat) -> Level? {
        switch stat {
        case .cpu: return Self.busyLevel(reading.cpu)
        case .memory: return Self.memoryLevel(used: reading.memoryUsed, total: reading.memoryTotal, pressure: reading.pressure)
        case .disk:
            guard let free = reading.diskFree, let total = reading.diskTotal else { return nil }
            return Self.diskLevel(free: free, total: total)
        case .gpu: return reading.gpu.map(Self.busyLevel)
        }
    }

    var levels: [Level?] { Stat.allCases.map(level) }

    /// The figure beside each meter.
    func figure(_ stat: Stat) -> String {
        switch stat {
        case .cpu: return Self.percent(reading.cpu)
        case .memory: return Self.gigabytes(reading.memoryUsed)
        case .disk: return reading.diskFree.map { Self.diskSize($0) + " free" } ?? "–"
        case .gpu: return reading.gpu.map(Self.percent) ?? "–"
        }
    }

    /// How full each meter is, 0 to 1.
    func share(_ stat: Stat) -> Double {
        switch stat {
        case .cpu: return reading.cpu
        case .memory: return Double(reading.memoryUsed) / Double(max(reading.memoryTotal, 1))
        case .disk:
            guard let free = reading.diskFree, let total = reading.diskTotal, total > 0 else { return 0 }
            return 1 - Double(free) / Double(total)
        case .gpu: return reading.gpu ?? 0
        }
    }

    /// What the ring says, in words, for VoiceOver and the flyout's meters.
    var summary: String {
        let parts = Stat.allCases.compactMap { stat -> String? in
            guard let level = level(stat) else { return nil }
            return "\(stat.name) \(figure(stat)), \(level.word)"
        }
        return "System Monitor: " + parts.joined(separator: "; ")
    }

    /// A line under the meters when something needs doing.
    var notes: [String] {
        var notes: [String] = []
        switch reading.pressure {
        case .normal: break
        case .warning: notes.append("Memory pressure is high: apps may slow down.")
        case .critical: notes.append("Memory pressure is critical: quit apps you aren't using.")
        }
        if let disk = level(.disk), disk >= .serious { notes.append("The startup disk is nearly full.") }
        return notes
    }

    // MARK: Sampling

    private func sample() {
        let now = Date()
        var next = reading
        if let ticks = Self.cpuTicks() {
            if let lastCPU { next.cpu = Self.busyShare(from: lastCPU, to: ticks) }
            lastCPU = ticks
        }
        if let used = Self.memoryUsed() { next.memoryUsed = used }
        next.pressure = Self.pressure()
        next.gpu = Self.gpuBusy()
        // The disk changes slowly: every minute, unless the flyout is open.
        if isOpen || now.timeIntervalSince(lastDiskCheck) > 60 {
            lastDiskCheck = now
            let disk = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
            ])
            next.diskFree = disk?.volumeAvailableCapacityForImportantUsage
            next.diskTotal = disk?.volumeTotalCapacity.map(Int64.init)
        }
        let counters = Self.networkCounters()
        if let lastNetwork {
            let seconds = max(now.timeIntervalSince(lastNetwork.at), 0.1)
            let moved = Self.bytesMoved(from: lastNetwork.counters, to: counters)
            next.download = Double(moved.received) / seconds
            next.upload = Double(moved.sent) / seconds
        }
        lastNetwork = (counters, now)
        if next != reading { reading = next }
    }

    private func readProcesses() {
        guard !readingProcesses else { return }
        readingProcesses = true
        DispatchQueue.global(qos: .utility).async {
            let found = Self.topProcesses(Self.parseProcesses(Self.runPS()), count: 3)
            DispatchQueue.main.async {
                let model = SystemMonitorModel.shared
                model.readingProcesses = false
                if model.top != found { model.top = found }
            }
        }
    }

    // MARK: Reading the system

    struct CPUTicks: Equatable {
        var busy: UInt64
        var total: UInt64
    }

    private static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        // User, system, idle, nice.
        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        return CPUTicks(busy: user + system + nice, total: user + system + idle + nice)
    }

    /// Memory Used as Activity Monitor counts it: app memory, wired and compressed.
    private static func memoryUsed() -> UInt64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return memoryUsed(internalPages: UInt64(stats.internal_page_count), purgeable: UInt64(stats.purgeable_count),
                          wired: UInt64(stats.wire_count), compressed: UInt64(stats.compressor_page_count),
                          pageSize: UInt64(vm_kernel_page_size))
    }

    private static func pressure() -> Pressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .normal }
        return Pressure(rawValue: Int(level)) ?? .normal
    }

    /// The busiest graphics processor's "Device Utilization %", which Activity
    /// Monitor's GPU History shows. Nil on Macs whose driver doesn't say.
    private static func gpuBusy() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        var busiest: Double?
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }
            guard let property = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0),
                  let stats = property.takeRetainedValue() as? [String: Any],
                  let percent = (stats["Device Utilization %"] as? NSNumber)?.doubleValue else { continue }
            busiest = max(busiest ?? 0, min(max(percent / 100, 0), 1))
        }
        return busiest
    }

    struct NetworkCounters: Equatable {
        var received: UInt32
        var sent: UInt32
    }

    /// Ethernet and Wi-Fi only: VPNs such as Tailscale send the same bytes again.
    private static func networkCounters() -> [String: NetworkCounters] {
        var result: [String: NetworkCounters] = [:]
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return result }
        defer { freeifaddrs(first) }
        var next = first
        while let entry = next {
            defer { next = entry.pointee.ifa_next }
            let flags = Int32(truncatingIfNeeded: entry.pointee.ifa_flags)
            guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
                  let data = entry.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) else { continue }
            let name = String(cString: entry.pointee.ifa_name)
            guard name.hasPrefix("en") else { continue }
            result[name] = NetworkCounters(received: data.pointee.ifi_ibytes, sent: data.pointee.ifi_obytes)
        }
        return result
    }

    nonisolated private static func runPS() -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        // Every process: its ID, CPU, resident memory (KB) and executable name.
        process.arguments = ["-A", "-c", "-o", "pid=,pcpu=,rss=,comm="]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return "" }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Arithmetic (tested)

    nonisolated static func busyShare(from old: CPUTicks, to new: CPUTicks) -> Double {
        guard new.total > old.total, new.busy >= old.busy else { return 0 }
        return min(1, Double(new.busy - old.busy) / Double(new.total - old.total))
    }

    nonisolated static func memoryUsed(internalPages: UInt64, purgeable: UInt64, wired: UInt64,
                                       compressed: UInt64, pageSize: UInt64) -> UInt64 {
        (internalPages - min(purgeable, internalPages) + wired + compressed) * pageSize
    }

    /// The interfaces' counters are 32-bit and wrap at 4 GB, so subtract with wrapping.
    nonisolated static func bytesMoved(from old: [String: NetworkCounters],
                                       to new: [String: NetworkCounters]) -> (received: UInt64, sent: UInt64) {
        var received: UInt64 = 0, sent: UInt64 = 0
        for (name, now) in new {
            guard let before = old[name] else { continue }
            received += UInt64(now.received &- before.received)
            sent += UInt64(now.sent &- before.sent)
        }
        return (received, sent)
    }

    /// Lines of `ps -A -c -o pid=,pcpu=,rss=,comm=`. Names can have spaces.
    nonisolated static func parseProcesses(_ text: String) -> [TopProcess] {
        text.split(separator: "\n").compactMap { line in
            var rest = Substring(line)
            func field() -> Substring? {
                rest = rest.drop(while: \.isWhitespace)
                let value = rest.prefix(while: { !$0.isWhitespace })
                rest = rest.dropFirst(value.count)
                return value.isEmpty ? nil : value
            }
            guard let pid = field().flatMap({ pid_t($0) }),
                  let cpu = field().flatMap({ Double($0.replacingOccurrences(of: ",", with: ".")) }),
                  let kilobytes = field().flatMap({ UInt64($0) }) else { return nil }
            let name = rest.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            return TopProcess(pid: pid, name: name, cpu: cpu, memory: kilobytes * 1024)
        }
    }

    /// The busiest first, leaving out the ps that was just run to find them.
    nonisolated static func topProcesses(_ all: [TopProcess], count: Int) -> [TopProcess] {
        Array(all.filter { $0.name != "ps" }.sorted { $0.cpu > $1.cpu }.prefix(count))
    }

    // MARK: Colours (tested)

    /// CPU and GPU: busy most of the time is fine; it's near flat out that matters.
    nonisolated static func busyLevel(_ share: Double) -> Level {
        share < 0.6 ? .good : share < 0.8 ? .warning : share < 0.9 ? .serious : .critical
    }

    /// Memory goes by macOS's memory pressure, as Activity Monitor's graph does:
    /// macOS fills spare memory with caches, so a high figure alone is no worry.
    nonisolated static func memoryLevel(used: UInt64, total: UInt64, pressure: Pressure) -> Level {
        switch pressure {
        case .critical: return .critical
        case .warning: return .serious
        case .normal: return total > 0 && Double(used) / Double(total) >= 0.85 ? .warning : .good
        }
    }

    /// The startup disk: a fifth free is fine, under a twentieth is critical.
    nonisolated static func diskLevel(free: Int64, total: Int64) -> Level {
        guard total > 0 else { return .good }
        let used = 1 - Double(free) / Double(total)
        return used < 0.8 ? .good : used < 0.9 ? .warning : used < 0.95 ? .serious : .critical
    }

    // MARK: Formatting

    nonisolated static func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }

    nonisolated static func gigabytes(_ bytes: UInt64) -> String {
        let value = Double(bytes) / 1_073_741_824
        return value < 10 ? String(format: "%.1f GB", value) : String(format: "%.0f GB", value)
    }

    /// Disk sizes as Finder gives them (1 GB is a billion bytes), without decimals past 10 GB.
    nonisolated static func diskSize(_ bytes: Int64) -> String {
        let gigabytes = Double(bytes) / 1_000_000_000
        if gigabytes >= 1000 { return String(format: "%.1f TB", gigabytes / 1000) }
        return gigabytes < 10 ? String(format: "%.1f GB", gigabytes) : String(format: "%.0f GB", gigabytes)
    }

    nonisolated static func rate(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond < 1000 { return "\(Int(bytesPerSecond)) B/s" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file) + "/s"
    }
}

// MARK: - Tray button

/// Rest the pointer on it to see the flyout; click to keep the flyout open.
struct SystemMonitorButton: View {
    @ObservedObject var monitor = SystemMonitorModel.shared
    let menu: () -> NSMenu

    var body: some View {
        TrayFlyoutButton(kind: .system, tooltip: monitor.summary, menu: menu) {
            SystemRing(levels: monitor.levels, size: 16, lineWidth: 3.25)
        }
    }
}

/// A ring in four quarters, clockwise from the top right: CPU, memory, disk and
/// GPU, each in its status colour, green to red. Grey where there's no figure.
struct SystemRing: View {
    let levels: [SystemMonitorModel.Level?]
    var size: CGFloat = 16
    var lineWidth: CGFloat = 3
    /// Colour only this quarter, the rest faint: the flyout's key to the ring.
    var only: SystemMonitorModel.Stat? = nil

    var body: some View {
        ZStack {
            ForEach(SystemMonitorModel.Stat.allCases) { stat in
                RingQuarter(index: stat.rawValue, gap: max(1.5, size / 9), lineWidth: lineWidth)
                    .stroke(color(stat), style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func color(_ stat: SystemMonitorModel.Stat) -> Color {
        if let only, only != stat { return Color.primary.opacity(0.14) }
        let level = levels.indices.contains(stat.rawValue) ? levels[stat.rawValue] : nil
        return level?.color ?? Color.primary.opacity(0.3)
    }
}

/// One quarter of the ring, with a gap of `gap` points at each end.
private struct RingQuarter: Shape {
    let index: Int
    let gap: CGFloat
    let lineWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        let radius = (min(rect.width, rect.height) - lineWidth) / 2
        guard radius > 0 else { return Path() }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        // Half the gap each side, as an angle at the middle of the stroke.
        let half = Angle.radians(Double(gap / 2 / radius))
        // Angles run clockwise from three o'clock here; the first quarter starts at twelve.
        let start = Angle.degrees(Double(index) * 90 - 90) + half
        let end = Angle.degrees(Double(index) * 90) - half
        var path = Path()
        path.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
        return path
    }
}

// MARK: - Flyout

struct SystemMonitorFlyoutView: View {
    @ObservedObject var model: SystemMonitorModel

    static let width: CGFloat = 264

    /// Grows by a line for each note.
    static func height(notes: Int) -> CGFloat { 292 + CGFloat(notes) * 19 }

    var body: some View {
        let notes = model.notes
        VStack(alignment: .leading, spacing: 0) {
            FlyoutHeader(title: "System Monitor", kind: .system)
            Divider().opacity(0.6)

            VStack(alignment: .leading, spacing: 7) {
                ForEach(SystemMonitorModel.Stat.allCases) { stat in
                    MeterRow(model: model, stat: stat)
                }
                NetworkRow(download: model.reading.download, upload: model.reading.upload)
                ForEach(notes, id: \.self) { note in
                    Label(note, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(height: 12)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider().opacity(0.6)

            Text("Using the most CPU")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .help("Percent of one core, as in Activity Monitor, so a busy app can pass 100%.")
                .padding(.horizontal, 12)
                .padding(.top, 7)
                .padding(.bottom, 2)
            VStack(spacing: 0) {
                ForEach(model.top) { process in
                    ProcessRow(process: process)
                }
            }
            .padding(.horizontal, 4)
            Spacer(minLength: 0)

            Divider().opacity(0.6)
            Button {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            } label: {
                Text("Open Activity Monitor")
                    .font(.system(size: 11.5))
                    .frame(maxWidth: .infinity)
                    .frame(height: 27)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
        .onChange(of: notes.count) { _, count in
            FlyoutController.shared.setHeight(Self.height(notes: count), for: .system)
        }
    }
}

/// One line per meter: its quarter of the ring as a key, the name, a bar in the
/// status colour, and the figure.
private struct MeterRow: View {
    @ObservedObject var model: SystemMonitorModel
    let stat: SystemMonitorModel.Stat

    var body: some View {
        let level = model.level(stat)
        let color = level?.color ?? Color.primary.opacity(0.3)
        HStack(spacing: 7) {
            SystemRing(levels: model.levels, size: 11, lineWidth: 2.5, only: stat)
            Text(stat.name)
                .font(.system(size: 11.5))
                .frame(width: 48, alignment: .leading)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    if level != nil {
                        Capsule().fill(color)
                            .frame(width: max(5, geometry.size.width * min(max(model.share(stat), 0), 1)))
                    }
                }
            }
            .frame(height: 5)
            Text(model.figure(stat))
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 78, alignment: .trailing)
        }
        .frame(height: 18)
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stat.name)
        .accessibilityValue([model.figure(stat), level?.word].compactMap { $0 }.joined(separator: ", "))
    }

    private var help: String {
        let reading = model.reading
        let word = model.level(stat).map { " (\($0.word))" } ?? ""
        switch stat {
        case .cpu: return "All cores together\(word)"
        case .memory:
            return "\(SystemMonitorModel.gigabytes(reading.memoryUsed)) of \(SystemMonitorModel.gigabytes(reading.memoryTotal)) used\(word)"
        case .disk:
            guard let free = reading.diskFree, let total = reading.diskTotal else { return "The startup disk" }
            return "\(SystemMonitorModel.diskSize(total - free)) of \(SystemMonitorModel.diskSize(total)) used\(word)"
        case .gpu:
            return reading.gpu == nil ? "This Mac doesn't say how busy its graphics are." : "The graphics processor\(word)"
        }
    }
}

private struct NetworkRow: View {
    let download: Double
    let upload: Double

    var body: some View {
        HStack(spacing: 14) {
            figure("↓", SystemMonitorModel.rate(download), name: "Download")
            figure("↑", SystemMonitorModel.rate(upload), name: "Upload")
            Spacer(minLength: 0)
        }
        .padding(.leading, 18)
        .frame(height: 16)
    }

    private func figure(_ arrow: String, _ rate: String, name: String) -> some View {
        HStack(spacing: 4) {
            Text(arrow).foregroundStyle(.secondary)
            Text(rate).monospacedDigit()
        }
        .font(.system(size: 11.5))
        .help("\(name) over Ethernet and Wi-Fi")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(rate)
    }
}

private struct ProcessRow: View {
    let process: SystemMonitorModel.TopProcess
    @State private var hover = false

    var body: some View {
        let app = NSRunningApplication(processIdentifier: process.pid)
        HStack(spacing: 7) {
            Group {
                if let icon = app?.icon {
                    Image(nsImage: icon).resizable().interpolation(.high)
                } else {
                    Image(systemName: "gearshape").foregroundStyle(.tertiary)
                }
            }
            .frame(width: 14, height: 14)
            Text(app?.localizedName ?? process.name)
                .font(.system(size: 11.5))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Text(String(format: "%.0f%%", process.cpu))
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.primary.opacity(hover ? 0.07 : 0))
        )
        .onHover { hover = $0 }
        .help("\(process.name), \(SystemMonitorModel.gigabytes(process.memory)) of memory")
        .contextMenu {
            if let app, app.activationPolicy == .regular {
                Button("Force Quit \(app.localizedName ?? process.name)…") { AppResponsiveness.shared.forceQuit(app) }
            }
        }
    }
}
