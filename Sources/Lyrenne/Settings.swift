// The app runs on iPad and iPhone only. Anywhere else (swift test on a Mac or on Linux) this file
// is empty, so the package still builds there and the core tests can run.
#if canImport(UIKit)
import SwiftUI
import LyrenneCore

/// Settings, behind the lyre at the top of the rail (and the gear on Home and in Library on an iPhone or a narrow split).
/// Only switches the app already has, gathered in one place.
struct SettingsSheet: View {
    @Environment(Session.self) private var session
    @Environment(Player.self) private var player
    @Environment(DownloadStore.self) private var downloads
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PlayReporter.settingKey) private var reportPlays = false
    @AppStorage("lyricsRomanize") private var romanize = true
    @AppStorage(LyricsTweaks.sourcesOffKey) private var sourcesOff = ""
    @AppStorage("togetherName") private var togetherName = deviceName
    @AppStorage("searchHistory") private var searchHistory = ""
    @AppStorage("cardSlot") private var cardSlot = CardSlot.lyrics.rawValue
    @State private var showLogin = false
    @State private var confirmSignOut = false

    var body: some View {
        @Bindable var player = player
        NavigationStack {
            List {
                Group {
                    Section {
                        if session.signedIn {
                            Label("Signed in to YouTube Music", systemImage: "person.crop.circle.fill.badge.checkmark")
                            Toggle(isOn: $reportPlays) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Count plays on YouTube")
                                    Text("Songs you finish here join your YouTube Music history")
                                        .lyrenneType(.secondary).foregroundStyle(Color.lyOnSurfaceVariant)
                                }
                            }
                            Button("Sign out", role: .destructive) { confirmSignOut = true }
                        } else {
                            Text(session.message ?? "Sign in to bring your liked songs and playlists, and to save mixes.")
                                .foregroundStyle(Color.lyOnSurfaceVariant)
                            Button("Sign in") { showLogin = true }.foregroundStyle(Color.gold)
                        }
                    } header: { header("Account") }

                    Section {
                        Toggle("Autoplay similar songs", isOn: $player.autoplay)
                    } header: { header("Playback") } footer: {
                        Text("When your playlist or queue runs out, songs like the last one keep playing. Off, the music stops there.")
                    }

                    Section {
                        Segmented(options: CardSlot.allCases.map { ($0.rawValue, $0.label) }, selection: $cardSlot)
                    } header: { header("Player card") } footer: {
                        Text("The fourth button on the player above the tabs, on an iPhone or in a narrow window. Long press the card to change it there too.")
                    }

                    Section {
                        Toggle("Show how lyrics read", isOn: $romanize)
                    } header: { header("Lyrics") } footer: {
                        Text("Romanized Japanese, Korean, Chinese, Cyrillic and other scripts under each line.")
                    }

                    Section {
                        ForEach(LyricsSource.allCases, id: \.self) { source in
                            Toggle(source.label, isOn: Binding {
                                LyricsSource.on(without: sourcesOff).contains(source)
                            } set: { sourcesOff = source.switched(on: $0, in: sourcesOff) })
                        }
                    } header: { header("Lyrics sources") } footer: {
                        Text("Lyrics that follow each word win, then each line, then plain text.")
                    }

                    Section {
                        TextField("Your name", text: $togetherName)
                    } header: { header("Listen Together") } footer: {
                        Text("What the host and others in the room see.")
                    }

                    Section {
                        LabeledContent("Downloads", value: downloads.songs.count == 1 ? "1 song" : "\(downloads.songs.count) songs")
                        Button("Clear recent searches") { searchHistory = "" }
                            .disabled(searchHistory.isEmpty)
                    } header: { header("On this \(deviceName)") } footer: {
                        Text("Downloads are also in the Files app under On My \(deviceName) > Lyrenne.")
                    }

                    Section {
                        LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                        Link("Lyrenne for iPad and iPhone on GitHub", destination: URL(string: "https://github.com/Doctordefector/Lyrenne-iPad")!)
                        Link("Made by Andrei with love <3", destination: URL(string: "https://github.com/Doctordefector")!)
                    } header: { header("About") } footer: {
                        Text("Free and open source (GPL-3.0). Set in Plus Jakarta Sans, under the SIL Open Font License.")
                    }
                }
                .listRowBackground(Color.lyContainerHigh) // on the List itself it does nothing
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.lySurface)
            .tint(.gold)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Sign out of YouTube Music?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { session.signOut() }
            } message: {
                Text("Downloads stay on this \(deviceName).")
            }
        }
        .presentationBackground(Color.lySurface)
        .signInSheet(isPresented: $showLogin)
    }

    private func header(_ title: String) -> some View {
        Text(title).lyrenneType(.label).foregroundStyle(Color.gold).textCase(nil)
    }
}
#endif
