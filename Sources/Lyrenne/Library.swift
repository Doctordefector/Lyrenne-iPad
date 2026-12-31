// The app runs on iPad and iPhone only. Anywhere else (swift test on a Mac or on Linux) this file
// is empty, so the package still builds there and the core tests can run.
#if canImport(UIKit)
import PhotosUI
import Security
import SwiftUI
import WebKit
import LyrenneCore

/// Signed-in state. The cookie lives in the Keychain and is refreshed on every launch,
/// like desktop's AuthManager, so the session doesn't quietly die after a few weeks.
@MainActor @Observable
final class Session {
    var signedIn = false
    var message: String?

    init() {
        InnerTube.cookie = Keychain.cookie
        signedIn = InnerTube.cookie != nil
        if signedIn { Task { await refresh() } }
    }

    func refresh() async {
        switch await InnerTube.refreshSession() {
        case true?:
            Keychain.cookie = InnerTube.cookie // rotated cookies
            signedIn = true
            message = nil
        case false?:
            signOut()
            message = "Your YouTube session expired. Sign in again to see your library."
        case nil:
            break // offline: keep the stored login
        }
    }

    func signIn(cookie: String) async {
        InnerTube.cookie = cookie
        await refresh()
        if !signedIn { message = "Sign-in didn't complete. Try again." }
    }

    func signOut() {
        InnerTube.cookie = nil
        InnerTube.dataSyncId = nil
        Keychain.cookie = nil
        signedIn = false
    }
}

enum Keychain {
    private static var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "lyrenne.youtube.cookie"] }

    static var cookie: String? {
        get {
            var item: CFTypeRef?
            let q = query.merging([kSecReturnData as String: true]) { $1 }
            guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let newValue else { return }
            let q = query.merging([
                kSecValueData as String: Data(newValue.utf8),
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            ]) { $1 }
            SecItemAdd(q as CFDictionary, nil)
        }
    }
}

/// Google's sign-in page, the same flow as upstream Android's LoginScreen: once it lands on
/// music.youtube.com, the youtube.com cookies are the session.
struct LoginWebView: UIViewRepresentable {
    let onCookie: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCookie: onCookie) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent() // a fresh sign-in every time; the Keychain keeps the result
        let web = WKWebView(frame: .zero, configuration: config)
        // Google refuses sign-in from user agents that look like an embedded view
        web.customUserAgent = "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: URL(string: "https://accounts.google.com/ServiceLogin?continue=https%3A%2F%2Fmusic.youtube.com")!))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onCookie: (String) -> Void
        var done = false
        init(onCookie: @escaping (String) -> Void) { self.onCookie = onCookie }

        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
            guard !done, web.url?.host == "music.youtube.com" else { return }
            web.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                let yt = cookies.filter { $0.domain.hasSuffix("youtube.com") }
                guard !self.done, yt.contains(where: { $0.name == "SAPISID" }) else { return }
                self.done = true
                self.onCookie(yt.map { "\($0.name)=\($0.value)" }.joined(separator: "; "))
            }
        }
    }
}

/// The signed-in library: its playlists, which songs are liked, and playlists' songs as last
/// loaded whole this session. Edits show at once and are put back if YouTube refuses them:
/// unlike desktop there's no local database here to keep a refused edit in.
@MainActor @Observable
final class LibraryStore {
    var playlists: [Playlist] = []
    var liked: Set<String> = []
    var songs: [String: [Song]] = [:]
    var loading = false
    /// The last edit YouTube refused, shown as an alert
    var error: String?

    /// Playlists a song can go into. ponytail: includes saved playlists of other people, which
    /// YouTube refuses edits to (the alert says so); the library listing doesn't mark ownership.
    var editable: [Playlist] { playlists.filter { $0.id != Playlist.likedSongs.id } }

    func load() async {
        loading = true
        if let found = try? await InnerTube.libraryPlaylists() { playlists = found.map(withFreshCover) }
        loading = false
        // Liked songs whole, so every song row knows its heart. Several pages on a big library,
        // which is fine here: nothing waits on it.
        if let likes = try? await InnerTube.playlistSongs(Playlist.likedSongs.id) {
            songs[Playlist.likedSongs.id] = likes
            liked = Set(likes.map(\.id))
        }
    }

    func clear() { playlists = []; liked = []; songs = [:] }

