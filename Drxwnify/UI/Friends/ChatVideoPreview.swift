import SwiftUI
import WebKit

/// The embedded browser is created only after the user taps the thumbnail.
struct ChatVideoPreview: View {
    let id: String
    @State private var showing = false
    @EnvironmentObject private var player: PlayerController

    var body: some View {
        Button {
            if player.isPlaying { player.pause() }
            showing = true
        } label: {
            ZStack {
                Color.black
                AsyncImage(url: URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")) { image in
                    image.resizable().scaledToFit()
                } placeholder: { Text("YouTube").foregroundColor(.white).offset(y: 32) }
                Image(systemName: "play.circle.fill").font(.system(size: 42))
                    .foregroundColor(.white).shadow(radius: 3)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxWidth: 280)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(L("play") + " · YouTube"))
        .sheet(isPresented: $showing) {
            AdaptiveNavigation {
                VideoEmbed(id: id)
                    .navigationTitle("YouTube")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button(L("close")) { showing = false } }
                        ToolbarItem(placement: .primaryAction) {
                            if let url = URL(string: "https://www.youtube.com/watch?v=\(id)") {
                                Link(destination: url) { Image(systemName: "safari") }.accessibilityLabel("YouTube")
                            }
                        }
                    }
            }
        }
    }
}

private struct VideoEmbed: UIViewRepresentable {
    let id: String

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let web = WKWebView(frame: .zero, configuration: config)
        guard id.range(of: #"^[a-zA-Z0-9_-]{11}$"#, options: .regularExpression) != nil else { return web }
        let html = """
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>*{margin:0;border:0}body{display:grid;place-items:center;background:#000;height:100dvh}iframe{width:100%;aspect-ratio:16/9}</style>
        <iframe src="https://www.youtube-nocookie.com/embed/\(id)?playsinline=1&autoplay=1"
            allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen></iframe>
        """
        let host = Bundle.main.bundleIdentifier ?? "com.drxwnify.ios"
        web.loadHTMLString(html, baseURL: URL(string: "https://\(host)/"))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
    static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) {
        uiView.pauseAllMediaPlayback()
        uiView.stopLoading()
    }
}
