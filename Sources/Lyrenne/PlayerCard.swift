// The app is iPad only. Anywhere else (swift test on a Mac or on Linux) this file is empty, so
// the package still builds there and the core tests can run.
#if canImport(UIKit)
import SwiftUI
import LyrenneCore

/// The card's fourth button, picked by the listener (Settings, or a long press on the card).
/// Same choices and stored names as Android's `cardSlot`.
enum CardSlot: String, CaseIterable {
    case lyrics = "Lyrics", upNext = "UpNext", shuffle = "Shuffle", repeatMode = "Repeat"

    var label: String {
        switch self {
        case .lyrics: "Lyrics"
        case .upNext: "Up next"
        case .shuffle: "Shuffle"
        case .repeatMode: "Repeat"
        }
    }
}

/// The tabs of the card under Now Playing's transport
enum PlayerTab: String, CaseIterable {
    case upNext = "Up next", lyrics = "Lyrics", recent = "Recent"
}

/// The narrow layout's player above the bottom bar, in two states and no others:
///
/// - Card: cover, title and like on top; a thick seek bar with a knob splitting it; previous,
///   play, next and the listener's own button below. Every control is one tap.
/// - Ticker (folded): one line, cover, title, play and an up chevron.
///
/// Tap the card or swipe it up for Now Playing, sideways to skip, down to fold it. Tap the ticker
/// to unfold it, swipe it sideways to skip, down to close the song. Long press picks the fourth button.
struct PlayerCard: View {
    let open: () -> Void
    let openLyrics: () -> Void
    @Environment(Player.self) private var player
    @Environment(Palettes.self) private var palettes
    @Environment(Session.self) private var session
    @Environment(LibraryStore.self) private var library
    @AppStorage("cardSlot") private var slotName = CardSlot.lyrics.rawValue
    @State private var folded = false
    @State private var pulled: CGFloat = 0

    var body: some View {
        if let song = player.current {
            let palette = palettes.palette(for: song.thumbnail)
            Group {
                if folded { ticker(song) } else { card(song) }
            }
            .background(palette.dock)
            .clipShape(.rect(cornerRadius: folded ? 22 : LyrenneTokens.radiusSheet))
            .animation(LyrenneTokens.tintFade, value: palette)
            .animation(.snappy, value: folded)
            .padding(.horizontal, 8)
            .offset(y: pulled)
            .opacity(1 - Double(min(pulled / 100, 0.8)))
        }
    }

    private var slot: CardSlot { CardSlot(rawValue: slotName) ?? .lyrics }

    private func card(_ song: Song) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Cover(url: song.thumbnail)
                    .frame(width: 48, height: 48)
                    .clipShape(.rect(cornerRadius: LyrenneTokens.radiusSmall))
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title).lyrenneType(.titleM).foregroundStyle(Color.lyOnSurface).lineLimit(1)
                    Text(song.artist).lyrenneType(.secondary).foregroundStyle(Color.lyOnSurface.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if session.signedIn {
                    let liked = library.liked.contains(song.id)
                    Button { Task { await library.toggleLike(song) } } label: {
                        Image(systemName: liked ? "heart.fill" : "heart").font(.system(size: 22))
                            .foregroundStyle(liked ? Color.gold : Color.lyOnSurface)
                            .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                    }
                    .accessibilityLabel(liked ? "Remove like" : "Like")
                }
            }
            .padding(.leading, 12).padding(.trailing, 4).padding(.top, 10)
            .contentShape(.rect)
            .onTapGesture(perform: open)
            CardSeek().padding(.horizontal, 16)
            HStack(spacing: 0) {
                transport("backward.fill", label: "Previous") { player.previous() }
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 22)).foregroundStyle(Color.onGold)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 48, height: 48)
                        .background(Color.gold, in: .circle)
                }
                .frame(maxWidth: .infinity)
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                transport("forward.fill", label: "Next") { player.next() }
                slotButton
            }
            .padding(.bottom, 8)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Picker("This button shows", selection: $slotName) {
                ForEach(CardSlot.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
            }
        }
        .gesture(DragGesture(minimumDistance: 20).onEnded { v in
            let w = v.translation.width, h = v.translation.height
            if abs(w) > abs(h) {
                if w < -50 { player.next() } else if w > 50 { player.previous() }
            } else if h < -30 { open() } else if h > 30 { folded = true }
        })
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open Now Playing", open)
        .accessibilityAction(named: "Fold the player") { folded = true }
        .accessibilityAction(named: "Close the song", closeSong)
    }

    private func transport(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 24)).foregroundStyle(Color.lyOnSurface)
                .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                .contentShape(.rect)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel(label)
    }

    private var slotButton: some View {
        let (icon, on, label): (String, Bool, String) = switch slot {
        case .lyrics: ("quote.bubble", false, "Lyrics")
        case .upNext: ("list.bullet", false, "Up next")
        case .shuffle: ("shuffle", false, "Shuffle upcoming")
        case .repeatMode: (player.repeatMode == .one ? "repeat.1" : "repeat", player.repeatMode != .off,
                           player.repeatMode == .off ? "Repeat off" : player.repeatMode == .all ? "Repeat all" : "Repeat one")
        }
        return Button {
            switch slot {
            case .lyrics: openLyrics()
            case .upNext: open()
            case .shuffle: player.shuffleUpcoming()
            case .repeatMode: player.repeatMode = switch player.repeatMode { case .off: .all; case .all: .one; case .one: .off }
            }
        } label: {
            Image(systemName: icon).font(.system(size: 22, weight: .semibold))
                .foregroundStyle(on ? Color.gold : Color.lyOnSurface)
                .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                .contentShape(.rect)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel(label)
    }

    private func ticker(_ song: Song) -> some View {
        HStack(spacing: 10) {
            Cover(url: song.thumbnail).frame(width: 30, height: 30).clipShape(.circle)
            Text("\(song.title) · \(song.artist)").lyrenneType(.label).foregroundStyle(Color.lyOnSurface).lineLimit(1)
            Spacer(minLength: 4)
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 18))
                    .foregroundStyle(Color.lyOnSurface).frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            Image(systemName: "chevron.up").font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.lyOnSurface.opacity(0.7)).padding(.trailing, 8)
        }
        .padding(.leading, 8)
        .frame(height: 44)
        .contentShape(.rect)
        .onTapGesture { folded = false }
        .gesture(DragGesture(minimumDistance: 20)
            .onChanged { v in
                // Follows the finger down, so closing the song is seen coming and can be taken back
                pulled = v.translation.height > abs(v.translation.width) ? v.translation.height : 0
            }
            .onEnded { v in
                let w = v.translation.width, h = v.translation.height
                if abs(w) > abs(h) {
                    if w < -50 { player.next() } else if w > 50 { player.previous() }
                } else if h < -30 { open() } else if h > 40 { return closeSong() }
                withAnimation(.snappy) { pulled = 0 }
            })
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Show the player card") { folded = false }
        .accessibilityAction(named: "Close the song", closeSong)
    }

    /// The next song starts with the whole card again
    private func closeSong() {
        withAnimation(.snappy) { player.close() }
        folded = false
        pulled = 0
    }
}