    func toggleLike(_ song: Song) async {
        let like = !liked.contains(song.id)
        setLiked(like, song)
        if !(await edit(like ? "like the song" : "remove the like", { try await InnerTube.setLiked(song.id, like) })) { setLiked(!like, song) }
    }

    private func setLiked(_ like: Bool, _ song: Song) {
        if like { liked.insert(song.id); songs[Playlist.likedSongs.id]?.insert(song, at: 0) }
        else { liked.remove(song.id); songs[Playlist.likedSongs.id]?.removeAll { $0.id == song.id } }
    }

    func add(_ song: Song, to playlist: Playlist) async {
        // Reloaded on next open rather than appended: the added entry's setVideoId (needed to
        // remove it again) only comes from YouTube's listing
        if await edit("add it to \(playlist.title)", { try await InnerTube.addToPlaylist(playlist.id, song.id) }) { songs[playlist.id] = nil }
    }

    /// Out of Liked songs means unliking it
    func remove(_ song: Song, from playlist: Playlist) async {
        if playlist.id == Playlist.likedSongs.id { if liked.contains(song.id) { await toggleLike(song) }; return }
        let before = songs[playlist.id]
        songs[playlist.id]?.removeAll { $0.setVideoId == song.setVideoId }
        if !(await edit("remove it from \(playlist.title)", { try await InnerTube.removeFromPlaylist(playlist.id, song) })) { songs[playlist.id] = before }
    }

    func create(_ title: String, with song: Song?) async {
        await edit("create \(title)") {
            let id = try await InnerTube.createPlaylist(title, videoIds: song.map { [$0.id] } ?? [])
            // Under Liked songs, where YouTube lists a new playlist too
            playlists.insert(Playlist(id: id, title: title, subtitle: "Playlist", thumbnail: nil), at: min(1, playlists.count))
        }
    }

    /// A playlist made elsewhere in the app (a saved mix): listed under Liked songs, where
    /// YouTube lists a new playlist too
    func added(_ id: String, title: String) {
        guard !playlists.contains(where: { $0.id == id }) else { return }
        playlists.insert(Playlist(id: id, title: title, subtitle: "Playlist", thumbnail: nil), at: min(1, playlists.count))
    }

    /// Covers changed here. YouTube's listing can carry the old one for about two minutes.
    @ObservationIgnored private var coverChanged: [String: (url: URL?, at: Date)] = [:]
    /// Playlists whose cover is on its way to YouTube
    var savingCover: Set<String> = []

    /// A playlist's own cover, or nil to go back to the one made from its songs. Shown once
    /// YouTube took it.
    func setCover(_ playlist: Playlist, jpeg: Data?) async {
        guard savingCover.insert(playlist.id).inserted else { return } // one change at a time
        defer { savingCover.remove(playlist.id) }
        await edit(jpeg == nil ? "remove the cover" : "change the cover") {
            let url = if let jpeg { try await InnerTube.setCover(playlist.id, jpeg: jpeg) } else { try await InnerTube.removeCover(playlist.id) }
            coverChanged[playlist.id] = (url, .now)
            // The answer usually carries the new cover; when it doesn't, the library does
            if url == nil, let found = try? await InnerTube.libraryPlaylists() { playlists = found }
            playlists = playlists.map(withFreshCover)
        }
    }

    private func withFreshCover(_ p: Playlist) -> Playlist {
        guard let c = coverChanged[p.id], let url = c.url, c.at.timeIntervalSinceNow > -120 else { return p }
        return Playlist(id: p.id, title: p.title, subtitle: p.subtitle, thumbnail: url)
    }

    func delete(_ playlist: Playlist) async -> Bool {
        guard await edit("delete \(playlist.title)", { try await InnerTube.deletePlaylist(playlist.id) }) else { return false }
        playlists.removeAll { $0.id == playlist.id }
        songs[playlist.id] = nil
        return true
    }

    @discardableResult
    private func edit(_ what: String, _ change: () async throws -> Void) async -> Bool {
        do { try await change(); return true } catch {
            self.error = "Couldn't \(what): \(error.localizedDescription)"
            return false
        }
    }
}

/// Browsing pages that aren't a playlist or an item
enum Screen: Hashable { case downloads, together }

extension View {
    /// Google's sign-in in a sheet; the session takes the cookie it ends with
    func signInSheet(isPresented: Binding<Bool>) -> some View { modifier(SignInSheet(isPresented: isPresented)) }
}

