import AppKit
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
        test("Home menu: Finder favourites, then the home folder", homeMenu)
        test("Trash: items from the folder's link count", trashCount)
        test("Screen time splits at midnight", screenTimeSplit)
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
