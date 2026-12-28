// The app runs on iPad and iPhone only. Anywhere else (swift test on a Mac or on Linux) this file
// is empty, so the package still builds there and the core tests can run.
#if canImport(UIKit)
import SwiftUI
import LyrenneCore

@main
struct LyrenneApp: App {
    @State private var player = Player()
    @State private var session = Session()
    @State private var downloads = DownloadStore()
    @State private var room = Room()
    @State private var library = LibraryStore()
    @State private var home = HomeFeed()
    @State private var nav = Nav()
    @State private var mix = MixStore()
    @State private var palettes = Palettes()
    @State private var glow = Glow()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Pushed pages' titles and system bars in Plus Jakarta Sans too
        let text = UIColor(Color.lyOnSurface)
        UINavigationBar.appearance().titleTextAttributes = [.font: LyrenneFont.uiFont(17, 700), .foregroundColor: text]
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: LyrenneType.headline.uiFont, .foregroundColor: text]
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: LyrenneFont.uiFont(17, 600)], for: .normal)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                // Loaded on sign-in, not when the Library tab opens: likes show on every song row
                .task(id: session.signedIn) { if session.signedIn { await library.load() } else { library.clear() } }
                .task(id: session.signedIn) { await home.load() } // the account's own feed, or the anonymous one
                .alert("Not saved", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
                } message: { Text(library.error ?? "") }
                .environment(player)
                .environment(session)
                .environment(downloads)
                .environment(room)
                .environment(library)
                .environment(home)
                .environment(nav)
                .environment(mix)
                .environment(palettes)
                .environment(glow)
                .onAppear { glow.player = player }
                .font(LyrenneType.body.font)
                .foregroundStyle(Color.lyOnSurface)
                .preferredColorScheme(.dark)
                .tint(.gold)
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { downloads.refresh() } }
    }
}
#endif