/// The seek bar splitting the card: 4 points thick with a gold knob always showing, so it reads as
/// something to drag
private struct CardSeek: View {
    @Environment(Player.self) private var player
    @State private var scrub: Double?

    var body: some View {
        let duration = player.duration
        let shown = scrub ?? player.time
        let fraction: CGFloat = duration > 0 ? CGFloat(min(max(shown / duration, 0), 1)) : 0
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.22)).frame(height: 4)
                Capsule().fill(Color.gold).frame(width: g.size.width * fraction, height: 4)
                Circle().fill(Color.gold).frame(width: scrub == nil ? 12 : 16, height: scrub == nil ? 12 : 16)
                    .offset(x: g.size.width * fraction - (scrub == nil ? 6 : 8))
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        guard duration > 0 else { return }
                        scrub = min(max(Double(v.location.x / max(g.size.width, 1)), 0), 1) * duration
                    }
                    .onEnded { _ in
                        if let t = scrub { player.seek(t) }
                        scrub = nil
                    }
            )
        }
        .frame(height: 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue("\(clockText(shown)) of \(clockText(duration))")
        .accessibilityAdjustableAction { direction in
            guard duration > 0 else { return }
            player.seek(min(max(player.time + (direction == .increment ? 10 : -10), 0), duration))
        }
    }
}

/// One card, three tabs, under Now Playing's transport: Up next, Lyrics, Recent. It replaced a
/// lyrics card and an Up next card stacked one under the other; the whole queue and full-screen
/// lyrics stay one tap away from it.
struct PlayerTabsCard: View {
    let palette: ArtPalette
    var showsUpNext = true
    let openLyrics: () -> Void
    @Binding var showQueue: Bool
    @Environment(Player.self) private var player
    @State private var tab: PlayerTab?

    var body: some View {
        let tabs = PlayerTab.allCases.filter { showsUpNext || $0 != .upNext }
        let hasLyrics = !lyricsNow(player).lines.isEmpty
        let shown = tab.flatMap { tabs.contains($0) ? $0 : nil } ?? (hasLyrics ? .lyrics : tabs.first ?? .lyrics)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(tabs, id: \.self) { t in
                    let on = t == shown
                    Button { tab = t } label: {
                        Text(t.rawValue).lyrenneType(.label)
                            .foregroundStyle(on ? Color.onGold : Color.lyOnSurface.opacity(0.8))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(on ? Color.gold : Color.clear, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                Spacer()
                if shown == .upNext {
                    Button("Edit") { showQueue = true }.lyrenneType(.titleM).foregroundStyle(Color.gold).frame(minHeight: 36)
                }
            }
            .padding(.horizontal, 12).padding(.top, 12)
            switch shown {
            case .lyrics:
                if hasLyrics { LyricsCard(palette: palette, open: openLyrics) }
                else { empty("No lyrics for this song") }
            case .upNext:
                let upcoming = Array(Array(player.queue.enumerated()).dropFirst(player.index + 1).prefix(8))
                if upcoming.isEmpty { empty("Nothing queued. Autoplay picks up from here") }
                else { rows(upcoming) }
            case .recent:
                let played = Array(Array(player.queue.enumerated()).prefix(max(player.index, 0)).reversed().prefix(8))
                if played.isEmpty { empty("Songs you play show up here") }
                else { rows(played) }
            }
        }
        .background(Color.lyContainer.opacity(0.6), in: .rect(cornerRadius: LyrenneTokens.radiusSheet))
        .animation(.snappy, value: shown)
    }

    private func empty(_ text: String) -> some View {
        Text(text).lyrenneType(.body).foregroundStyle(Color.lyOnSurface.opacity(0.7))
            .frame(maxWidth: .infinity, minHeight: 120)
    }

    private func rows(_ items: [(offset: Int, element: Song)]) -> some View {
        VStack(spacing: 0) {
            ForEach(items, id: \.offset) { i, song in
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
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .songActions(song, swipes: false)
            }
        }
        .padding(.bottom, 8)
    }
}
#endif
