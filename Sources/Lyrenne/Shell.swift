// The app is iPad only. Anywhere else (swift test on a Mac or on Linux) this file is empty, so
// the package still builds there and the core tests can run.
#if canImport(UIKit)
import SwiftUI
import UIKit
import LyrenneCore

/// The navigation shell. Regular width (an iPad full screen or most splits): a 72 point rail, the
/// browsing column, and Now Playing as a permanent right pane at 40%, with the queue as a third
/// column from 1200 points when browsing still keeps 440. Compact width (Slide Over, narrow splits): a bottom bar, the
/// floating mini player dock above it, and Now Playing as a sheet from the dock.
struct ContentView: View {
    // LYRENNE_TAB picks the starting tab (CI screenshots); otherwise Home, or Search for LYRENNE_DEMO
    @State private var tab = ProcessInfo.processInfo.environment["LYRENNE_TAB"]
        ?? (ProcessInfo.processInfo.environment["LYRENNE_DEMO"] == nil ? "Home" : "Search")
    @Environment(Nav.self) private var nav
    @Environment(Player.self) private var player
    @Environment(Palettes.self) private var palettes
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showPlayer = false
    @State private var showLyrics = false
    @State private var sheetDrag: CGFloat = 0
    @State private var showSettings = ProcessInfo.processInfo.environment["LYRENNE_SETTINGS"] != nil // CI screenshots
    @Namespace private var art

    var body: some View {
        GeometryReader { g in
            let wide = sizeClass != .compact
            let pane = max(320, (g.size.width * 0.4).rounded())
            // The spec's queue column starts at 1200, but an 11" iPad in landscape (1194 to 1210)
            // would be left a 350 point browsing column; it waits until browsing keeps 440
            let queueColumn = g.size.width >= 1200 && g.size.width - LyrenneTokens.railWidth - pane - 300 >= 440
            ZStack {
                Color.lyBackground.ignoresSafeArea()
                if wide {
                    HStack(spacing: 0) {
                        Rail(tab: tab, select: select) { showSettings = true }
                        browser.frame(maxWidth: .infinity)
                        if queueColumn { QueueColumn().frame(width: 300) }
                        NowPlayingView(art: art, showLyrics: $showLyrics, showsUpNext: !queueColumn)
                            .frame(width: pane)
                    }
                } else {
                    browser
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            VStack(spacing: 8) {
                                MiniDock(open: openPlayer)
                                BottomBar(tab: tab, select: select)
                            }
                        }
                }
                if !wide && showPlayer {
                    NowPlayingView(art: art, showLyrics: $showLyrics, close: closePlayer)
                        .clipShape(.rect(cornerRadius: sheetDrag > 0 ? LyrenneTokens.radiusSheet : 0))
                        .offset(y: sheetDrag)
                        .simultaneousGesture(dismissDrag(height: g.size.height))
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                        .zIndex(1)
                }
                if showLyrics {
                    FullLyricsView(art: art) {
                        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.5, dampingFraction: 0.85)) { showLyrics = false }
                    }
                    .transition(.opacity)
                    .zIndex(2)
                }
            }
        }
        .task(id: player.current?.thumbnail) { await palettes.load(player.current?.thumbnail) }
        .sheet(isPresented: $showSettings) { SettingsSheet() }
        .task {
            // LYRENNE_LANDSCAPE=1: turn to landscape (CI screenshots)
            guard ProcessInfo.processInfo.environment["LYRENNE_LANDSCAPE"] != nil else { return }
            try? await Task.sleep(for: .seconds(1))
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { error in
                    print("landscape refused: \(error.localizedDescription)")
                }
            }
        }
        .task {
            // LYRENNE_LYRICS=1: open full-screen lyrics once the demo song is up (CI screenshots)
            guard ProcessInfo.processInfo.environment["LYRENNE_LYRICS"] != nil else { return }
            try? await Task.sleep(for: .seconds(25))
            showLyrics = true
        }
        // Nothing left to show in the sheet once its song is gone
        .onChange(of: player.current == nil) { _, none in if none { showPlayer = false } }
    }

    private var browser: some View {
        NavigationStack(path: Bindable(nav).path) {
            root
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Playlist.self) { PlaylistView(playlist: $0) }
                .navigationDestination(for: Item.self) { ItemPage(item: $0) }
                .navigationDestination(for: Screen.self) { screen in
                    switch screen {
                    case .downloads: DownloadsView().navigationTitle("Downloads")
                    case .together: TogetherView().navigationTitle("Listen Together")
                    }
                }
        }
        .tint(.gold)
    }

    @ViewBuilder private var root: some View {
        switch tab {
        case "Library": LibraryView()
        case "Downloads": RootPage(title: "Downloads") { DownloadsView() } // CI's offline check; in the app it's under Library
        case "Together": RootPage(title: "Listen Together") { TogetherView() }
        case "Search": SearchView()
        default: HomeView()
        }
    }

    private func select(_ name: String) {
        nav.path = NavigationPath() // a tab always opens at its top
        tab = name
    }

    private var sheetAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.45, dampingFraction: 0.85)
    }

    private func openPlayer() {
        guard player.current != nil else { return }
        sheetDrag = 0
        withAnimation(sheetAnimation) { showPlayer = true }
    }

    private func closePlayer() {
        withAnimation(sheetAnimation) { showPlayer = false; sheetDrag = 0 }
    }

    /// Down from the top of the sheet follows the finger; far or fast enough closes it
    private func dismissDrag(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { v in
                guard v.startLocation.y < 160 else { return }
                sheetDrag = max(0, v.translation.height)
            }
            .onEnded { v in
                guard v.startLocation.y < 160 else { return }
                if v.translation.height > height * 0.22 || v.predictedEndTranslation.height > height * 0.45 {
                    closePlayer()
                } else {
                    withAnimation(sheetAnimation) { sheetDrag = 0 }
                }
            }
    }
}

