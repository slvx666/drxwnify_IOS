import Foundation

func testProxyConfig() {
    section("ProxyConfig")
    let http = ProxyConfig(enabled: true, type: .http, url: "127.0.0.1:8080", username: "u", password: "p")
    let ep1 = http.parsedEndpoint()
    expect(ep1?.host == "127.0.0.1" && ep1?.port == 8080 && ep1?.scheme == .http && ep1?.username == "u" && ep1?.password == "p", "HTTP host:port parsed")
    let d1 = http.connectionProxyDictionary()
    expect((d1?["HTTPEnable"] as? Int) == 1 && (d1?["HTTPSEnable"] as? Int) == 1, "HTTP dictionary enables HTTP/HTTPS")

    let socks = ProxyConfig(enabled: true, type: .socks, url: "socks5://10.0.0.2:1080", username: "", password: "")
    let ep2 = socks.parsedEndpoint()
    expect(ep2?.host == "10.0.0.2" && ep2?.port == 1080 && ep2?.scheme == .socks, "SOCKS5 URL parsed")
    let d2 = socks.connectionProxyDictionary()
    expect((d2?["SOCKSEnable"] as? Int) == 1 && (d2?["SOCKSPort"] as? Int) == 1080, "SOCKS5 dictionary enables SOCKS")

    let disabled = ProxyConfig(enabled: false, type: .http, url: "127.0.0.1:8080", username: "", password: "")
    expect(disabled.parsedEndpoint() == nil && disabled.connectionProxyDictionary() == nil, "Disabled proxy yields nil")

    let bad = ProxyConfig(enabled: true, type: .http, url: "   ", username: "", password: "")
    expect(bad.parsedEndpoint() == nil, "Empty URL invalid")

    let embedded = ProxyConfig(enabled: true, type: .http, url: "http://alice:secret@proxy.local:3128", username: "", password: "")
    let ep3 = embedded.parsedEndpoint()
    expect(ep3?.host == "proxy.local" && ep3?.port == 3128 && ep3?.username == "alice" && ep3?.password == "secret", "Embedded auth parsed")
}
