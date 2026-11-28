import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// How much of a song has to be heard before it counts as a listen: half of it or four minutes,
/// whichever comes first. Nil when it never counts (shorter than 30 s, the Last.fm and
/// ListenBrainz convention). An unknown length counts after four minutes.
/// Desktop's `listenThresholdMs`.
public func listenThreshold(_ duration: TimeInterval) -> TimeInterval? {
    guard duration > 0 else { return 240 }
    if duration < 30 { return nil }
    return min(duration / 2, 240)
}

/// Turns the player's position into "this song was listened to", counting time actually heard.
/// A port of desktop's `ScrobbleTracker`: only position that advanced by playing counts, in steps
/// of a few seconds at most, so a seek forward adds nothing, a pause stops the count until play
/// resumes, and skipping through a queue is never a listen.
///
/// Pure (no clock or I/O of its own), so the tests can feed it ticks.
public struct ListenTracker: Sendable {
    /// The player reports its position four times a second; anything past this between two
    /// looks is a seek, not play.
    static let maxStep: TimeInterval = 3

    private var id: String?
    private var heard: TimeInterval = 0
    private var last: TimeInterval = -1
    private var counted = false

    public init() {}

    /// Feed every position the player reports. True exactly once per listen: when [id] has been
    /// heard for `listenThreshold(duration)`.
    public mutating func tick(id: String?, playing: Bool, position: TimeInterval, duration: TimeInterval) -> Bool {
        guard let id else {
            self.id = nil
            return false
        }
        if id != self.id { start(id, position) }
        // Repeat one, or the song started over after it already counted: a second listen
        if counted, position < 3, last - position > 10 { start(id, position) }

        if playing {
            let step = position - last
            if last >= 0, step > 0, step <= Self.maxStep { heard += step }
        }
        last = position

        guard !counted, let threshold = listenThreshold(duration), heard >= threshold else { return false }
        counted = true
        return true
    }

    private mutating func start(_ id: String, _ position: TimeInterval) {
        self.id = id
        heard = 0
        last = position
        counted = false
    }
}

/// Lets through at most [maxPerHour] reports in any hour and never two within [minGap] seconds.
/// Nobody listens faster than that, so anything it stops is a bug upstream (a loop, a replayed
/// queue), and a bug must not be able to pour plays into somebody's Google account.
/// Desktop's `ReportGate`.
public struct ReportGate: Sendable {
    let maxPerHour: Int
    let minGap: TimeInterval
    private var sent: [TimeInterval] = []

    public init(maxPerHour: Int = 40, minGap: TimeInterval = 15) {
        self.maxPerHour = maxPerHour
        self.minGap = minGap
    }

    /// [now] in seconds on any clock that only moves forward
    public mutating func allow(_ now: TimeInterval) -> Bool {
        sent.removeAll { now - $0 >= 3600 }
        if sent.count >= maxPerHour { return false }
        if let latest = sent.last, now - latest < minGap { return false }
        sent.append(now)
        return true
    }
}

/// Tells YouTube a song was played here, so it lands in the account's history beside plays from
/// the phone and the computer. That history is what YouTube's recommendations, and Lyrenne's own
/// Mix, learn from. A port of desktop's `sync/PlayReporter.kt`.
///
/// It is the request the YouTube Music web player makes for every song: read the song's
/// `videostatsPlaybackUrl` from a WEB_REMIX player response, then GET it. It writes to somebody's
/// Google account, so it is deliberately tame. Do not loosen these:
///
/// - **Off until switched on** (`settingKey`, absent means off), and only while signed in.
/// - **A real listen only**: the caller reports when `ListenTracker` says so, half the song or
///   four minutes heard. Skipping through a queue reports nothing.
/// - **One try.** A report that fails is dropped, never queued and never sent again: a batch of
///   old plays arriving at once is exactly what does not look like a person listening.
/// - **Nothing from the past.** Plays from before the switch are never sent, and `HeardLog` (what
///   this iPad remembers hearing) must never be replayed into YouTube.
/// - **`ReportGate`** as a fuse behind all of that: 40 an hour, never two within 15 s.
/// - Podcast episodes are left to YouTube's own clients.
public actor PlayReporter {
    public static let shared = PlayReporter()

    /// The UserDefaults key of the "Count plays on YouTube" switch
    public static let settingKey = "reportPlaysToYouTube"

    private var gate = ReportGate()
    private let allowed: @Sendable () -> Bool
    private let trackingURL: @Sendable (String) async -> String?
    private let send: @Sendable (String) async -> Bool

    /// The defaults are the real thing; the tests swap all three out.
    init(allowed: @escaping @Sendable () -> Bool = { UserDefaults.standard.bool(forKey: PlayReporter.settingKey) && InnerTube.cookie != nil },
         trackingURL: @escaping @Sendable (String) async -> String? = { await InnerTube.playbackTrackingURL(for: $0) },
         send: @escaping @Sendable (String) async -> Bool = { await InnerTube.registerPlayback($0) }) {
        self.allowed = allowed
        self.trackingURL = trackingURL
        self.send = send
    }

    /// Reports one listen of [videoId], once. True when YouTube took it.
    @discardableResult
    public func report(_ videoId: String, now: Date = Date()) async -> Bool {
        guard allowed() else { return false }
        // Decided before the first await, so two listens arriving together can't both pass
        guard gate.allow(now.timeIntervalSince1970) else { return false }
        guard let url = await trackingURL(videoId) else { return false }
        return await send(url)
    }
}

