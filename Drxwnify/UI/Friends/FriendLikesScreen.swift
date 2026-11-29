import SwiftUI

/// Screen displaying a friend's liked tracks as a playlist, with play/shuffle and auto-sync toggle.
struct FriendLikesScreen: View {
    let pubkey: String
    @EnvironmentObject private var friends: FriendsHub
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject private var likesSync = FriendLikesSync.shared

    private var name: String {
        friends.data[pubkey]?.name ?? friends.friends.first { $0.pubkey == pubkey }?.name ?? String(pubkey.prefix(8))
    }

    private var likes: FriendsHub.SharedLikes? {
        friends.data[pubkey]?.likes
    }

    private var tracks: [Track] {
        likes?.tracks.map { $0.track } ?? []
    }

    private var isFollowed: Bool {
        likesSync.isFollowed(pubkey)
    }

    var body: some View {
        let title = String(format: L("friend_likes_playlist_name"), name)
        SelectableTrackList {
            Section {
                VStack(spacing: 12) {
                    FriendAvatar(name: name, avatar: friends.data[pubkey]?.avatar, size: 80)
                    Text(title)
                        .font(.headline.weight(.bold))
                        .multilineTextAlignment(.center)
                    if let likes, likes.total > tracks.count {
                        Text(L("friend_likes_shown", tracks.count, likes.total))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Text(LPlural("n_song", tracks.count))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    if likes != nil, !tracks.isEmpty {
                        Button(action: toggleFollow) {
                            Label(
                                isFollowed ? L("ios_unfollow_playlist") : L("ios_follow_playlist"),
                                systemImage: isFollowed ? "checkmark.circle.fill" : "plus.circle"
                            )
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.accentColor.opacity(isFollowed ? 0.2 : 0.9)))
                            .foregroundColor(isFollowed ? .accentColor : .white)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .listRowBackground(Color.clear)
            }

            if !tracks.isEmpty {
                TrackPlayShuffleRow(tracks: tracks, queueTitle: title)
                ForEach(Array(tracks.enumerated()), id: \.offset) { i, track in
                    TrackRow(track: track, context: tracks, index: i, queueTitle: title)
                }
            } else {
                Text(L("friend_likes_none"))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .listRowBackground(Color.clear)
            }

            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { friends.startLive() }
        .onDisappear { friends.stopLive() }
    }

    private func toggleFollow() {
        if isFollowed {
            likesSync.unfollow(pubkey: pubkey)
        } else if let l = likes {
            let title = String(format: L("friend_likes_playlist_name"), name)
            likesSync.follow(pubkey: pubkey, title: title, likes: l, db: env.database)
        }
    }
}
