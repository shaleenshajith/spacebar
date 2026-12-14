import AppKit
import CoreImage
import Security
import SQLite3

/// Spacebar's tests: `./build.sh test`. Built with all of Spacebar's code and
/// -D TESTING, which leaves out the app's own entry point. No Xcode needed.
@main
@MainActor
enum SpacebarTests {
    private static var checks = 0
    private static var failures: [String] = []
    private static var current = ""

    static func main() {
        test("Browser tab list: text and number window IDs, and errors", browserList)
        test("Browser windows pair with the window server's", browserPairing)
        test("Favicons: the size nearest 32 pixels, then the same site", favicons)
        test("Every Lucide icon reads and fits its grid", lucideIcons)
        test("Time calculator: lengths and times of day", timeCalculator)
        test("Timer lengths as typed", timerLengths)
        test("Countdown runs pause and carry on", countdownRuns)
        test("Snake moves, eats, and dies at walls and itself", snake)
        test("Clipboard skips passwords and matches repeats", clipboard)
        test("Copy note: text cut short, links and file names", copyNote)
        test("Code scanner: what a code means", scannerMeanings)
        test("Code scanner: tiles, places and one row per code", scannerGrouping)
        test("Code scanner: every code in a picture, with Vision", scannerVision)
        test("Home menu: Finder favourites, then the home folder", homeMenu)
        test("Trash: items from the folder's link count", trashCount)
        test("Widgets: To Do and Volume to start with, then your choice", widgetDefaults)
        test("Menu bar and background apps, as their Info.plist says", appKinds)
        test("Widgets: the order you drag them into", widgetOrder)
        test("Settings files: only the shared settings, only Spacebar's", settingsFiles)
        test("System monitor: CPU, memory, network and the process list", systemMonitor)
        test("System monitor: the ring's colours", systemRing)
        test("Weather: reading Open-Meteo's forecast", weatherForecast)
        test("Weather: cities, words and pictures", weatherWords)
        test("Place search: forgiving a slip in the spelling", placeSpelling)
        test("World clock: cities, countries, time zones and towns", worldClock)
        test("Screen time splits at midnight", screenTimeSplit)
        test("Screen time: sessions, weeks and years", screenTimePeriods)
        test("Dock badges: what counts as news", dockBadgeNews)
        test("Durations read naturally", durations)
        test("Updates: which versions are newer", updateVersions)
        test("Updates: reading GitHub's release", updateRelease)
        test("Updates: the signature an update needs", updateRequirement)

        print("")
        if failures.isEmpty {
            print("✓ \(checks) checks passed")
            exit(0)
        }
        print("✗ \(failures.count) of \(checks) checks failed:")
        failures.forEach { print("  - \($0)") }
        exit(1)
    }

    // MARK: Harness

    private static func test(_ name: String, _ body: () throws -> Void) {
        current = name
        let before = failures.count
        do { try body() } catch { failures.append("\(name): threw \(error)") }
        print("\(failures.count == before ? "✓" : "✗") \(name)")
    }

    private static func check(_ condition: Bool, _ message: @autoclosure () -> String, line: Int = #line) {
        checks += 1
        if !condition { failures.append("\(current) (line \(line)): \(message())") }
    }

    private static func equal<T: Equatable>(_ actual: T, _ expected: T, _ what: String = "", line: Int = #line) {
        check(actual == expected, "\(what.isEmpty ? "" : what + ": ")expected \(expected), got \(actual)", line: line)
    }

    // MARK: Browser tabs

    private static func browserList() {
        let json = """
            [{"id":"1234","x":0,"y":25,"w":1200,"h":800,"active":2,
              "titles":["Inbox","Docs"],"urls":["https://mail.example.com/","https://docs.example.com/a"]},
             {"id":5678,"x":10,"y":30,"w":800,"h":600,"active":1,"titles":["Only"],"urls":[null]},
             {"error":"Error: the window went away"}]
            """
        guard let parsed = BrowserScripting.parseWindows(json) else { return check(false, "didn't parse") }
        equal(parsed.windows.count, 2, "windows")
        equal(parsed.errors, ["Error: the window went away"], "errors")
        let first = parsed.windows[0]
        equal(first.id, "1234", "text ID (Chrome, Brave)")
        equal(first.bounds, CGRect(x: 0, y: 25, width: 1200, height: 800), "bounds")
        equal(first.tabs.map(\.title), ["Inbox", "Docs"], "titles")
        equal(first.activeTitle, "Docs", "active tab")
        equal(parsed.windows[1].id, "5678", "number ID (Safari)")
        equal(parsed.windows[1].tabs.first?.url, nil, "missing URL")
        check(BrowserScripting.parseWindows("not json") == nil, "rubbish should fail")
    }

    private static func browserWindow(_ id: String, _ bounds: CGRect, active: String) -> BrowserScripting.Window {
        BrowserScripting.Window(id: id, bounds: bounds, activeIndex: 1, tabs: [.init(title: active, url: nil)])
    }

    private static func browserPairing() {
        let a = CGRect(x: 0, y: 0, width: 1000, height: 700)
        let b = CGRect(x: 200, y: 100, width: 900, height: 600)
        // By position and size, whatever the order.
        var pairs = BrowserScripting.pair([browserWindow("A", a, active: "One"), browserWindow("B", b, active: "Two")],
                                          with: [(b, "Two - Chrome"), (a, "One - Chrome")])
        equal(pairs[0]?.id, "B")
        equal(pairs[1]?.id, "A")

        // Same size and place: the title decides.
        pairs = BrowserScripting.pair([browserWindow("A", a, active: "Inbox"), browserWindow("B", a, active: "Docs")],
                                      with: [(a, "Docs - Google Chrome"), (a, "Inbox - Google Chrome")])
        equal(pairs[0]?.id, "B", "by title")
        equal(pairs[1]?.id, "A", "by title")

        // Positions reported differently, same count: in order.
        let off = CGRect(x: 5000, y: 5000, width: 10, height: 10)
        pairs = BrowserScripting.pair([browserWindow("A", off, active: ""), browserWindow("B", off, active: "")],
                                      with: [(a, nil), (b, nil)])
        equal(pairs[0]?.id, "A", "in order")
        equal(pairs[1]?.id, "B", "in order")

        // Different counts and nothing lines up: no guesses.
        pairs = BrowserScripting.pair([browserWindow("A", off, active: "")], with: [(a, nil), (b, nil)])
        check(pairs.isEmpty, "shouldn't pair \(pairs)")
    }

    // MARK: Favicons

    private static func favicons() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SpacebarTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Favicons")

        var db: OpaquePointer?
        guard sqlite3_open(file.path, &db) == SQLITE_OK else { return check(false, "couldn't make a database") }
        let sql = """
            CREATE TABLE icon_mapping (id INTEGER PRIMARY KEY, page_url TEXT, icon_id INTEGER);
            CREATE TABLE favicon_bitmaps (id INTEGER PRIMARY KEY, icon_id INTEGER, width INTEGER, image_data BLOB);
            INSERT INTO icon_mapping (page_url, icon_id) VALUES ('https://example.com/page', 1), ('https://other.org/', 2);
            INSERT INTO favicon_bitmaps (icon_id, width, image_data) VALUES (1, 16, X'10'), (1, 32, X'20'), (1, 64, X'40'), (2, 16, X'16');
            """
        check(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "couldn't fill the database")
        sqlite3_close(db)

