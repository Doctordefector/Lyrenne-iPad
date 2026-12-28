// The app runs on iPad and iPhone only. Anywhere else (swift test on a Mac or on Linux) this file
// is empty, so the package still builds there and the core tests can run.
#if canImport(UIKit)
import SwiftUI
import LyrenneCore

/// A cover, or an icon on a quiet tile until it loads
struct Cover: View {
    let url: URL?
    var icon = "music.note"

    var body: some View {
        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: {
            Image(systemName: icon).foregroundStyle(Color.gold.opacity(0.8))
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.lyContainerHigh)
        }
    }
}

/// The playing song's cover at full size, with the list's small one (already loaded) until it
/// arrives. Keyed by song: reused for the next song, AsyncImage could keep the previous cover.
struct SongArt: View {
    let song: Song

    var body: some View {
        AsyncImage(url: song.artwork) { $0.resizable().scaledToFill() } placeholder: {
            AsyncImage(url: song.thumbnail) { $0.resizable().scaledToFill() } placeholder: { Color.lyContainerHigh }
        }
        .id(song.id)
    }
}

/// Three gold bars moving with the music beside the playing song; at rest while paused, in Low
/// Power Mode or under Reduce Motion
struct Equalizer: View {
    let playing: Bool
    @Environment(Glow.self) private var glow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let moving = playing && !reduceMotion && !glow.lowPower
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !moving)) { context in
            let now = glow.sample(context.date)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule().fill(Color.gold)
                        .frame(width: 3, height: moving ? Self.height(now, i) : Self.rest[i])
                }
            }
            .frame(width: 15, height: 14, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }

    private static let rest: [CGFloat] = [8, 13, 6]

    /// Each bar moves at its own speed, and higher the harder the music plays
    private static func height(_ now: (time: Double, energy: Double), _ i: Int) -> CGFloat {
        let bar = Double(i)
        let wave: Double = 0.5 + 0.5 * sin(now.time * (5.1 + 1.3 * bar) + bar * 1.9)
        return CGFloat(3 + (4 + 7 * now.energy) * wave)
    }
}

/// A song in a list: 60 high, art 48 (or its number on an album), title over artist, length.
/// The playing song is gold, with the equalizer in place of its number or over its art.
struct SongRow: View {
    let song: Song
    var number: Int?
    @Environment(Player.self) private var player
    @Environment(DownloadStore.self) private var downloads

    var body: some View {
        let playing = player.current?.id == song.id
        HStack(spacing: 14) {
            if let number {
                Group {
                    if playing { Equalizer(playing: player.isPlaying) } else {
                        Text("\(number)").lyrenneType(.secondary).monospacedDigit().foregroundStyle(Color.lyOnSurfaceVariant)
                    }
                }
                .frame(width: 28)
            } else {
                Cover(url: song.thumbnail)
                    .frame(width: LyrenneTokens.rowArt, height: LyrenneTokens.rowArt)
                    .overlay {
                        if playing {
                            Color.black.opacity(0.45)
                            Equalizer(playing: player.isPlaying)
                        }
                    }
                    .clipShape(.rect(cornerRadius: LyrenneTokens.radiusSmall))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).lyrenneType(.titleM).lineLimit(1)
                    .foregroundStyle(playing ? Color.gold : Color.lyOnSurface)
                Text(song.artist).lyrenneType(.secondary).foregroundStyle(Color.lyOnSurfaceVariant).lineLimit(1)
            }
            Spacer(minLength: 8)
            if downloads.isDownloaded(song.id) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.lyOnSurfaceVariant).accessibilityLabel("Downloaded")
            } else if downloads.isQueued(song.id) {
                ProgressView().controlSize(.small)
            }
            if let d = song.duration {
                Text(d).lyrenneType(.label).monospacedDigit().foregroundStyle(Color.lyOnSurfaceVariant)
            }
        }
        .frame(minHeight: LyrenneTokens.rowHeight)
        .contentShape(.rect)
    }
}

/// An album, artist or playlist in a list, beside SongRow
struct ItemRow: View {
    let item: Item

