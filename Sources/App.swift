import AVKit
import SwiftUI
import WebKit

extension Color { static let ink = Color(red: 15/255, green: 17/255, blue: 26/255), card = Color(red: 27/255, green: 31/255, blue: 44/255), line = Color(red: 52/255, green: 58/255, blue: 76/255), snow = Color(red: 243/255, green: 245/255, blue: 251/255), dim = Color(red: 162/255, green: 170/255, blue: 189/255), sun = Color(red: 1, green: 176/255, blue: 32/255) }
extension Font { static func m(_ s: CGFloat) -> Font { .custom("ManropeExtraLight-Medium", size: s) }; static func b(_ s: CGFloat) -> Font { .custom("ManropeExtraLight-Bold", size: s) } }

@main struct LoviApp: App {
    @StateObject private var s = Store(); @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Home().environmentObject(s).preferredColorScheme(.dark)
                .onOpenURL { u in if let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value { s.paste(q) } }
                .task { await Probe.run(s) }
        }.onChange(of: phase) { p in if p == .active, !Probe.on { s.peek(); Stats.sync() } }
    }
}

/// Знак «Лови»: ворота и стрелка. y сдвигает стрелку.
struct Mark: View {
    var y: CGFloat = 0
    var body: some View { Canvas { c, z in
        let u = z.width / 100, st = StrokeStyle(lineWidth: 10 * u, lineCap: .round, lineJoin: .round); var g = Path()
        g.move(to: CGPoint(x: 28 * u, y: 50 * u)); g.addLine(to: CGPoint(x: 28 * u, y: 39 * u)); g.addArc(tangent1End: CGPoint(x: 28 * u, y: 17 * u), tangent2End: CGPoint(x: 50 * u, y: 17 * u), radius: 22 * u); g.addArc(tangent1End: CGPoint(x: 72 * u, y: 17 * u), tangent2End: CGPoint(x: 72 * u, y: 39 * u), radius: 22 * u); g.addLine(to: CGPoint(x: 72 * u, y: 50 * u)); c.stroke(g, with: .color(.snow), style: st)
        var a = Path(); let t = y * u; a.move(to: CGPoint(x: 50 * u, y: 39 * u + t)); a.addLine(to: CGPoint(x: 50 * u, y: 80 * u + t)); a.move(to: CGPoint(x: 34 * u, y: 65 * u + t)); a.addLine(to: CGPoint(x: 50 * u, y: 81 * u + t)); a.addLine(to: CGPoint(x: 66 * u, y: 65 * u + t)); c.stroke(a, with: .color(.sun), style: st)
    }.accessibilityHidden(true) }
}

struct Home: View {
    @EnvironmentObject var s: Store
    @State private var text = ""
    @State private var settings = false
    @State private var play: Item?
    @State private var pulse = false
    @FocusState private var typing: Bool
    private let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.ink.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack { Text("Лови").font(.b(34)).foregroundColor(.snow); Spacer(); Button { settings = true } label: { Image(systemName: "gearshape.fill").font(.system(size: 20)).foregroundColor(.dim).frame(width: 48, height: 48) }.accessibilityLabel("Настройки") }
                    if let m = UserDefaults.standard.string(forKey: "msg"), !m.isEmpty { Text(m).font(.m(15)).foregroundColor(.snow).padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.card).cornerRadius(20).padding(.top, 8) }
                    VStack(spacing: 14) {
                        Mark(y: pulse ? 5 : -3).frame(width: 96, height: 96).animation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true), value: pulse).onAppear { pulse = true }
                        Text("Скопируйте ссылку в TikTok, Instagram или YouTube и вернитесь сюда").font(.m(16)).foregroundColor(.dim).multilineTextAlignment(.center)
                        PasteButton(payloadType: String.self) { a in Task { @MainActor in s.paste(a.first) } }.labelStyle(.titleAndIcon).tint(.sun).buttonBorderShape(.capsule).controlSize(.large)
                        HStack(spacing: 8) {
                            TextField("", text: $text, prompt: Text("или введите ссылку").foregroundColor(.dim)).font(.m(16)).foregroundColor(.snow).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().focused($typing).submitLabel(.go).onSubmit(go)
                            if !text.isEmpty { Button(action: go) { Image(systemName: "arrow.down").font(.system(size: 17, weight: .bold)).foregroundColor(.ink).frame(width: 36, height: 36).background(Color.sun).clipShape(Circle()) }.accessibilityLabel("Скачать") }
                        }.padding(.horizontal, 16).frame(minHeight: 52).background(Color.ink).clipShape(Capsule())
                    }.padding(20).frame(maxWidth: .infinity).background(Color.card).cornerRadius(28).padding(.top, 10)
                    if !s.items.isEmpty { Text("Поймано").font(.b(20)).foregroundColor(.snow).padding(.top, 28).padding(.bottom, 12) }
                    LazyVGrid(columns: cols, spacing: 12) { ForEach(s.items) { i in Tile(i: i) { play = i }.transition(.scale(scale: 0.6).combined(with: .opacity)) } }
                }.padding(.horizontal, 18).padding(.bottom, 40)
            }.scrollDismissesKeyboard(.interactively)
            if !s.toast.isEmpty { Text(s.toast).font(.m(15)).foregroundColor(.ink).padding(.horizontal, 20).padding(.vertical, 14).background(Color.snow).clipShape(RoundedRectangle(cornerRadius: 22)).padding(20).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }.animation(.spring(), value: s.toast)
        .sheet(isPresented: $settings) { Settings().environmentObject(s) }
        .sheet(isPresented: $s.login) { Login().environmentObject(s) }
        .fullScreenCover(item: $play) { Viewer(i: $0) }
    }
    private func go() { typing = false; if !text.isEmpty { s.paste(text); text = "" } }
}

