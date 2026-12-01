// The app is iPad only. Anywhere else (swift test on a Mac or on Linux) this file is empty, so
// the package still builds there and the core tests can run.
#if canImport(UIKit)
import SwiftUI
import LyrenneCore

/// The lyrics as they stand right now: the lines, whether they're timed, and the line being sung
@MainActor
func lyricsNow(_ player: Player, at time: TimeInterval? = nil) -> (lines: [LyricLine], synced: Bool, active: Int?) {
    // Only blank lines (an instrumental's "♪") counts as none
    let lines = player.lyrics.allSatisfy { $0.text.isEmpty } ? [] : player.lyrics
    // Last line whose time has passed; plain lyrics are all at 0, so none highlights.
    // A positive offset runs the lyrics ahead of the song by that much.
    let synced = lines.contains { $0.time > 0 }
    let now = (time ?? player.time) + player.lyricsOffset
    return (lines, synced, synced ? lines.lastIndex { $0.time <= now } : nil)
}

extension View {
    /// The cover's shared move between the player and full-screen lyrics; a plain cross-fade under Reduce Motion
    @ViewBuilder func heroArt(_ namespace: Namespace.ID, enabled: Bool) -> some View {
        if enabled { matchedGeometryEffect(id: "art", in: namespace) } else { self }
    }
}

/// Now Playing over the art-tint backdrop, top to bottom: bar, cover, title, seek, transport, the
/// live lyrics card and the up next card. One scrolling column; the cover shrinks and fades as
/// the cards come up. A permanent pane on the wide layout, a sheet on the narrow one ([close]).
struct NowPlayingView: View {
    let art: Namespace.ID
    @Binding var showLyrics: Bool
    var close: (() -> Void)?
    var showsUpNext = true
    @Environment(Player.self) private var player
    @Environment(Room.self) private var room
    @Environment(Session.self) private var session
    @Environment(LibraryStore.self) private var library
    @Environment(DownloadStore.self) private var downloads
    @Environment(Nav.self) private var nav
    @Environment(Palettes.self) private var palettes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showQueue = false

    var body: some View {
        let palette = palettes.palette(for: player.current?.thumbnail)
        ZStack {
            Backdrop(palette: palette, playing: player.isPlaying, visible: !showLyrics)
            if let song = player.current {
                GeometryReader { g in
                    let side = max(160, min(g.size.width - 56, 520, g.size.height * 0.36)) // room for the lyrics card in landscape
                    ScrollView {
                        VStack(spacing: 22) {
                            topBar(song)
                            cover(song, side: side)
                            titleRow(song)
                            if let e = player.error { PlayError(details: e) } else { SeekBar() }
                            Transport()
                            LyricsCard(palette: palette) { openLyrics() }
                            if showsUpNext { UpNextCard(showQueue: $showQueue) }
                        }
                        .padding(.horizontal, 28)
                        .padding(.bottom, 32)
                        .frame(maxWidth: 600)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollIndicators(.hidden)
                }
            } else {
                VStack(spacing: 14) {
                    if let close { HStack { closeButton(close); Spacer() }.padding(.horizontal, 20) }
                    Spacer()
                    Image(systemName: "music.note").font(.system(size: 44)).foregroundStyle(Color.gold)
                    Text("Nothing playing").lyrenneType(.section).foregroundStyle(Color.lyOnSurface)
                    Text("Search for a song, or open your library, to start listening.")
                        .lyrenneType(.body).foregroundStyle(Color.lyOnSurfaceVariant).multilineTextAlignment(.center)
                    Spacer()
                }
                .padding(28)
            }
        }
        .sheet(isPresented: $showQueue) {
            NavigationStack {
                QueueView()
                    .navigationTitle("Up next").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { showQueue = false } }
            }
            .presentationBackground(Color.lySurface)
            .tint(.gold)
        }
    }

