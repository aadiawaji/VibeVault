import SwiftUI

/// The queue: what's playing now and what's up next, with reordering and removal.
struct QueueView: View {
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var editMode: EditMode = .inactive

    var body: some View {
        NavigationStack {
            List {
                if let current = player.currentTrack {
                    Section {
                        HStack(spacing: 12) {
                            ArtworkView(track: current, cornerRadius: 8, maxPixel: 160)
                                .frame(width: 48, height: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(current.title)
                                    .font(.system(.body, design: .rounded).weight(.semibold))
                                    .foregroundStyle(Theme.accentSoft)
                                    .lineLimit(1)
                                Text(current.displayCreator)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            NowPlayingBars(isAnimating: player.isPlaying)
                                .frame(width: 18, height: 16)
                        }
                        .listRowBackground(Color.clear)
                    } header: {
                        ListSectionTitle("Now Playing")
                    }
                }

                Section {
                    if player.upNext.isEmpty {
                        Text(player.repeatMode == .all ? "Repeat is on: the queue starts over after this sound." : "Nothing queued. Use “Play Next” or “Add to Queue” on any sound.")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .listRowBackground(Color.clear)
                    } else {
                        ForEach(Array(player.upNext.enumerated()), id: \.offset) { offset, track in
                            Button {
                                player.playFromUpNext(offset: offset)
                            } label: {
                                HStack(spacing: 12) {
                                    ArtworkView(track: track, cornerRadius: 8, maxPixel: 160)
                                        .frame(width: 44, height: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.title)
                                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(1)
                                        Text("\(track.displayCreator) · \(track.playableDuration.mmss)")
                                            .font(.caption)
                                            .foregroundStyle(Theme.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                        }
                        .onMove { source, destination in
                            player.moveUpNext(fromOffsets: source, toOffset: destination)
                        }
                        .onDelete { offsets in
                            player.removeUpNext(atOffsets: offsets)
                        }
                    }
                } header: {
                    HStack {
                        ListSectionTitle("Up Next")
                        Spacer()
                        if !player.upNext.isEmpty {
                            Button("Clear") { withAnimation { player.clearUpNext() } }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.accentSoft)
                                .textCase(nil)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, $editMode)
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 4) {
                        Button { player.toggleShuffle() } label: {
                            Image(systemName: "shuffle")
                                .foregroundStyle(player.isShuffled ? Theme.accentPale : Theme.textSecondary)
                        }
                        Button { player.cycleRepeatMode() } label: {
                            Image(systemName: player.repeatMode.symbol)
                                .foregroundStyle(player.repeatMode == .off ? Theme.textSecondary : Theme.accentPale)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(editMode.isEditing ? "Done" : "Edit") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    .fontWeight(.semibold)
                    .disabled(player.upNext.isEmpty && !editMode.isEditing)
                }
            }
        }
    }
}