/// A root page with a Headline title over it, for pages that have none of their own
struct RootPage<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).lyrenneType(.headline).foregroundStyle(Color.lyOnSurface)
                .padding(.horizontal, LyrenneTokens.gutter)
                .padding(.top, 16)
            content
        }
        .background(Color.lyBackground)
    }
}

/// Home, Search and Library; Listen Together sits at the foot of the rail, and under Library's More
private let primaryTabs = [("Home", "house"), ("Search", "magnifyingglass"), ("Library", "books.vertical")]

/// One destination: the icon filled in gold on a primaryContainer pill when selected, label under it
private struct TabItem: View {
    let name: String
    let icon: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .symbolVariant(selected ? .fill : .none)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(selected ? Color.gold : Color.lyOnSurfaceVariant)
                    .frame(width: 56, height: 32)
                    .background(selected ? Color.lyPrimaryContainer : .clear, in: .capsule)
                Text(name).lyrenneType(.label).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(selected ? Color.lyOnSurface : Color.lyOnSurfaceVariant)
            }
            .frame(minWidth: 64, minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(.snappy, value: selected)
    }
}

/// The slim rail of the wide layout
struct Rail: View {
    let tab: String
    let select: (String) -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            // The app icon's lyre, in gold; it opens Settings
            Button(action: openSettings) {
                LyreMark()
                    .fill(Color.gold)
                    .frame(width: 34, height: 34)
                    .frame(width: 56, height: 56)
                    .background(Color.lyContainer, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .padding(.top, 10).padding(.bottom, 8)
            .accessibilityLabel("Settings")
            ForEach(primaryTabs, id: \.0) { name, icon in
                TabItem(name: name, icon: icon, selected: tab == name) { select(name) }
            }
            Spacer()
            TabItem(name: "Together", icon: "person.2", selected: tab == "Together") { select("Together") }
                .padding(.bottom, 16)
        }
        .frame(width: LyrenneTokens.railWidth)
        .background(Color.lyContainerLow.ignoresSafeArea())
    }
}

/// The narrow layout's bottom bar: three tabs, labels always shown, no top border
struct BottomBar: View {
    let tab: String
    let select: (String) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(primaryTabs, id: \.0) { name, icon in
                TabItem(name: name, icon: icon, selected: tab == name) { select(name) }
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: LyrenneTokens.barHeight)
        .background(Color.lyContainerLow.opacity(0.94).ignoresSafeArea(edges: .bottom))
    }
}

