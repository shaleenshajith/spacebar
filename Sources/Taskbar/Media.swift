import AppKit
import SwiftUI

// MARK: - Model

/// What's playing, and the buttons to control it.
///
/// macOS no longer lets ordinary apps ask what's playing, but its own script
/// runner still may, so the details come from a short JavaScript run by
/// osascript while the flyout is open. The buttons press the keyboard's media
/// keys, which go to whichever app is playing (music apps, browsers, video).
@MainActor
final class MediaModel: ObservableObject {
    static let shared = MediaModel()

    struct NowPlaying: Equatable {
        var app: String?
        var bundleID: String?
        var title: String?
        var artist: String?
        var album: String?
        var duration: TimeInterval?
        /// Where it was at `timestamp`.
        var elapsed: TimeInterval?
        var timestamp: Date?
        var rate: Double = 0
        var isPlaying = false

        var hasTrack: Bool { !(title ?? "").isEmpty }

        func position(at now: Date = Date()) -> TimeInterval? {
            guard let elapsed else { return nil }
            guard isPlaying, let timestamp else { return elapsed }
            let position = elapsed + now.timeIntervalSince(timestamp) * (rate == 0 ? 1 : rate)
            return duration.map { min(position, $0) } ?? position
        }
    }

    @Published private(set) var nowPlaying = NowPlaying()
    @Published private(set) var artwork: NSImage?
    /// The script runner couldn't load macOS's media framework.
    @Published private(set) var isUnsupported = false
    private var artworkFor: String?
    private var timer: Timer?
    private var reading = false

    /// Reads now and every second while the flyout is open.
    func startWatching() {
        refresh()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { MediaModel.shared.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stopWatching() {
        timer?.invalidate()
        timer = nil
    }

    func refresh(soon delay: Double = 0) {
        if delay > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MediaModel.shared.refresh() }
            return
        }
        guard !reading else { return }
        reading = true
        // The picture is only fetched once per track.
        let wantsArtwork = artworkFor != Self.key(nowPlaying) || artworkFor == nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Self.read(artwork: wantsArtwork)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { MediaModel.shared.apply(result, askedForArtwork: wantsArtwork) }
            }
        }
    }

    private static func key(_ info: NowPlaying) -> String {
        [info.app, info.title, info.album].map { $0 ?? "" }.joined(separator: "|")
    }

    private func apply(_ result: (info: NowPlaying, artwork: Data?, unsupported: Bool)?, askedForArtwork: Bool) {
        reading = false
        guard let result else { return }
        isUnsupported = result.unsupported
        if result.info != nowPlaying { nowPlaying = result.info }
        let key = Self.key(result.info)
        if askedForArtwork {
            artwork = result.artwork.flatMap(NSImage.init(data:))
            artworkFor = key
        } else if key != artworkFor {
            artwork = nil   // a new track: its picture comes with the next read
        }
    }

    // MARK: Buttons

    enum Key: Int32 {
        case playPause = 16, next = 17, previous = 18
    }

    func press(_ key: Key) {
        guard WindowManager.isTrusted else { return WindowManager.requestAccessOnce() }
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((key.rawValue << 16) | ((down ? 0xa : 0xb) << 8))
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0,
                                           windowNumber: 0, context: nil, subtype: 8, data1: data1, data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
        if key == .playPause { nowPlaying.isPlaying.toggle() }
        refresh(soon: 0.35)
    }

    func openPlayer() {
        guard let bundleID = nowPlaying.bundleID,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return }
        FlyoutController.shared.close(.media)
        WindowManager.activate(app)
    }

    // MARK: Reading

    nonisolated private static let script = """
    function run(argv) {
      const wantArt = argv[0] === "art";
      $.NSBundle.bundleWithPath("/System/Library/PrivateFrameworks/MediaRemote.framework/").load;
      const R = $.NSClassFromString("MRNowPlayingRequest");
      if (!R || R.isNil()) return JSON.stringify({ unsupported: true });
      const out = { playing: R.localIsPlaying };
      try {
        const path = R.localNowPlayingPlayerPath;
        if (!path.isNil() && !path.client.isNil()) {
          out.app = ObjC.unwrap(path.client.displayName);
          out.bundle = ObjC.unwrap(path.client.bundleIdentifier);
        }
      } catch (e) {}
      const item = R.localNowPlayingItem;
      if (!item.isNil() && !item.nowPlayingInfo.isNil()) {
        const info = item.nowPlayingInfo;
        const get = (key) => ObjC.unwrap(info.valueForKey("kMRMediaRemoteNowPlayingInfo" + key));
        out.title = get("Title"); out.artist = get("Artist"); out.album = get("Album");
        out.duration = get("Duration"); out.elapsed = get("ElapsedTime"); out.rate = get("PlaybackRate");
        const stamp = info.valueForKey("kMRMediaRemoteNowPlayingInfoTimestamp");
        if (!stamp.isNil()) out.timestamp = stamp.timeIntervalSince1970;
        if (wantArt) {
          const art = info.valueForKey("kMRMediaRemoteNowPlayingInfoArtworkData");
          if (!art.isNil()) out.art = ObjC.unwrap(art.base64EncodedStringWithOptions(0));
        }
      }
      return JSON.stringify(out);
    }
    """

    nonisolated private static func read(artwork: Bool) -> (info: NowPlaying, artwork: Data?, unsupported: Bool)? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script, artwork ? "art" : "no"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if json["unsupported"] as? Bool == true { return (NowPlaying(), nil, true) }
        func number(_ key: String) -> Double? { (json[key] as? NSNumber)?.doubleValue }
        var info = NowPlaying()
        info.app = json["app"] as? String
        info.bundleID = json["bundle"] as? String
        info.title = json["title"] as? String
        info.artist = json["artist"] as? String
        info.album = json["album"] as? String
        info.duration = number("duration").flatMap { $0 > 0 ? $0 : nil }
        info.elapsed = number("elapsed")
        info.timestamp = number("timestamp").map { Date(timeIntervalSince1970: $0) }
        info.rate = number("rate") ?? 0
        info.isPlaying = json["playing"] as? Bool ?? (info.rate > 0)
        let art = (json["art"] as? String).flatMap { Data(base64Encoded: $0) }
        return (info, art, false)
    }
}

