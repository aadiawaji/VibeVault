import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppRouter.self) private var router
    @Query private var tracks: [Track]
    @Query private var playlists: [Playlist]

    @AppStorage("vv.pasteBannerEnabled") private var pasteBannerEnabled = true
    @AppStorage("vv.linkImportEnabled") private var linkImportEnabled = true
    @AppStorage(ImportCenter.autoTrimOutroKey) private var autoTrimOutro = true

    @State private var storageBytes: Int64 = 0
    @State private var isScanning = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    statRow("Sounds", value: "\(tracks.count)", symbol: "waveform")
                    statRow("Playlists", value: "\(playlists.count)", symbol: "music.note.list")
                    statRow("Liked", value: "\(tracks.filter(\.isFavorite).count)", symbol: "heart.fill")
                    statRow("Storage used", value: ByteCountFormatter.string(fromByteCount: storageBytes, countStyle: .file), symbol: "internaldrive")
                } header: {
                    Text("Your Library")
                } footer: {
                    Text("Everything is stored on this iPhone only: no account, no cloud, no tracking. Sounds play offline.")
                }

                Section {
                    Toggle(isOn: $autoTrimOutro) {
                        Label("Remove TikTok ending", systemImage: "scissors")
                    }
                    Toggle(isOn: $linkImportEnabled) {
                        Label("TikTok link import", systemImage: "link")
                    }
                    Toggle(isOn: $pasteBannerEnabled) {
                        Label("Offer to import copied links", systemImage: "doc.on.clipboard")
                    }
                    .disabled(!linkImportEnabled)
                } header: {
                    Text("Importing")
                } footer: {
                    Text("Remove TikTok ending stops saved TikToks before the logo and \u{201C}boop\u{201D} at the end. It never changes the file: undo it in Edit Details & Trim. Link import is an optional extra that reads TikTok's public web page. It can stop working whenever TikTok changes its site. Importing a saved video always works.")
                }

                Section {
                    Button {
                        Task {
                            isScanning = true
                            let before = tracks.count
                            await LibraryStore.recoverOrphanedAudio(context: modelContext)
                            isScanning = false
                            let found = max(0, tracks.count - before)
                            router.showToast(found == 0 ? "Library is complete" : "Recovered \(found) sound\(found == 1 ? "" : "s")",
                                             symbol: "checkmark.seal.fill")
                            storageBytes = FileStore.storageUsed()
                        }
                    } label: {
                        HStack {
                            Label("Scan for missing sounds", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if isScanning { ProgressView() }
                        }
                    }
                    .disabled(isScanning)
                } header: {
                    Text("Maintenance")
                } footer: {
                    Text("Re-adds any audio file in BetterMusic's storage that isn't in the library.")
                }

                Section {
                    infoRow(symbol: "lock.iphone", title: "Background playback",
                            text: "Keeps playing when your phone is locked or another app is open. Controls appear on the Lock Screen and in Control Center.")
                    infoRow(symbol: "airpodspro", title: "AirPods & Bluetooth",
                            text: "Tap or squeeze to play, pause and skip. Playback pauses when you take your AirPods out.")
                    infoRow(symbol: "scissors", title: "The TikTok ending",
                            text: "Saved TikToks end with a logo and a short jingle. BetterMusic cuts it automatically when you import a video. For sounds imported before, open Edit Details & Trim to cut it.")
                } header: {
                    Text("Good to know")
                }

                Section {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                            .foregroundStyle(Theme.textSecondary)
                    }
                } footer: {
                    Text("BetterMusic")
                }
            }
            .scrollContentBackground(.hidden)
            .background(MusicBackground())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .task {
                storageBytes = await Task.detached { FileStore.storageUsed() }.value
            }
        }
    }

    private func statRow(_ title: String, value: String, symbol: String) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            Text(value)
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
        }
        .listRowBackground(Theme.surface)
    }

    private func infoRow(symbol: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.accentSoft)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.vertical, 2)
    }
}
