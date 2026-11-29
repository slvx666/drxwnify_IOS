import SwiftUI
import WebKit

/// Экран аккаунта YouTube Music (вход через Google-аккаунт, просмотр профиля, выход).
/// Соответствует экрану LoginScreen.kt и секции YouTubeAccountSection.kt на Android.
struct YouTubeLoginScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var isLoggedIn = YouTubeAuth.isLoggedIn
    @State private var accountName = YouTubeAuth.accountName
    @State private var accountEmail = YouTubeAuth.accountEmail
    @State private var channelHandle = YouTubeAuth.channelHandle
    @State private var showWebLogin = false
    @State private var showLogoutDialog = false

    var body: some View {
        List { ThemedRows {
            if isLoggedIn {
                Section(header: Text(L("main_account"))) {
                    HStack(spacing: 14) {
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 38))
                            .foregroundColor(.red)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(accountName.isEmpty ? "YouTube Music" : accountName)
                                .font(.headline)
                            if !accountEmail.isEmpty {
                                Text(accountEmail)
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            if !channelHandle.isEmpty {
                                Text(channelHandle)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section(header: Text(L("settings")), footer: Text(L("youtube_integration_info"))) {
                    Toggle(L("use_login_for_browse"), isOn: Binding(
                        get: { env.prefs.settings.get(PK.useLoginForBrowse) ?? true },
                        set: { env.prefs.settings.set(PK.useLoginForBrowse, $0) }
                    ))
                }

                AccountCommonSection(source: .YOUTUBE)

                Section {
                    Button(action: { showWebLogin = true }) {
                        Label(L("login_switch_account"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    Button(action: { showLogoutDialog = true }) {
                        Label(L("action_logout"), systemImage: "rectangle.portrait.and.arrow.right")
                            .foregroundColor(.red)
                    }
                }
            } else {
                Section(footer: Text(L("youtube_integration_info"))) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Image(systemName: "play.rectangle.fill")
                                .font(.system(size: 38))
                                .foregroundColor(.red)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("YouTube Music")
                                    .font(.headline)
                                Text(L("audio_source_youtube"))
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Text(L("playback_hint_youtube_login"))
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 6)
                }

                Section {
                    Button(action: { showWebLogin = true }) {
                        HStack {
                            Spacer()
                            Label(L("action_login"), systemImage: "person.crop.circle.badge.plus")
                                .font(.body.weight(.semibold))
                            Spacer()
                        }
                    }
                }
            }
        }}
        .themedList()
        .listStyle(InsetGroupedListStyle())
        .listMiniPlayerSpace()
        .navigationTitle("YouTube Music")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            refreshState()
        }
        .sheet(isPresented: $showWebLogin) {
            YouTubeWebLoginSheet(onSuccess: {
                MainAccount.shared.didLink(.YOUTUBE, wasLinked: false, mainBefore: MainAccount.shared.main)
                refreshState()
                Task {
                    await YouTubeAuth.fetchAccountInfo()
                    refreshState()
                }
            })
        }
        .confirmationDialog(L("logout_dialog_title"), isPresented: $showLogoutDialog, titleVisibility: .visible) {
            Button(L("action_logout"), role: .destructive) {
                YouTubeAuth.logout()
                MainAccount.shared.didUnlink(.YOUTUBE)
                refreshState()
            }
            Button(L("cancel"), role: .cancel) {}
        } message: {
            Text(L("logout_dialog_message"))
        }
    }

    private func refreshState() {
        isLoggedIn = YouTubeAuth.isLoggedIn
        accountName = YouTubeAuth.accountName
        accountEmail = YouTubeAuth.accountEmail
        channelHandle = YouTubeAuth.channelHandle
    }
}

/// Веб-экран авторизации в YouTube Music.
struct YouTubeWebLoginSheet: View {
    @Environment(\.presentationMode) private var presentationMode
    let onSuccess: () -> Void

    @State private var isLoading = true

    var body: some View {
        NavigationView {
            ZStack {
                YouTubeLoginWebView(
                    onLoginComplete: {
                        presentationMode.wrappedValue.dismiss()
                        onSuccess()
                    },
                    onLoadingChanged: { loading in
                        isLoading = loading
                    }
                )

                if isLoading {
                    ProgressView()
                        .scaleEffect(1.2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black.opacity(0.15))
                }
            }
            .navigationTitle("YouTube Music")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(
                leading: Button(L("cancel")) {
                    presentationMode.wrappedValue.dismiss()
                }
            )
        }
    }
}

struct YouTubeLoginWebView: UIViewRepresentable {
    let onLoginComplete: () -> Void
    let onLoadingChanged: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onLoginComplete: onLoginComplete, onLoadingChanged: onLoadingChanged)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
        wv.navigationDelegate = context.coordinator

        if let url = URL(string: "https://music.youtube.com") {
            wv.load(URLRequest(url: url))
        }
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    class Coordinator: NSObject, WKNavigationDelegate {
        let onLoginComplete: () -> Void
        let onLoadingChanged: (Bool) -> Void
        private var hasCompleted = false

        init(onLoginComplete: @escaping () -> Void, onLoadingChanged: @escaping (Bool) -> Void) {
            self.onLoginComplete = onLoginComplete
            self.onLoadingChanged = onLoadingChanged
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            onLoadingChanged(true)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onLoadingChanged(false)
            checkLoginState(webView: webView)
        }

        private func checkLoginState(webView: WKWebView) {
            guard !hasCompleted else { return }

            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self = self, !self.hasCompleted else { return }
                let cookieString = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")

                let hasSapisid = cookies.contains { $0.name == "SAPISID" || $0.name == "__Secure-3PAPISID" }
                if hasSapisid {
                    self.hasCompleted = true

                    webView.evaluateJavaScript("window.yt && window.yt.config_ ? window.yt.config_.VISITOR_DATA : ''") { vData, _ in
                        let visitorData = vData as? String
                        webView.evaluateJavaScript("window.yt && window.yt.config_ ? window.yt.config_.DATASYNC_ID : ''") { dSync, _ in
                            let dataSyncId = dSync as? String

                            YouTubeAuth.saveSession(
                                cookies: cookieString,
                                visitorData: visitorData,
                                dataSyncId: dataSyncId
                            )

                            DispatchQueue.main.async {
                                self.onLoginComplete()
                            }
                        }
                    }
                }
            }
        }
    }
}
