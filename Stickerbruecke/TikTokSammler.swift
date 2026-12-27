import Foundation
import Observation
import WebKit

struct Fund: Identifiable, Hashable {
    let id: String
    let url: URL?
    /// Gesetzt, wenn die Seite das Bild selbst geliefert hat
    var daten: Data?
}

/// Zeigt TikTok als Webseite und sammelt die Sticker, die dort geladen werden.
/// Die Anmeldung passiert auf der TikTok-Seite, die App sieht das Passwort nicht.
@MainActor
@Observable
final class TikTokSammler: NSObject {
    private(set) var funde: [Fund] = []
    private(set) var sucht = false
    private(set) var laedt = false
    private(set) var antippen = false
    var meldung: String?

    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private var gestartet = false

    private static let nachrichten = URL(string: "https://www.tiktok.com/messages?lang=de-DE")
    private static let welt = WKContentWorld.defaultClient

    override init() {
        let konfiguration = WKWebViewConfiguration()
        // Nachrichten zeigt TikTok nur in der Desktop-Ansicht
        konfiguration.defaultWebpagePreferences.preferredContentMode = .desktop
        konfiguration.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15"
        konfiguration.allowsInlineMediaPlayback = true
        konfiguration.mediaTypesRequiringUserActionForPlayback = .all
        let modus = UserDefaults.standard.integer(forKey: "modus")
        if modus >= 5 {
            konfiguration.userContentController.addUserScript(WKUserScript(source: """
            (() => {
              const setzen = () => {
                const breite = location.pathname.startsWith("/login") ? 600 : 1024;
                let meta = document.querySelector("meta[name=viewport]");
                if (!meta) { if (!document.head) return; meta = document.createElement("meta"); meta.name = "viewport"; document.head.append(meta); }
                const soll = "width=" + breite;
                if (meta.content !== soll) meta.content = soll;
              };
              new MutationObserver(setzen).observe(document, { childList: true, subtree: true });
              setInterval(setzen, 800);
            })();
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        }
        webView = WKWebView(frame: .zero, configuration: konfiguration)
        if modus >= 5 {
            webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
        }
        super.init()
        Task { @MainActor in
            for runde in 1...4 {
                try? await Task.sleep(for: .seconds(9))
                webView.evaluateJavaScript("JSON.stringify({href:location.href,ua:navigator.userAgent,w:innerWidth,sw:screen.width,tp:navigator.maxTouchPoints,pf:navigator.platform,vp:document.querySelector('meta[name=viewport]')?.content,titel:document.title,text:document.body?.innerText.slice(0,300)})", in: nil, in: .page) { e in
                    let zeile = "\(runde) \(e)\n"
                    let ziel = URL.documentsDirectory.appending(path: "probe.txt")
                    let alt = (try? String(contentsOf: ziel, encoding: .utf8)) ?? ""
                    try? (alt + zeile).write(to: ziel, atomically: true, encoding: .utf8)
                }
            }
        }

        let steuerung = webView.configuration.userContentController
        steuerung.add(self, contentWorld: Self.welt, name: "sticker")
        if let datei = Bundle.main.url(forResource: "sammler", withExtension: "js"),
           let code = try? String(contentsOf: datei, encoding: .utf8) {
            steuerung.addUserScript(WKUserScript(
                source: code, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: Self.welt
            ))
        }
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
    }

    func oeffneNachrichten(neu: Bool = false) {
        guard neu || !gestartet, let ziel = Self.nachrichten else { return }
        gestartet = true
        if UserDefaults.standard.integer(forKey: "modus") == 6 {
            webView.load(URLRequest(url: URL(string: "https://www.tiktok.com/login/phone-or-email/email?lang=de-DE&redirect_url=https%3A%2F%2Fwww.tiktok.com%2Fmessages%3Flang%3Dde-DE")!))
            return
        }
        webView.load(URLRequest(url: ziel))
    }

    func sucheStarten() {
        sucht = true
        meldung = nil
        if antippen { antippenUmschalten() }
        fuehreAus("window.__sammler ? (window.__sammler.start(), true) : false") { [weak self] bereit in
            guard !bereit else { return }
            self?.sucht = false
            self?.meldung = "Die Seite ist noch nicht fertig geladen."
        }
    }

    func sucheStoppen() {
        fuehreAus("window.__sammler?.stopp(); true")
    }

    func antippenUmschalten() {
        antippen.toggle()
        fuehreAus("window.__sammler?.antippen(\(antippen)); true")
        meldung = antippen ? "Tippe im Chat auf einen Sticker, um ihn einzusammeln." : nil
    }

    func leeren() {
        funde = []
        meldung = nil
        fuehreAus("window.__sammler?.leeren(); true")
    }

    func abmelden() async {
        funde = []
        meldung = nil
        await webView.configuration.websiteDataStore.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
        )
        oeffneNachrichten(neu: true)
    }

    private func fuehreAus(_ code: String, danach: ((Bool) -> Void)? = nil) {
        webView.evaluateJavaScript(code, in: nil, in: Self.welt) { ergebnis in
            var bereit = false
            if case .success(let wert) = ergebnis { bereit = (wert as? Bool) ?? false }
            danach?(bereit)
        }
    }

    // MARK: Herunterladen

    /// Lädt ein gefundenes Bild. Die Adressen laufen nach einiger Zeit ab, also bald importieren.
    nonisolated static func lade(_ fund: Fund) async throws -> Data {
        if let daten = fund.daten { return daten }
        guard let url = fund.url, url.scheme == "https" else { throw StickerFehler.unlesbar }
        var anfrage = URLRequest(url: url, timeoutInterval: 20)
        anfrage.setValue("https://www.tiktok.com/", forHTTPHeaderField: "Referer")
        let (daten, antwort) = try await URLSession.shared.data(for: anfrage)
        guard let http = antwort as? HTTPURLResponse, http.statusCode == 200,
              !daten.isEmpty, daten.count < 20_000_000 else { throw StickerFehler.unlesbar }
        return daten
    }
}

// MARK: - Nachrichten von sammler.js

extension TikTokSammler: WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
    ) {
        // Nur TikTok selbst darf etwas melden
        let host = message.frameInfo.securityOrigin.host
        guard host == "tiktok.com" || host.hasSuffix(".tiktok.com"),
              let inhalt = message.body as? [String: Any],
              let typ = inhalt["typ"] as? String else { return }

        switch typ {
        case "funde":
            for eintrag in inhalt["funde"] as? [[String: Any]] ?? [] {
                guard let id = eintrag["id"] as? String, let text = eintrag["url"] as? String,
                      let url = URL(string: text) else { continue }
                aufnehmen(Fund(id: id, url: url))
            }
        case "daten":
            guard let id = inhalt["id"] as? String, let text = inhalt["base64"] as? String,
                  let daten = Data(base64Encoded: text) else { return }
            aufnehmen(Fund(id: id, url: nil, daten: daten))
        case "ende":
            sucht = false
            switch inhalt["grund"] as? String {
            case "kein_chat": meldung = "Öffne zuerst den Chat, in dem deine Sticker liegen."
            case "kein_bild": meldung = "Dort liegt kein Bild. Tippe genau auf den Sticker."
            case "schon_da": meldung = "Der Sticker ist schon in der Auswahl."
            case "nicht_lesbar": meldung = "Dieser Sticker ließ sich nicht lesen."
            case "fertig" where funde.isEmpty:
                meldung = "Keine Sticker gefunden. Nutze „Antippen“, um sie einzeln auszuwählen."
            case "fertig": meldung = "Chat durchsucht."
            default: meldung = nil
            }
        default:
            break
        }
    }

    private func aufnehmen(_ fund: Fund) {
        guard !funde.contains(where: { $0.id == fund.id }) else { return }
        funde.append(fund)
    }
}

// MARK: - Navigation

extension TikTokSammler: WKNavigationDelegate, WKUIDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences
    ) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        preferences.preferredContentMode = .desktop
        // Sprünge in die TikTok-App (snssdk…://) blockieren, sonst verlässt man die Ansicht
        switch navigationAction.request.url?.scheme?.lowercased() {
        case "https", "http", "about", "blob", "data": return (.allow, preferences)
        default: return (.cancel, preferences)
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        laedt = true
        sucht = false
        antippen = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        laedt = false
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        ladefehler(error)
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        ladefehler(error)
    }

    private func ladefehler(_ fehler: Error) {
        laedt = false
        guard (fehler as? URLError)?.code != .cancelled else { return }
        meldung = "TikTok lädt nicht: \(fehler.localizedDescription)"
    }

    /// Fenster, die TikTok neu öffnen will, in derselben Ansicht zeigen
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }
}