    private func openLyrics() {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.5, dampingFraction: 0.85)) { showLyrics = true }
    }

    private func closeButton(_ close: @escaping () -> Void) -> some View {
        Button(action: close) {
            Image(systemName: "chevron.down").font(.system(size: 22, weight: .semibold))
                .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.lyOnSurface)
        .accessibilityLabel("Close")
    }

    private func topBar(_ song: Song) -> some View {
        HStack {
            if let close { closeButton(close) } else { Color.clear.frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch) }
            Spacer()
            if case .joined(let code) = room.status {
                Label("Listening together · \(code)", systemImage: "person.2.fill")
                    .lyrenneType(.label).foregroundStyle(Color.gold)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.lyPrimaryContainer, in: .capsule)
            } else {
                Text("Now playing").lyrenneType(.label).foregroundStyle(Color.lyOnSurface.opacity(0.6))
            }
            Spacer()
            Menu {
                Button("Lyrics", systemImage: "quote.bubble") { openLyrics() }
                Button("Queue", systemImage: "list.bullet") { showQueue = true }
                if let artist = song.artistPage { Button("Go to artist", systemImage: "music.mic") { go(artist) } }
                if let album = song.albumPage { Button("Go to album", systemImage: "square.stack") { go(album) } }
                if !downloads.isDownloaded(song.id) && !downloads.isQueued(song.id) {
                    Button("Download", systemImage: "arrow.down.circle") { downloads.download([song]) }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.lyOnSurface)
                    .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                    .contentShape(.rect)
            }
            .accessibilityLabel("More")
        }
    }

    private func go(_ item: Item) {
        nav.open(item)
        close?()
    }

    private func cover(_ song: Song, side: CGFloat) -> some View {
        let shrink = !reduceMotion
        // Smaller while paused, back to full size playing; still while it loads
        let breath: CGFloat = reduceMotion || player.isPlaying || player.duration == 0 ? 1 : 0.94
        return ZStack {
            if !showLyrics {
                SongArt(song: song)
                    .heroArt(art, enabled: !reduceMotion)
                    .transition(.opacity)
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: LyrenneTokens.radiusTile))
        .artShadow()
        .animation(.easeInOut(duration: 0.3), value: song.id)
        .scaleEffect(breath)
        .animation(.easeInOut(duration: 0.4), value: player.isPlaying)
        .visualEffect { content, proxy in
            // Scrolled up past its top: shrink toward the cards and fade
            let top: CGFloat = proxy.frame(in: .scrollView).minY
            let gone: CGFloat = shrink ? min(max(-top / max(proxy.size.height, 1), 0), 1) : 0
            return content.scaleEffect(1 - 0.3 * gone, anchor: .bottom).opacity(Double(1 - gone))
        }
        .onTapGesture { openLyrics() }
        .accessibilityLabel("Cover. Opens the lyrics")
    }

    private func titleRow(_ song: Song) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Marquee(text: song.title, type: .playerTitle).foregroundStyle(Color.lyOnSurface)
                // Opens the artist when the listing linked one
                Button { if let artist = song.artistPage { go(artist) } } label: {
                    Text(song.artist).lyrenneType(.secondary).foregroundStyle(Color.lyOnSurface.opacity(0.7)).lineLimit(1)
                }
                .buttonStyle(.plain)
                .disabled(song.artistPage == nil)
            }
            Spacer(minLength: 0)
            if session.signedIn {
                let liked = library.liked.contains(song.id)
                Button { Task { await library.toggleLike(song) } } label: {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .font(.system(size: LyrenneTokens.icon, weight: .semibold))
                        .foregroundStyle(liked ? Color.gold : Color.lyOnSurface)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(liked ? "Remove like" : "Like")
            }
        }
    }
}

/// One line of text that slides to show its end when it doesn't fit; cut short under Reduce Motion
struct Marquee: View {
    let text: String
    let type: LyrenneType
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var shifted = false