extension InnerTube {
    /// The version stamp of YouTube's player script, which a WEB_REMIX player request has to
    /// carry: without it the answer is UNPLAYABLE ("The page needs to be reloaded") and has no
    /// playbackTracking at all. Desktop gets it from NewPipe; it is a number in the script's
    /// text, so one pattern finds it without running any JavaScript.
    /// Kept for six hours: the script is 3 MB and only changes every few days.
    nonisolated(unsafe) static var signatureTimestampCache: (value: Int, at: Date)?

    static func signatureTimestamp() async -> Int? {
        if let cached = signatureTimestampCache, Date().timeIntervalSince(cached.at) < 6 * 3600 { return cached.value }
        guard let api = await page("https://www.youtube.com/iframe_api"),
              let player = playerHash(in: api),
              let script = await page("https://www.youtube.com/s/player/\(player)/player_ias.vflset/en_US/base.js"),
              let value = signatureTimestamp(in: script) else { return nil }
        signatureTimestampCache = (value, Date())
        return value
    }

    /// The player script's id, from the page that loads it (`...\/s\/player\/b485e332\/...`)
    static func playerHash(in page: String) -> String? { firstMatch(#"player\\?/([0-9a-f]{8})\\?/"#, in: page) }

    static func signatureTimestamp(in script: String) -> Int? {
        firstMatch(#"signatureTimestamp[=:](\d+)"#, in: script).flatMap { Int($0) }
    }

    /// A public page's text, fetched signed out
    private static func page(_ address: String) async -> String? {
        var req = URLRequest(url: URL(string: address)!, timeoutInterval: 20)
        req.httpShouldHandleCookies = false
        req.setValue(webRemix.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// The address YouTube Music's web player pings when [videoId] starts playing, read from a
    /// signed-in WEB_REMIX player response. Nil signed out, for a podcast episode, and whenever
    /// YouTube gives none.
    static func playbackTrackingURL(for videoId: String) async -> String? {
        guard cookie != nil, let stamp = await signatureTimestamp() else { return nil }
        let body: [String: Any] = ["videoId": videoId, "playbackContext": ["contentPlaybackContext": ["signatureTimestamp": stamp]]]
        guard let json = try? await post("player", client: webRemix, body: body, auth: true) else { return nil }
        let url = playbackTrackingURL(in: json)
        // No tracking can mean the stamp went stale under us: look it up afresh next time, but
        // not on every miss, which would fetch the 3 MB script again and again
        if url == nil, let cached = signatureTimestampCache, Date().timeIntervalSince(cached.at) > 600 { signatureTimestampCache = nil }
        return url
    }

    static func playbackTrackingURL(in player: [String: Any]) -> String? {
        // Episodes are left to YouTube's own clients, as on desktop
        if (player["videoDetails"] as? [String: Any])?["musicVideoType"] as? String == "MUSIC_VIDEO_TYPE_PODCAST_EPISODE" { return nil }
        let tracking = (player["playbackTracking"] as? [String: Any])?["videostatsPlaybackUrl"] as? [String: Any]
        return tracking?["baseUrl"] as? String
    }

    /// The report itself: one GET of the tracking address with the signed-in headers, the
    /// request desktop's and Android's `registerPlayback` make. One attempt; true on HTTP 2xx.
    static func registerPlayback(_ trackingURL: String) async -> Bool {
        guard cookie != nil, let url = playbackReportURL(trackingURL, cpn: randomCPN()) else { return false }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpShouldHandleCookies = false // our cookie string, not URLSession's jar
        for (k, v) in clientHeaders(webRemix) { req.setValue(v, forHTTPHeaderField: k) }
        for (k, v) in authHeaders() { req.setValue(v, forHTTPHeaderField: k) }
        if let visitorData { req.setValue(visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        guard let (_, response) = try? await URLSession.shared.data(for: req) else { return false }
        return (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// [base] with the three parameters a report adds. Nil unless it is an https address at
    /// youtube.com: the request carries the account's cookie, which goes nowhere else.
    static func playbackReportURL(_ base: String, cpn: String) -> URL? {
        guard var parts = URLComponents(string: base), parts.scheme == "https",
              let host = parts.host?.lowercased(), host == "youtube.com" || host.hasSuffix(".youtube.com") else { return nil }
        parts.percentEncodedQueryItems = (parts.percentEncodedQueryItems ?? []) + [
            URLQueryItem(name: "c", value: webRemix.name),
            URLQueryItem(name: "cpn", value: cpn),
            URLQueryItem(name: "ver", value: "2"),
        ]
        return parts.url
    }

    /// A client playback nonce: 16 characters of YouTube's 64, new for every play
    static func randomCPN() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        return String((0..<16).map { _ in alphabet.randomElement()! })
    }
}