// MARK: - View

struct MediaFlyoutView: View {
    @ObservedObject var model: MediaModel

    var body: some View {
        let playing = model.nowPlaying
        VStack(spacing: 0) {
            FlyoutHeader(title: "Now Playing", kind: .media)
            Divider().opacity(0.6)

            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    artwork
                    VStack(alignment: .leading, spacing: 2) {
                        Text(playing.hasTrack ? playing.title ?? "" : "Nothing playing")
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(2)
                        if let line = subtitle(playing) {
                            Text(line)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let app = playing.app {
                            Button(action: model.openPlayer) {
                                Text(app)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)
                            .help("Go to \(app)")
                        } else if model.isUnsupported {
                            Text("This version of macOS doesn't share what's playing.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }

                if let duration = playing.duration, playing.hasTrack {
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        let position = playing.position(at: context.date) ?? 0
                        VStack(spacing: 3) {
                            ProgressView(value: min(position, duration), total: duration)
                                .progressViewStyle(.linear)
                                .controlSize(.small)
                                .tint(.primary.opacity(0.7))
                            HStack {
                                Text(Self.time(position))
                                Spacer()
                                Text("−" + Self.time(max(0, duration - position)))
                            }
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                HStack(spacing: 18) {
                    RoundButton(icon: .skipBack, help: "Previous") { model.press(.previous) }
                    RoundButton(icon: playing.isPlaying ? .pause : .play, help: playing.isPlaying ? "Pause" : "Play", filled: true) {
                        model.press(.playPause)
                    }
                    RoundButton(icon: .skipForward, help: "Next") { model.press(.next) }
                }
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
        .onAppear { model.startWatching() }
        .onDisappear { model.stopWatching() }
    }

    @ViewBuilder
    private var artwork: some View {
        if let image = model.artwork {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        } else {
            LucideIcon(.music, size: 22)
                .foregroundStyle(.secondary)
                .frame(width: 56, height: 56)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.07)))
        }
    }

    private func subtitle(_ playing: MediaModel.NowPlaying) -> String? {
        let parts = [playing.artist, playing.album].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " — ")
    }

    static func time(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        return total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}