    var body: some View {
        let overflow = max(0, textWidth - boxWidth)
        // The truncated line sets the size; the whole line slides in an overlay, which can't
        // widen the column around it
        Text(text).lyrenneType(type).lineLimit(1)
            .opacity(reduceMotion || overflow <= 1 ? 1 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
            .overlay(alignment: .leading) {
                if !reduceMotion {
                    Text(text).lyrenneType(type).lineLimit(1)
                        .fixedSize()
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
                        .offset(x: shifted ? -overflow : 0)
                        .opacity(overflow > 1 ? 1 : 0)
                }
            }
            .clipped()
            .task(id: "\(text)|\(overflow > 1)|\(reduceMotion)") {
                shifted = false
                guard overflow > 1, !reduceMotion else { return }
                let travel = Double(overflow) / 30 // 30 points a second
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2.5))
                    withAnimation(.linear(duration: travel)) { shifted = true }
                    try? await Task.sleep(for: .seconds(travel + 2))
                    withAnimation(.linear(duration: travel)) { shifted = false }
                    try? await Task.sleep(for: .seconds(travel))
                }
            }
            .accessibilityLabel(text)
    }
}

/// A 4 point track in white at 20%, the played part in onSurface; the thumb shows only while
/// touched. Only a drag seeks, on release: seeking from a binding also fired when the range
/// changed under it at a song switch, sending the new song to the old one's position.
struct SeekBar: View {
    var hairline = false
    @Environment(Player.self) private var player
    @State private var scrub: Double?

    var body: some View {
        let duration = player.duration
        let shown = scrub ?? player.time
        let fraction: CGFloat = duration > 0 ? CGFloat(min(max(shown / duration, 0), 1)) : 0
        let track: CGFloat = hairline ? 2 : 4
        VStack(spacing: hairline ? 4 : 6) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.2)).frame(height: scrub == nil ? track : track + 2)
                    Capsule().fill(Color.lyOnSurface).frame(width: g.size.width * fraction, height: scrub == nil ? track : track + 2)
                    if scrub != nil {
                        Circle().fill(Color.lyOnSurface).frame(width: 14, height: 14)
                            .offset(x: g.size.width * fraction - 7)
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            guard duration > 0 else { return }
                            let x = Double(v.location.x / max(g.size.width, 1))
                            scrub = min(max(x, 0), 1) * duration
                        }
                        .onEnded { _ in
                            if let t = scrub { player.seek(t) }
                            scrub = nil
                        }
                )
                .animation(.easeOut(duration: 0.15), value: scrub == nil)
            }
            .frame(height: 24)
            HStack {
                Text(clockText(shown))
                Spacer()
                Text("-" + clockText(max(duration - shown, 0)))
            }
            .lyrenneType(.label).monospacedDigit()
            .foregroundStyle(Color.lyOnSurface.opacity(0.6))
        }
        .opacity(duration == 0 ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue("\(clockText(shown)) of \(clockText(duration))")
        .accessibilityAdjustableAction { direction in
            guard duration > 0 else { return }
            player.seek(min(max(player.time + (direction == .increment ? 10 : -10), 0), duration))
        }
    }
}

func clockText(_ t: TimeInterval) -> String {
    guard t.isFinite else { return "0:00" }
    return String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
}

/// Shuffle, previous, the gold Play, next, repeat. [compact]: previous, a 56 Play and next only.
struct Transport: View {
    var compact = false
    @Environment(Player.self) private var player

    var body: some View {
        HStack(spacing: 0) {
            if !compact {
                toggleButton("shuffle", active: false, label: "Shuffle upcoming") { player.shuffleUpcoming() }
                Spacer(minLength: 0)
            }
            iconButton("backward.fill", label: "Previous") { player.previous() }
            Spacer(minLength: 0)
            PlayButton(playing: player.isPlaying, size: compact ? 56 : 72,
                       loading: player.duration == 0 && player.error == nil) { player.toggle() }
            Spacer(minLength: 0)
            iconButton("forward.fill", label: "Next") { player.next() }
            if !compact {
                Spacer(minLength: 0)
                toggleButton(player.repeatMode == .one ? "repeat.1" : "repeat", active: player.repeatMode != .off,
                             label: player.repeatMode == .off ? "Repeat off" : player.repeatMode == .all ? "Repeat all" : "Repeat one") {
                    player.repeatMode = switch player.repeatMode { case .off: .all; case .all: .one; case .one: .off }
                }
            }
        }
        .frame(maxWidth: compact ? 280 : .infinity)
    }

