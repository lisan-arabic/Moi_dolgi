import UIKit
import WebKit

let agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15"
/// Мост под теми же именами, что и на Android, поэтому скрипты общие. Синхронные вызовы идут через prompt.
private let shim = """
(function(){const P=(t,a)=>window.webkit.messageHandlers.vd.postMessage(Object.assign({t},a));
window.Vd={igResult:(s)=>P('page',{s}),begin:(t)=>{prompt('vd:begin',String(t))},chunk:(b)=>prompt('vd:chunk',b)==='1'};
window.Native={ready:(o,m)=>P('ready',{o:!!o,s:String(m)}),result:(i,s)=>P('result',{s}),log:(s)=>P('log',{s:String(s)}),http:(r)=>prompt('vd:http',r)};})();
"""

/// Невидимое окно браузера.
@MainActor final class Hidden: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    let web: WKWebView
    var onMessage: (String, [String: Any]) -> Void = { _, _ in }
    var onPage: (String) -> Void = { _ in }
    var onDead: () -> Void = {}
    var sync: (String, String) async -> String = { _, _ in "" }

    init(engine: Bool) {
        let c = WKWebViewConfiguration()
        c.userContentController.addUserScript(WKUserScript(source: shim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        c.mediaTypesRequiringUserActionForPlayback = .all; c.allowsInlineMediaPlayback = true
        if engine { c.setURLSchemeHandler(Files(), forURLScheme: "vd"); c.websiteDataStore = .nonPersistent() }
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1200, height: 900), configuration: c)
        super.init()
        c.userContentController.add(Weak(self), name: "vd")
        web.navigationDelegate = self; web.uiDelegate = self; if !engine { web.customUserAgent = agent }
        web.isUserInteractionEnabled = false; web.accessibilityElementsHidden = true
        // Без окна iOS усыпляет страницу, поэтому кладём её под интерфейс
        if let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first { w.insertSubview(web, at: 0) }
    }
    func close() { web.stopLoading(); web.configuration.userContentController.removeAllScriptMessageHandlers(); web.removeFromSuperview() }

    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) { if let b = m.body as? [String: Any], let t = b["t"] as? String { onMessage(t, b) } }
    func webView(_ w: WKWebView, didCommit n: WKNavigation!) { onPage(w.url?.absoluteString ?? "") }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { onPage(w.url?.absoluteString ?? "") }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { if (e as NSError).code != NSURLErrorCancelled { onMessage("page", ["s": "{\"ok\":false,\"error\":\"connection \((e as NSError).code)\"}"]) } }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { onDead() }
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler d: @escaping (WKNavigationActionPolicy) -> Void) {
        let s = a.request.url?.scheme ?? ""
        // +2: открыть здесь, а не в приложении TikTok или Instagram
        d(s == "https" || s == "vd" || s == "about" ? (WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2) ?? .allow) : .cancel)
    }
    func webView(_ w: WKWebView, runJavaScriptTextInputPanelWithPrompt p: String, defaultText t: String?, initiatedByFrame f: WKFrameInfo, completionHandler done: @escaping (String?) -> Void) {
        guard f.isMainFrame, p.hasPrefix("vd:") else { done(nil); return }
        Task { done(await sync(String(p.dropFirst(3)), t ?? "")) }
    }
    func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler done: @escaping () -> Void) { done() }
    func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler done: @escaping (Bool) -> Void) { done(false) }
}
private final class Weak: NSObject, WKScriptMessageHandler {
    weak var h: Hidden?; init(_ h: Hidden) { self.h = h }
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) { h?.userContentController(u, didReceive: m) }
}

