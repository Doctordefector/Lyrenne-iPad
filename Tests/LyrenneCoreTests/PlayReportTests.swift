import XCTest
@testable import LyrenneCore

/// What a test's stand-ins were asked for, safe to share with the reporter's closures
private actor Calls {
    var asked: [String] = []
    func add(_ what: String) { asked.append(what) }
}

/// The safety rules of counting plays on YouTube. None of these may be loosened: the report
/// writes to somebody's Google account.
final class PlayReportTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// A reporter that is switched on, with [lookups] and [sends] recording what it did
    private func reporter(_ lookups: Calls, _ sends: Calls, allowed: Bool = true, tracking: Bool = true, accepted: Bool = true) -> PlayReporter {
        PlayReporter(allowed: { allowed },
                     trackingURL: { id in await lookups.add(id); return tracking ? "https://s.youtube.com/api/stats/playback?docid=\(id)" : nil },
                     send: { url in await sends.add(url); return accepted })
    }

    func testOffUntilSwitchedOn() async {
        let lookups = Calls(), sends = Calls()
        // The real default: no setting stored means off, and nothing is even looked up
        UserDefaults.standard.removeObject(forKey: PlayReporter.settingKey)
        let untouched = PlayReporter(trackingURL: { id in await lookups.add(id); return "https://s.youtube.com/x" },
                                     send: { url in await sends.add(url); return true })
        let reported = await untouched.report("a", now: start)
        XCTAssertFalse(reported)
        // Switched on but signed out is still off
        UserDefaults.standard.set(true, forKey: PlayReporter.settingKey)
        defer { UserDefaults.standard.removeObject(forKey: PlayReporter.settingKey) }
        InnerTube.cookie = nil
        let signedOut = await untouched.report("a", now: start)
        XCTAssertFalse(signedOut)
        let (asked, sent) = await (lookups.asked, sends.asked)
        XCTAssertEqual(asked + sent, [])
    }

    func testAReportGoesOutOnce() async {
        let lookups = Calls(), sends = Calls()
        let reported = await reporter(lookups, sends).report("a", now: start)
        XCTAssertTrue(reported)
        let (asked, sent) = await (lookups.asked, sends.asked)
        XCTAssertEqual(asked, ["a"])
        XCTAssertEqual(sent, ["https://s.youtube.com/api/stats/playback?docid=a"])
    }

    func testAFailedReportIsDroppedNotRetriedOrQueued() async {
        let lookups = Calls(), sends = Calls()
        let refusing = reporter(lookups, sends, accepted: false)
        let first = await refusing.report("a", now: start)
        XCTAssertFalse(first)
        var sent = await sends.asked
        XCTAssertEqual(sent.count, 1, "one try")
        // The next listen sends itself only: the failed one is gone for good
        _ = await refusing.report("b", now: start.addingTimeInterval(60))
        sent = await sends.asked
        XCTAssertEqual(sent, ["https://s.youtube.com/api/stats/playback?docid=a", "https://s.youtube.com/api/stats/playback?docid=b"])
    }

    func testNoTrackingAddressMeansNoReport() async {
        let lookups = Calls(), sends = Calls()
        let reported = await reporter(lookups, sends, tracking: false).report("a", now: start)
        XCTAssertFalse(reported)
        let sent = await sends.asked
        XCTAssertEqual(sent, [])
    }

    func testTheReporterNeverSendsTwoWithinFifteenSecondsOrOverFortyAnHour() async {
        let lookups = Calls(), sends = Calls()
        let steady = reporter(lookups, sends)
        var passed = 0
        // A listen every 5 s for two hours: far faster than anyone listens
        for i in 0..<1440 {
            if await steady.report("s\(i)", now: start.addingTimeInterval(Double(i) * 5)) { passed += 1 }
        }
        XCTAssertEqual(passed, 80, "40 in each of the two hours")
        let asked = await lookups.asked
        XCTAssertEqual(asked.count, 80, "a stopped report is not even looked up")
    }

    func testTheReportGateStopsBurstsAndCapsTheHour() {
        var gate = ReportGate(maxPerHour: 3, minGap: 15)
        XCTAssertTrue(gate.allow(0))
        XCTAssertFalse(gate.allow(10), "too soon after the last")
        XCTAssertTrue(gate.allow(20))
        XCTAssertTrue(gate.allow(40))
        XCTAssertFalse(gate.allow(60), "over the hourly limit")
        XCTAssertTrue(gate.allow(3600), "the first has aged out an hour later")
        // The shipped limits
        var real = ReportGate()
        XCTAssertEqual((0..<3600).filter { real.allow(Double($0)) }.count, 40)
    }

    func testHowMuchOfASongIsAListen() {
        XCTAssertEqual(listenThreshold(200), 100)
        XCTAssertEqual(listenThreshold(900), 240, "four minutes of a long one")
        XCTAssertEqual(listenThreshold(0), 240, "unknown length")
        XCTAssertNil(listenThreshold(20), "too short to count")
    }

    /// Plays [seconds] of song [id] from [from], a quarter second at a time, as the player does
    private func play(_ tracker: inout ListenTracker, _ id: String, from: Double, seconds: Double, duration: Double = 200) -> Int {
        var listens = 0
        for step in 0...Int(seconds * 4) {
            if tracker.tick(id: id, playing: true, position: from + Double(step) / 4, duration: duration) { listens += 1 }
        }
        return listens
    }

    func testOnlyTimeActuallyHeardCounts() {
        var tracker = ListenTracker()
        XCTAssertEqual(play(&tracker, "a", from: 0, seconds: 99), 0)
        XCTAssertEqual(play(&tracker, "a", from: 99.25, seconds: 100), 1, "half the song, once")

        // Skipping through a queue, ten seconds of each song, is never a listen
        var skipper = ListenTracker()
        XCTAssertEqual((0..<30).map { play(&skipper, "q\($0)", from: 0, seconds: 10) }.reduce(0, +), 0)

        // Seeking ahead adds nothing: 10 s heard, a jump to 2:30, 49 s more is 59 s of 100
        var seeker = ListenTracker()
        XCTAssertEqual(play(&seeker, "a", from: 0, seconds: 10) + play(&seeker, "a", from: 150, seconds: 49), 0)

        // Paused, the position can move (a scrub) without counting
        var paused = ListenTracker()
        for position in stride(from: 0.0, to: 190, by: 1) {
            XCTAssertFalse(paused.tick(id: "a", playing: false, position: position, duration: 200))
        }

        // Shorter than 30 s never counts, and an unknown length counts after four minutes
        var short = ListenTracker(), unknown = ListenTracker()
        XCTAssertEqual(play(&short, "jingle", from: 0, seconds: 20, duration: 20), 0)
        XCTAssertEqual(play(&unknown, "a", from: 0, seconds: 239, duration: 0), 0)
        XCTAssertEqual(play(&unknown, "a", from: 239.25, seconds: 2, duration: 0), 1)
    }

    func testRepeatingASongIsASecondListenAndNothingPlayingIsNone() {
        var tracker = ListenTracker()
        XCTAssertEqual(play(&tracker, "a", from: 0, seconds: 199), 1)
        XCTAssertEqual(play(&tracker, "a", from: 0, seconds: 99), 0, "started over: counting again from nothing")
        XCTAssertEqual(play(&tracker, "a", from: 99.25, seconds: 10), 1)
        XCTAssertFalse(tracker.tick(id: nil, playing: false, position: 0, duration: 0))
    }

    func testTheReportAddressKeepsYouTubesParametersAndGoesNowhereElse() throws {
        let base = "https://s.youtube.com/api/stats/playback?cl=123&docid=abc&ei=x%2By&len=249"
        let url = try XCTUnwrap(InnerTube.playbackReportURL(base, cpn: "0123456789abcdef"))
        XCTAssertEqual(url.absoluteString, base + "&c=WEB_REMIX&cpn=0123456789abcdef&ver=2")
        // The request carries the account's cookie: only https, only youtube.com
        for elsewhere in ["http://s.youtube.com/api/stats/playback?x=1", "https://example.com/api/stats/playback",
                          "https://youtube.com.example.net/x", "https://notyoutube.com/x", "not a url"] {
            XCTAssertNil(InnerTube.playbackReportURL(elsewhere, cpn: "0123456789abcdef"), elsewhere)
        }
        XCTAssertNotNil(InnerTube.playbackReportURL("https://music.youtube.com/api/stats/playback", cpn: "0123456789abcdef"))
    }

    func testAPlaybackNonceIsSixteenOfYouTubesCharacters() {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        let nonces = (0..<50).map { _ in InnerTube.randomCPN() }
        XCTAssertTrue(nonces.allSatisfy { $0.count == 16 && $0.allSatisfy(allowed.contains) })
        XCTAssertEqual(Set(nonces).count, 50)
    }

    func testThePlayerAnswerGivesTheTrackingAddressButNotForEpisodes() {
        let tracking: [String: Any] = ["videostatsPlaybackUrl": ["baseUrl": "https://s.youtube.com/api/stats/playback?docid=abc"]]
        let song: [String: Any] = ["playbackTracking": tracking, "videoDetails": ["musicVideoType": "MUSIC_VIDEO_TYPE_ATV"]]
        let episode: [String: Any] = ["playbackTracking": tracking, "videoDetails": ["musicVideoType": "MUSIC_VIDEO_TYPE_PODCAST_EPISODE"]]
        XCTAssertEqual(InnerTube.playbackTrackingURL(in: song), "https://s.youtube.com/api/stats/playback?docid=abc")
        XCTAssertNil(InnerTube.playbackTrackingURL(in: episode))
        // UNPLAYABLE, which is what a request without the signature timestamp gets
        XCTAssertNil(InnerTube.playbackTrackingURL(in: ["playabilityStatus": ["status": "UNPLAYABLE"]]))
    }

    func testTheSignatureTimestampIsReadFromThePlayerScript() {
        let api = #"var scriptUrl = 'https:\/\/www.youtube.com\/s\/player\/b485e332\/www-widgetapi.vflset\/www-widgetapi.js';"#
        XCTAssertEqual(InnerTube.playerHash(in: api), "b485e332")
        XCTAssertEqual(InnerTube.playerHash(in: "https://www.youtube.com/s/player/0a1b2c3d/player_ias.vflset/en_US/base.js"), "0a1b2c3d")
        XCTAssertEqual(InnerTube.signatureTimestamp(in: "a.b={c:1,signatureTimestamp:20779,d:2}"), 20779)
        XCTAssertNil(InnerTube.signatureTimestamp(in: "nothing here"))
    }
}