    var body: some View {
        HStack(spacing: 14) {
            Cover(url: item.thumbnail, icon: item.isArtist ? "person.fill" : "music.note.list")
                .frame(width: LyrenneTokens.rowArt, height: LyrenneTokens.rowArt)
                .clipShape(item.shape(LyrenneTokens.radiusSmall))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lyrenneType(.titleM).foregroundStyle(Color.lyOnSurface).lineLimit(1)
                Text(item.subtitle).lyrenneType(.secondary).foregroundStyle(Color.lyOnSurfaceVariant).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: LyrenneTokens.rowHeight)
        .contentShape(.rect)
    }
}

extension Item {
    /// Artists round, everything else a rounded square
    func shape(_ radius: CGFloat) -> AnyShape { isArtist ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: radius)) }
}

/// A shelf tile: 156 wide, square art (round for artists), two lines of title, one of subtitle
struct ItemCard: View {
    let item: Item
    var width = LyrenneTokens.tileWidth

    var body: some View {
        VStack(alignment: item.isArtist ? .center : .leading, spacing: 8) {
            Cover(url: sized(item.thumbnail, 400), icon: item.isArtist ? "person.fill" : "music.note")
                .frame(width: width, height: width)
                .clipShape(item.shape(LyrenneTokens.radiusTile))
            VStack(alignment: item.isArtist ? .center : .leading, spacing: 2) {
                Text(item.title).lyrenneType(.titleM).foregroundStyle(Color.lyOnSurface).lineLimit(2)
                Text(item.subtitle).lyrenneType(.secondary).foregroundStyle(Color.lyOnSurfaceVariant).lineLimit(1)
            }
        }
        .multilineTextAlignment(item.isArtist ? .center : .leading)
        .frame(width: width, alignment: item.isArtist ? .center : .leading)
        .contentShape(.rect)
    }
}

/// Home's quick grid tile: art 52 and a two-line title on a card, 60 high
struct QuickTile: View {
    let item: Item
    @Environment(Player.self) private var player
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let playing = item.song != nil && player.current?.id == item.id
        HStack(spacing: 10) {
            Cover(url: sized(item.thumbnail, 160), icon: item.isArtist ? "person.fill" : "music.note")
                .frame(width: 52, height: 52)
                // Over the art, not after the title: on an iPhone the title needs every point
                .overlay { if playing { Color.black.opacity(0.45); Equalizer(playing: player.isPlaying) } }
                .clipShape(item.shape(LyrenneTokens.radiusSmall))
                .padding(.leading, 4)
            Text(item.title).lyrenneType(sizeClass == .compact ? .secondary : .titleM).lineLimit(2)
                .foregroundStyle(playing ? Color.gold : Color.lyOnSurface)
            Spacer(minLength: 0)
        }
        .frame(height: 60)
        .background(Color.lyGlass, in: .rect(cornerRadius: LyrenneTokens.radiusTile))
        .contentShape(.rect)
    }
}

/// A grey placeholder in the shape of a shelf tile, while Home loads
struct SkeletonCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: LyrenneTokens.radiusTile).fill(Color.lyGlassHigh)
                .frame(width: LyrenneTokens.tileWidth, height: LyrenneTokens.tileWidth)
            Capsule().fill(Color.lyGlassHigh).frame(width: 120, height: 12)
            Capsule().fill(Color.lyGlassHigh.opacity(0.7)).frame(width: 80, height: 10)
        }
        .shimmer()
    }
}

/// Sizes in this app's lists: "3:45" or "1:02:03" summed and said as "1 hr 12 min"
func totalLength(_ songs: [Song]) -> String? {
    let total = songs.compactMap(\.seconds).reduce(0, +)
    guard total > 0 else { return nil }
    let minutes = Int(total / 60)
    return minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min" : "\(minutes) min"
}

/// Places its subviews left to right, wrapping to a new row when one doesn't fit
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let widest = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + row.height - size.height), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append(i)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.items.isEmpty }
    }
}
#endif