/// The floating mini player: art-tinted, art 44, title over artist, Play/Pause and Next, and a
/// 2 point gold progress hairline along its bottom edge. Tap or swipe up opens Now Playing;
/// swipe left or right skips.
struct MiniDock: View {
    let open: () -> Void
    @Environment(Player.self) private var player
    @Environment(Palettes.self) private var palettes

    var body: some View {
        if let song = player.current {
            let palette = palettes.palette(for: song.thumbnail)
            let fraction: CGFloat = player.duration > 0 ? CGFloat(min(max(player.time / player.duration, 0), 1)) : 0
            HStack(spacing: 12) {
                Cover(url: song.thumbnail)
                    .frame(width: 44, height: 44)
                    .clipShape(.rect(cornerRadius: LyrenneTokens.radiusSmall))
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title).lyrenneType(.titleM).foregroundStyle(Color.lyOnSurface).lineLimit(1)
                    Text(song.artist).lyrenneType(.secondary).foregroundStyle(Color.lyOnSurface.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 4)
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: LyrenneTokens.iconMini))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").font(.system(size: LyrenneTokens.iconMini))
                        .frame(width: LyrenneTokens.touch, height: LyrenneTokens.touch)
                }
                .accessibilityLabel("Next")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.lyOnSurface)
            .padding(.leading, 10).padding(.trailing, 4)
            .frame(height: LyrenneTokens.dockHeight)
            .background(palette.dock)
            .overlay(alignment: .bottomLeading) {
                GeometryReader { g in
                    Rectangle().fill(Color.gold).frame(width: g.size.width * fraction, height: 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .clipShape(.rect(cornerRadius: LyrenneTokens.radiusSheet))
            .animation(LyrenneTokens.tintFade, value: palette)
            .contentShape(.rect)
            .onTapGesture(perform: open)
            .gesture(DragGesture(minimumDistance: 20).onEnded { v in
                let w = v.translation.width, h = v.translation.height
                if abs(w) > abs(h) {
                    if w < -50 { player.next() } else if w > 50 { player.previous() }
                } else if h < -30 {
                    open()
                }
            })
            .padding(.horizontal, 8)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Open Now Playing", open)
        }
    }
}
/// The lyre of the app icon (Resources/AppIcon.png), as a shape: crossbar, arms, five strings and
/// the sound box. Drawn on the icon's 1024 grid, cropped to the lyre (x 266 to 758, y 253 to 822).
struct LyreMark: Shape {
    func path(in rect: CGRect) -> Path {
        let minX: CGFloat = 266, minY: CGFloat = 253, side: CGFloat = 569 // the lyre's height; width 492
        let scale = min(rect.width, rect.height) / side
        let dx = rect.midX - (minX + 246) * scale, dy = rect.midY - (minY + side / 2) * scale
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * scale + dx, y: y * scale + dy) }
        // Crossbar with its angled ends
        var bar = Path()
        bar.addLines([pt(268, 282), pt(284, 253), pt(740, 253), pt(756, 282), pt(740, 311), pt(284, 311)])
        bar.closeSubpath()
        // Arms: a thick U from under the crossbar down to the sound box
        var arms = Path()
        arms.move(to: pt(322, 300))
        arms.addCurve(to: pt(512, 688), control1: pt(262, 470), control2: pt(350, 688))
        arms.addCurve(to: pt(702, 300), control1: pt(674, 688), control2: pt(762, 470))
        // Five strings
        var strings = Path()
        for x in [436, 478, 520, 562, 604] as [CGFloat] {
            strings.addRect(CGRect(origin: pt(x - 7, 305), size: CGSize(width: 14 * scale, height: 385 * scale)))
        }
        // Sound box
        var box = Path()
        box.move(to: pt(388, 696))
        box.addLine(to: pt(636, 696))
        box.addCurve(to: pt(512, 822), control1: pt(626, 790), control2: pt(586, 822))
        box.addCurve(to: pt(388, 696), control1: pt(438, 822), control2: pt(398, 790))
        box.closeSubpath()
        // Joined into one outline, so overlaps don't cancel each other out when filled
        let path = bar
            .union(arms.strokedPath(StrokeStyle(lineWidth: 58 * scale, lineCap: .butt)))
            .union(strings)
            .union(box)
        return path
    }
}
#endif