private struct SignInSheet: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(Session.self) private var session

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            NavigationStack {
                LoginWebView { cookie in
                    Task { @MainActor in
                        isPresented = false
                        await session.signIn(cookie: cookie)
                    }
                }
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Sign in").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Cancel") { isPresented = false } }
            }
        }
    }
}

struct LibraryView: View {
    enum Part: String { case liked = "Liked", playlists = "Playlists", downloads = "Downloads" }

    @Environment(Session.self) private var session
    @Environment(LibraryStore.self) private var library
    @Environment(DownloadStore.self) private var downloads
    @Environment(Player.self) private var player
    @Environment(Nav.self) private var nav
    @State private var section = Part.playlists
    @State private var showLogin = false
    @State private var naming = false
    @State private var newName = ""
    @State private var showSettings = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        // Downloads stay reachable signed in or not: they're what plays offline
        let shown = session.signedIn ? section : .downloads
        VStack(alignment: .leading, spacing: 8) {
            header
            if !session.signedIn { hero }
            pills(shown)
            switch shown {
            case .liked: liked
            case .playlists: playlists
            case .downloads: DownloadsView()
            }
        }
        .glowPage()
        .newPlaylistAlert(isPresented: $naming, name: $newName) { await library.create($0, with: nil) }
        .signInSheet(isPresented: $showLogin)
        .sheet(isPresented: $showSettings) { SettingsSheet() }
    }

    private var header: some View {
        HStack {
            Text("Library").lyrenneType(.headline).foregroundStyle(Color.lyOnSurface)
            Spacer()
            // No rail on an iPhone or a narrow split, so Settings opens from here
            if sizeClass == .compact {
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.gold)
                        .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                }
                .accessibilityLabel("Settings")
            }
            if session.signedIn {
                Button { naming = true } label: {
                    Image(systemName: "plus").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.gold)
                        .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                }
                .accessibilityLabel("New playlist")
            }
        }
        .padding(.horizontal, LyrenneTokens.gutter)
        .padding(.top, 16)
    }

    /// Signed out: what signing in brings, on a bronze-tinted card
    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "music.note.house.fill").font(.system(size: 28)).foregroundStyle(Color.gold)
            Text("Your library lives here").lyrenneType(.section).foregroundStyle(Color.lyOnSurface)
            Text(session.message ?? "Sign in with your Google account to bring your liked songs and playlists, and to save mixes to YouTube Music.")
                .lyrenneType(.body).foregroundStyle(Color.lyOnSurface.opacity(0.75))
            Button { showLogin = true } label: {
                Text("Sign in").lyrenneType(.titleM).foregroundStyle(Color.onGold)
                    .padding(.horizontal, 24).frame(height: LyrenneTokens.touch)
                    .background(Color.gold, in: .capsule)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ArtPalette.bronze.lyricsCard, in: .rect(cornerRadius: LyrenneTokens.radiusSheet))
        .padding(.horizontal, LyrenneTokens.gutter)
        .padding(.vertical, 8)
    }

    private func pills(_ shown: Part) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if session.signedIn {
                    Pill(title: "Liked", icon: "heart.fill", selected: shown == .liked) { section = .liked }
                    Pill(title: "Playlists", selected: shown == .playlists) { section = .playlists }
                }
                Pill(title: "Downloads", icon: "arrow.down.circle.fill", selected: shown == .downloads) { section = .downloads }
                Menu {
                    Button("Listen Together", systemImage: "person.2.fill") { nav.path.append(Screen.together) }
                } label: {
                    HStack(spacing: 6) {
                        Text("More").lyrenneType(.label)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    }
                    .padding(.horizontal, 16).frame(height: 36)
                    .foregroundStyle(Color.lyOnSurface)
                    .background(Color.lyGlass, in: .capsule)
                    .padding(.vertical, 6)
                }
            }
            .padding(.horizontal, LyrenneTokens.gutter)
        }
        .scrollIndicators(.hidden)
        .animation(.snappy, value: shown)
    }

    private var liked: some View {
        let songs = library.songs[Playlist.likedSongs.id] ?? []
        return List {
            if !songs.isEmpty {
                HStack(spacing: 16) {
                    PlayButton(playing: false, size: 48) { player.play(songs, at: 0) }
                    RoundIconButton(icon: "shuffle", label: "Shuffle") { player.playShuffled(songs) }
                    Text("\(songs.count) songs").lyrenneType(.secondary).foregroundStyle(Color.lyOnSurfaceVariant)
                }
                .padding(.vertical, 4)
                .libraryRow()
            }
            ForEach(Array(songs.enumerated()), id: \.offset) { i, song in
                Button { player.play(songs, at: i) } label: { SongRow(song: song) }
                    .buttonStyle(.plain)
                    .songActions(song)
                    .swipeActions {
                        Button("Remove like", systemImage: "heart.slash", role: .destructive) {
                            Task { await library.remove(song, from: .likedSongs) }
                        }
                    }
                    .libraryRow()
            }
            Credit().libraryRow()
        }
        .libraryList()
        .overlay {
            if library.songs[Playlist.likedSongs.id] == nil { ProgressView() }
            else if songs.isEmpty { ContentUnavailableView("No liked songs yet", systemImage: "heart") }
        }
        .refreshable { await library.load() }
    }

    private var playlists: some View {
        List {
            ForEach(library.playlists.filter { $0.id != Playlist.likedSongs.id }) { p in
                NavigationLink(value: p) { ItemRow(item: .playlist(p)) }
                    .libraryRow()
            }
            Credit().libraryRow()
        }
        .libraryList()
        .overlay { if library.loading && library.playlists.isEmpty { ProgressView() } }
        .refreshable { await library.load() }
    }
}

