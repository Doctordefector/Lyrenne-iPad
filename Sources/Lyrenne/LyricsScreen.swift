// The app runs on iPad and iPhone only. Anywhere else (swift test on a Mac or on Linux) this file
// is empty, so the package still builds there and the core tests can run.
#if canImport(UIKit)
import SwiftUI
import LyrenneCore

/// Full-screen lyrics, the hero screen. The cover moves into a 56 thumbnail in the top bar; lines
/// fill the screen, the sung one held a third of the way down, lit word by word when the
/// provider timed the words. Touching the lyrics stops them following the song until 4 s pass
/// or "Back to now" is tapped; tapping a line seeks to it.
struct FullLyricsView: View {
    let art: Namespace.ID
    let close: () -> Void
    @Environment(Player.self) private var player
    @Environment(Palettes.self) private var palettes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("lyricsRomanize") private var romanize = true
    @State private var romanized: [String: String] = [:]
    @State private var showTiming = false
    @State private var editing: EditedText?
    @State private var follow = true
    @State private var touchedAt = Date.distantPast
    /// The player's last reported time and when it came, so the karaoke fill moves between reports
    @State private var tick = (time: 0.0, date: Date())

    var body: some View {
        let now = lyricsNow(player)
        let foreign = now.lines.contains { Romanize.needed($0.text) }
        let toRomanize = romanize && foreign ? now.lines.map(\.text) : []
        ZStack {
            Backdrop(palette: palettes.palette(for: player.current?.thumbnail), playing: player.isPlaying)
            VStack(spacing: 0) {
                topBar(synced: now.synced, foreign: foreign, hasLyrics: !now.lines.isEmpty)
                lyrics(now)
                VStack(spacing: 8) {
                    SeekBar(hairline: true)
                    Transport(compact: true)
                }
                .frame(maxWidth: 640)
                .padding(.horizontal, 28)
                .padding(.bottom, 12)
            }
        }
        .onAppear { tick = (player.time, Date()) }
        .onChange(of: player.time) { _, t in tick = (t, Date()) }
        // Worked out off the main thread, once per set of lyrics
        .task(id: toRomanize) {
            let texts = toRomanize
            romanized = texts.isEmpty ? [:] : await Task.detached { Romanize.lines(texts) }.value
        }
        .sheet(item: $editing) { start in LyricsEditor(text: start.text) }
    }

    private var lyricsType: LyrenneType { sizeClass == .compact ? .lyricsPhone : .lyricsTablet }

    private func topBar(synced: Bool, foreign: Bool, hasLyrics: Bool) -> some View {
        HStack(spacing: sizeClass == .compact ? 8 : 14) {
            if let song = player.current {
                SongArt(song: song)
                    .heroArt(art, enabled: !reduceMotion)
                    .frame(width: 56, height: 56)
                    .clipShape(.rect(cornerRadius: LyrenneTokens.radiusSmall))
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).lyrenneType(.titleM).foregroundStyle(Color.lyOnSurface).lineLimit(1)
                    Text(song.artist).lyrenneType(.secondary).foregroundStyle(Color.lyOnSurface.opacity(0.7)).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if sizeClass == .compact {
                // Four tools and the title do not fit across an iPhone: they fold into one menu
                toolMenu(synced: synced, foreign: foreign, hasLyrics: hasLyrics)
            } else {
                tools(synced: synced, foreign: foreign, hasLyrics: hasLyrics)
            }
            toolButton("chevron.down", label: "Close lyrics", on: false, action: close)
        }
        .padding(.leading, sizeClass == .compact ? 20 : 28)
        .padding(.trailing, sizeClass == .compact ? 8 : 28)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    @ViewBuilder private func tools(synced: Bool, foreign: Bool, hasLyrics: Bool) -> some View {
        if synced {
            // Gold while moved, so a forgotten offset is noticeable
            toolButton("timer", label: "Lyrics timing", on: player.lyricsOffset != 0) { showTiming = true }
                .popover(isPresented: $showTiming) { LyricsTiming().padding(24).frame(width: 320) }
        }
        if foreign {
            toolButton("character.textbox", label: romanize ? "Hide romanization" : "Show romanization", on: romanize) { romanize.toggle() }
        }
        // The user's own lyrics are only given up from the editor, which asks for it by name
        if player.current != nil, !player.lyricsEdited {
            toolButton("arrow.clockwise", label: "Look up lyrics again", on: false) { player.revertLyrics() }
        }
        toolButton("square.and.pencil", label: hasLyrics ? "Edit lyrics" : "Write lyrics", on: false) { edit(hasLyrics) }
    }

    private func toolMenu(synced: Bool, foreign: Bool, hasLyrics: Bool) -> some View {
        Menu {
            if synced { Button("Lyrics timing", systemImage: "timer") { showTiming = true } }
            if foreign { Toggle("Show how lyrics read", systemImage: "character.textbox", isOn: $romanize) }
            if player.current != nil, !player.lyricsEdited {
                Button("Look up again", systemImage: "arrow.clockwise") { player.revertLyrics() }
            }
            Button(hasLyrics ? "Edit lyrics" : "Write lyrics", systemImage: "square.and.pencil") { edit(hasLyrics) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold))
                .foregroundStyle(player.lyricsOffset != 0 ? Color.gold : Color.lyOnSurface)
                .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                .contentShape(.rect)
        }
        .accessibilityLabel("Lyrics tools")
        .popover(isPresented: $showTiming) {
            LyricsTiming().padding(24).frame(width: 320).presentationCompactAdaptation(.popover)
        }
    }