struct Tile: View {
    @EnvironmentObject var s: Store
    let i: Item, open: () -> Void
    @State private var pic: UIImage?
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.card
            if let pic { Color.clear.overlay(Image(uiImage: pic).resizable().scaledToFill()).clipped(); LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom) }
            switch i.state {
            case .wait, .work:
                VStack(spacing: 12) {
                    ZStack { Circle().stroke(Color.line, lineWidth: 6); if i.progress >= 0 { Circle().trim(from: 0, to: max(0.03, i.progress)).stroke(Color.sun, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90)); Text("\(Int(i.progress * 100))%").font(.b(16)).foregroundColor(.snow) } else { ProgressView().tint(.sun) } }.frame(width: 72, height: 72)
                    Text(i.state == .wait ? "В очереди" : i.step).font(.m(13)).foregroundColor(.dim).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(12)
            case .fail:
                VStack(spacing: 10) {
                    Text(i.error).font(.m(13)).foregroundColor(.snow).multilineTextAlignment(.center).lineLimit(6).minimumScaleFactor(0.8)
                    Button(i.error.hasPrefix("Instagram просит войти") && !loggedOnce ? "Войти" : "Повторить") { if i.error.hasPrefix("Instagram просит войти") && !loggedOnce { s.login = true } else { s.again(i) } }.font(.b(14)).foregroundColor(.ink).padding(.horizontal, 16).frame(minHeight: 44).background(Color.sun).clipShape(Capsule())
                }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(12)
            case .done:
                VStack(alignment: .leading, spacing: 4) {
                    Text(i.title).font(.b(13)).foregroundColor(.white).lineLimit(2)
                    Text(i.quality + (i.inPhotos ? " · в «Фото»" : "")).font(.m(12)).foregroundColor(.white.opacity(0.8))
                }.padding(12).padding(.trailing, 46)
                ShareLink(item: Store.dir.appendingPathComponent(i.file)) { Image(systemName: "paperplane.fill").font(.system(size: 16)).foregroundColor(.ink).frame(width: 44, height: 44).background(Color.sun).clipShape(Circle()) }.accessibilityLabel("Отправить").frame(maxWidth: .infinity, alignment: .trailing).padding(8)
            }
        }.aspectRatio(0.7, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 24)).contentShape(RoundedRectangle(cornerRadius: 24))
        .onTapGesture { if i.state == .done { open() } }
        .contextMenu { Button(role: .destructive) { s.remove(i) } label: { Label("Удалить из «Лови»", systemImage: "trash") } }
        .task(id: i.file) { pic = await thumb() }
    }
    private var loggedOnce: Bool { UserDefaults.standard.bool(forKey: "ig") }
    private func thumb() async -> UIImage? {
        guard !i.file.isEmpty else { return nil }; let f = Store.dir.appendingPathComponent(i.file)
        if i.photo { return await UIImage(contentsOfFile: f.path)?.byPreparingThumbnail(ofSize: CGSize(width: 500, height: 700)) }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: f)); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 600, height: 800)
        return (try? await g.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image).map { UIImage(cgImage: $0) }
    }
}

