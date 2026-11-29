import SwiftUI

struct ListenTogetherSettingsScreen: View {
    @ObservedObject var settings: TypedStore
    @ObservedObject private var client = ListenTogetherClient.shared
    @State private var server = ""
    @State private var username = ""
    @State private var blocked = ""

    var body: some View {
        List {
            Section {
                TextField(L("listen_together_server_url"), text: $server)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .disabled(client.roomState != nil)
                    .onSubmit { client.setServerUrl(server.trimmingCharacters(in: .whitespacesAndNewlines)) }
                TextField(L("listen_together_username"), text: $username)
                    .disabled(client.roomState != nil)
                    .onSubmit { settings.set(PK.listenTogetherUsername, username.trimmingCharacters(in: .whitespacesAndNewlines)) }
            }
            Section {
                PrefToggle(title: L("listen_together_auto_approval_joins"), key: PK.listenTogetherAutoApproval,
                           defaultValue: false, settings: settings)
                    .disabled(client.roomState != nil && client.role != .host)
                PrefToggle(title: L("listen_together_auto_approval_suggestions"), key: PK.listenTogetherAutoApproveSuggestions,
                           defaultValue: false, settings: settings)
                    .disabled(client.roomState != nil && client.role != .host)
                PrefToggle(title: L("listen_together_sync_volume"), key: PK.listenTogetherSyncVolume,
                           defaultValue: true, settings: settings)
            }
            Section(header: Text(L("listen_together_blocked_users")), footer: Text(L("listen_together_blocked_users"))) {
                TextField(L("listen_together_blocked_users"), text: $blocked)
                    .onSubmit { settings.set(PK.listenTogetherBlockedUsers, blocked) }
            }
        }
        .listStyle(InsetGroupedListStyle())
        .navigationTitle(L("listen_together"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            server = settings.get(PK.listenTogetherServerUrl) ?? ListenTogetherServers.defaultServerUrl
            username = settings.get(PK.listenTogetherUsername) ?? ""
            blocked = settings.get(PK.listenTogetherBlockedUsers) ?? ""
        }
        .onDisappear {
            if client.roomState == nil {
                client.setServerUrl(server.trimmingCharacters(in: .whitespacesAndNewlines))
                settings.set(PK.listenTogetherUsername, username.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            settings.set(PK.listenTogetherBlockedUsers, blocked)
        }
    }
}
