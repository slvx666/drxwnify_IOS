import SwiftUI
import ImageIO

/// Вкладка «Вместе»: профиль, запросы в друзья, друзья с тем, что они слушают, и чаты (SOC-0xx, SOC-1xx).
struct TogetherScreen: View {
    @EnvironmentObject private var friends: FriendsHub
    @EnvironmentObject private var chats: ChatHub

    var body: some View {
        Group {
            if friends.hasProfile {
                TogetherTabs()
            } else {
                CreateProfileView()
            }
        }
        .navigationTitle(L("together"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            friends.startLive()
            chats.hold("screen", true)
            ChatNotifier.requestPermission()
        }
        .onDisappear {
            friends.stopLive()
            chats.hold("screen", false)
        }
    }
}

/// Куда перейти из вкладок «Вместе». Ссылки внутри листаемого `TabView` на iOS 15–16 не срабатывают,
/// поэтому строки только запоминают цель, а переход делает ссылка снаружи вкладок.
final class TogetherNav: ObservableObject {
    @Published var chat: String?
    @Published var friend: String?
    @Published var profile = false
    @Published var collab: String?
    @Published var collabOwner = ""
}

/// Вкладки «Вместе», как на Android: Чаты, Друзья, Слушать вместе; листаются свайпом.
private struct TogetherTabs: View {
    @EnvironmentObject private var chats: ChatHub
    /// Первой открывается вкладка «Чаты» (первая по порядку, как на Android).
    @State private var page = 0
    @StateObject private var nav = TogetherNav()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                tab(0, chats.unreadTotal > 0 ? "\(L("chats_title")) · \(chats.unreadTotal)" : L("chats_title"))
                tab(1, L("friends_title"))
                tab(2, L("listen_together"))
            }
            .padding(.horizontal, 8)
            Divider()
            TabView(selection: $page) {
                ChatsListView().tag(0)
                FriendsListView().tag(1)
                ListenTogetherTab().tag(2)
            }
            .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
            .environmentObject(nav)
        }
        .background(Group {
            NavigationLink(destination: ChatScreen(peer: nav.chat ?? ""),
                           isActive: Binding(get: { nav.chat != nil }, set: { if !$0 { nav.chat = nil } })) { EmptyView() }
            NavigationLink(destination: FriendScreen(pubkey: nav.friend ?? ""),
                           isActive: Binding(get: { nav.friend != nil }, set: { if !$0 { nav.friend = nil } })) { EmptyView() }
            NavigationLink(destination: MyProfileScreen(), isActive: $nav.profile) { EmptyView() }
            NavigationLink(destination: CollabPlaylistScreen(owner: nav.collabOwner, playlistId: nav.collab ?? ""),
                           isActive: Binding(get: { nav.collab != nil }, set: { if !$0 { nav.collab = nil } })) { EmptyView() }
        }.opacity(0))
    }

    private func tab(_ index: Int, _ title: String) -> some View {
        Button(action: { withAnimation { page = index } }) {
            VStack(spacing: 6) {
                Text(title).font(.subheadline.weight(page == index ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundColor(page == index ? .accentColor : .secondary)
                Capsule().fill(page == index ? Color.accentColor : Color.clear).frame(width: 36, height: 3)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
        }
        .buttonStyle(PlainButtonStyle())
    }
}

/// Вкладка «Чаты»: переписки по времени последнего сообщения.
private struct ChatsListView: View {
    @EnvironmentObject private var chats: ChatHub
    @EnvironmentObject private var nav: TogetherNav

    var body: some View {
        List {
            ForEach(chats.previews) { p in
                Button(action: { nav.chat = p.last.peer }) {
                    ChatPreviewRow(preview: p).contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
                .themedRow()
            }
            if chats.previews.isEmpty {
                Text(L("ios_chats_empty")).foregroundColor(.secondary).listRowBackground(Color.clear)
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }
        .listStyle(PlainListStyle())
        .refreshable { chats.refresh() }
    }
}

/// Вкладка «Слушать вместе»: друзья, которые сейчас слушают и разрешили слушать с ними.
private struct ListenTogetherTab: View {
    @EnvironmentObject private var friends: FriendsHub
    @EnvironmentObject private var nav: TogetherNav
    @ObservedObject private var client = ListenTogetherClient.shared
    @State private var joinCode = ""
    @State private var hostName = ""
    @State private var showCopied = false

    private var live: [FriendsHub.Friend] {
        friends.friends.filter { f in
            guard let n = friends.data[f.pubkey]?.now else { return false }
            return n.isLive() && n.listenAlong
        }
    }

    var body: some View {
        List { ThemedRows {
            // Server Room Section
            if let state = client.roomState {
                Section(header: Text(L("ios_listen_room"))) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L("ios_listen_room_code") + ": \(state.roomCode)")
                                .font(.system(.headline, design: .monospaced))
                            Text(client.role == .host ? L("ios_listen_role_host") : L("ios_listen_role_guest"))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button(action: {
                            UIPasteboard.general.string = state.roomCode
                            showCopied = true
                        }) {
                            Image(systemName: showCopied ? "checkmark" : "doc.on.doc")
                                .font(.subheadline)
                        }
                    }

                    if let ct = state.currentTrack {
                        HStack(spacing: 10) {
                            ArtworkView(url: ct.thumbnail, size: 40, cornerRadius: 6)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ct.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(ct.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: state.isPlaying ? "speaker.wave.2.fill" : "speaker.slash")
                                .foregroundColor(.accentColor)
                        }
                    }

                    // Pending requests for host
                    if client.role == .host && !client.pendingJoinRequests.isEmpty {
                        ForEach(client.pendingJoinRequests, id: \.userId) { req in
                            HStack {
                                Text(req.username).font(.subheadline)
                                Spacer()
                                Button(action: { client.approveJoin(userId: req.userId) }) {
                                    Text(L("approve")).font(.caption.weight(.semibold)).foregroundColor(.green)
                                }
                                Button(action: { client.rejectJoin(userId: req.userId) }) {
                                    Text(L("reject")).font(.caption).foregroundColor(.red)
                                }
                            }
                        }
                    }

                    // Suggestions for host
                    if client.role == .host && !client.suggestions.isEmpty {
                        ForEach(client.suggestions) { sug in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sug.trackInfo.title).font(.subheadline).lineLimit(1)
                                    Text(sug.fromUsername).font(.caption2).foregroundColor(.secondary)
                                }
                                Spacer()
                                Button(action: { client.approveSuggestion(id: sug.suggestionId) }) {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                                }
                                Button(action: { client.rejectSuggestion(id: sug.suggestionId) }) {
                                    Image(systemName: "xmark.circle.fill").foregroundColor(.red)
                                }
                            }
                        }
                    }

                    // Users list
                    ForEach(state.users) { u in
                        HStack {
                            Text(u.username).font(.subheadline)
                            if u.isHost {
                                Text(L("ios_listen_role_host"))
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Capsule().fill(Color.accentColor.opacity(0.2)))
                                    .foregroundColor(.accentColor)
                            }
                            Spacer()
                            if client.role == .host && !u.isHost {
                                Button(action: { client.kickUser(userId: u.userId) }) {
                                    Image(systemName: "person.crop.circle.badge.minus")
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }

                    Button(action: { client.leaveRoom() }) {
                        Label(L("ios_listen_leave_room"), systemImage: "xmark.circle")
                            .foregroundColor(.red)
                    }
                }
            } else {
                Section(header: Text(L("ios_listen_together_title")), footer: Text(L("ios_listen_together_desc"))) {
                    HStack {
                        TextField(L("ios_listen_room_code_prompt"), text: $joinCode)
                            .autocapitalization(.allCharacters)
                            .disableAutocorrection(true)
                        Button(action: {
                            let name = (client.preferredUsername.isEmpty ? nil : client.preferredUsername) ?? friends.profile?.name ?? "Guest"
                            client.joinRoom(roomCode: joinCode, username: name)
                        }) {
                            Text(L("ios_listen_join_btn"))
                                .font(.subheadline.weight(.semibold))
                        }
                        .disabled(joinCode.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    Button(action: {
                        let name = (client.preferredUsername.isEmpty ? nil : client.preferredUsername) ?? friends.profile?.name ?? "Host"
                        client.createRoom(username: name)
                    }) {
                        Label(L("ios_listen_create_room"), systemImage: "plus.circle")
                    }

                    if client.connectionState == .connecting {
                        HStack {
                            ProgressView()
                            Text(L("connecting")).font(.caption).foregroundColor(.secondary)
                        }
                    } else if let err = client.errorMessage {
                        Text(err).font(.caption).foregroundColor(.red)
                    }
                }
            }

            // Nostr Listen Along Section
            if let id = friends.listeningTo {
                Section {
                    Button(action: friends.stopListenAlong) {
                        Label(L("ios_listen_along_stop") + " · " + (friends.data[id]?.name ?? ""), systemImage: "stop.circle")
                    }
                }
            }
            Section(header: Text(L("ios_listen_along")), footer: Text(L("ios_listen_tab_hint"))) {
                ForEach(live) { f in
                    HStack {
                        Button(action: { nav.friend = f.pubkey }) {
                        HStack {
                            FriendRow(friend: f)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                    .themedRow()
                        Button(action: { friends.startListenAlong(f.pubkey) }) {
                            Image(systemName: friends.listeningTo == f.pubkey ? "headphones.circle.fill" : "headphones")
                                .font(.title3).foregroundColor(.accentColor)
                        }
                        .buttonStyle(BorderlessButtonStyle())
                    }
                }
                if live.isEmpty {
                    Text(L("ios_listen_tab_empty")).foregroundColor(.secondary)
                }
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .refreshable { friends.restartLive() }
    }
}

/// Аватар друга: base64-JPEG или первая буква имени.
///
/// Картинка раскодируется один раз, в фоне и сразу под размер кружка. Раньше `UIImage(data:)` стоял прямо в `body`:
/// на каждую перерисовку (а странички друзей перерисовываются от каждого события с релеев) и на каждую прокрутку
/// система заново раскодировала полноразмерный JPEG на главном потоке — на iPhone 8 до 1,5 с, нажатия терялись.
struct FriendAvatar: View {
    let name: String
    let avatar: String?
    var size: CGFloat = 44

    @StateObject private var loader = AvatarLoader()

    var body: some View {
        Group {
            if let image = loader.image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.accentColor.opacity(0.35)
                    Text(String(name.first ?? "?").uppercased()).font(.system(size: size * 0.42, weight: .bold)).foregroundColor(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .onAppear { loader.load(avatar, size: size) }
        .onChange(of: avatar) { loader.load($0, size: size) }
        .onChange(of: size) { loader.load(avatar, size: $0) }
    }
}

final class AvatarLoader: ObservableObject {
    @Published private(set) var image: UIImage?
    private var key: AvatarImages.Key?

    func load(_ avatar: String?, size: CGFloat) {
        guard let a = avatar, !a.isEmpty else { key = nil; if image != nil { image = nil }; return }
        let k = AvatarImages.Key(avatar: a, pixels: Int(size * UIScreen.main.scale))
        if k == key { return }
        key = k
        if let cached = AvatarImages.cached(k) { image = cached; return }
        AvatarImages.decode(k) { [weak self] img in
            guard let self = self, self.key == k else { return }
            self.image = img
        }
    }
}

/// Раскодированные аватары: по строке base64 и размеру в пикселях; раскодирование и уменьшение — в фоне.
enum AvatarImages {
    struct Key: Hashable {
        let avatar: String
        let pixels: Int
    }

    private static var cache: [Key: UIImage] = [:]
    private static var waiting: [Key: [(UIImage?) -> Void]] = [:]
    private static let queue = DispatchQueue(label: "avatar.decode", qos: .userInitiated)

    static func cached(_ k: Key) -> UIImage? { cache[k] }

    static func decode(_ k: Key, _ done: @escaping (UIImage?) -> Void) {
        if waiting[k] != nil { waiting[k]?.append(done); return }
        waiting[k] = [done]
        queue.async {
            let img = make(k)
            DispatchQueue.main.async {
                if let img = img {
                    if cache.count > 64 { cache.removeAll() }
                    cache[k] = img
                }
                for d in waiting.removeValue(forKey: k) ?? [] { d(img) }
            }
        }
    }

    private static func make(_ k: Key) -> UIImage? {
        guard let data = Data(base64Encoded: k.avatar, options: .ignoreUnknownCharacters),
              let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(k.pixels, 32),
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

private struct CreateProfileView: View {
    @EnvironmentObject private var friends: FriendsHub
    @State private var name = ""
    @State private var nsec = ""
    @State private var error: String?

    var body: some View {
        Form { ThemedRows {
            Section(header: Text(L("ios_friends_create")), footer: Text(L("ios_friends_create_hint"))) {
                TextField(L("ios_friends_name"), text: $name)
                Button(L("ios_friends_create_action")) { friends.createProfile(name: name) }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Section(header: Text(L("ios_friends_restore")), footer: Text(error ?? L("ios_friends_restore_hint")).foregroundColor(error == nil ? .secondary : .red)) {
                SecureField("nsec1…", text: $nsec)
                Button(L("ios_friends_restore_action")) {
                    if !friends.importProfile(nsec: nsec, name: name) { error = L("ios_friends_bad_key") }
                }
                .disabled(nsec.isEmpty)
            }
        }}
        .themedList()
    }
}

private struct FriendsListView: View {
    @EnvironmentObject private var friends: FriendsHub
    @EnvironmentObject private var chats: ChatHub
    @EnvironmentObject private var nav: TogetherNav
    @State private var showAdd = false
    @State private var shareItems: [Any]?
    /// Время раз в полминуты: «слушает сейчас» гаснет само, когда устарело.
    @State private var clock = FriendsHub.nowMs()

    private var sortedFriends: [FriendsHub.Friend] {
        friends.friends.sorted { a, b in
            let pa = friends.pinned.contains(a.pubkey), pb = friends.pinned.contains(b.pubkey)
            if pa != pb { return pa }
            // Остальные по активности (Android 2.3.0): слушает сейчас → по последнему слову (свежее выше) → молчащие.
            let na = friends.data[a.pubkey]?.now?.isLive(clock) == true, nb = friends.data[b.pubkey]?.now?.isLive(clock) == true
            if na != nb { return na }
            let ta = friends.data[a.pubkey]?.now?.at ?? 0, tb = friends.data[b.pubkey]?.now?.at ?? 0
            if ta != tb { return ta > tb }
            return a.name.lowercased() < b.name.lowercased()
        }
    }

    var body: some View {
        List { ThemedRows {
            if let me = friends.profile {
                Section {
                    Button(action: { nav.profile = true }) {
                        HStack(spacing: 12) {
                            FriendAvatar(name: me.name, avatar: me.avatar, size: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(me.name.isEmpty ? L("ios_friends_no_name") : me.name).font(.headline).foregroundColor(.primary)
                                Text(L("ios_friends_my_profile")).font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                    HStack(spacing: 10) {
                        Button(action: { if let link = friends.inviteLink() { shareItems = [link] } }) {
                            Label(L("friends_invite_short"), systemImage: "link.badge.plus")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundColor(Color(.systemBackground))
                                .background(Capsule().fill(Color.accentColor))
                        }
                        .buttonStyle(BorderlessButtonStyle())
                        Button(action: { showAdd = true }) {
                            Label(L("friends_add"), systemImage: "person.badge.plus")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundColor(.primary)
                                .background(Capsule().fill(Color.secondary.opacity(0.25)))
                        }
                        .buttonStyle(BorderlessButtonStyle())
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }
            }
            if !friends.requests.isEmpty {
                Section(header: Text(L("ios_friends_requests"))) {
                    ForEach(friends.requests) { r in
                        HStack {
                            FriendAvatar(name: r.name, avatar: friends.data[r.pubkey]?.avatar, size: 40)
                            Text(r.name.isEmpty ? String(r.pubkey.prefix(8)) : r.name)
                            Spacer()
                            Button(action: { friends.addFriend(r.pubkey, name: r.name) }) {
                                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundColor(.green)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                            Button(action: { friends.dismissRequest(r.pubkey) }) {
                                Image(systemName: "xmark.circle").font(.title2).foregroundColor(.secondary)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                        }
                    }
                }
            }
            Section(header: Text("\(L("friends_title")) · \(friends.friends.count)")) {
                ForEach(sortedFriends) { f in
                    Button(action: { nav.friend = f.pubkey }) {
                        HStack {
                            FriendRow(friend: f)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                    .themedRow()
                }
                if friends.friends.isEmpty {
                    Text(L("ios_friends_empty")).foregroundColor(.secondary)
                }
            }
            CollabPlaylistsSection()
            Color.clear.frame(height: 1).listRowBackground(Color.clear).miniPlayerInset()
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .refreshable { friends.restartLive() }
        .sheet(isPresented: $showAdd) { AddFriendSheet().environmentObject(friends) }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in clock = FriendsHub.nowMs() }
        .sheet(isPresented: Binding(get: { shareItems != nil }, set: { if !$0 { shareItems = nil } })) { ShareSheet(items: shareItems ?? []) }
    }
}

private struct CollabPlaylistsSection: View {
    @EnvironmentObject private var friends: FriendsHub
    @EnvironmentObject private var nav: TogetherNav
    @ObservedObject private var manager = CollabPlaylistManager.shared
    @State private var creating = false
    @State private var name = ""

    var body: some View {
        Section(header: Text("\(L("collab_playlists_title")) · \(manager.playlists.count)/\(CollabPlaylistManager.maxPlaylists)")) {
            ForEach(manager.playlists) { playlist in
                Button(action: {
                    nav.collabOwner = playlist.ownerPubkey
                    nav.collab = playlist.id
                }) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(playlist.name).foregroundColor(.primary)
                            Text(LPlural("n_song", playlist.tracks.count)).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        if playlist.roundRobin { Text(L("collab_party_round_robin")).font(.caption).foregroundColor(.accentColor) }
                        Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            if manager.playlists.count < CollabPlaylistManager.maxPlaylists {
                Button(action: { creating = true }) {
                    Label(L("collab_playlist_create"), systemImage: "plus")
                }
            }
        }
        .alert(L("collab_playlist_create"), isPresented: $creating) {
            TextField(L("collab_playlist_name_hint"), text: $name)
            Button(L("cancel"), role: .cancel) { name = "" }
            Button(L("create")) {
                _ = manager.create(name: name)
                name = ""
            }
        }
    }
}

private struct FriendRow: View {
    let friend: FriendsHub.Friend
    @EnvironmentObject private var friends: FriendsHub

    var body: some View {
        let d = friends.data[friend.pubkey]
        HStack(spacing: 12) {
            FriendAvatar(name: d?.name ?? friend.name, avatar: d?.avatar)
                .overlay(d?.now?.isLive() == true
                         ? Circle().fill(Color.green).frame(width: 12, height: 12)
                            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2))
                         : nil,
                         alignment: .bottomTrailing)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(d?.name ?? friend.name).lineLimit(1)
                    if friend.pubkey == FriendsHub.developerPubkey {
                        Image(systemName: "checkmark.seal.fill").font(.caption).foregroundColor(.accentColor)
                    }
                    if friends.pinned.contains(friend.pubkey) { Image(systemName: "pin.fill").font(.caption2).foregroundColor(.secondary) }
                }
                if let now = d?.now {
                    HStack(spacing: 4) {
                        Image(systemName: now.isLive() ? "waveform" : "pause.fill").font(.caption2)
                            .foregroundColor(now.isLive() ? .green : .secondary)
                        Text("\(now.track.artist) — \(now.track.title)").font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }
}

private struct ChatPreviewRow: View {
    let preview: ChatPreview
    @EnvironmentObject private var friends: FriendsHub
    @EnvironmentObject private var chats: ChatHub

    var body: some View {
        let peer = preview.last.peer
        let d = friends.data[peer]
        let name = d?.name ?? friends.friends.first { $0.pubkey == peer }?.name ?? String(peer.prefix(8))
        HStack(spacing: 12) {
            FriendAvatar(name: name, avatar: d?.avatar, size: 50)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.body.weight(.semibold)).lineLimit(1)
                Text(chats.isTyping(peer) ? L("ios_typing") : previewText)
                    .font(.subheadline).foregroundColor(chats.isTyping(peer) ? .accentColor : .secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            // Справа, как на Android и в Telegram: галочки и время, под ними — непрочитанные.
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 3) {
                    if preview.last.mine {
                        Image(systemName: preview.last.read ? "checkmark.circle.fill" : "checkmark").font(.caption2).foregroundColor(.accentColor)
                    }
                    Text(when(preview.last.ts)).font(.caption).foregroundColor(.secondary)
                }
                if preview.unread > 0 {
                    Text("\(preview.unread)").font(.caption2.weight(.bold)).foregroundColor(Color(.systemBackground))
                        .padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(Color.accentColor))
                } else {
                    Text(" ").font(.caption2).padding(.vertical, 3)
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// Сегодня — время, на этой неделе — день недели, раньше — дата.
    private func when(_ ms: Int64) -> String {
        let d = Date(timeIntervalSince1970: Double(ms) / 1000)
        let cal = Calendar.current
        let f = DateFormatter()
        f.locale = Locale(identifier: AppLanguage.current)
        if cal.isDateInToday(d) { f.dateFormat = "HH:mm" }
        else if let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: Date())).day, days < 7 { f.dateFormat = "EE" }
        else { f.dateFormat = "dd.MM.yy" }
        return f.string(from: d)
    }

    private var previewText: String {
        let m = preview.last
        let body = m.text.isEmpty ? (m.card.map { "♪ " + $0.label } ?? "") : Stickers.plain(m.text)
        return (m.mine ? L("ios_you") + ": " : "") + body
    }
}

/// Добавить друга: код (npub), ссылка-приглашение или поиск по нику.
private struct AddFriendSheet: View {
    @EnvironmentObject private var friends: FriendsHub
    @Environment(\.presentationMode) private var presentation
    @State private var code = ""
    @State private var query = ""
    @State private var found: [FriendsHub.Found] = []
    @State private var searching = false
    @State private var error: String?

    var body: some View {
        NavigationView {
            Form { ThemedRows {
                Section(header: Text(L("ios_friends_by_code")), footer: Text(error ?? L("ios_friends_by_code_hint")).foregroundColor(error == nil ? .secondary : .red)) {
                    TextField("npub1… / https://drxwnify.pages.dev/add/…", text: $code).autocapitalization(.none).disableAutocorrection(true)
                    Button(L("ios_friends_add")) {
                        if let pub = friends.parseCode(code) {
                            friends.addFriend(pub)
                            presentation.wrappedValue.dismiss()
                        } else {
                            error = L("ios_friends_bad_code")
                        }
                    }
                    .disabled(code.isEmpty)
                    Button(L("ios_paste")) { code = UIPasteboard.general.string ?? "" }
                }
                Section(header: Text(L("ios_friends_by_name"))) {
                    HStack {
                        TextField(L("ios_friends_name"), text: $query, onCommit: search)
                        if searching { ProgressView() } else { Button(L("search"), action: search).disabled(query.count < 2) }
                    }
                    ForEach(found) { f in
                        HStack {
                            FriendAvatar(name: f.name, avatar: f.avatar, size: 36)
                            Text(f.name)
                            Spacer()
                            if friends.friends.contains(where: { $0.pubkey == f.pubkey }) {
                                Image(systemName: "checkmark").foregroundColor(.secondary)
                            } else {
                                Button(L("ios_friends_add")) { friends.addFriend(f.pubkey, name: f.name) }.buttonStyle(BorderlessButtonStyle())
                            }
                        }
                    }
                }
            }}
            .themedList()
            .navigationTitle(L("ios_friends_add"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(leading: Button(L("close")) { presentation.wrappedValue.dismiss() })
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func search() {
        guard query.count >= 2 else { return }
        searching = true
        friends.searchByName(query) { list in
            found = list
            searching = false
        }
    }
}

/// Свой профиль: имя, код, приватность, резервный ключ.
struct MyProfileScreen: View {
    @EnvironmentObject private var friends: FriendsHub
    @State private var name = ""
    @State private var showKey = false
    @State private var shareItems: [Any]?

    private func audienceTitle(_ a: FriendsHub.Audience) -> String {
        switch a {
        case .NOBODY: return L("ios_audience_nobody")
        case .VERIFIED: return L("ios_audience_verified")
        case .FRIENDS: return L("ios_audience_friends")
        case .EVERYONE: return L("ios_audience_everyone")
        }
    }

    private func audiencePicker(_ title: String, _ keyPath: WritableKeyPath<FriendsHub.Privacy, FriendsHub.Audience>) -> some View {
        Picker(title, selection: Binding(get: { friends.privacy[keyPath: keyPath] }, set: {
            var p = friends.privacy
            p[keyPath: keyPath] = $0
            friends.setPrivacy(p)
        })) {
            ForEach(FriendsHub.Audience.allCases, id: \.self) { Text(audienceTitle($0)).tag($0) }
        }
    }

    private func toggle(_ title: String, _ keyPath: WritableKeyPath<FriendsHub.Privacy, Bool>) -> some View {
        Toggle(title, isOn: Binding(get: { friends.privacy[keyPath: keyPath] }, set: {
            var p = friends.privacy
            p[keyPath: keyPath] = $0
            friends.setPrivacy(p)
        }))
    }

    var body: some View {
        Form { ThemedRows {
            if let me = friends.profile {
                Section {
                    HStack {
                        FriendAvatar(name: me.name, avatar: me.avatar, size: 64)
                        TextField(L("ios_friends_name"), text: $name, onCommit: { friends.rename(name) })
                            .font(.title3.weight(.semibold))
                    }
                    Button(action: { if let link = friends.inviteLink() { shareItems = [link] } }) {
                        Label(L("ios_friends_invite"), systemImage: "square.and.arrow.up")
                    }
                    Button(action: { UIPasteboard.general.string = me.code }) {
                        Label(L("ios_friends_copy_code"), systemImage: "doc.on.doc")
                    }
                    Text(me.code).font(.system(.caption, design: .monospaced)).foregroundColor(.secondary).lineLimit(1)
                    if let tags = friends.myPortrait?.tags, !tags.isEmpty { PortraitTags(tags: tags) }
                    NavigationLink(destination: ProfilePreviewScreen()) {
                        Label(L("ios_how_others_see"), systemImage: "eye")
                    }
                }
            }
            // Свой портрет прямо в профиле, как на Android.
            if let portrait = friends.myPortrait {
                PortraitSection(portrait: portrait, queueTitle: friends.profile?.name ?? "")
            }
            Section(header: Text(L("ios_privacy"))) {
                audiencePicker(L("ios_privacy_now"), \.nowPlaying)
                audiencePicker(L("ios_privacy_history"), \.history)
                audiencePicker(L("ios_privacy_playlists"), \.playlists)
                audiencePicker(L("ios_privacy_stats"), \.stats)
                toggle(L("ios_privacy_discoverable"), \.discoverable)
                toggle(L("ios_privacy_along"), \.listenAlong)
                toggle(L("ios_privacy_read"), \.readReceipts)
            }
            Section(footer: Text(L("ios_friends_key_hint"))) {
                Button(L("ios_friends_show_key")) { showKey.toggle() }
                if showKey, let key = friends.backupKey() {
                    Text(key).font(.system(.caption, design: .monospaced))
                    Button(L("ios_friends_copy_key")) { UIPasteboard.general.string = key }
                }
            }
        }}
        .themedList()
        .navigationTitle(L("ios_friends_my_profile"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = friends.profile?.name ?? "" }
        .sheet(isPresented: Binding(get: { shareItems != nil }, set: { if !$0 { shareItems = nil } })) { ShareSheet(items: shareItems ?? []) }
    }
}