/// The credit, at the foot of Library
struct Credit: View {
    var body: some View {
        Link("Made by Andrei with love <3", destination: URL(string: "https://github.com/Doctordefector")!)
            .lyrenneType(.label).foregroundStyle(Color.lyOnSurfaceVariant.opacity(0.7))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
    }
}

extension View {
    /// A list row on the page's own background, inset by the gutter, without separators
    func libraryRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: LyrenneTokens.gutter, bottom: 0, trailing: LyrenneTokens.gutter))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    func libraryList() -> some View {
        listStyle(.plain).scrollContentBackground(.hidden)
    }

    /// Asks for a playlist's name, then hands it to [create]
    func newPlaylistAlert(isPresented: Binding<Bool>, name: Binding<String>, create: @escaping (String) async -> Void) -> some View {
        alert("New playlist", isPresented: isPresented) {
            TextField("Name", text: name)
            Button("Create") {
                let title = name.wrappedValue.trimmingCharacters(in: .whitespaces)
                name.wrappedValue = ""
                if !title.isEmpty { Task { await create(title) } }
            }
            Button("Cancel", role: .cancel) { name.wrappedValue = "" }
        }
    }
}

/// An album or playlist: the art-tint header, then its songs (numbered on an album)
struct PlaylistView: View {
    let playlist: Playlist
    var numbered = false
    @Environment(Player.self) private var player
    @Environment(DownloadStore.self) private var downloads
    @Environment(LibraryStore.self) private var library
    @Environment(Palettes.self) private var palettes
    @Environment(\.dismiss) private var dismiss
    /// The pages so far, while a first load is still arriving
    @State private var partial: [Song] = []
    @State private var loading = true
    @State private var confirmDelete = false
    @State private var headerY: CGFloat = 0
    @State private var headerRest: CGFloat?

    /// The whole playlist once loaded (kept in the library, so edits show here), else the pages so far
    private var songs: [Song] { library.songs[playlist.id] ?? partial }
    /// In the library: removing songs and deleting it are offered. Albums and playlists opened
    /// from Home or search aren't.
    private var inLibrary: Bool { library.playlists.contains { $0.id == playlist.id } }
    /// The cover, or the first song's for playlists listed without one (Liked songs)
    private var art: URL? { cover ?? songs.first?.thumbnail }
    /// The library's copy first: a cover changed on this page shows at once
    private var cover: URL? { library.playlists.first { $0.id == playlist.id }?.thumbnail ?? playlist.thumbnail }
    @State private var choosingCover = false
    @State private var picked: PhotosPickerItem?
    @State private var picture: CoverPicture?