    private func edit(_ hasLyrics: Bool) { editing = EditedText(text: hasLyrics ? Lyrics.text(player.lyrics) : "") }

    private func toolButton(_ icon: String, label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .semibold))
                .foregroundStyle(on ? Color.gold : Color.lyOnSurface)
                .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func lyrics(_ now: (lines: [LyricLine], synced: Bool, active: Int?)) -> some View {
        GeometryReader { g in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 30) {
                        ForEach(Array(now.lines.enumerated()), id: \.offset) { i, line in
                            lineView(i, line, now)
                                .id(i)
                                .contentShape(.rect)
                                .onTapGesture {
                                    guard now.synced else { return }
                                    player.seek(max(line.time - player.lyricsOffset, 0))
                                    follow = true
                                }
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, g.size.height / 3)
                    .padding(.bottom, g.size.height * 2 / 3)
                    .frame(maxWidth: 900, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.hidden)
                .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in
                    guard now.synced else { return }
                    follow = false
                    touchedAt = Date()
                })
                // Lines fade out at the top and bottom edges instead of being cut off
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                             .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay {
                    if now.lines.isEmpty {
                        ContentUnavailableView {
                            Label("No lyrics", systemImage: "quote.bubble")
                        } actions: {
                            Button("Write lyrics") { editing = EditedText(text: "") }.tint(.gold)
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    if !follow && now.synced {
                        Button { follow = true } label: {
                            Label("Back to now", systemImage: "arrow.down.to.line")
                                .lyrenneType(.label).foregroundStyle(Color.onGold)
                                .padding(.horizontal, 18).frame(height: 40)
                                .background(Color.gold, in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 12)
                        .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: follow)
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
    }

    private static let third = UnitPoint(x: 0.5, y: 1.0 / 3)

    private func scroll(_ proxy: ScrollViewProxy, to i: Int) {
        if reduceMotion {
            proxy.scrollTo(i, anchor: Self.third)
        } else {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { proxy.scrollTo(i, anchor: Self.third) }
        }
    }

    /// Past lines at 40%, upcoming at 60%, the sung one full white (and filling word by word)
    @ViewBuilder
    private func lineView(_ i: Int, _ line: LyricLine, _ now: (lines: [LyricLine], synced: Bool, active: Int?)) -> some View {
        let current = now.synced && i == now.active
        let opacity: Double = !now.synced || current ? 1 : (now.active.map { i < $0 } ?? false) ? 0.4 : 0.6
        VStack(alignment: .leading, spacing: 8) {
            if !line.words.isEmpty {
                if current {
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !player.isPlaying)) { context in
                        KaraokeLine(words: line.words, now: smoothedTime(context.date), type: lyricsType)
                    }
                } else {
                    KaraokeLine(words: line.words, now: nil, type: lyricsType)
                }
            } else {
                Text(line.text.isEmpty ? "♪" : line.text).lyrenneType(lyricsType).foregroundStyle(Color.white)
            }
            // The reading under its line, smaller, so the sung script stays the main thing
            if romanize, let reading = romanized[line.text] {
                Text(reading).font(LyrenneFont.font(lyricsType.size * 0.6, 500, italic: true)).foregroundStyle(Color.white)
            }
        }
        .opacity(opacity)
        .animation(.easeOut(duration: 0.3), value: now.active)
    }

    /// Where the song is now, moved on from the player's last report while it plays
    private func smoothedTime(_ date: Date) -> TimeInterval {
        let since = player.isPlaying ? min(max(date.timeIntervalSince(tick.date), 0), 0.5) : 0
        return tick.time + since + player.lyricsOffset
    }
}

/// A line drawn word by word. [now] nil: fully lit. Otherwise each word is drawn dim, then again
/// in white clipped to its sung part, with a soft 12 point edge inside the word being sung.
/// Background vocals follow under the lead at 70% size.
struct KaraokeLine: View {
    let words: [LyricWord]
    let now: TimeInterval?
    let type: LyrenneType

    var body: some View {
        let lead = Self.groups(words.filter { !$0.background })
        let back = Self.groups(words.filter(\.background))
        VStack(alignment: .leading, spacing: 8) {
            if !lead.isEmpty { flow(lead, size: type.size) }
            if !back.isEmpty { flow(back, size: type.size * 0.7) }
        }
    }

