// The app runs on iPad and iPhone only. Anywhere else (swift test on a Mac or on Linux) this file
// is empty, so the package still builds there and the core tests can run.
#if canImport(UIKit)
import SwiftUI
import LyrenneCore

/// The browsing column's navigation stack, so the player and song menus can open an artist or album
@MainActor @Observable
final class Nav {
    var path = NavigationPath()
    func open(_ item: Item) { path.append(item) }
}

extension Song {
    var artistPage: Item? { artistId.map { .artist(Playlist(id: $0, title: artist, subtitle: "", thumbnail: nil)) } }
    var albumPage: Item? { albumId.map { .album(Playlist(id: $0, title: title, subtitle: "", thumbnail: thumbnail)) } }
}

/// The home feed, kept across tab switches. Loaded again when the account changes.
@MainActor @Observable
final class HomeFeed {
    var shelves: [Shelf] = []
    var loading = false
    var failed = false

    /// The first page and up to four more, like desktop's five, shown as each arrives
    func load() async {
        loading = true; failed = false
        var all: [Shelf] = []
        var token: String?
        do {
            for _ in 0..<5 {
                let page = try await InnerTube.home(continuation: token)
                all += page.shelves
                shelves = all
                guard let next = page.next else { break }
                token = next
            }
        } catch {}
        // Offline, or an empty answer (a dead session's): say so instead of spinning
        failed = all.isEmpty
        loading = false
    }
}

struct HomeView: View {
    @Environment(HomeFeed.self) private var feed
    @Environment(MixStore.self) private var mix
    @Environment(LibraryStore.self) private var library
    @Environment(Session.self) private var session
    @State private var showMix = false
    @State private var showLogin = false
    @State private var showSettings = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LyrenneTokens.sectionGap) {
                header
                chips
                if let first = feed.shelves.first {
                    QuickGrid(shelf: first)
                    ForEach(Array(feed.shelves.dropFirst().enumerated()), id: \.offset) { ShelfView(shelf: $0.element) }
                } else if !feed.failed {
                    skeleton
                }
            }
            .padding(.vertical, 20)
        }
        .scrollIndicators(.hidden)
        .glowPage()
        .refreshable { await feed.load() }
        .sheet(isPresented: $showMix) { MixSheet() }
        .sheet(isPresented: $showSettings) { SettingsSheet() }
        .signInSheet(isPresented: $showLogin)
        .task {
            // LYRENNE_MIX=Balanced (a blend's name): open Mix and build one (CI screenshots)
            guard let demo = ProcessInfo.processInfo.environment["LYRENNE_MIX"], mix.mix == nil, !mix.building else { return }
            mix.blend = MixBlend(rawValue: demo) ?? .balanced
            mix.make(liked: library.songs[Playlist.likedSongs.id])
            showMix = true
        }
        .overlay {
            if feed.shelves.isEmpty && feed.failed {
                ContentUnavailableView {
                    Label("Couldn't load Home", systemImage: "wifi.exclamationmark")
                } actions: {
                    Button("Try again", systemImage: "arrow.clockwise") { Task { await feed.load() } }
                        .buttonStyle(.lySecondary)
                }
            }
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text(greeting).lyrenneType(sizeClass == .compact ? .headline : .display).foregroundStyle(Color.lyOnSurface).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 12)
            // Signed in, the account lives in Settings (the lyre); signed out, a way in
            if !session.signedIn {
                Button("Sign in", systemImage: "person.crop.circle") { showLogin = true }
                    .buttonStyle(LyrenneButtonStyle(kind: .secondary, compact: sizeClass == .compact))
            }
            // No rail on an iPhone or a narrow split, so Settings opens from here
            if sizeClass == .compact {
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.gold)
                        .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                }
                .buttonStyle(.plain)
                .padding(.trailing, -12) // the icon, not its touch area, lines up with the gutter
                .accessibilityLabel("Settings")
            }
        }
        .padding(.horizontal, LyrenneTokens.gutter)
    }

    /// Mix sits where the mood chips go: always there, before the feed loads and when it doesn't
    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Pill(title: "Mix", icon: "sparkles", selected: true) { showMix = true }
                Text(sizeClass == .compact ? "40 songs, known and new" : "Songs you know and songs you don't, 40 at a time")
                    .lyrenneType(.secondary).foregroundStyle(Color.lyOnSurfaceVariant).lineLimit(1)
                    .padding(.leading, 4)
            }
            .padding(.horizontal, LyrenneTokens.gutter)
        }
        .scrollIndicators(.hidden)
    }

    private var skeleton: some View {
        VStack(alignment: .leading, spacing: LyrenneTokens.sectionGap) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(0..<8, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: LyrenneTokens.radiusTile).fill(Color.lyGlass).frame(height: 60).shimmer()
                }
            }
            .padding(.horizontal, LyrenneTokens.gutter)
            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    Capsule().fill(Color.lyGlassHigh).frame(width: 180, height: 18).padding(.horizontal, LyrenneTokens.gutter).shimmer()
                    ScrollView(.horizontal) {
                        HStack(spacing: LyrenneTokens.shelfGap) { ForEach(0..<4, id: \.self) { _ in SkeletonCard() } }
                            .padding(.horizontal, LyrenneTokens.gutter)
                    }
                    .scrollDisabled(true)
                    .scrollIndicators(.hidden)
                }
            }
        }
        .accessibilityLabel("Loading")
    }
}