/// Файлы движка внутри приложения.
private final class Files: NSObject, WKURLSchemeHandler {
    func webView(_ w: WKWebView, start t: WKURLSchemeTask) {
        let u = t.request.url!, p = u.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !p.contains(".."), let d = try? Data(contentsOf: Bundle.main.bundleURL.appendingPathComponent("web/engine/" + p)) else { t.didReceive(HTTPURLResponse(url: u, statusCode: 404, httpVersion: nil, headerFields: nil)!); t.didFinish(); return }
        let e = (p as NSString).pathExtension, m = ["html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8", "mjs": "text/javascript; charset=utf-8", "wasm": "application/wasm", "json": "application/json"][e] ?? "application/octet-stream"
        t.didReceive(HTTPURLResponse(url: u, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": m, "Content-Length": String(d.count), "Access-Control-Allow-Origin": "*"])!); t.didReceive(d); t.didFinish()
    }
    func webView(_ w: WKWebView, stop t: WKURLSchemeTask) {}
}

/// Открывает страницу TikTok или Instagram и берёт из неё адрес файла.
@MainActor enum Page {
    static func run(_ url: String, script: String, grab key: String = "", mode: String, to file: FileHandle? = nil, progress: @escaping (Int64, Int64) -> Void = { _, _ in }) async throws -> [String: Any] {
        guard let f = Bundle.main.url(forResource: "web/" + script, withExtension: "js"), var js = try? String(contentsOf: f, encoding: .utf8) else { throw Fail("нет " + script) }
        let logged = await cookies(for: "www.instagram.com").contains { $0.name == "sessionid" && !$0.value.isEmpty }
        for (a, b) in ["__MODE__": mode, "__AUDIO__": "false", "__GRAB__": key.filter { $0.isLetter || $0.isNumber || "_-.".contains($0) }, "__LOGGED__": logged ? "true" : "false"] { js = js.replacingOccurrences(of: a, with: b) }
        let h = Hidden(engine: false); defer { h.close() }
        var got: String?, dead = false, at = Date(), total: Int64 = 0, sum: Int64 = 0
        h.onMessage = { t, b in if t == "page" { got = got ?? (b["s"] as? String) } }
        h.onDead = { dead = true }
        h.onPage = { u in if script == "tt" ? Links.tiktok(u) : Links.insta(u) { h.web.evaluateJavaScript(js + "\n;0", completionHandler: nil) } }
        h.sync = { n, v in
            at = Date(); guard let file else { return "0" }
            if n == "begin" { total = Int64(Double(v) ?? 0); sum = 0; try? file.truncate(atOffset: 0); return "1" }
            guard n == "chunk", let d = Data(base64Encoded: v) else { return "0" }
            do { try file.write(contentsOf: d) } catch { return "0" }
            sum += Int64(d.count); progress(sum, total); return "1"
        }
        guard let u = URL(string: url.replacingOccurrences(of: "http://", with: "https://")) else { throw Fail("BAD_LINK") }
        h.web.load(URLRequest(url: u))
        while got == nil && !dead && Date().timeIntervalSince(at) < 60 { try await Task.sleep(nanoseconds: 200_000_000) }
        guard let got, let d = got.data(using: .utf8), let o = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw Fail("timeout") }
        guard o["ok"] as? Bool == true else { throw Fail(o["error"] as? String ?? "?") }
        if file != nil, sum == 0 || (total > 0 && sum < total) { throw Fail("connection") }
        return o
    }
    static func cookies(for host: String) async -> [HTTPCookie] {
        await WKWebsiteDataStore.default().httpCookieStore.allCookies().filter { let d = $0.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")); return host == d || host.hasSuffix("." + d) }
    }
}

/// yt-dlp внутри приложения.
@MainActor final class Engine {
    static let shared = Engine()
    private var h: Hidden?, ready: Bool?, note = "", result: String?
    private(set) var log: [String] = []

    private func boot() async throws {
        if h != nil, ready == true { return }
        h?.close(); ready = nil; let n = Hidden(engine: true); h = n
        n.onMessage = { [weak self] t, b in guard let self else { return }; let s = b["s"] as? String ?? ""
            switch t { case "ready": self.ready = b["o"] as? Bool ?? false; self.note = s; case "result": self.result = s; default: self.log.append(s); if self.log.count > 60 { self.log.removeFirst() } } }
        n.onDead = { [weak self] in self?.ready = false; self?.note = "не хватило памяти"; self?.result = self?.result ?? "" }
        n.sync = { k, v in k == "http" ? await Http.engine(v) : "" }
        n.web.load(URLRequest(url: URL(string: "vd://local/engine.html")!))
        let t = Date(); while ready == nil && Date().timeIntervalSince(t) < 120 { try await Task.sleep(nanoseconds: 100_000_000) }
        if ready != true { h?.close(); h = nil; throw Fail("Движок не запустился: " + (note.isEmpty ? "слишком долго" : note)) }
    }
    func extract(_ url: String, mode: String) async throws -> [String: Any] {
        try await boot(); result = nil
        let o = String(data: try JSONSerialization.data(withJSONObject: ["mode": mode, "audio": false, "cookies": NSNull(), "clients": NSNull()] as [String: Any]), encoding: .utf8)!
        let a = String(data: try JSONSerialization.data(withJSONObject: [url, o]), encoding: .utf8)!
        h?.web.evaluateJavaScript("run('1',...\(a));0", completionHandler: nil)
        let t = Date(); while result == nil && Date().timeIntervalSince(t) < 180 { try await Task.sleep(nanoseconds: 150_000_000) }
        guard let r = result, let d = r.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { h?.close(); h = nil; ready = nil; throw Fail("timeout") }
        guard j["ok"] as? Bool == true else { throw Fail(j["error"] as? String ?? "?") }
        return j
    }
}