    private func iconButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: LyrenneTokens.iconTransport))
                .foregroundStyle(Color.lyOnSurface)
                .frame(width: LyrenneTokens.touch, height: 56)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Gold with a small dot under it while on
    private func toggleButton(_ icon: String, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: LyrenneTokens.icon, weight: .semibold))
                Circle().frame(width: 4, height: 4).opacity(active ? 1 : 0)
            }
            .foregroundStyle(active ? Color.gold : Color.lyOnSurface)
            .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The lyrics on the art-tinted card, as a list of their own: scroll it, tap a line to play from
/// there, and it follows the song again 4 s after the last touch. Only the header opens
/// full-screen lyrics, so a tap meant for a line never leaves the player. Plain lyrics just
/// scroll; no lyrics at all, no card.
struct LyricsCard: View {
    let palette: ArtPalette
    let open: () -> Void
    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var follow = true
    @State private var touchedAt = Date.distantPast

    /// About five lines, the sung one a third of the way down: enough to read ahead, short enough to scroll past
    private static let height: CGFloat = 240
    private static let third = UnitPoint(x: 0.5, y: 1.0 / 3)

    var body: some View {
        let now = lyricsNow(player)
        if !now.lines.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Button(action: open) {
                    HStack {
                        Text("Lyrics").lyrenneType(.label).foregroundStyle(Color.lyOnSurface.opacity(0.7))
                        Spacer()
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.lyOnSurface.opacity(0.7))
                    }
                    .frame(minHeight: 32)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Lyrics")
                .accessibilityHint("Opens full-screen lyrics")
                lines(now)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.lyricsCard, in: .rect(cornerRadius: LyrenneTokens.radiusSheet))
            .clipShape(.rect(cornerRadius: LyrenneTokens.radiusSheet))
            .animation(LyrenneTokens.tintFade, value: palette)
        }
    }

    private func lines(_ now: (lines: [LyricLine], synced: Bool, active: Int?)) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(now.lines.enumerated()), id: \.offset) { i, line in
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .lyrenneType(.lyricsCard)
                            .foregroundStyle(Color.lyOnSurface.opacity(opacity(i, now)))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(i)
                            .contentShape(.rect)
                            .onTapGesture {
                                guard now.synced else { return }
                                player.seek(max(line.time - player.lyricsOffset, 0))
                                follow = true
                            }
                            .accessibilityAddTraits(now.synced ? .isButton : [])
                            .accessibilityHint(now.synced ? "Plays from this line" : "")
                    }
                }
                .animation(.easeOut(duration: 0.3), value: now.active)
                .padding(.top, now.synced ? Self.height / 3 : 8)
                .padding(.bottom, now.synced ? Self.height * 2 / 3 : 20)
            }
            .frame(height: Self.height)
            .scrollIndicators(.hidden)
            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in
                guard now.synced else { return }
                follow = false
                touchedAt = Date()
            })
            // Lines fade at the card's edges instead of being cut off
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                         .init(color: .black, location: 0.85), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .onAppear { if let i = now.active { proxy.scrollTo(i, anchor: Self.third) } }
            .onChange(of: now.active) { _, i in if follow, let i { scroll(proxy, to: i) } }
            .onChange(of: follow) { _, on in if on, let i = lyricsNow(player).active { scroll(proxy, to: i) } }
            // Back to following 4 s after the last touch
            .task(id: touchedAt) {
                guard !follow else { return }
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled { follow = true }
            }
        }
    }

    private func opacity(_ i: Int, _ now: (lines: [LyricLine], synced: Bool, active: Int?)) -> Double {
        guard now.synced else { return 0.85 }
        return i == now.active ? 1 : 0.5
    }

    private func scroll(_ proxy: ScrollViewProxy, to i: Int) {
        if reduceMotion {
            proxy.scrollTo(i, anchor: Self.third)
        } else {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { proxy.scrollTo(i, anchor: Self.third) }
        }
    }
}

