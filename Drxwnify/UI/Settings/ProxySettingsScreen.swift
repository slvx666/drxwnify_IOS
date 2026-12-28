import SwiftUI

/// Экран настройки прокси (Android `ContentSettings.kt`: HTTP / SOCKS5, URL, авторизация).
struct ProxySettingsScreen: View {
    @ObservedObject var settings: TypedStore
    @State private var enabled = false
    @State private var proxyType = ProxyConfig.ProxyType.http
    @State private var url = ""
    @State private var authEnabled = false
    @State private var username = ""
    @State private var password = ""
    @State private var saved = false
    @State private var error: String?

    var body: some View {
        Form { ThemedRows {
            Section(footer: Text(L("ios_proxy_hint"))) {
                Toggle(L("config_proxy"), isOn: $enabled)
                Picker(L("proxy_type"), selection: $proxyType) {
                    Text("HTTP").tag(ProxyConfig.ProxyType.http)
                    Text("SOCKS5").tag(ProxyConfig.ProxyType.socks)
                }
                TextField(L("proxy_url"), text: $url)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .keyboardType(.URL)
            }
            Section {
                Toggle(L("enable_authentication"), isOn: $authEnabled)
                if authEnabled {
                    TextField(L("proxy_username"), text: $username)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    SecureField(L("proxy_password"), text: $password)
                }
            }
            if let error {
                Section {
                    Text(error).font(.footnote).foregroundColor(.red)
                }
            }
            Section {
                Button(L("save")) { save() }
                    .font(.body.weight(.semibold))
                if saved {
                    Label(L("ios_proxy_saved"), systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundColor(.green)
                }
            }
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .listMiniPlayerSpace()
        .navigationTitle(L("config_proxy"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
    }

    private func load() {
        enabled = settings.get(PK.proxyEnabled) ?? false
        let rawType = (settings.get(PK.proxyType) ?? "HTTP").uppercased()
        proxyType = rawType.contains("SOCKS") ? .socks : .http
        url = settings.get(PK.proxyUrl) ?? ""
        username = settings.get(PK.proxyUsername) ?? ""
        password = settings.get(PK.proxyPassword) ?? ""
        authEnabled = !username.isEmpty || !password.isEmpty
    }

    private func save() {
        error = nil
        saved = false
        let trimmedUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalUser = authEnabled ? username.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let finalPass = authEnabled ? password : ""
        let candidate = ProxyConfig(enabled: enabled, type: proxyType, url: trimmedUrl, username: finalUser, password: finalPass)
        if enabled && candidate.parsedEndpoint() == nil {
            error = L("ios_proxy_invalid")
            return
        }
        settings.set(PK.proxyEnabled, enabled)
        settings.set(PK.proxyType, proxyType.rawValue)
        settings.set(PK.proxyUrl, trimmedUrl)
        settings.set(PK.proxyUsername, finalUser)
        settings.set(PK.proxyPassword, finalPass)
        ProxyConfig.update(candidate)
        saved = true
    }
}
