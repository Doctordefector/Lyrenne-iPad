// The app runs on iPad and iPhone only. Anywhere else (swift test on a Mac or on Linux) this file
// is empty, so the package still builds there and the core tests can run.
#if canImport(UIKit)
import SwiftUI
import LyrenneCore

/// The last mix and blend, so reopening the sheet shows what is playing and it can still be
/// saved. It also owns the work: started from the sheet's own task, closing the sheet would
/// cancel a mix half built, or a save half way up to YouTube.
@MainActor @Observable
final class MixStore {
    var blend = MixBlend.balanced
    var mix: Mix?
    /// Why the last attempt gave no mix
    var failure: String?
    var building = false
    var saved: MixMaker.Saved?
    var saveFailure: String?
    /// Songs sent so far while a save is running, nil otherwise
    var saving: Int?

    /// [liked] is the library's liked songs when it has them loaded
    func make(liked: [Song]?) {
        guard !building, saving == nil else { return }
        building = true
        saved = nil
        saveFailure = nil
        let blend = blend
        Task {
            switch await MixMaker.shared.make(blend, liked: liked, heard: HeardLog.load()) {
            case .ready(let made): mix = made; failure = nil
            case .failed(let why): mix = nil; failure = why
            }
            building = false
        }
    }

    func save(into library: LibraryStore) {
        guard let mix, saving == nil, saved == nil else { return }
        saving = 0
        saveFailure = nil
        Task {
            do {
                let done = try await MixMaker.save(mix, name: MixMaker.defaultName()) { count in await self.sent(count) }
                saved = done
                library.added(done.playlistId, title: done.name)
            } catch {
                saveFailure = "Couldn't save it: \(error.localizedDescription)"
            }
            saving = nil
        }
    }

    private func sent(_ count: Int) { saving = count }
}

/// Mix: a fresh queue on demand, part songs the listener knows and has not heard lately, part
/// songs they have never played. One choice (how much is new), then Play, Another or Save.
/// Desktop's `ui/mix/MixDialog.kt`.
struct MixSheet: View {
    @Environment(MixStore.self) private var store
    @Environment(Player.self) private var player
    @Environment(Session.self) private var session
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PlayReporter.settingKey) private var reportPlays = false
    /// Decided once, when the sheet opens: the row must not vanish under the finger that flips it
    @State private var offerReporting: Bool?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                blends
                Text(store.blend.hint).lyrenneType(.secondary).foregroundStyle(Color.lyOnSurfaceVariant)
                content
                if offerReporting == true { reporting }
                actions
            }
            .padding()
            .background(Color.lySurface)
            .navigationTitle("Mix")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .tint(.gold)
        .presentationBackground(Color.lySurface)
        .onAppear { if offerReporting == nil { offerReporting = session.signedIn && !reportPlays } }
    }

    /// The one choice, every option in view
    private var blends: some View {
        @Bindable var store = store
        return Segmented(options: MixBlend.allCases.map { ($0, $0.rawValue) }, selection: $store.blend)
    }

    @ViewBuilder private var content: some View {
        if store.building {
            VStack(spacing: 10) {
                ProgressView()
                Text("Picking songs").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let mix = store.mix {
            Text("\(mix.songs.count) songs, \(mix.newCount) of them new to you").lyrenneType(.titleM)
            List {
                ForEach(Array(mix.songs.enumerated()), id: \.offset) { i, song in
                    Button { play(mix, at: i) } label: { SongRow(song: labelled(song, in: mix)) }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            status(mix)
        } else {
            ContentUnavailableView {
                Label(store.failure == nil ? "A fresh queue" : "No mix", systemImage: "sparkles")
            } description: {
                Text(store.failure ?? "Forty songs: ones you know and have not heard lately, and ones you have never played.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The song as the list shows it: a new one says so before its artist
    private func labelled(_ song: Song, in mix: Mix) -> Song {
        guard mix.newIds.contains(song.id) else { return song }
        var shown = song
        shown.artist = "New · \(song.artist)"
        return shown
    }

    /// Where a save stands, under the list
    @ViewBuilder private func status(_ mix: Mix) -> some View {
        Group {
            if let count = store.saving {
                Text("Saving, \(count) of \(mix.songs.count)")
            } else if let saved = store.saved {
                Text("Saved as \"\(saved.name)\" on YouTube, so it is on your other devices too"
                     + (saved.failures > 0 ? ". \(saved.failures) songs did not get there" : ""))
            } else if let failure = store.saveFailure {
                Text(failure).foregroundStyle(.red)
            } else if !session.signedIn {
                Text("Sign in under Library to save a mix as a playlist")
            }
        }
        .lyrenneType(.secondary).foregroundStyle(Color.lyOnSurfaceVariant)
    }

    /// Offered here once, to someone signed in who has it off; the switch itself lives in
    /// Settings
    private var reporting: some View {
        Toggle(isOn: $reportPlays) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Count plays on YouTube").font(.subheadline.weight(.semibold))
                Text("Songs you finish here join your YouTube Music history, so mixes and recommendations learn from this \(deviceName) as well as your other devices")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(Color.lyContainer, in: .rect(cornerRadius: LyrenneTokens.radiusTile))
    }

    private var actions: some View {
        Group {
            if let mix = store.mix, !store.building {
                // One row where it fits; on an iPhone Play goes on a row of its own
                ViewThatFits(in: .horizontal) {
                    HStack { another; save; Spacer(); playButton(mix) }
                    VStack(spacing: 10) {
                        playButton(mix)
                        HStack { another; Spacer(minLength: 8); save }.buttonStyle(.lySecondaryCompact)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                HStack {
                    Spacer()
                    Button("Make a mix", systemImage: "sparkles") { make() }
                        .buttonStyle(.lyPrimary)
                        .disabled(store.building)
                }
            }
        }
        .buttonStyle(.lySecondary)
    }

    private var another: some View {
        Button("Another", systemImage: "arrow.triangle.2.circlepath") { make() }.disabled(store.saving != nil).fixedSize()
    }

    private var save: some View {
        Button(store.saved != nil ? "Saved" : "Save as playlist", systemImage: store.saved != nil ? "checkmark" : "text.badge.plus") { store.save(into: library) }
            .disabled(!session.signedIn || store.saved != nil || store.saving != nil)
            .fixedSize()
    }

    private func playButton(_ mix: Mix) -> some View {
        Button("Play", systemImage: "play.fill") { play(mix, at: 0) }.buttonStyle(.lyPrimary).fixedSize()
    }

    private func make() { store.make(liked: library.songs[Playlist.likedSongs.id]) }

    /// Playing belongs to the player, which outlives this sheet
    private func play(_ mix: Mix, at index: Int) {
        player.play(mix.songs, at: index)
        dismiss()
    }
}
#endif