/// Home's first section: 2 columns by 4 rows of compact tiles. A song plays with its shelf as the queue.
struct QuickGrid: View {
    let shelf: Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: shelf.title) { MoreLink(more: shelf.more) }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(Array(shelf.items.prefix(8).enumerated()), id: \.offset) { _, item in
                    ItemLink(item, in: shelf.items) { QuickTile(item: item) }
                }
            }
            .padding(.horizontal, LyrenneTokens.gutter)
        }
    }
}

/// "More" in gold, when the shelf links its whole list
struct MoreLink: View {
    let more: Playlist?

    var body: some View {
        if let more {
            NavigationLink(value: Item.playlist(more)) {
                Text("More").lyrenneType(.titleM).foregroundStyle(Color.gold)
            }
            .buttonStyle(.plain)
        }
    }
}

/// A titled row of tiles
struct ShelfView: View {
    let shelf: Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: shelf.title) { MoreLink(more: shelf.more) }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: LyrenneTokens.shelfGap) {
                    ForEach(Array(shelf.items.enumerated()), id: \.offset) { _, item in
                        ItemLink(item, in: shelf.items) { ItemCard(item: item) }
                    }
                }
                .padding(.horizontal, LyrenneTokens.gutter)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// A song plays, with the songs after it in [items]; anything else opens its page
struct ItemLink<Label: View>: View {
    let item: Item
    let items: [Item]
    let label: Label
    @Environment(Player.self) private var player

    init(_ item: Item, in items: [Item], @ViewBuilder label: () -> Label) {
        self.item = item; self.items = items; self.label = label()
    }

    var body: some View {
        if let song = item.song {
            Button { player.play(song, in: items) } label: { label }
                .buttonStyle(.plain)
                .songActions(song)
        } else {
            NavigationLink(value: item) { label }.buttonStyle(.plain)
        }
    }
}

/// Where an Item NavigationLink goes
struct ItemPage: View {
    let item: Item

    var body: some View {
        switch item {
        case .artist(let p): ArtistView(artist: p)
        case .album(let p): PlaylistView(playlist: p, numbered: true)
        case .playlist(let p): PlaylistView(playlist: p)
        case .song: EmptyView()
        }
    }
}

// MARK: Collections (album, playlist, artist)

