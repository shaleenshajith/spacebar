import AppKit
import Security
import SwiftUI

/// Keeps Spacebar up to date from its releases on GitHub.
///
/// About once a day (unless turned off in Settings) it asks GitHub for the
/// newest release, and when that's newer it shows what's new and offers to
/// install it. Installing downloads the release's zip, checks that the app
/// inside is signed with Spacebar's own certificate and is the newer version,
/// swaps it in for this copy and starts it. The certificate is the same, so
/// macOS keeps Spacebar's permissions.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    /// Where .github/workflows/release.yml publishes releases.
    nonisolated static let repository = "shaleenshajith/spacebar"

    /// What an update must be signed with: Spacebar's own certificate. The
    /// same as scripts/signing-requirement.txt (the tests check).
    nonisolated static let requirement =
        #"identifier "local.Taskbar" and certificate leaf = H"3d2cf011633406dbb9e47387102f2ce5779e67d8""#

    struct Release: Equatable, Sendable {
        var version: String
        var notes: String
        var page: URL
        var download: URL
    }

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        case installing(Release)
        case failed(Problem, Release?)
    }

    enum Problem: Error, Equatable {
        case offline(String)
        case server(Int)
        case unreadable
        case noApp
        case notSigned
        case wrongVersion
        case translocated
        case blocked
        case notAllowed(String)
        case other(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastChecked: Date?
    @Published var checksAutomatically: Bool {
        didSet { UserDefaults.standard.set(checksAutomatically, forKey: Keys.automatic) }
    }

    private enum Keys {
        static let automatic = "checksForUpdates"
        static let lastChecked = "lastUpdateCheck"
        static let skipped = "skippedUpdateVersion"
    }

    private var timer: Timer?
    private var checking = false

    private init() {
        checksAutomatically = UserDefaults.standard.object(forKey: Keys.automatic) as? Bool ?? true
        lastChecked = UserDefaults.standard.object(forKey: Keys.lastChecked) as? Date
    }

    nonisolated static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    var isBusy: Bool {
        if checking { return true }
        if case .installing = state { return true }
        return false
    }

    // MARK: Checking

    /// Checks a little after launch, then about once a day while Spacebar runs.
    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            MainActor.assumeIsolated { Updater.shared.checkIfDue() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self.checkIfDue() }
    }

    private func checkIfDue() {
        guard checksAutomatically, !isBusy else { return }
        if let lastChecked, Date().timeIntervalSince(lastChecked) < 23 * 3600 { return }
        Task { await check(manual: false) }
    }

    /// Check for Updates: shows the window with whatever it finds.
    func checkNow() {
        SpacebarWindows.shared.showUpdate()
        guard !isBusy else { return }
        Task { await check(manual: true) }
    }

    /// `open Spacebar.app --args --install-update`: checks, and installs any
    /// newer version without asking.
    func installLatest() {
        guard !isBusy else { return }
        SpacebarWindows.shared.showUpdate()
        Task {
            await check(manual: true)
            if case .available(let release) = state { install(release) }
        }
    }

    /// A check in the background changes what the window shows only when it
    /// finds something; if it fails, it says nothing: there's another tomorrow.
    func check(manual: Bool) async {
        checking = true
        defer { checking = false }
        if manual { state = .checking }
        do {
            let release = try await Self.latestRelease()
            lastChecked = Date()
            UserDefaults.standard.set(lastChecked, forKey: Keys.lastChecked)
            guard let release, Self.isNewer(release.version, than: Self.currentVersion) else {
                state = .upToDate
                if manual { TaskbarLog.write("Update: \(Self.currentVersion) is the newest version") }
                return
            }
            TaskbarLog.write("Update: Spacebar \(release.version) is available")
            state = .available(release)
            let skipped = UserDefaults.standard.string(forKey: Keys.skipped) == release.version
            if !manual && !skipped { SpacebarWindows.shared.showUpdate() }
        } catch {
            TaskbarLog.write("Update check failed: \(error.localizedDescription)")
            if manual { state = .failed(Self.problem(error), nil) }
        }
    }

    #if TESTING
    /// For pictures of the window in each state.
    func preview(_ state: State, lastChecked: Date?) {
        self.state = state
        self.lastChecked = lastChecked
    }
    #endif

    func skip(_ release: Release) {
        UserDefaults.standard.set(release.version, forKey: Keys.skipped)
        SpacebarWindows.shared.closeUpdate()
    }

    // MARK: Installing

    func install(_ release: Release) {
        if case .installing = state { return }
        state = .installing(release)
        TaskbarLog.write("Update: installing Spacebar \(release.version)")
        let current = Bundle.main.bundleURL
        Task {
            do {
                let (app, folder) = try await Self.prepare(release, replacing: current)
                // Swapping the app renames this copy's folder: not a move to the Trash.
                TrashWatcher.stop()
                do {
                    try Self.swap(current, for: app, aside: folder)
                } catch {
                    TrashWatcher.start()
                    try? FileManager.default.removeItem(at: folder)
                    throw error
                }
                // Quitting ends everything at once, so tidy up first. This copy
                // keeps running from memory meanwhile.
                try? FileManager.default.removeItem(at: folder)
                TaskbarLog.write("Update: installed Spacebar \(release.version), restarting")
                relaunchSpacebar()
            } catch {
                TaskbarLog.write("Update failed: \(error.localizedDescription)")
                state = .failed(Self.problem(error), release)
            }
        }
    }

    // MARK: GitHub

    /// No cookies or cache kept on disk.
    nonisolated private static let session = URLSession(configuration: .ephemeral)

    /// GitHub's newest release. SPACEBAR_UPDATE_FEED points it elsewhere, for testing.
    nonisolated static var feed: URL {
        if let custom = ProcessInfo.processInfo.environment["SPACEBAR_UPDATE_FEED"], let url = URL(string: custom) {
            return url
        }
        return URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    }

    /// Requests say which version is asking, and nothing else.
    nonisolated private static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("Spacebar/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// The newest release, or nil when nothing's published yet.
    nonisolated static func latestRelease() async throws -> Release? {
        var request = request(feed)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if status == 404 { return nil }
        guard status == 200 else { throw Problem.server(status) }
        guard let release = parseRelease(data) else { throw Problem.unreadable }
        return release
    }

    /// A release from GitHub's JSON, with its zip (Spacebar-1.2.zip). The notes
    /// stop at a line of "---": what follows is for people new to Spacebar.
    nonisolated static func parseRelease(_ data: Data) -> Release? {
        struct Payload: Decodable {
            struct Asset: Decodable {
                let name: String
                let browserDownloadUrl: URL
            }
            let tagName: String
            let body: String?
            let htmlUrl: URL
            let assets: [Asset]
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let payload = try? decoder.decode(Payload.self, from: data) else { return nil }
        let version = payload.tagName.hasPrefix("v") ? String(payload.tagName.dropFirst()) : payload.tagName
        guard !parts(version).isEmpty,
              let zip = payload.assets.first(where: { $0.name == "Spacebar-\(version).zip" })
        else { return nil }
        let body = (payload.body ?? "").replacingOccurrences(of: "\r\n", with: "\n")
        let notes = body.components(separatedBy: "\n---").first ?? body
        return Release(
            version: version,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            page: payload.htmlUrl,
            download: zip.browserDownloadUrl
        )
    }

    /// Whether `version` comes after `current`: 1.10 after 1.9, 1.2.1 after 1.2.
    nonisolated static func isNewer(_ version: String, than current: String) -> Bool {
        let new = parts(version), old = parts(current)
        guard !new.isEmpty else { return false }
        for index in 0..<max(new.count, old.count) {
            let a = index < new.count ? new[index] : 0
            let b = index < old.count ? old[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    nonisolated static func parts(_ version: String) -> [Int] {
        var text = Substring(version)
        if text.first == "v" || text.first == "V" { text = text.dropFirst() }
        let numbers = text.split(separator: ".").map { Int($0.prefix { $0.isNumber }) }
        return numbers.contains(nil) ? [] : numbers.compactMap { $0 }
    }

    // MARK: Download, check and swap

    /// Downloads the release and unpacks it next to this copy (the same disk, so
    /// swapping is a rename). Returns the app inside, once it's checked, and the
    /// folder to remove afterwards.
    nonisolated static func prepare(_ release: Release, replacing current: URL) async throws -> (app: URL, folder: URL) {
        let files = FileManager.default
        if current.path.contains("/AppTranslocation/") { throw Problem.translocated }
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: current, create: true)
        do {
            let (download, response) = try await session.download(for: request(release.download))
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            guard status == 200 else { throw Problem.server(status) }
            let zip = folder.appendingPathComponent("update.zip")
            try files.moveItem(at: download, to: zip)
            let unpacked = folder.appendingPathComponent("unpacked")
            try await unzip(zip, into: unpacked)
            guard let app = findApp(in: unpacked) else { throw Problem.noApp }
            try verify(app, version: release.version)
            return (app, folder)
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
    }

    nonisolated private static func unzip(_ zip: URL, into folder: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-x", "-k", zip.path, folder.path]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { process in
                if process.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: Problem.noApp)
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    /// The app in a release's zip: at the top, or one folder down.
    nonisolated static func findApp(in folder: URL) -> URL? {
        let files = FileManager.default
        let top = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        if let app = top.first(where: { $0.pathExtension == "app" }) { return app }
        for item in top {
            let inner = (try? files.contentsOfDirectory(at: item, includingPropertiesForKeys: nil)) ?? []
            if let app = inner.first(where: { $0.pathExtension == "app" }) { return app }
        }
        return nil
    }

    /// Signed with Spacebar's certificate, nothing changed since, and the
    /// version the release says, which is newer than this one.
    nonisolated static func verify(_ app: URL, version: String) throws {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(Self.requirement as CFString, [], &requirement) == errSecSuccess,
              let requirement
        else { throw Problem.notSigned }
        let flags = SecCSFlags(rawValue: UInt32(kSecCSCheckAllArchitectures) | UInt32(kSecCSStrictValidate) | UInt32(kSecCSCheckNestedCode))
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else { throw Problem.notSigned }
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let found = info?["CFBundleShortVersionString"] as? String, found == version,
              isNewer(found, than: currentVersion)
        else { throw Problem.wrongVersion }
    }

    /// Puts the new app where this one is. This copy moves into `aside`
    /// (removed afterwards) and comes back if the new one can't go in.
    nonisolated static func swap(_ current: URL, for app: URL, aside folder: URL) throws {
        let files = FileManager.default
        let parent = current.deletingLastPathComponent()
        guard files.isWritableFile(atPath: parent.path) else { throw Problem.notAllowed(parent.path) }
        let old = folder.appendingPathComponent("Spacebar-old.app")
        try files.moveItem(at: current, to: old)
        do {
            try files.moveItem(at: app, to: current)
        } catch {
            try? files.moveItem(at: old, to: current)
            throw error
        }
    }

    nonisolated static func problem(_ error: Error) -> Problem {
        if let problem = error as? Problem { return problem }
        let error = error as NSError
        if error.domain == NSURLErrorDomain { return .offline(error.localizedDescription) }
        // macOS's App Management protection says EPERM; plain file permissions say EACCES.
        let posix = (error.userInfo[NSUnderlyingErrorKey] as? NSError).flatMap { $0.domain == NSPOSIXErrorDomain ? $0.code : nil }
        if posix == Int(EPERM) { return .blocked }
        return .other(error.localizedDescription)
    }
}

extension Updater.Problem: LocalizedError {
    var errorDescription: String? { message }

    var message: String {
        switch self {
        case .offline(let reason):
            return "Couldn't reach GitHub. \(reason)"
        case .server(403), .server(429):
            return "GitHub has had a lot of requests from your network. Try again in an hour."
        case .server(let status):
            return "GitHub answered with an error (\(status)). Try again later."
        case .unreadable:
            return "GitHub's answer couldn't be read."
        case .noApp:
            return "The download didn't contain Spacebar."
        case .notSigned:
            return "The download isn't signed with Spacebar's certificate, so it wasn't installed."
        case .wrongVersion:
            return "The download wasn't the version GitHub listed, so it wasn't installed."
        case .translocated:
            return "Spacebar is running from a temporary copy macOS made for it. Move Spacebar to your Applications folder, open it from there, then try again."
        case .blocked:
            return "macOS didn't let Spacebar replace itself. Turn Spacebar on under Privacy & Security › App Management, then try again."
        case .notAllowed(let folder):
            return "Your account can't change \(folder), so Spacebar can't replace itself there. Download the update from GitHub instead."
        case .other(let reason):
            return reason
        }
    }
}

/// Quits, then opens this copy of Spacebar again once it has ended.
@MainActor
func relaunchSpacebar() {
    runProcess("/bin/sh", [
        "-c", "while /bin/kill -0 \"$0\" 2>/dev/null; do /bin/sleep 0.1; done; /usr/bin/open -g \"$1\"",
        String(getpid()), Bundle.main.bundlePath,
    ])
    NSApp.terminate(nil)
}

// MARK: - Window

struct UpdateView: View {
    @ObservedObject var updater = Updater.shared
    let close: () -> Void
    /// Sets the window's height, which follows what it shows.
    var resize: (CGFloat) -> Void = { _ in }

    /// Tall for release notes, short for a message.
    static func height(for state: Updater.State) -> CGFloat {
        if case .available = state { return 340 }
        return 170
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            middle
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            buttons
        }
        .padding(20)
        .frame(width: 460, height: Self.height(for: updater.state))
        .onChange(of: Self.height(for: updater.state)) { _, height in resize(height) }
    }

    private var title: String {
        switch updater.state {
        case .idle, .checking: return "Checking for updates…"
        case .upToDate: return "Spacebar is up to date"
        case .available(let release): return "Spacebar \(release.version) is available"
        case .installing(let release): return "Installing Spacebar \(release.version)…"
        case .failed(_, let release): return release == nil ? "Couldn't check for updates" : "Couldn't install the update"
        }
    }

    private var detail: String {
        switch updater.state {
        case .idle, .checking: return "Asking GitHub for the newest version."
        case .upToDate: return "\(Updater.currentVersion) is the newest version."
        case .available: return "You have \(Updater.currentVersion). Here's what's new:"
        case .installing: return "Downloading it and checking it's signed by Spacebar. Spacebar restarts when it's done."
        case .failed(let problem, _): return problem.message
        }
    }

    @ViewBuilder private var middle: some View {
        switch updater.state {
        case .idle, .checking, .installing:
            ProgressView()
                .progressViewStyle(.linear)
                .padding(.top, 6)
        case .available(let release):
            ScrollView {
                Text(Self.notes(release.notes))
                    .font(.system(size: 12))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.25)))
        default:
            Color.clear
        }
    }

    @ViewBuilder private var buttons: some View {
        HStack {
            switch updater.state {
            case .idle, .checking:
                Spacer()
                Button("Cancel", action: close)
                    .keyboardShortcut(.cancelAction)
            case .upToDate:
                Spacer()
                Button("OK", action: close)
                    .keyboardShortcut(.defaultAction)
            case .available(let release):
                Button("Skip This Version") { updater.skip(release) }
                Spacer()
                Button("Later", action: close)
                    .keyboardShortcut(.cancelAction)
                Button("Install and Relaunch") { updater.install(release) }
                    .keyboardShortcut(.defaultAction)
            case .installing:
                Spacer()
                Button("Install and Relaunch") {}
                    .disabled(true)
            case .failed(let problem, let release):
                Button("Open Download Page") {
                    NSWorkspace.shared.open(release?.page ?? URL(string: "https://github.com/\(Updater.repository)/releases")!)
                }
                if problem == .blocked {
                    Button("Open Settings") { Permissions.open("Privacy_AppBundles") }
                }
                Spacer()
                Button("Close", action: close)
                    .keyboardShortcut(.cancelAction)
                Button("Try Again") {
                    if let release { updater.install(release) } else { updater.checkNow() }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    /// The release notes, with Markdown's bold, code and links, and "•" for "-".
    static func notes(_ text: String) -> AttributedString {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let trimmed = line.drop { $0 == " " }
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") { return "• " + trimmed.dropFirst(2) }
            if trimmed.hasPrefix("#") { return "**\(trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces))**" }
            return String(line)
        }
        let joined = lines.joined(separator: "\n")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: joined, options: options)) ?? AttributedString(joined)
    }
}
