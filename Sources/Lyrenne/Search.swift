// The app is iPad only. Anywhere else (swift test on a Mac or on Linux) this file is empty, so
// the package still builds there and the core tests can run.
#if canImport(UIKit)
import SwiftUI
import LyrenneCore

/// A pinned search field and filter pills; idle, recent searches as pills; typing, YouTube's
/// suggestions; then results in the same rows as everywhere else
struct SearchView: View {
    @Environment(Player.self) private var player
    @State private var query = ""
    @State private var filter = InnerTube.SearchFilter.songs
    @State private var results: [Item] = []
    @State private var searched = "" // the query the results are for
    @State private var loading = false
    @State private var suggestions: [String] = []
    @FocusState private var typing: Bool
    // ponytail: newest 20, newline-joined in UserDefaults
    @AppStorage("searchHistory") private var historyText = ""
    private var history: [String] { historyText.split(separator: "\n").map(String.init) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            field
            pills
            if typing && query.isEmpty && !loading {
                idle // empty field: recent searches
            } else if typing && query != searched && !suggestions.isEmpty {
                suggestionList
            } else if !searched.isEmpty || loading {
                resultList
            } else {
                idle
            }
        }
        .background(Color.lyBackground)
        .onChange(of: filter) { if !searched.isEmpty { Task { await search(searched) } } }
        .task(id: query) {
            suggestions = []
            guard !query.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(250)) // ask once typing pauses
            guard !Task.isCancelled, let found = try? await InnerTube.suggestions(query) else { return }
            suggestions = found
        }
        .task {
            // LYRENNE_DEMO="query": search and play the first result (CI screenshots)
            guard results.isEmpty, let demo = ProcessInfo.processInfo.environment["LYRENNE_DEMO"], demo != "downloads" else { return }
            query = demo
            await search(demo)
            player.play(results.compactMap(\.song), at: 0)
        }
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.lyOnSurfaceVariant)
            TextField("", text: $query, prompt: Text("Songs, artists, lyrics you half remember").foregroundStyle(Color.lyOnSurfaceVariant))
                .lyrenneType(.body)
                .foregroundStyle(Color.lyOnSurface)
                .focused($typing)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { Task { await search(query) } }
            if !query.isEmpty {
                Button { query = ""; typing = true } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(Color.lyOnSurfaceVariant)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 18).padding(.trailing, 8)
        .frame(height: 52)
        .background(Color.lyContainerHigh, in: .rect(cornerRadius: LyrenneTokens.radiusField))
        .contentShape(.rect)
        .onTapGesture { typing = true }
        .padding(.horizontal, LyrenneTokens.gutter)
        .padding(.top, 16)
    }

    private var pills: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(InnerTube.SearchFilter.allCases, id: \.self) { f in
                    Pill(title: f.rawValue, selected: filter == f) { filter = f }
                }
            }
            .padding(.horizontal, LyrenneTokens.gutter)
        }
        .scrollIndicators(.hidden)
        .animation(.snappy, value: filter)
    }

    private var suggestionList: some View {
        List(suggestions, id: \.self) { s in
            Button { query = s; Task { await search(s) } } label: {
                HStack(spacing: 14) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.lyOnSurfaceVariant)
                    Text(s).lyrenneType(.titleM).foregroundStyle(Color.lyOnSurface)
                    Spacer()
                }
                .frame(minHeight: LyrenneTokens.touch)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .libraryRow()
        }
        .libraryList()
    }

    private var resultList: some View {
        List(Array(results.enumerated()), id: \.offset) { _, item in
            ItemLink(item, in: results) {
                if let song = item.song { SongRow(song: song) } else { ItemRow(item: item) }
            }
            .libraryRow()
        }
        .libraryList()
        .scrollDismissesKeyboard(.immediately)
        .overlay {
            if loading {
                ProgressView()
            } else if results.isEmpty {
                ContentUnavailableView.search(text: searched)
            }
        }
    }

    private var idle: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if history.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Find something to play").lyrenneType(.section).foregroundStyle(Color.lyOnSurface)
                        Text("Tap a song to play it, and everything below it after.")
                            .lyrenneType(.body).foregroundStyle(Color.lyOnSurfaceVariant)
                    }
                    .padding(.horizontal, LyrenneTokens.gutter)
                    .padding(.top, 20)
                } else {
                    SectionTitle(title: "Recent") {
                        Button("Clear") { historyText = "" }
                            .lyrenneType(.titleM).foregroundStyle(Color.gold)
                    }
                    .padding(.top, 16)
                    FlowLayout(spacing: 8, lineSpacing: 0) {
                        ForEach(history, id: \.self) { h in
                            Pill(title: h, icon: "clock.arrow.circlepath") { query = h; Task { await search(h) } }
                        }
                    }
                    .padding(.horizontal, LyrenneTokens.gutter)
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func search(_ q: String) async {
        guard !q.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        typing = false
        loading = true
        results = (try? await InnerTube.search(q, filter)) ?? []
        searched = q
        loading = false
        historyText = ([q] + history.filter { $0 != q }).prefix(20).joined(separator: "\n")
    }
}
#endif
