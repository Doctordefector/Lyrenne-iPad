import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct Song: Identifiable, Hashable, Codable, Sendable {
    public let id: String // YouTube videoId
    public let title: String
    public var artist: String
    public var thumbnail: URL?
    /// The listed length; filled from the audio file for songs listed without one
    public var duration: String?
    /// The song's entry in the playlist it was listed from, which removing it needs. Nil elsewhere.
    public var setVideoId: String?
    /// The song's artist and album pages, when the listing links them
    public var artistId: String?
    public var albumId: String?

    public init(id: String, title: String, artist: String, thumbnail: URL?, duration: String?) {
        self.id = id; self.title = title; self.artist = artist; self.thumbnail = thumbnail; self.duration = duration
    }

    /// The listed length ("3:45") in seconds
    public var seconds: TimeInterval? { duration.flatMap(LyrenneCore.seconds) }

    /// The cover at full size, as desktop's song details do
    public var artwork: URL? { sized(thumbnail, 1200) }
}

/// Album art URLs carry their size (`=w60-h60-…`), so ask for [px]; video frames (ytimg.com)
/// stay as they are.
public func sized(_ url: URL?, _ px: Int) -> URL? {
    guard let s = url?.absoluteString,
          let r = s.range(of: #"=w\d+-h\d+"#, options: .regularExpression) else { return url }
    return URL(string: s.replacingCharacters(in: r, with: "=w\(px)-h\(px)"))
}

/// A port of the desktop's InnerTube use: search, radio, and stream resolution.
public enum InnerTube {
    struct Client {
        let name: String, version: String, id: String, userAgent: String
        var extra: [String: String] = [:]
        var userAgentInContext = false
    }

    static let webRemix = Client(
        name: "WEB_REMIX", version: "1.20260707.12.00", id: "67",
        userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0")

    // ponytail: only clients whose URLs need no signature deobfuscation; desktop's web clients need
    // NewPipe's JS player, which has no iOS port. Add them if all of these stop working.
    static let streamClients = [
        Client(name: "VISIONOS", version: "0.1", id: "101",
               userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
               extra: ["osName": "visionOS", "osVersion": "1.3.21O771", "deviceMake": "Apple", "deviceModel": "RealityDevice14,1"]),
        Client(name: "ANDROID_VR", version: "1.65.10", id: "28",
               userAgent: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
               extra: ["osName": "Android", "osVersion": "12L", "deviceMake": "Oculus", "deviceModel": "Quest 3", "androidSdkVersion": "32"],
               userAgentInContext: true),
        Client(name: "ANDROID_VR", version: "1.43.32", id: "28",
               userAgent: "com.google.android.apps.youtube.vr.oculus/1.43.32 (Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; Cronet/107.0.5284.2)",
               extra: ["osName": "Android", "osVersion": "12", "deviceMake": "Oculus", "deviceModel": "Quest 3", "androidSdkVersion": "32"],
               userAgentInContext: true),
        Client(name: "ANDROID_VR", version: "1.61.48", id: "28",
               userAgent: "com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12; en_US; Oculus Quest 3; Build/SQ3A.220605.009.A1; Cronet/132.0.6808.3)",
               userAgentInContext: true),
        Client(name: "IOS", version: "21.03.1", id: "5",
               userAgent: "com.google.ios.youtube/21.03.1 (iPhone16,2; U; CPU iOS 18_2 like Mac OS X;)",
               extra: ["osVersion": "18.2.22C152"]),
    ]

    static let filterSongs = "EgWKAQIIAWoKEAkQBRAKEAMQBA=="

    /// Desktop's `onBehalfOfUserRejected`: since December 2026 YouTube answers 400 INVALID_ARGUMENT
    /// to playlist edits that carry `onBehalfOfUser` for an ordinary account, and takes the same
    /// edit without it. Brand accounts may still need it, so it is sent until YouTube refuses it
    /// once, then left out until another account signs in. A refused edit changed nothing, so
    /// sending it again is safe.
    static func post(_ endpoint: String, client: Client, body: [String: Any], auth: Bool = false) async throws -> [String: Any] {
        let named = auth && !onBehalfRejected && dataSyncId != nil
        let json = try await send(endpoint, client: client, body: body, auth: auth, onBehalfOf: named ? dataSyncId : nil)
        guard named, refusesOnBehalf(json) else { return json }
        onBehalfRejected = true
        return try await send(endpoint, client: client, body: body, auth: auth, onBehalfOf: nil)
    }

    nonisolated(unsafe) static var onBehalfRejected = false

    static func refusesOnBehalf(_ json: [String: Any]) -> Bool {
        let error = json["error"] as? [String: Any]
        return error?["code"] as? Int == 400 && error?["status"] as? String == "INVALID_ARGUMENT"
    }

    private static func send(_ endpoint: String, client: Client, body: [String: Any], auth: Bool, onBehalfOf user: String?,
                             visitor: Visitor? = nil) async throws -> [String: Any] {
        var context: [String: Any] = ["clientName": client.name, "clientVersion": client.version, "hl": "en", "gl": "US"]
        context.merge(client.extra) { $1 }
        if client.userAgentInContext { context["userAgent"] = client.userAgent }
        let visitorId = visitor == nil ? visitorData : visitor?.id
        if let visitorId { context["visitorData"] = visitorId }
        var payload = body
        payload["context"] = ["client": context]
        if let user { payload["context"] = ["client": context, "user": ["onBehalfOfUser": user]] }

        var req = URLRequest(url: URL(string: "https://music.youtube.com/youtubei/v1/\(endpoint)?prettyPrint=false")!)
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (k, v) in clientHeaders(client) { req.setValue(v, forHTTPHeaderField: k) }
        // Our cookie string, or none for a visitor of its own; not whatever URLSession's jar picked up
        if auth || visitor != nil { req.httpShouldHandleCookies = false }
        if auth {
            for (k, v) in authHeaders() { req.setValue(v, forHTTPHeaderField: k) }
        }
        if let visitorId { req.setValue(visitorId, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        let (data, _) = try await URLSession.shared.data(for: req)
        let json = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if visitor == nil, visitorData == nil { visitorData = (json["responseContext"] as? [String: Any])?["visitorData"] as? String }
        return json
    }

    /// The headers that say which client is asking, on every request to YouTube Music
    static func clientHeaders(_ client: Client) -> [String: String] {
        [
            "User-Agent": client.userAgent,
            "X-Goog-Api-Format-Version": "1", "X-YouTube-Client-Name": client.id,
            "X-YouTube-Client-Version": client.version, "Origin": "https://music.youtube.com",
            "Referer": "https://music.youtube.com/",
        ]
    }

    /// YouTube's id for this anonymous visitor, from the first response that carries one.
    /// Without it the Android VR clients answer LOGIN_REQUIRED ("confirm you're not a bot").
    nonisolated(unsafe) public static var visitorData: String?

    public static func search(_ query: String) async throws -> [Song] {
        try await search(query, .songs).compactMap(\.song)
    }

    /// The radio YouTube Music would play after [videoId], the source of autoplay.
    public static func radio(after videoId: String) async throws -> [Song] {
        let json = try await post("next", client: webRemix, body: ["videoId": videoId, "playlistId": "RDAMVM\(videoId)"])
        return find("playlistPanelVideoRenderer", in: json).compactMap { r in
            guard let id = r["videoId"] as? String else { return nil }
            var song = Song(id: id, title: text(r["title"]) ?? "", artist: text(r["shortBylineText"]) ?? "",
                            thumbnail: thumbnail(r["thumbnail"]), duration: text(r["lengthText"]))
            song.link(browseIds(r["longBylineText"]))
            return song
        }
    }

    /// The text on YouTube Music's Lyrics tab, nil when the song has none
    public static func lyrics(_ videoId: String) async throws -> String? {
        let next = try await post("next", client: webRemix, body: ["videoId": videoId])
        guard let id = find("browseEndpoint", in: next).lazy.compactMap({ $0["browseId"] as? String })
            .first(where: { $0.hasPrefix("MPLYt") }) else { return nil }
        let page = try await post("browse", client: webRemix, body: ["browseId": id])
        return find("musicDescriptionShelfRenderer", in: page).first.flatMap { text($0["description"]) }
    }

    /// Same order as desktop's getStreamUrl: each client's URL gets checked (issue #17), and if
    /// none passes the first is returned anyway so a misfiring check costs nothing. When every
    /// client fails, the error says why for each, like desktop's per-client log lines.
    public static func streamURL(for videoId: String) async throws -> URL {
        try await streamURL(
            visitor: { await StreamVisitor.shared.id(replacing: $0) },
            ask: { try await send("player", client: $0, body: ["videoId": videoId], auth: false, onBehalfOf: nil, visitor: Visitor(id: $1)) },
            // Probe the last byte: URLs that want a PO token serve only the first MiB, so a
            // first-byte check (desktop's) passes them
            served: { await isServed($0, at: $1 - 1) })
    }

    /// YouTube can turn on a visitor id: VISIONOS, the one client whose URLs always serve the whole
    /// file, then answers 400 FAILED_PRECONDITION to every song, and what the others hand out is
    /// refused more often than not. A new id plays at once (desktop's anonymousVisitorData), so
    /// when that shows, one is fetched and the clients are asked once more.
    /// [visitor] gives the id to use, a new one when told the old. The tests stand in for all three.
    static func streamURL(visitor: (String?) async -> String?, ask: (Client, String?) async throws -> [String: Any],
                          served: (URL, Int) async -> Bool) async throws -> URL {
        var id = await visitor(nil)
        var unchecked: URL?
        var reasons: [String] = []
        for lastTry in [false, true] {
            reasons = []
            var turnedAway = false
            for client in streamClients {
                let json: [String: Any]
                do { json = try await ask(client, id) } catch {
                    reasons.append("\(client.name) \(client.version): \(error.localizedDescription)")
                    continue
                }
                if let error = json["error"] as? [String: Any] {
                    reasons.append("\(client.name) \(client.version): \(error["code"] ?? "") \(error["message"] ?? "")")
                    turnedAway = turnedAway || client.name == "VISIONOS"
                    if turnedAway, !lastTry { break } // no use asking the rest as this visitor
                    continue
                }
                let playability = json["playabilityStatus"] as? [String: Any]
                guard playability?["status"] as? String == "OK",
                      let formats = (json["streamingData"] as? [String: Any])?["adaptiveFormats"] as? [[String: Any]]
                else {
                    reasons.append("\(client.name) \(client.version): \(playability?["status"] as? String ?? "no answer") \(playability?["reason"] as? String ?? "")")
                    continue
                }
                // AVPlayer decodes AAC (m4a) but not Opus/WebM
                let best = formats
                    .filter { ($0["mimeType"] as? String)?.hasPrefix("audio/mp4") == true && $0["url"] != nil }
                    .max { ($0["bitrate"] as? Int ?? 0) < ($1["bitrate"] as? Int ?? 0) }
                guard let s = best?["url"] as? String, let url = URL(string: s) else {
                    reasons.append("\(client.name) \(client.version): no m4a URL")
                    continue
                }
                let length = (best?["contentLength"] as? String).flatMap(Int.init) ?? 1
                if await served(url, length) { return url }
                reasons.append("\(client.name) \(client.version): stream refused")
                unchecked = unchecked ?? url
            }
            // A song nobody may play (age limit, taken down) is the same for a new visitor
            guard !lastTry, turnedAway || unchecked != nil, !Task.isCancelled else { break }
            id = await visitor(id)
        }
        if let unchecked { return unchecked }
        throw URLError(.resourceUnavailable, userInfo: [NSLocalizedDescriptionKey: reasons.joined(separator: "\n")])
    }

    /// A visitor id to send in place of the app's own; nil inside asks as someone new
    struct Visitor { let id: String? }

    /// An id for someone YouTube has not seen, nil when it can't be asked
    private static func newVisitor() async -> String? {
        let json = try? await send("visitor_id", client: webRemix, body: [:], auth: false, onBehalfOf: nil, visitor: Visitor(id: nil))
        return (json?["responseContext"] as? [String: Any])?["visitorData"] as? String
    }

    /// The visitor streams are asked for as: signed out and apart from `visitorData`, which can
    /// come from an answer to the account.
    private actor StreamVisitor {
        static let shared = StreamVisitor()
        private var id: String?

        /// The id in use, or a new one when there is none yet or [old] is still the one in use.
        /// The old one stays when YouTube can't be asked.
        func id(replacing old: String?) async -> String? {
            if id == nil || id == old {
                let new = await InnerTube.newVisitor()
                id = new ?? id
            }
            return id
        }
    }

    /// One line per stream client saying whether it still hands out whole-file URLs.
    /// What to look at when playback breaks (lyrenne-check prints it).
    public static func clientReport(for videoId: String) async -> [String] {
        var lines: [String] = []
        let visitor = Visitor(id: await StreamVisitor.shared.id(replacing: nil))
        for client in streamClients {
            let json = (try? await send("player", client: client, body: ["videoId": videoId], auth: false, onBehalfOf: nil, visitor: visitor)) ?? [:]
            let status = (json["playabilityStatus"] as? [String: Any])?["status"] as? String
                ?? (json["error"] as? [String: Any])?["status"] as? String ?? "no answer"
            let m4a = ((json["streamingData"] as? [String: Any])?["adaptiveFormats"] as? [[String: Any]] ?? [])
                .first { ($0["mimeType"] as? String)?.hasPrefix("audio/mp4") == true }
            var whole = "-"
            if let u = (m4a?["url"] as? String).flatMap(URL.init(string:)), let len = (m4a?["contentLength"] as? String).flatMap(Int.init) {
                whole = await isServed(u, at: len - 1) ? "whole file served" : "first MiB only (wants a PO token)"
            }
            lines.append("client \(client.name) \(client.version): \(status), \(whole)")
        }
        return lines
    }

    public static func isServed(_ url: URL, at byte: Int = 0) async -> Bool {
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("bytes=\(byte)-\(byte)", forHTTPHeaderField: "Range")
        let code = (try? await URLSession.shared.data(for: req))?.1 as? HTTPURLResponse
        return (200..<300).contains(code?.statusCode ?? 0)
    }

    // MARK: JSON helpers. ponytail: untyped walk instead of Codable models for YouTube's renderer tree

    static func find(_ key: String, in node: Any) -> [[String: Any]] {
        if let d = node as? [String: Any] {
            if let hit = d[key] as? [String: Any] { return [hit] }
            return d.values.flatMap { find(key, in: $0) }
        }
        if let a = node as? [Any] { return a.flatMap { find(key, in: $0) } }
        return []
    }

    static func runs(_ node: Any?) -> [String] {
        ((node as? [String: Any])?["runs"] as? [[String: Any]])?.compactMap { $0["text"] as? String } ?? []
    }

    static func text(_ node: Any?) -> String? {
        if let s = (node as? [String: Any])?["simpleText"] as? String { return s }
        let r = runs(node)
        return r.isEmpty ? nil : r.joined()
    }

    static func thumbnail(_ node: Any?) -> URL? {
        let thumbs = find("thumbnails", inArrayOf: node)
        return (thumbs.last?["url"] as? String).flatMap(URL.init(string:))
    }

    static func find(_ key: String, inArrayOf node: Any?) -> [[String: Any]] {
        if let d = node as? [String: Any] {
            if let a = d[key] as? [[String: Any]] { return a }
            for v in d.values { let r = find(key, inArrayOf: v); if !r.isEmpty { return r } }
        }
        return []
    }

    static func song(fromListItem r: [String: Any]) -> Song? {
        let item = r["playlistItemData"] as? [String: Any]
        guard let id = item?["videoId"] as? String else { return nil }
        let cols = columns(r)
        let title = cols.first.flatMap { text($0) } ?? ""
        // Search: second column reads "Artist • Album • 3:45". Playlists: just the artist, duration in a fixed column
        let parts = cols.count > 1 ? byline(text(cols[1]) ?? "") : []
        let fixed = (r["fixedColumns"] as? [[String: Any]])?.first?["musicResponsiveListItemFixedColumnRenderer"] as? [String: Any]
        let duration = text(fixed?["text"]) ?? parts.last.flatMap { $0.contains(":") ? $0 : nil }
        var song = Song(id: id, title: title, artist: parts.first ?? "", thumbnail: thumbnail(r["thumbnail"]), duration: duration)
        song.setVideoId = item?["playlistSetVideoId"] as? String
        song.link(cols.flatMap(browseIds))
        return song
    }

    /// A list row's columns, the text node of each
    static func columns(_ r: [String: Any]) -> [[String: Any]] {
        (r["flexColumns"] as? [[String: Any]])?.map {
            ($0["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any] ?? [:]
        } ?? []
    }

    /// "Song • Artist • Album" to its parts, without the type label unfiltered results start with
    static func byline(_ s: String) -> [String] {
        let parts = s.components(separatedBy: " • ")
        return ["Song", "Video", "Episode"].contains(parts.first ?? "") ? Array(parts.dropFirst()) : parts
    }

    /// The pages a text's runs link to (artists, albums)
    static func browseIds(_ node: Any?) -> [String] {
        ((node as? [String: Any])?["runs"] as? [[String: Any]] ?? []).compactMap {
            (($0["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String
        }
    }
}

extension Song {
    mutating func link(_ browseIds: [String]) {
        artistId = browseIds.first { $0.hasPrefix("UC") }
        albumId = browseIds.first { $0.hasPrefix("MPREb") }
    }
}