/// Art 220 centred (round for artists), the title, a meta line, then the actions
struct CollectionHeader<Actions: View>: View {
    let art: URL?
    var round = false
    var icon = "music.note.list"
    let title: String
    let meta: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 18) {
            Cover(url: sized(art, 600), icon: icon)
                .font(.system(size: 56))
                .frame(width: 220, height: 220)
                .clipShape(round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: LyrenneTokens.radiusTile)))
                .artShadow()
            VStack(spacing: 6) {
                Text(title).lyrenneType(.headline).foregroundStyle(Color.lyOnSurface)
                    .multilineTextAlignment(.center).lineLimit(3)
                if !meta.isEmpty {
                    Text(meta).lyrenneType(.secondary).foregroundStyle(Color.lyOnSurfaceVariant)
                        .multilineTextAlignment(.center).lineLimit(2)
                }
            }
            actions
        }
        .padding(.top, 20)
        .padding(.bottom, 12)
        .padding(.horizontal, LyrenneTokens.gutter)
        .frame(maxWidth: .infinity)
    }
}

/// A round icon button for the collection actions: Shuffle, Download, more
struct RoundIconButton: View {
    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.gold)
                .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                .background(Color.lyGlassHigh, in: .circle)
                .overlay(Circle().strokeBorder(Color.gold.opacity(0.32), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The art-tint gradient behind a collection's header: the cover's hue at the top, fading into the
/// page's glow over 360 below the bar, and moving up with the header as it scrolls away
struct CollectionBackdrop: View {
    let tint: Color
    /// The header's top, relative to where it rests; negative once scrolled
    let offset: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            GlowBackground()
            LinearGradient(colors: [tint, tint.opacity(0.55), tint.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 360 + 100) // 100: about the status and navigation bars above the header
                .offset(y: min(0, offset))
                .id(tint)
                .transition(.opacity)
        }
        .animation(LyrenneTokens.tintFade, value: tint)
        .ignoresSafeArea()
    }
}

extension View {
    /// A pushed page's top bar: see-through over the header, then the title on the surface once
    /// the header has scrolled away
    func collectionBar(title: String, collapsed: Bool) -> some View {
        navigationTitle(collapsed ? title : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.lySurface, for: .navigationBar)
            .toolbarBackground(collapsed ? .visible : .hidden, for: .navigationBar)
    }
}

struct ArtistView: View {
    let artist: Playlist
    @Environment(Player.self) private var player
    @Environment(Palettes.self) private var palettes
    @State private var page: ArtistPage?
    @State private var failed = false
    @State private var headerY: CGFloat = 0
    @State private var headerRest: CGFloat?

    var body: some View {
        let art = page?.thumbnail ?? artist.thumbnail
        ScrollView {
            VStack(alignment: .leading, spacing: LyrenneTokens.sectionGap) {
                header
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { y in
                    // Measured against where it first rests, so it is 0 there and negative scrolled up
                    if headerRest == nil { headerRest = y }
                    headerY = y - (headerRest ?? y)
                }
                ForEach(Array((page?.shelves ?? []).enumerated()), id: \.offset) { ShelfView(shelf: $0.element) }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background { CollectionBackdrop(tint: palettes.palette(for: art).header, offset: headerY) }
        .collectionBar(title: page?.title ?? artist.title, collapsed: headerY < -300)
        .task(id: art) { await palettes.load(art) }
        .overlay {
            if page == nil { if failed { ContentUnavailableView("Couldn't load \(artist.title)", systemImage: "wifi.exclamationmark") } else { ProgressView() } }
        }
        .task {
            guard page == nil else { return }
            do { page = try await InnerTube.artist(artist.id) } catch { failed = true }
        }
    }

    private var header: some View {
        // Top songs is the first shelf; Play starts them and autoplay carries on from there
        let top = page?.shelves.first?.items.compactMap(\.song) ?? []
        return CollectionHeader(art: page?.thumbnail ?? artist.thumbnail, round: true, icon: "person.fill",
                                title: page?.title ?? artist.title, meta: top.isEmpty ? "" : "Artist") {
            HStack(spacing: 20) {
                PlayButton(playing: false, size: 56) { player.play(top, at: 0) }
                RoundIconButton(icon: "shuffle", label: "Shuffle") { player.play(top.shuffled(), at: 0) }
            }
            .disabled(top.isEmpty)
            .opacity(top.isEmpty ? 0.5 : 1)
        }
    }
}
#endif