    var body: some View {
        List {
            header
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { y in
                    // Measured against where it first rests, so it is 0 there and negative scrolled up
                    if headerRest == nil { headerRest = y }
                    headerY = y - (headerRest ?? y)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            ForEach(Array(songs.enumerated()), id: \.offset) { i, song in
                Button { player.play(songs, at: i, from: playlist.id) } label: { SongRow(song: song, number: numbered ? i + 1 : nil) }
                    .buttonStyle(.plain)
                    .songActions(song)
                    .swipeActions {
                        if inLibrary {
                            Button(playlist.id == Playlist.likedSongs.id ? "Remove like" : "Remove", systemImage: "minus.circle", role: .destructive) {
                                partial.removeAll { $0.id == song.id && $0.setVideoId == song.setVideoId }
                                Task { await library.remove(song, from: playlist) }
                            }
                        }
                    }
                    .libraryRow()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background { CollectionBackdrop(tint: palettes.palette(for: art).header, offset: headerY) }
        .overlay {
            if loading && songs.isEmpty { ProgressView().padding(.top, 320) }
            else if !loading && songs.isEmpty { ContentUnavailableView("Empty playlist", systemImage: "music.note.list").padding(.top, 320) }
        }
        .collectionBar(title: playlist.title, collapsed: headerY < -300)
        .task(id: art) { await palettes.load(art) }
        .photosPicker(isPresented: $choosingCover, selection: $picked, matching: .images)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil // so the same picture can be picked again
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = await CoverPicture.read(data) { picture = CoverPicture(image: image) }
                else { library.error = "Lyrenne can't read that picture. Try another one." }
            }
        }
        .sheet(item: $picture) { p in
            CoverEditor(image: p.image) { jpeg in Task { await library.setCover(playlist, jpeg: jpeg) } }
        }
        .confirmationDialog("Delete \(playlist.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete playlist", role: .destructive) { Task { if await library.delete(playlist) { dismiss() } } }
        } message: {
            Text("It's deleted from YouTube Music too.")
        }
        .task {
            // Opened before this session: shown at once, then swapped for a fresh copy when that
            // has loaded whole. First time: filled in page by page as YouTube sends them.
            // ponytail: memory only, so a relaunch loads again; persist it if that bites
            if library.songs[playlist.id] != nil {
                loading = false
                if let fresh = try? await InnerTube.playlistSongs(playlist.id) { library.songs[playlist.id] = fresh }
                return
            }
            let player = player, library = library, id = playlist.id
            let loader = Task {
                var all: [Song] = []
                do {
                    for try await page in InnerTube.playlistPages(id) {
                        all += page; partial = all; loading = false
                        player.extend(with: page, from: id) // started before it had all loaded
                    }
                    // Left before the last page: don't keep a partial list as if it were the playlist
                    if !Task.isCancelled { library.songs[id] = all }
                } catch {}
                loading = false
            }
            // Leaving the page stops the loading, unless this playlist is what is playing: the
            // queue, and shuffle with it, wants all of it
            await withTaskCancellationHandler { await loader.value } onCancel: {
                Task { @MainActor in if player.source != id { loader.cancel() } }
            }
        }
    }

    /// Artist, song count and length, under the title
    private var meta: String {
        var parts: [String] = []
        if !playlist.subtitle.isEmpty && playlist.subtitle != "Playlist" { parts.append(playlist.subtitle) }
        if !loading || !songs.isEmpty { parts.append("\(songs.count) songs") }
        if !loading, let length = totalLength(songs) { parts.append(length) }
        return parts.joined(separator: " · ")
    }

    private var header: some View {
        CollectionHeader(art: art, icon: playlist.id == Playlist.likedSongs.id ? "heart.fill" : "music.note.list",
                         title: playlist.title, meta: meta) {
            HStack(spacing: 20) {
                PlayButton(playing: false, size: 56) { player.play(songs, at: 0, from: playlist.id) }
                    .disabled(songs.isEmpty)
                RoundIconButton(icon: "shuffle", label: "Shuffle") { player.playShuffled(songs, from: playlist.id) }
                    .disabled(songs.isEmpty)
                RoundIconButton(icon: "arrow.down.circle", label: "Download all") { downloads.download(songs) }
                    .disabled(songs.isEmpty)
                if inLibrary && playlist.id != Playlist.likedSongs.id {
                    Menu {
                        Button("Change cover", systemImage: "photo") { choosingCover = true }
                        if InnerTube.isCustomCover(cover) {
                            Button("Remove cover", systemImage: "arrow.uturn.backward") { Task { await library.setCover(playlist, jpeg: nil) } }
                        }
                        Button("Delete playlist", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } label: {
                        Group {
                            if library.savingCover.contains(playlist.id) { ProgressView() }
                            else { Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold)) }
                        }
                        .foregroundStyle(Color.lyOnSurface)
                        .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                        .background(Color.lyContainer.opacity(0.7), in: .circle)
                    }
                    .disabled(library.savingCover.contains(playlist.id))
                    .accessibilityLabel("More")
                }
            }
        }
    }
}
#endif