/// The next three songs as compact rows; "Queue" opens the whole queue
struct UpNextCard: View {
    @Binding var showQueue: Bool
    @Environment(Player.self) private var player

    var body: some View {
        let upcoming = Array(Array(player.queue.enumerated()).dropFirst(player.index + 1).prefix(3))
        if !upcoming.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Up next").lyrenneType(.label).foregroundStyle(Color.lyOnSurface.opacity(0.7))
                    Spacer()
                    Button("Queue") { showQueue = true }
                        .lyrenneType(.titleM).foregroundStyle(Color.gold)
                        .frame(minHeight: 36)
                }
                ForEach(upcoming, id: \.offset) { i, song in
                    Button { player.start(i) } label: {
                        HStack(spacing: 12) {
                            Cover(url: song.thumbnail).frame(width: 40, height: 40)
                                .clipShape(.rect(cornerRadius: LyrenneTokens.radiusSmall))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(song.title).lyrenneType(.titleM).foregroundStyle(Color.lyOnSurface).lineLimit(1)
                                Text(song.artist).lyrenneType(.secondary).foregroundStyle(Color.lyOnSurface.opacity(0.6)).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 52)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .songActions(song)
                }
            }
            .padding(16)
            .background(Color.lyContainer.opacity(0.6), in: .rect(cornerRadius: LyrenneTokens.radiusSheet))
        }
    }
}

struct QueueView: View {
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player
        List {
            Toggle(isOn: $player.autoplay) {
                Label("Autoplay similar songs", systemImage: "infinity").lyrenneType(.titleM).foregroundStyle(Color.lyOnSurface)
            }
            .tint(.gold)
            .frame(minHeight: LyrenneTokens.touch)
            .libraryRow()
            ForEach(Array(player.queue.enumerated()), id: \.offset) { i, song in
                Button { player.start(i) } label: { SongRow(song: song) }
                    .buttonStyle(.plain)
                    .songActions(song)
                    .libraryRow()
            }
            .onDelete { set in
                // ponytail: removing the playing song just leaves it playing until it ends
                for i in set where i < player.index { player.index -= 1 }
                player.queue.remove(atOffsets: set)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if player.queue.isEmpty {
                ContentUnavailableView("Queue is empty", systemImage: "list.bullet",
                                       description: Text("Songs you play, and the ones autoplay picks, line up here."))
            }
        }
    }
}

/// The queue as the third column, from 1200 points wide
struct QueueColumn: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Up next").padding(.top, 24)
            QueueView()
        }
        .background(Color.lySurface)
    }
}

/// A short message with the next steps; the per-client reasons are behind Details
struct PlayError: View {
    let details: String
    @Environment(Player.self) private var player

    var body: some View {
        VStack(spacing: 12) {
            Label("Couldn't play this song", systemImage: "exclamationmark.triangle.fill")
                .lyrenneType(.titleM).foregroundStyle(Color.lyOnSurface)
            HStack {
                Button("Try again", systemImage: "arrow.clockwise") { player.start(player.index) }
                Button("Skip", systemImage: "forward.end") { player.next() }
            }
            .buttonStyle(.bordered)
            .tint(.gold)
            DisclosureGroup("Details") {
                Text(details).font(.caption2.monospaced()).foregroundStyle(Color.lyOnSurfaceVariant)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .lyrenneType(.label)
            .tint(.gold)
        }
        .padding(16)
        .background(Color.lyContainer.opacity(0.7), in: .rect(cornerRadius: LyrenneTokens.radiusSheet))
    }
}
#endif