        guard let icons = IconDatabase(file) else { return check(false, "couldn't open it") }
        defer { icons.close() }
        equal(icons.icon(for: "https://example.com/page"), Data([0x20]), "the 32-pixel one")
        equal(icons.icon(for: "https://example.com/elsewhere"), Data([0x20]), "same site")
        equal(icons.icon(for: "https://other.org/x"), Data([0x16]), "the only size there is")
        equal(icons.icon(for: "https://example.community/"), nil, "a different site that starts the same")
        equal(icons.icon(for: "https://nothing.net/"), nil, "unknown site")
    }

    // MARK: Icons

    private static func lucideIcons() {
        for icon in Lucide.allCases {
            let box = icon.outline.boundingBoxOfPath
            check(!icon.outline.isEmpty, "\(icon) is empty")
            check(box.minX >= -0.5 && box.minY >= -0.5 && box.maxX <= 24.5 && box.maxY <= 24.5, "\(icon) spills out: \(box)")
        }
    }

    // MARK: Time

    private static func timeCalculator() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let tenAM = Date(timeIntervalSince1970: 10 * 3600)   // 1 Jan 1970, 10:00 UTC
        func value(_ input: String) -> TimeCalculator.Value? {
            TimeCalculator.evaluate(input, now: tenAM, calendar: calendar)?.value
        }
        let hour: TimeInterval = 3600
        equal(value("9:00 am to 5:30 pm"), .duration(8.5 * hour))
        equal(TimeCalculator.evaluate("9:00 am to 5:30 pm")?.main, "8:30")
        equal(value("9:30 to 5:15"), .duration(7.75 * hour), "afternoon")
        equal(value("9 to 5"), .duration(8 * hour), "hours alone")
        equal(value("22:00 to 6:00"), .duration(8 * hour), "overnight")
        equal(value("9 pm to 5 am"), .duration(8 * hour), "overnight with am/pm")
        equal(value("1:45 + 2:30 - 0:20"), .duration(3 * hour + 55 * 60))
        equal(value("1:45 + 2:30 − 0:20"), .duration(3 * hour + 55 * 60), "with a real minus sign")
        equal(value("9am + 7.5h"), .timeOfDay(16.5 * hour))
        equal(value("1:15 × 4"), .duration(5 * hour))
        equal(value("1:15 x 4"), .duration(5 * hour))
        equal(value("8h / 2"), .duration(4 * hour))
        equal(value("90 min"), .duration(90 * 60))
        equal(value("1h 30m + 45"), .duration(2 * hour + 15 * 60), "a bare number is minutes")
        equal(value("now + 30 min"), .timeOfDay(10.5 * hour))
        equal(value("5pm - 9:30am"), .duration(7.5 * hour))
        equal(value("now - 9 am"), .duration(1 * hour))
        equal(value("hello"), nil)
        equal(value(""), nil)
        equal(value("9am + "), nil)
    }

    private static func timerLengths() {
        equal(TimeCalculator.parseTimerLength("10"), 600)
        equal(TimeCalculator.parseTimerLength("7:30"), 450)
        equal(TimeCalculator.parseTimerLength("1:00:00"), 3600)
        equal(TimeCalculator.parseTimerLength("1h 15m"), 4500)
        equal(TimeCalculator.parseTimerLength("90s"), 90)
        equal(TimeCalculator.parseTimerLength("0"), nil)
        equal(TimeCalculator.parseTimerLength("soon"), nil)
    }

    private static func countdownRuns() {
        var run = CountdownModel.Run(length: 60)
        check(!run.isRunning && !run.isStarted, "a new run hasn't started")
        equal(run.left(), 60)
        run.start()
        check(run.isRunning, "running after start")
        check(abs(run.left() - 60) < 1, "about a minute left: \(run.left())")
        run.pause()
        check(!run.isRunning && abs(run.remaining - 60) < 1, "paused with about a minute: \(run.remaining)")
        equal(CountdownModel.format(59.2), "01:00", "rounds up, so it never shows 00:00 early")
        equal(CountdownModel.format(3725), "1:02:05")
    }

    // MARK: Snake

    /// The same "random" numbers every run (SplitMix64), so the tests repeat.
    private struct SeededRandom: RandomNumberGenerator {
        var state: UInt64 = 42

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static func snake() {
        typealias P = SnakeGame.Point
        var random = SeededRandom()

        var game = SnakeGame(columns: 20, rows: 14, food: P(x: 0, y: 0))
        equal(game.snake.count, 3, "starts three long")
        let start = game.snake[0]
        equal(game.step(using: &random), .moved)
        equal(game.snake[0], P(x: start.x + 1, y: start.y), "goes right")
        game.turn(.left)   // straight back: ignored
        _ = game.step(using: &random)
        equal(game.snake[0], P(x: start.x + 2, y: start.y), "can't reverse")

        game = SnakeGame(columns: 20, rows: 14, food: P(x: 8, y: 7))
        equal(game.step(using: &random), .ate)
        equal(game.snake.count, 4, "grows")
        equal(game.score, 1)
        check(!game.snake.contains(game.food), "new food isn't on the snake")

        game = SnakeGame(columns: 5, rows: 5, snake: [P(x: 4, y: 2), P(x: 3, y: 2), P(x: 2, y: 2)], direction: .right, food: P(x: 0, y: 0))
        equal(game.step(using: &random), .died, "hits the wall")
        check(game.isOver, "game over")

        // Turning right runs into its own body.
        game = SnakeGame(columns: 10, rows: 10,
                         snake: [P(x: 5, y: 5), P(x: 5, y: 6), P(x: 6, y: 6), P(x: 6, y: 5), P(x: 6, y: 4)],
                         direction: .up, food: P(x: 0, y: 0))
        game.turn(.right)
        equal(game.step(using: &random), .died, "hits itself")

        // Following its own tail is fine: the tail moves out of the way.
        game = SnakeGame(columns: 10, rows: 10,
                         snake: [P(x: 5, y: 5), P(x: 5, y: 6), P(x: 6, y: 6), P(x: 6, y: 5)],
                         direction: .up, food: P(x: 0, y: 0))
        game.turn(.right)
        equal(game.step(using: &random), .moved, "chasing its tail")
    }

    // MARK: Clipboard

    private static func clipboard() {
        check(ClipboardModel.shouldRecord(types: ["public.utf8-plain-text"]), "plain text is kept")
        check(!ClipboardModel.shouldRecord(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]), "passwords are skipped")
        check(!ClipboardModel.shouldRecord(types: ["org.nspasteboard.TransientType", "public.utf8-plain-text"]), "transient is skipped")
        check(!ClipboardModel.shouldRecord(types: []), "nothing to keep")
        let a = ClipboardEntry(kind: .text, text: "hello")
        let b = ClipboardEntry(kind: .text, text: "hello", appName: "Notes")
        let c = ClipboardEntry(kind: .text, text: "hello there")
        check(a.sameContent(as: b), "same text matches")
        check(!a.sameContent(as: c), "different text doesn't")
        equal(ClipboardEntry(kind: .text, text: "one\ntwo").title, "one ⏎ two")
        equal(ClipboardEntry(kind: .files, paths: ["/a/b.txt"]).title, "b.txt")
        check(ClipboardEntry(kind: .text, text: "#1E6FD9").color != nil, "hex colour")
        check(ClipboardEntry(kind: .text, text: "fa0").color != nil, "short hex colour")
        check(ClipboardEntry(kind: .text, text: "#1E6FD").color == nil, "five digits isn't a colour")
        check(ClipboardEntry(kind: .text, text: "decade").color == nil, "a word made of hex letters isn't a colour")
        check(ClipboardEntry(kind: .text, text: "#decade").color != nil, "unless it has a #")
        check(ClipboardEntry(kind: .text, text: "hello!").color == nil, "words aren't colours")
    }

    // MARK: Home and Trash

    private static func homeMenu() {
        // Whatever Finder's sidebar holds here, it's only files and folders that exist.
        for favourite in FinderFavourite.all() {
            check(favourite.url.isFileURL && FileManager.default.fileExists(atPath: favourite.url.path),
                  "\(favourite.name) isn't a file that's there: \(favourite.url)")
        }

        let home = HomeFolder.shared
        let favourites = [
            FinderFavourite(name: "Applications", url: URL(fileURLWithPath: "/Applications")),
            FinderFavourite(name: "Temporary", url: FileManager.default.temporaryDirectory),
        ]
        let menu = home.menu(favourites: favourites)
        let titles = menu.items.map { $0.isSeparatorItem ? "—" : $0.title }
        equal(titles, ["Finder Favourites", "Applications", "Temporary", "—", "Choose Home Folder…", "Use Downloads"])
        check(menu.items.first?.isSectionHeader == true, "the favourites have a heading")
        check(menu.items[1].image != nil, "favourites have their icons")

        let plain = home.menu(favourites: []).items.map { $0.isSeparatorItem ? "—" : $0.title }
        equal(plain, ["Open \(home.name)", "—", "Choose Home Folder…", "Use Downloads"], "with no favourites")
    }

    private static func trashCount() {
        equal(Trash.count(linkCount: 2, hasDSStore: false), 0, "an empty folder")
        equal(Trash.count(linkCount: 3, hasDSStore: true), 0, "only Finder's .DS_Store")
        equal(Trash.count(linkCount: 3, hasDSStore: false), 1, "one item")
        equal(Trash.count(linkCount: 6, hasDSStore: true), 3, "three items and .DS_Store")
        equal(Trash.tooltip(count: 0), "Open Trash (empty)")
        equal(Trash.tooltip(count: 1), "Open Trash (1 item)")
        equal(Trash.tooltip(count: nil), "Open Trash")

        // The same counting on a real APFS folder, as the Trash uses it.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SpacebarTrashTest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["a", "b", ".DS_Store"] {
            FileManager.default.createFile(atPath: folder.appendingPathComponent(name).path, contents: Data())
        }
        try? FileManager.default.createDirectory(at: folder.appendingPathComponent("c"), withIntermediateDirectories: false)
        var info = stat()
        guard stat(folder.path, &info) == 0 else { return check(false, "couldn't read the test folder") }
        equal(Trash.count(linkCount: Int(info.st_nlink), hasDSStore: true), 3, "two files and a folder on disk")
    }

    // MARK: Widgets

    private static func widgetDefaults() {
        let fresh = TrayWidgets.hidden(saved: nil)
        let shown = TrayWidget.allCases.filter { !fresh.contains($0.rawValue) }
        equal(shown, [.todo, .volume], "on to start with")
        equal(TrayWidgets.hidden(saved: []), [], "everything on, as chosen")
        equal(TrayWidgets.hidden(saved: ["todo", "snake"]), ["todo", "snake"], "a choice is kept")
    }

    private static func widgetOrder() {
        typealias W = TrayWidgets
        equal(W.order(saved: nil), TrayWidget.allCases, "the standard order to start with")
        let saved = W.order(saved: ["volume", "todo", "volume", "nonsense"])
        equal(Array(saved.prefix(3)), [.weather, .volume, .todo],
              "dragged order kept; repeats and unknown names dropped; weather (first in the standard order) goes first")
        equal(saved.count, TrayWidget.allCases.count, "every widget is somewhere")
        equal(saved.firstIndex(of: .timer), saved.firstIndex(of: .todo).map { $0 + 1 }, "a new widget follows the one it follows as standard")

        let order: [TrayWidget] = [.todo, .timer, .snake, .volume]
        let shown: Set<TrayWidget> = [.todo, .snake, .volume]
        equal(W.reordered(order, moving: .volume, before: .todo, shown: shown), [.volume, .todo, .timer, .snake])
        equal(W.reordered(order, moving: .todo, before: nil, shown: shown), [.timer, .snake, .volume, .todo], "to the end")
        equal(W.reordered(order, moving: .todo, before: .snake, shown: shown), [.timer, .todo, .snake, .volume],
              "the hidden timer keeps its place")
        equal(W.reordered(order, moving: .todo, before: .todo, shown: shown), order, "onto itself")

        let others: [(widget: TrayWidget, midX: CGFloat)] = [(.volume, 300), (.todo, 100), (.snake, 200)]
        equal(W.dropTarget(pointerX: 50, others: others), .todo, "left of everything")
        equal(W.dropTarget(pointerX: 150, others: others), .snake, "between")
        equal(W.dropTarget(pointerX: 350, others: others), nil, "right of everything")
    }

    private static func appKinds() {
        check(AppKind.isMenuBarOrBackground(["LSUIElement": true]), "LSUIElement true (Tailscale)")
        check(AppKind.isMenuBarOrBackground(["LSUIElement": "1"]), "LSUIElement as the string 1")
        check(AppKind.isMenuBarOrBackground(["LSBackgroundOnly": NSNumber(value: 1)]), "background only")
        check(!AppKind.isMenuBarOrBackground(["LSUIElement": false]), "LSUIElement false")
        check(!AppKind.isMenuBarOrBackground(["CFBundleName": "Safari"]), "an ordinary app")
        check(!AppKind.isMenuBarOrBackground(nil), "no Info.plist")
        check(AppKind.isBackgroundOnly(["LSBackgroundOnly": "YES"]), "LSBackgroundOnly as YES")
        check(!AppKind.isBackgroundOnly(["LSUIElement": true]), "menu bar apps aren't background only")
    }

    // MARK: Settings files

    private static func settingsFiles() throws {
        func plist(_ value: Any) throws -> Data {
            try PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0)
        }
        let file = try plist([
            "SpacebarSettings": 1,
            "settings": ["pinnedApps": Data([1, 2]), "showLabels": false, "todoItems": "private", "somethingElse": 3],
        ] as [String: Any])
        let settings = try SharedSettings.read(file)
        equal(Set(settings.keys), ["pinnedApps", "showLabels"], "keeps only shared settings")
        equal(settings["showLabels"] as? Bool, false)

        check((try? SharedSettings.read(try plist(["showLabels": true]))) == nil, "a plist that isn't Spacebar's is refused")
        check((try? SharedSettings.read(Data("not a plist".utf8))) == nil, "rubbish is refused")
        check(!SharedSettings.keys.contains("todoItems") && !SharedSettings.keys.contains("stopwatches")
              && !SharedSettings.keys.contains("savedDockSettings"), "personal data and the saved Dock stay behind")
        // What this Mac would export reads back.
        check((try? SharedSettings.read(SharedSettings.data())) != nil, "an export reads back")
    }

    // MARK: System monitor

    private static func systemMonitor() {
        typealias M = SystemMonitorModel
        equal(M.busyShare(from: .init(busy: 100, total: 1000), to: .init(busy: 350, total: 2000)), 0.25, "a quarter busy")
        equal(M.busyShare(from: .init(busy: 100, total: 1000), to: .init(busy: 100, total: 1000)), 0, "no time passed")
        equal(M.memoryUsed(internalPages: 100, purgeable: 10, wired: 20, compressed: 5, pageSize: 16384), 115 * 16384)
        equal(M.memoryUsed(internalPages: 5, purgeable: 10, wired: 0, compressed: 0, pageSize: 4096), 0, "purgeable never goes below zero")

        let before = ["en0": M.NetworkCounters(received: UInt32.max - 99, sent: 1000)]
        let after = ["en0": M.NetworkCounters(received: 900, sent: 1500), "en1": M.NetworkCounters(received: 7, sent: 7)]
        let moved = M.bytesMoved(from: before, to: after)
        equal(moved.received, 1000, "across the 4 GB wrap")
        equal(moved.sent, 500)

        let ps = """
              1   0.0  12345 launchd
            412  35.5 204800 Google Chrome Helper (Renderer)
             77 120.2  10240 WindowServer
            900   0.1    100 ps
            bad line
            """
        let parsed = M.parseProcesses(ps)
        equal(parsed.count, 4, "four good lines")
        equal(parsed.first { $0.pid == 412 }?.name, "Google Chrome Helper (Renderer)", "names keep their spaces")
        equal(parsed.first { $0.pid == 412 }?.memory, 204800 * 1024)
        equal(M.topProcesses(parsed, count: 2).map(\.pid), [77, 412], "busiest first, without ps")

        equal(M.percent(0.256), "26%")
        equal(M.gigabytes(15 * 1_073_741_824 + 300_000_000), "15 GB")
        equal(M.gigabytes(1_610_612_736), "1.5 GB")
        equal(M.rate(512), "512 B/s")
        equal(M.diskSize(166_380_000_000), "166 GB")
        equal(M.diskSize(1_200_000_000_000), "1.2 TB")
    }

    private static func systemRing() {
        typealias M = SystemMonitorModel
        equal(M.busyLevel(0.1), .good)
        equal(M.busyLevel(0.6), .warning, "60% busy")
        equal(M.busyLevel(0.85), .serious)
        equal(M.busyLevel(0.95), .critical)
        equal(M.memoryLevel(used: 10, total: 100, pressure: .normal), .good)
        equal(M.memoryLevel(used: 90, total: 100, pressure: .normal), .warning, "nearly full, no pressure")
        equal(M.memoryLevel(used: 50, total: 100, pressure: .warning), .serious, "pressure counts more than the figure")
        equal(M.memoryLevel(used: 50, total: 100, pressure: .critical), .critical)
        equal(M.diskLevel(free: 50, total: 100), .good)
        equal(M.diskLevel(free: 15, total: 100), .warning)
        equal(M.diskLevel(free: 7, total: 100), .serious)
        equal(M.diskLevel(free: 2, total: 100), .critical)
        equal(M.diskLevel(free: 0, total: 0), .good, "no disk figures")
        equal(M.Stat.allCases.map(\.name), ["CPU", "Memory", "Disk", "GPU"], "clockwise from the top right")
        check(M.Level.good < M.Level.critical, "levels go up to critical")
    }

    // MARK: Weather

    private static let melbourne = WeatherModel.Place(
        name: "Melbourne", region: "Victoria, Australia", latitude: -37.814, longitude: 144.96332,
        timeZone: "Australia/Melbourne")

    private static func weatherForecast() {
        let json = """
            {"latitude":-37.8,"longitude":144.9,"utc_offset_seconds":39600,"timezone":"Australia/Melbourne",
             "current":{"time":"2026-12-11T14:45","temperature_2m":22.6,"apparent_temperature":21.2,
                        "relative_humidity_2m":55,"weather_code":2,"wind_speed_10m":14.4,"is_day":1},
             "hourly":{"time":["2026-12-11T14:00","2026-12-11T15:00","2026-12-11T16:00"],
                       "temperature_2m":[22.1,23.0,null],"weather_code":[2,61,3],
                       "precipitation_probability":[5,40,null],"is_day":[1,1,1]},
             "daily":{"time":["2026-12-11","2026-12-12"],"weather_code":[2,63],
                      "temperature_2m_max":[24.5,19.0],"temperature_2m_min":[13.2,11.8],
                      "precipitation_probability_max":[40,85],
                      "sunrise":["2026-12-11T05:52","2026-12-12T05:52"],"sunset":["2026-12-11T20:31","2026-12-12T20:32"]}}
            """
        let units = WeatherModel.Units(fahrenheit: false, mph: false)
        let fetched = Date(timeIntervalSince1970: 1_000)
        guard let forecast = WeatherModel.parseForecast(Data(json.utf8), place: melbourne, units: units, fetched: fetched) else {
            return check(false, "didn't parse")
        }
        let utc = ISO8601DateFormatter()
        equal(forecast.now.temperature, 22.6)
        equal(forecast.now.feelsLike, 21.2)
        equal(forecast.now.humidity, 55)
        equal(forecast.now.code, 2)
        check(forecast.now.isDay, "day")
        equal(forecast.timeZone, "Australia/Melbourne")
        equal(forecast.hours.count, 2, "an hour without a temperature is left out")
        equal(forecast.hours.first?.time, utc.date(from: "2026-12-11T03:00:00Z"), "times are the place's own (UTC+11)")
        equal(forecast.hours.last?.rainChance, 40)
        equal(forecast.days.count, 2)
        equal(forecast.days.first?.date, utc.date(from: "2026-12-10T13:00:00Z"), "days start at the place's midnight")
        equal(forecast.days.last?.high, 19.0)
        equal(forecast.days.last?.rainChance, 85)
        equal(forecast.days.first?.sunset, utc.date(from: "2026-12-11T09:31:00Z"))
        equal(forecast.fetched, fetched)
        check(WeatherModel.parseForecast(Data("{}".utf8), place: melbourne, units: units, fetched: fetched) == nil, "rubbish fails")

        let url = WeatherModel.forecastURL(for: melbourne, units: WeatherModel.Units(fahrenheit: true, mph: true)).absoluteString
        check(url.hasPrefix("https://api.open-meteo.com/v1/forecast?latitude=-37.8140&longitude=144.9633&"), url)
        check(url.contains("temperature_unit=fahrenheit") && url.contains("wind_speed_unit=mph"), "units: \(url)")
    }

    private static func weatherWords() {
        typealias W = WeatherModel
        let json = """
            {"results":[
              {"name":"Melbourne","latitude":28.08,"longitude":-80.6,"timezone":"America/New_York","admin1":"Florida","country":"United States"},
              {"name":"Melbourne","latitude":-37.814,"longitude":144.96332,"timezone":"Australia/Melbourne","admin1":"Victoria","country":"Australia"},
              {"name":"Singapore","latitude":1.29,"longitude":103.85,"timezone":"Asia/Singapore","admin1":"Singapore","country":"Singapore"},
              {"name":"Nowhere"}]}
            """
        let places = W.parsePlaces(Data(json.utf8))
        equal(places.count, 3, "a result without a position is left out")
        equal(places[1].region, "Victoria, Australia")
        equal(places[2].region, "Singapore", "a state named as the city isn't repeated")
        equal(W.parsePlaces(Data("{}".utf8)).count, 0, "nothing found")
        equal(W.bestGuess(places, timeZone: "Australia/Melbourne")?.latitude, -37.814, "the one in this time zone")
        equal(W.bestGuess(places, timeZone: "Europe/Paris"), nil, "no guess beats a wrong one")

        equal(W.cityName(timeZone: "Australia/Melbourne"), "Melbourne")
        equal(W.cityName(timeZone: "America/Argentina/Buenos_Aires"), "Buenos Aires")
        equal(W.cityName(timeZone: "Etc/UTC"), nil)
        equal(W.cityName(timeZone: "GMT"), nil)

        equal(W.icon(code: 0, isDay: true), .sun)
        equal(W.icon(code: 0, isDay: false), .moon)
        equal(W.icon(code: 2, isDay: true), .cloudSun)
        equal(W.icon(code: 3, isDay: true), .cloud)
        equal(W.icon(code: 45, isDay: true), .cloudFog)
        equal(W.icon(code: 53, isDay: true), .cloudDrizzle)
        equal(W.icon(code: 81, isDay: true), .cloudRain)
        equal(W.icon(code: 75, isDay: true), .cloudSnow)
        equal(W.icon(code: 96, isDay: true), .cloudLightning)
        equal(W.describe(code: 2), "Partly cloudy")
        equal(W.describe(code: 65), "Heavy rain")
        equal(W.describe(code: 7), "Unknown")

        equal(W.degrees(22.5), "23°")
        equal(W.degrees(-3.6), "-4°")
        equal(W.degrees(-0.4), "0°", "never minus nought")
    }

    private static func placeSpelling() {
        typealias W = WeatherModel
        equal(W.folded(" Kōchi "), "kochi")
        equal(W.folded("New_York"), "new york")
        equal(W.spellingPrefixes("thirssur"), ["thi", "tih", "thr"])
        equal(W.spellingPrefixes("lodnon"), ["lod", "ldo", "lon"])
        equal(W.spellingPrefixes("ab"), [], "too short to look under")
        equal(W.editDistance("thirssur", "thrissur"), 1, "two letters swapped")
        equal(W.editDistance("melborne", "melbourne"), 1, "a letter left out")
        equal(W.editDistance("london", "london"), 0)
        equal(W.editDistance("abc", ""), 3)
        func place(_ name: String, _ latitude: Double) -> W.Place {
            W.Place(name: name, region: "", latitude: latitude, longitude: 0, timeZone: "Asia/Kolkata")
        }
        let near = [place("Thiruvalla", 1), place("Thirsk", 2), place("Thrissur", 3), place("Thrissur", 3), place("Thrisur", 4)]
        equal(W.closeSpellings(near, to: "thirssur").map(\.latitude), [3, 4], "closest first, each once")
        equal(W.closeSpellings(near, to: "thrisu").map(\.latitude), [4], "one slip in a short name")
    }

    private static func worldClock() {
        typealias M = WorldClockModel
        typealias City = M.City
        let codes = M.countryCodes(in: "# a comment\nIN\t+2232+08822\tAsia/Kolkata\nAU\t-4253+14719\tAustralia/Hobart\tTasmania\nUS\t+404251-0740023\tAmerica/New_York\tEastern (most areas)\n")
        equal(codes, ["Asia/Kolkata": "IN", "Australia/Hobart": "AU", "America/New_York": "US"])
        let zones = M.makeZoneCities(countries: codes, locale: Locale(identifier: "en_AU"))
        let kolkata = City(name: "Kolkata", region: "India", zone: "Asia/Kolkata")
        check(zones.contains { $0.city == kolkata }, "Kolkata, in India")
        check(!zones.contains { $0.city.zone.hasPrefix("Etc/") }, "no Etc zones")

        func names(_ cities: [City]) -> [String] { cities.map(\.name) }
        check(names(M.zoneMatches("kol", in: zones).strong).contains("Kolkata"), "the start of a city")
        let india = M.makeZoneCities(countries: codes.merging(["America/Indiana/Indianapolis": "US"]) { $1 },
                                     locale: Locale(identifier: "en_AU"))
        equal(names(M.zoneMatches("india", in: india).strong), ["Kolkata", "Indianapolis"], "a whole country first")
        equal(M.zoneMatches("hob", in: zones).strong.first?.region, "Australia")
        let everywhere = M.makeZoneCities(countries: [:], locale: Locale(identifier: "en_AU"))
        check(everywhere.count > 300 && everywhere.contains { $0.city.name == "New York" }, "without the table, Foundation's list")
        check(M.zoneMatches("ind", in: zones).weak.contains(kolkata), "the start of a country, below the towns")
        if TimeZone.abbreviationDictionary["IST"] == "Asia/Kolkata" {
            check(M.zoneMatches("IST", in: zones).strong.contains(kolkata), "an abbreviation")
        }
        check(names(M.zoneMatches("york", in: zones).weak).contains("New York"), "a later word")
        check(names(M.zoneMatches("new y", in: zones).strong).contains("New York"), "words and spaces")
        equal(names(M.zoneMatches("utc", in: zones).strong).first, "UTC")
        let thrissur = M.zoneMatches("Thrissur", in: zones)
        check(thrissur.strong.isEmpty && thrissur.weak.isEmpty, "no time zone is named after Thrissur")
        check(M.zoneMatches("  ", in: zones).strong.isEmpty, "nothing typed")

        let town = City(name: "Kolkata", region: "West Bengal, India", zone: "Asia/Kolkata")
        let thrissurTown = City(name: "Thrissur", region: "Kerala, India", zone: "Asia/Kolkata")
        let london = City(name: "London", region: "United Kingdom", zone: "Europe/London")
        equal(M.merge(strong: [kolkata], towns: [town, thrissurTown], weak: [london], leaving: [], limit: 6),
              [town, thrissurTown, london], "the same place once, with the fuller region")
        equal(M.merge(strong: [], towns: [thrissurTown, london], weak: [], leaving: [thrissurTown], limit: 6),
              [london], "not one already on the clock")
        equal(M.merge(strong: [kolkata, london], towns: [thrissurTown], weak: [], leaving: [], limit: 2).count, 2)

        let saved: [Any] = [
            ["name": "Thrissur", "region": "Kerala, India", "zone": "Asia/Kolkata"],
            ["name": "Nowhere", "zone": "Not/A_Zone"],
            "America/New_York",
        ]
        let cities = M.cities(from: saved)
        equal(cities.map(\.name), ["Thrissur", "New York"], "1.4's places and 1.3's time zones")
        equal(cities.first?.fullName, "Thrissur, Kerala, India")
        equal(M.cities(from: nil).map(\.zone), ["Europe/London", "America/New_York"], "to start with")
        equal(M.cities(from: [Any]()).count, 0, "all removed stays empty")
        equal(City(place: WeatherModel.Place(name: "Somewhere", region: "", latitude: 0, longitude: 0, timeZone: "")), nil,
              "a place without a time zone")

        let date = Date(timeIntervalSince1970: 1_797_278_400)   // 14 Dec 2026, 20:00 UTC
        let hobart = TimeZone(identifier: "Australia/Hobart")!
        let utc = TimeZone(identifier: "GMT")!
        equal(M.offset(date, to: kolkata.timeZone, from: hobart), "−5.5 h")
        equal(M.offset(date, to: kolkata.timeZone, from: utc), "+5.5 h")
        equal(M.offset(date, to: hobart, from: hobart), "same time")
        equal(M.dayWord(date, in: kolkata.timeZone, from: hobart), "", "15 December in both")
        equal(M.dayWord(date, in: utc, from: hobart), "Yesterday")
        equal(M.dayWord(date, in: hobart, from: utc), "Tomorrow")
    }

    // MARK: Screen time

    private static func screenTimeSplit() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let start = Date(timeIntervalSince1970: 86_400 - 600)   // 1 Jan 1970, 23:50
        let end = Date(timeIntervalSince1970: 86_400 + 1200)    // 2 Jan, 00:20
        let parts = ScreenTimeModel.split(from: start, to: end, calendar: calendar)
        equal(parts.map(\.day), ["1970-01-01", "1970-01-02"])
        equal(parts.map(\.seconds), [600, 1200])
        check(ScreenTimeModel.split(from: end, to: start, calendar: calendar).isEmpty, "backwards is nothing")
        equal(ScreenTimeModel.split(from: start, to: start.addingTimeInterval(60), calendar: calendar).count, 1)
    }

    private static func screenTimePeriods() {
        typealias S = ScreenTimeModel
        equal(S.compact(0), "0m")
        equal(S.compact(45 * 60 + 59), "45m")
        equal(S.compact(65 * 60), "1h 5m")
        equal(S.compact(2 * 3600), "2h")
        equal(S.compact(12 * 3600 + 300), "12h", "long sessions drop the minutes to fit")
        equal(S.total(99 * 3600 + 120), "99 h 2 min")
        check(S.total(1311 * 3600 + 1740).hasPrefix("1") && S.total(1311 * 3600 + 1740).hasSuffix("311 h"), "a year's hours, grouped")

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let start = now.addingTimeInterval(-3600).timeIntervalSince1970
        equal(S.resumedSession(nil, now: now), now, "a new session")
        equal(S.resumedSession([start, now.addingTimeInterval(-120).timeIntervalSince1970], now: now).timeIntervalSince1970, start,
              "Spacebar restarted while you were here")
        equal(S.resumedSession([start, now.addingTimeInterval(-6 * 60).timeIntervalSince1970], now: now), now,
              "away for more than five minutes since")
        equal(S.resumedSession([start, now.addingTimeInterval(60).timeIntervalSince1970], now: now), now, "the clock went back")

        let days: [String: [String: Double]] = ["2026-11-30": ["a": 60], "2026-12-01": ["a": 30, "b": 90], "2026-12-02": ["b": 10]]
        let parts = S.partition(days, at: "2026-12-01")
        equal(parts.recent.keys.sorted(), ["2026-12-01", "2026-12-02"])
        equal(parts.older.keys.sorted(), ["2026-11-30"])
        equal(S.sum(days, on: ["2026-11-30", "2026-12-01", "2026-12-25"]), ["a": 90, "b": 90])

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2   // Monday, as in Australia
        func date(_ text: String) -> Date {
            let parts = text.split(separator: "-").compactMap { Int($0) }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 15))!
        }
        func keys(_ dates: [Date]) -> [String] { dates.map { S.dayKey($0, calendar: calendar) } }
        equal(S.dayKeys(from: date("2026-01-30"), through: date("2026-02-02"), calendar: calendar),
              ["2026-01-30", "2026-01-31", "2026-02-01", "2026-02-02"])
        let wednesday = date("2026-12-16")
        equal(keys(S.weekStarts(count: 3, through: wednesday, calendar: calendar)), ["2026-11-30", "2026-12-07", "2026-12-14"],
              "weeks start on Monday")
        let months = S.monthStarts(ofYearOf: wednesday, calendar: calendar)
        equal(months.count, 12)
        equal(keys([months[0], months[11]]), ["2026-01-01", "2026-12-01"])
        equal(S.days(of: .weekOfYear, from: date("2026-12-14"), upTo: wednesday, calendar: calendar).count, 3, "this week so far")
        equal(S.days(of: .weekOfYear, from: date("2026-12-07"), upTo: wednesday, calendar: calendar).count, 7)
        equal(S.days(of: .month, from: date("2026-12-01"), upTo: wednesday, calendar: calendar).count, 16)
        equal(S.days(of: .year, from: wednesday, upTo: wednesday, calendar: calendar).count, 350, "1 January to 16 December")
        equal(S.days(of: .month, from: date("2027-01-01"), upTo: wednesday, calendar: calendar), [], "a month to come")

        let week = S.dayKeys(from: date("2026-12-07"), through: date("2026-12-13"), calendar: calendar)
        equal(S.dailyAverage(7 * 3600, over: week, firstDay: nil), 3600)
        equal(S.dailyAverage(5 * 3600, over: week, firstDay: "2026-12-09"), 1 * 3600, "not the days before counting began")
        equal(S.dailyAverage(0, over: [], firstDay: nil), 0)
    }

    private static func copyNote() {
        typealias N = CopyNote
        equal(N.describe("  hello\n\n  world\t again ")?.title, "hello world again", "on one line")
        equal(N.describe("hello")?.detail, nil, "short text needs no length")
        check(N.describe("   \n ") == nil, "nothing but spaces")
        let long = String(repeating: "word ", count: 100)
        let cut = N.describe(long, limit: 20)
        equal(cut?.title, "word word word word…")
        equal(cut?.detail, "499 characters")
        let huge = String(repeating: "x", count: 10_000)
        equal(N.describe(huge, limit: 20)?.title.count, 21, "a huge copy is cut without reading it all")
        equal(N.describe("https://example.com/a?b=c")?.isLink, true)
        equal(N.describe("see https://example.com")?.isLink, false, "a link inside text is text")
        equal(N.describe("example.com")?.isLink, false, "no scheme, not a link")
        equal(N.fileTitle(["Report.pdf"]), "Report.pdf")
        equal(N.fileTitle(["a.png", "b.png"]), "a.png, b.png")
        equal(N.fileTitle(["a.png", "b.png", "c.png", "d.png", "e.png"]), "a.png, b.png and 3 more")
    }

    // MARK: Code scanner

    private static func scannerMeanings() {
        typealias M = CodeMeaning
        equal(M("https://example.com/a?b=1"), .link(URL(string: "https://example.com/a?b=1")!))
        equal(M("HTTPS://EXAMPLE.COM/AB12"), .link(URL(string: "https://example.com/AB12")!),
              "capitals, as printed codes use: scheme and host made small, the path kept")
        equal(M("www.example.com/menu"), .link(URL(string: "https://www.example.com/menu")!))
        equal(M("www.example.com is great").title, "Text", "words after it: text")
        equal(M("javascript:alert(1)").openURL, nil, "only web links open")
        equal(M("file:///etc/passwd").openURL, nil)

        equal(M("WIFI:T:WPA;S:Home Net;P:pa\\;ss\\:word;;"),
              .wifi(network: "Home Net", password: "pa;ss:word", security: "WPA", hidden: false), "escaped ; and :")
        equal(M("WIFI:S:\"Cafe\";T:nopass;H:true;;"),
              .wifi(network: "Cafe", password: nil, security: nil, hidden: true), "quoted, open and hidden")
        equal(M("WIFI:S:Cafe;T:nopass;;").detail, "No password")
        equal(M("WIFI:T:WPA;S:Home;P:secret;;").detail, "WPA, with a password")
        equal(M("WIFI:T:WPA;S:Home;P:secret;;").password, "secret")
        equal(M("WIFI:T:WPA;S:Home;P:secret;;").copyText(payload: ""), "Home", "Copy gives the network's name")
        equal(M("WIFI:P:secret;;").title, "Text", "no network name: just text")

        equal(M("mailto:ada@example.com?subject=Hello%20there"),
              .email(address: "ada@example.com", subject: "Hello there", body: nil))
        equal(M("MATMSG:TO:ada@example.com;SUB:Hi;BODY:See you;;"),
              .email(address: "ada@example.com", subject: "Hi", body: "See you"))
        equal(M("MATMSG:TO:ada@example.com;SUB:Hi;;").openURL?.absoluteString, "mailto:ada@example.com?subject=Hi")
        equal(M("tel:+61 3 6200 0000"), .phone("+61 3 6200 0000"))
        equal(M("tel:+61 3 6200 0000").openURL?.absoluteString, "tel:+61362000000", "dialled without spaces")
        equal(M("SMSTO:+61400000000:Running late"), .message(number: "+61400000000", body: "Running late"))
        equal(M("sms:+61400000000?body=On%20my%20way"), .message(number: "+61400000000", body: "On my way"))
        equal(M("geo:-42.8821,147.3272;u=35"), .place(latitude: -42.8821, longitude: 147.3272))
        equal(M("geo:200,1").title, "Text", "not on Earth")

        equal(M("BEGIN:VCARD\nVERSION:3.0\nN:Lovelace;Ada;;;\nFN:Ada Lovelace\nEND:VCARD"), .contact(name: "Ada Lovelace"))
        equal(M("BEGIN:VCARD\r\nN:Lovelace;Ada;;;\r\nEND:VCARD"), .contact(name: "Ada Lovelace"), "from N, given name first")
        equal(M("MECARD:N:Lovelace,Ada;TEL:123;;"), .contact(name: "Ada Lovelace"))
        equal(M("BEGIN:VEVENT\nSUMMARY:Team lunch\nDTSTART:20261215T120000\nEND:VEVENT"), .event(title: "Team lunch"))
        equal(M("otpauth://totp/Example:ada@example.com?secret=JBSWY3DP&issuer=Example"),
              .twoFactor(account: "Example:ada@example.com"))
        check(M("otpauth://totp/x?secret=A").openURL == nil, "a two-factor secret never opens")
        check(M("otpauth://totp/x?secret=A").holdsSecret && M("otpauth://totp/x?secret=A").copyIsSecret, "and copies as a password")
        check(M("WIFI:S:Home;P:pw;;").holdsSecret && !M("WIFI:S:Home;P:pw;;").copyIsSecret, "Wi-Fi: its name isn't secret, its text is")
        check(!M("WIFI:S:Cafe;T:nopass;;").holdsSecret, "an open network has no secret")
        check(!M("https://example.com").holdsSecret, "a link isn't secret")

        equal(M("9310000000001").title, "Number")
        equal(M("hello\nthere").summary, "hello there", "on one line")
        equal(M("plain words").copyText(payload: "plain words"), "plain words")

        typealias S = CodeScanner
        equal(S.symbologyName("VNBarcodeSymbologyQR"), "QR code")
        equal(S.symbologyName("VNBarcodeSymbologyEAN13"), "EAN-13")
        equal(S.symbologyName("VNBarcodeSymbologyCode39FullASCII"), "Code 39")
        equal(S.symbologyName("VNBarcodeSymbologySomethingNew"), "SomethingNew", "one macOS adds later")
        equal(S.foundText(codes: 1, source: .screen, pictures: 1), "1 code on the screen")
        equal(S.foundText(codes: 3, source: .screen, pictures: 2), "3 codes on 2 screens")
        equal(S.foundText(codes: 2, source: .clipboard, pictures: 1), "2 codes in the picture")
        equal(S.foundText(codes: 2, source: .area, pictures: 1), "2 codes in the area")
    }

    private static func scannerGrouping() {
        typealias S = CodeScanner
        equal(S.tiles(for: CGSize(width: 900, height: 600)), [CGRect(x: 0, y: 0, width: 900, height: 600)],
              "a small picture whole")
        let tiles = S.tiles(for: CGSize(width: 3456, height: 2234))
        equal(tiles.count, 16, "whole, then five across and three down")
        equal(tiles.last, CGRect(x: 2456, y: 1234, width: 1000, height: 1000), "the last flush with the corner")
        equal(S.tiles(for: CGSize(width: 2000, height: 800)).map(\.minX), [0, 0, 750, 1000], "wide but short: one row")
        equal(S.tiles(for: CGSize(width: 2000, height: 800)).last?.height, 800)

        let size = CGSize(width: 4000, height: 2000)
        let whole = CGRect(origin: .zero, size: size)
        let box = CGRect(x: 0.25, y: 0.5, width: 0.1, height: 0.2)
        let same = S.place(box, in: whole, of: size)
        check(abs(same.minX - box.minX) + abs(same.minY - box.minY) + abs(same.width - box.width) + abs(same.height - box.height) < 1e-9,
              "the whole picture: as it is, not \(same)")
        // A tile 1000 square at the top left: its bottom-left quarter is the
        // picture's 0–0.125 across and 0.25–0.5 up.
        let placed = S.place(CGRect(x: 0, y: 0, width: 0.5, height: 0.5), in: CGRect(x: 0, y: 0, width: 1000, height: 1000), of: size)
        check(abs(placed.minX) < 1e-9 && abs(placed.width - 0.125) < 1e-9, "across: \(placed)")
        check(abs(placed.minY - 0.5) < 1e-9 && abs(placed.height - 0.25) < 1e-9, "up, from the bottom: \(placed)")

        func found(_ payload: String, _ x: CGFloat, _ y: CGFloat, picture: Int = 0, kind: String = "VNBarcodeSymbologyQR") -> S.Detection {
            S.Detection(symbology: kind, payload: payload, picture: picture, box: CGRect(x: x, y: y, width: 0.05, height: 0.05))
        }
        let codes = S.group([
            found("bottom", 0.1, 0.1),
            found("top right", 0.8, 0.9),
            found("top left", 0.1, 0.9),
            found("top left", 0.101, 0.901),               // the same one, from a tile
            found("top left", 0.5, 0.5),                    // printed again
            found("second screen", 0.1, 0.9, picture: 1),
            found("top left", 0.3, 0.3, kind: "VNBarcodeSymbologyCode128"),
        ])
        equal(codes.map(\.payload), ["top left", "top right", "top left", "bottom", "second screen"],
              "reading order, one row per code and kind")
        equal(codes.map(\.id), [1, 2, 3, 4, 5], "numbered in order")
        equal(codes.first?.places.count, 2, "found twice in one spot is one place; printed twice is two")
        equal(codes[2].kind, "Code 128", "the same text as another kind is another code")
    }

    private static func scannerVision() {
        let context = CIContext()
        func code(_ filter: String, _ message: String, scale: CGFloat) -> CGImage? {
            guard let generator = CIFilter(name: filter) else { return nil }
            generator.setValue(Data(message.utf8), forKey: "inputMessage")
            guard let output = generator.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else { return nil }
            return context.createCGImage(output, from: output.extent)
        }
        // A big screen's worth, with a code too small to read when it's shrunk.
        let width = 3456, height = 2234
        guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return check(false, "couldn't make a picture")
        }
        canvas.setFillColor(CGColor(gray: 0.96, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let codes: [(String, String, CGFloat, CGPoint)] = [
            ("CIQRCodeGenerator", "https://example.com/a", 4, CGPoint(x: 200, y: 1800)),
            ("CIQRCodeGenerator", "WIFI:S:Home;T:WPA;P:secret;;", 3, CGPoint(x: 2600, y: 1700)),
            ("CIQRCodeGenerator", "https://example.com/a", 4, CGPoint(x: 1600, y: 300)),
            ("CICode128BarcodeGenerator", "ABC-12345", 3, CGPoint(x: 900, y: 900)),
            ("CIQRCodeGenerator", "small", 2, CGPoint(x: 3200, y: 1100)),
        ]
        for (filter, message, scale, at) in codes {
            guard let image = code(filter, message, scale: scale) else { return check(false, "couldn't draw \(message)") }
            canvas.draw(image, in: CGRect(origin: at, size: CGSize(width: image.width, height: image.height)))
        }
        guard let picture = canvas.makeImage() else { return check(false, "couldn't make a picture") }
        let start = Date()
        let found = CodeScanner.detect(in: [picture])
        print("    (a 3456 × 2234 picture took \(Int(Date().timeIntervalSince(start) * 1000)) ms)")
        equal(Set(found.map(\.payload)), ["https://example.com/a", "WIFI:S:Home;T:WPA;P:secret;;", "ABC-12345", "small"],
              "every code, the small one too")
        equal(found.first { $0.payload == "https://example.com/a" }?.places.count, 2, "the link printed twice")
        equal(found.first?.payload, "https://example.com/a", "the top left one first")
        equal(found.first { $0.payload == "ABC-12345" }?.kind, "Code 128")
        let small = CodeScanner.thumbnail(of: picture)
        equal([small.width, small.height], [720, 465], "kept small, the same shape")

        // A code on a see-through background, as copied from a web page.
        guard let qr = code("CIQRCodeGenerator", "see-through", scale: 6),
              let clear = CGContext(data: nil, width: qr.width + 40, height: qr.height + 40, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return check(false, "couldn't make a see-through picture")
        }
        // Only the dark squares: the light ones left clear.
        let mask = CIImage(cgImage: qr).applyingFilter("CIMaskToAlpha").applyingFilter("CIColorInvert")
        if let dark = context.createCGImage(CIImage(color: .black).cropped(to: mask.extent)
            .applyingFilter("CIBlendWithAlphaMask", parameters: ["inputMaskImage": CIImage(cgImage: qr).applyingFilter("CIColorInvert").applyingFilter("CIMaskToAlpha")]),
                                            from: mask.extent) {
            clear.draw(dark, in: CGRect(x: 20, y: 20, width: qr.width, height: qr.height))
        }
        guard let seeThrough = clear.makeImage() else { return check(false, "couldn't make a see-through picture") }
        equal(CodeScanner.detect(in: [CodeScanner.flattened(seeThrough)]).map(\.payload), ["see-through"], "read on white")
    }

    // MARK: Badges

    private static func dockBadgeNews() {
        check(DockBadges.isNews("1", after: nil), "a new badge")
        check(DockBadges.isNews("•", after: nil), "a new dot")
        check(DockBadges.isNews("3", after: "2"), "more unread")
        check(!DockBadges.isNews("2", after: "3"), "fewer unread")
        check(!DockBadges.isNews("•", after: "•"), "the same dot")
        check(DockBadges.isNews("1,204", after: "1,203"), "big numbers with commas")
    }

    private static func durations() {
        equal(formatDuration(0), "0 min")
        equal(formatDuration(45), "45 s")
        equal(formatDuration(3600), "1 h")
        equal(formatDuration(5400), "1 h 30 min")
        equal(formatDuration(150, showSeconds: true), "2 min 30 s")
    }

    // MARK: Updates

    private static func updateVersions() {
        check(Updater.isNewer("1.2", than: "1.1"), "1.2 after 1.1")
        check(Updater.isNewer("1.10", than: "1.9"), "1.10 after 1.9, not before")
        check(Updater.isNewer("1.2.1", than: "1.2"), "1.2.1 after 1.2")
        check(Updater.isNewer("v2.0", than: "1.9.9"), "a leading v")
        check(!Updater.isNewer("1.2", than: "1.2"), "the same version")
        check(!Updater.isNewer("1.2.0", than: "1.2"), "1.2.0 is 1.2")
        check(!Updater.isNewer("1.1", than: "1.2"), "older")
        check(!Updater.isNewer("beta", than: "1.2"), "not a version")
        equal(Updater.parts("v1.2.3"), [1, 2, 3])
        equal(Updater.parts("1.x"), [])
    }

    private static func updateRelease() throws {
        let json = """
            {"tag_name": "v1.3", "html_url": "https://github.com/o/r/releases/tag/v1.3",
             "body": "- Faster\\r\\n- Fixes\\r\\n\\r\\n---\\r\\n**New to Spacebar?** Install it like this.",
             "assets": [
               {"name": "Spacebar-1.3.dmg", "browser_download_url": "https://example.com/Spacebar-1.3.dmg"},
               {"name": "Spacebar-1.3.zip", "browser_download_url": "https://example.com/Spacebar-1.3.zip"}
             ]}
            """
        guard let release = Updater.parseRelease(Data(json.utf8)) else {
            check(false, "the release should read")
            return
        }
        equal(release.version, "1.3")
        equal(release.download.absoluteString, "https://example.com/Spacebar-1.3.zip", "the zip, not the disk image")
        equal(release.notes, "- Faster\n- Fixes", "the notes stop at ---")
        equal(release.page.absoluteString, "https://github.com/o/r/releases/tag/v1.3")

        let noZip = json.replacingOccurrences(of: "Spacebar-1.3.zip", with: "Other.zip")
        check(Updater.parseRelease(Data(noZip.utf8)) == nil, "no zip, no release")
        check(Updater.parseRelease(Data("{}".utf8)) == nil, "not a release")

        let notes = String(UpdateView.notes("## Fixed\n- **Faster** start").characters)
        equal(notes, "Fixed\n• Faster start")
    }

    private static func updateRequirement() throws {
        // The updater, scripts/import-signing-keychain.sh and the release
        // workflow must all expect the same certificate.
        let file = try String(contentsOfFile: "scripts/signing-requirement.txt", encoding: .utf8)
        equal(file.trimmingCharacters(in: .whitespacesAndNewlines), Updater.requirement)
        var requirement: SecRequirement?
        equal(SecRequirementCreateWithString(Updater.requirement as CFString, [], &requirement), errSecSuccess, "macOS reads it")
    }
}