struct Viewer: View {
    let i: Item; @Environment(\.dismiss) private var dismiss; @State private var p: AVPlayer?
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea(); let f = Store.dir.appendingPathComponent(i.file)
            if i.photo { if let u = UIImage(contentsOfFile: f.path) { Image(uiImage: u).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity) } } else if let p { VideoPlayer(player: p) }
            Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).foregroundColor(.white).frame(width: 44, height: 44).background(.black.opacity(0.5)).clipShape(Circle()) }.accessibilityLabel("Закрыть").padding(12)
        }.onAppear { if !i.photo { try? AVAudioSession.sharedInstance().setCategory(.playback); let q = AVPlayer(url: Store.dir.appendingPathComponent(i.file)); p = q; q.play() } }.onDisappear { p?.pause() }
    }
}

struct Settings: View {
    @EnvironmentObject var s: Store; @Environment(\.dismiss) private var dismiss
    var body: some View { NavigationStack { List {
        Section { Toggle("Ловить ссылку при открытии", isOn: $s.auto).tint(.sun) } footer: { Text("Скопировали ссылку, открыли «Лови», и загрузка начинается сама. iPhone может спросить разрешение на вставку.") }
        Section("Instagram") { if UserDefaults.standard.bool(forKey: "ig") { Button("Выйти из Instagram", role: .destructive) { Task { for c in await Page.cookies(for: "www.instagram.com") { await WKWebsiteDataStore.default().httpCookieStore.deleteCookie(c) }; UserDefaults.standard.set(false, forKey: "ig"); dismiss() } } } else { Button("Войти в Instagram") { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { s.login = true } } } }
        Section { Link("Конфиденциальность", destination: URL(string: "https://lisan-arabic.github.io/lisan/lovi/privacy.html")!) } footer: { Text("Версия 1.0. Скачивайте свои видео или те, на которые есть разрешение автора.") }
    }.font(.m(16)).navigationTitle("Настройки").toolbar { Button("Готово") { dismiss() } } }.tint(.sun).preferredColorScheme(.dark) }
}

/// Вход на настоящей странице Instagram. Пароль видит только Instagram.
struct Login: View {
    @EnvironmentObject var s: Store
    var body: some View { NavigationStack { LoginWeb { UserDefaults.standard.set(true, forKey: "ig"); s.login = false; for i in s.items where i.state == .fail && i.error.hasPrefix("Instagram просит") { s.again(i) } }.ignoresSafeArea(edges: .bottom).navigationTitle("Instagram").navigationBarTitleDisplayMode(.inline).toolbar { Button("Закрыть") { s.login = false } } } }
}
struct LoginWeb: UIViewRepresentable {
    let done: () -> Void
    final class C: NSObject, WKNavigationDelegate { var done: () -> Void; var over = false; init(_ d: @escaping () -> Void) { done = d }
        func webView(_ w: WKWebView, didFinish n: WKNavigation!) { Task { @MainActor in if !over, await Page.cookies(for: "www.instagram.com").contains(where: { $0.name == "sessionid" && !$0.value.isEmpty }) { over = true; done() } } } }
    func makeCoordinator() -> C { C(done) }
    func makeUIView(context: Context) -> WKWebView { let w = WKWebView(); w.navigationDelegate = context.coordinator; w.load(URLRequest(url: URL(string: "https://www.instagram.com/accounts/login/")!)); return w }
    func updateUIView(_ w: WKWebView, context: Context) {}
}

/// Проверка на имитации iPhone при сборке: LOVI_TEST = ссылки через пробел.
@MainActor enum Probe {
    static let links = ProcessInfo.processInfo.environment["LOVI_TEST"]?.split(separator: " ").map(String.init) ?? [], on = ProcessInfo.processInfo.environment["LOVI_TEST"] != nil
    static func run(_ s: Store) async {
        guard on else { return }; Stats.on = false; for u in links { s.add(u) }
        let t = Date(); while s.items.contains(where: { $0.state == .wait || $0.state == .work }) && Date().timeIntervalSince(t) < 600 { try? await Task.sleep(nanoseconds: 500_000_000) }
        let r = s.items.map { ["url": $0.url, "state": $0.state.rawValue, "title": $0.title, "file": $0.file, "q": $0.quality, "photos": $0.inPhotos, "error": $0.error] as [String: Any] }
        let o: [String: Any] = ["items": r, "log": Engine.shared.log]; try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys]).write(to: Store.dir.appendingPathComponent("test.json"))
    }
}