    private func flow(_ groups: [[LyricWord]], size: CGFloat) -> some View {
        let font = LyrenneFont.font(size, type.weight)
        return FlowLayout(spacing: size * 0.28, lineSpacing: 4) {
            ForEach(groups.indices, id: \.self) { g in
                // Pieces of one word stay together on a line
                HStack(spacing: 0) {
                    ForEach(groups[g].indices, id: \.self) { w in
                        KaraokeWord(text: groups[g][w].text, progress: progress(groups[g][w]), font: font, tracking: type.tracking)
                    }
                }
            }
        }
    }

    private func progress(_ w: LyricWord) -> Double {
        guard let now else { return 1 }
        if now <= w.time { return 0 }
        if now >= w.end || w.end <= w.time { return 1 }
        return (now - w.time) / (w.end - w.time)
    }

    /// Timed pieces grouped into words: a new word starts after a piece followed by a space
    static func groups(_ words: [LyricWord]) -> [[LyricWord]] {
        var groups: [[LyricWord]] = []
        var current: [LyricWord] = []
        for w in words {
            current.append(w)
            if w.spaceAfter { groups.append(current); current = [] }
        }
        if !current.isEmpty { groups.append(current) }
        return groups
    }
}

struct KaraokeWord: View {
    let text: String
    let progress: Double
    let font: Font
    let tracking: CGFloat

    var body: some View {
        let label = Text(text).font(font).tracking(tracking)
        if progress >= 1 {
            label.foregroundStyle(Color.white)
        } else {
            label.foregroundStyle(Color.white.opacity(0.45))
                .overlay {
                    if progress > 0 {
                        label.foregroundStyle(Color.white)
                            .mask {
                                GeometryReader { g in
                                    let edge: Double = min(1, 12 / Double(max(g.size.width, 1)))
                                    let head: Double = progress * (1 + edge)
                                    LinearGradient(stops: [.init(color: .black, location: 0),
                                                           .init(color: .black, location: min(max(head - edge, 0), 1)),
                                                           .init(color: .clear, location: min(max(head, 0), 1))],
                                                   startPoint: .leading, endPoint: .trailing)
                                }
                            }
                    }
                }
        }
    }
}

/// The editor's starting text, as something a sheet can be presented for
struct EditedText: Identifiable {
    let id = UUID()
    let text: String
}

/// Moves the playing song's lyrics earlier or later. Worded that way rather than as a signed
/// number, since which way "+" goes is a convention nobody can guess. Saved per song.
struct LyricsTiming: View {
    @Environment(Player.self) private var player

    var body: some View {
        let offset = player.lyricsOffset
        VStack(spacing: 14) {
            Text("Lyrics timing").lyrenneType(.titleM)
            Text(offset == 0 ? "On time" : String(format: "%.1f s ", abs(offset)) + (offset > 0 ? "earlier" : "later"))
                .lyrenneType(.playerTitle).monospacedDigit()
                .foregroundStyle(offset == 0 ? Color.lyOnSurface : Color.gold)
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("Earlier").lyrenneType(.secondary).gridColumnAlignment(.leading)
                    Button("0.1 s") { player.setLyricsOffset(offset + 0.1) }
                    Button("0.5 s") { player.setLyricsOffset(offset + 0.5) }
                }
                GridRow {
                    Text("Later").lyrenneType(.secondary)
                    Button("0.1 s") { player.setLyricsOffset(offset - 0.1) }
                    Button("0.5 s") { player.setLyricsOffset(offset - 0.5) }
                }
            }
            .buttonStyle(.lySecondaryCompact)
            Text("Lyrics behind the singer? Show them earlier.")
                .lyrenneType(.secondary).foregroundStyle(Color.lyOnSurfaceVariant).multilineTextAlignment(.center)
            Button("Reset", systemImage: "arrow.uturn.backward") { player.setLyricsOffset(0) }.disabled(offset == 0)
                .buttonStyle(.lySecondaryCompact)
        }
        .tint(.gold)
    }
}

/// The lyrics as text, editable: LRC ("[01:23.45] A line") or plain. Saved for this song, and
/// "Use found lyrics" goes back to what the lookup finds.
struct LyricsEditor: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State var text: String

    var body: some View {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text("Plain text, or a time on each line, like [01:23.45] A line. Fixing one wrong time is usually enough; the timer button moves them all.")
                    .lyrenneType(.secondary).foregroundStyle(Color.lyOnSurfaceVariant)
                TextEditor(text: $text)
                    .font(.body.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Color.lyContainer, in: .rect(cornerRadius: LyrenneTokens.radiusTile))
                if player.lyricsEdited {
                    Button("Use found lyrics instead", role: .destructive) {
                        player.revertLyrics()
                        dismiss()
                    }
                }
            }
            .padding()
            .background(Color.lySurface)
            .navigationTitle(player.lyrics.isEmpty ? "Write lyrics" : "Edit lyrics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        player.saveLyrics(trimmed)
                        dismiss()
                    }
                    .disabled(trimmed.isEmpty)
                }
            }
        }
        .tint(.gold)
    }
}
#endif
