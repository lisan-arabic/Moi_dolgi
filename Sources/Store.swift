import AVFoundation
import SwiftUI
import UIKit

struct Item: Identifiable, Codable, Equatable {
    enum State: String, Codable { case wait, work, done, fail }
    var id: UUID = UUID()
    var url: String
    var title: String = ""
    var author: String = ""
    var file: String = ""
    var quality: String = ""
    var error: String = ""
    var state: State = .wait
    var photo: Bool = false
    var inPhotos: Bool = false
    var when: Date = Date()
    var progress: Double = -1
    var step: String = ""
    enum CodingKeys: String, CodingKey { case id, url, title, author, file, quality, error, state, photo, inPhotos, when }
}

@MainActor final class Store: ObservableObject {
    static let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    @Published var items: [Item] = []
    @Published var login = false
    @Published var toast = ""
    @AppStorage("auto") var auto = true
    private var busy = false
    private let index = Store.dir.appendingPathComponent("index.json")
    var saveToPhotos = true

    init() {
        if let d = try? Data(contentsOf: index), let a = try? JSONDecoder().decode([Item].self, from: d) { items = a.map { var i = $0; if i.state == .work || i.state == .wait { i.state = .fail; i.error = "Загрузка прервалась" }; return i } }
    }
    func save() { try? JSONEncoder().encode(items).write(to: index, options: .atomic) }
    func edit(_ id: UUID, _ f: (inout Item) -> Void) { if let i = items.firstIndex(where: { $0.id == id }) { f(&items[i]) } }

    /// При открытии проверяем, нет ли в буфере новой ссылки. iOS сама спросит разрешение на вставку.
    func peek() {
        let p = UIPasteboard.general; guard auto, p.changeCount != UserDefaults.standard.integer(forKey: "clip") else { return }
        p.detectPatterns(for: [.probableWebURL]) { r in
            guard case .success(let s) = r, s.contains(.probableWebURL) else { return }
            Task { @MainActor in UserDefaults.standard.set(p.changeCount, forKey: "clip"); if let u = Links.video(p.string ?? p.url?.absoluteString), !self.items.contains(where: { $0.url == u && $0.state != .fail }) { self.add(u) } }
        }
    }
    func paste(_ s: String?) { UserDefaults.standard.set(UIPasteboard.general.changeCount, forKey: "clip"); if let u = Links.video(s) { add(u) } else { say("Это не ссылка на видео из TikTok, Instagram или YouTube") } }
    func say(_ s: String) { toast = s; Task { try? await Task.sleep(nanoseconds: 3_500_000_000); if toast == s { toast = "" } } }
    func add(_ u: String) { withAnimation(.spring()) { items.insert(Item(url: u), at: 0) }; save(); pump() }
    func again(_ i: Item) { edit(i.id) { $0.state = .wait; $0.error = ""; $0.progress = -1 }; pump() }
    func remove(_ i: Item) { if !i.file.isEmpty { try? FileManager.default.removeItem(at: Store.dir.appendingPathComponent(i.file)) }; withAnimation { items.removeAll { $0.id == i.id } }; save() }

    private func pump() {
        guard !busy, let i = items.last(where: { $0.state == .wait }) else { return }
        busy = true; edit(i.id) { $0.state = .work; $0.step = "Ищу видео…" }
        let bg = UIApplication.shared.beginBackgroundTask()
        Task {
            do { try await load(i); Stats.count(true) } catch { edit(i.id) { $0.state = .fail; $0.error = Links.human(error.localizedDescription) }; Stats.count(false) }
            save(); busy = false; UIApplication.shared.endBackgroundTask(bg); Stats.sync(); pump()
        }
    }

    private func find(_ u: String) async throws -> [String: Any] {
        if let b = Stats.blocked { throw Fail(b) }
        if Links.tiktok(u) || Links.insta(u) {
            let t = Links.tiktok(u); var last: Error = Fail("?")
            for n in 0..<2 { do { return try await Page.run(u, script: t ? "tt" : "ig", mode: t ? "max" : "compat") } catch { last = error; let m = error.localizedDescription; if m == "LOGIN" || m.hasPrefix("NO_VIDEO") || m == "BAD_LINK" || m == "TT_LOGIN" || m == "TT_HOME" || m.contains("private") || m.contains("unavailable") { break }; if n == 0 { try await Task.sleep(nanoseconds: 2_000_000_000) } } }
            throw last
        }
        return try await Engine.shared.extract(u, mode: "compat")
    }

    private func load(_ i: Item) async throws {
        let r = try await find(i.url), list = r["items"] as? [[String: Any]] ?? []; guard !list.isEmpty else { throw Fail("NO_VIDEO") }
        for (n, x) in list.enumerated() {
            var id = i.id
            if n > 0 { let c = Item(url: i.url, state: .work); id = c.id; if let p = items.firstIndex(where: { $0.id == i.id }) { items.insert(c, at: p + n) } }
            edit(id) { $0.title = x["title"] as? String ?? ""; $0.author = x["author"] as? String ?? ""; $0.step = "Скачиваю…" }
            do { try await one(x, id, i.url) } catch { if n == 0 && list.count == 1 { throw error }; edit(id) { $0.state = .fail; $0.error = Links.human(error.localizedDescription) } }
        }
    }

    private func one(_ x: [String: Any], _ id: UUID, _ page: String) async throws {
        // iPhone проигрывает H.264 и HEVC; остальное пропускаем
        let all = x["candidates"] as? [[String: Any]] ?? []
        let ok = all.filter { ["direct", "mp4", "photo"].contains($0["kind"] as? String ?? "") && ["avc", "hevc", ""].contains($0["codec"] as? String ?? "") && $0["ext"] as? String != "webm" }
        var last: Error = Fail("NO_VIDEO"); let tmp = FileManager.default.temporaryDirectory
        for c in ok.prefix(5) {
            let photo = c["kind"] as? String == "photo", v = tmp.appendingPathComponent(id.uuidString + (photo ? ".jpg" : ".v.mp4")), a = tmp.appendingPathComponent(id.uuidString + ".a.m4a"), m = tmp.appendingPathComponent(id.uuidString + ".mp4")
            defer { for f in [v, a, m] { try? FileManager.default.removeItem(at: f) } }
            do {
                let au = c["audio"] as? [String: Any], share = au == nil ? 1.0 : 0.9
                let show: (Double) -> Void = { p in Task { @MainActor in self.edit(id) { $0.progress = p } } }
                var vm = c["video"] as? [String: Any] ?? [:]
                if Links.tiktok(page) || Links.insta(page), let u = URL(string: vm["url"] as? String ?? ""), let host = u.host {
                    var h = vm["headers"] as? [String: String] ?? [:]; let ck = await Page.cookies(for: host); if !ck.isEmpty { h["Cookie"] = ck.map { $0.name + "=" + $0.value }.joined(separator: "; ") }; vm["headers"] = h
                }
                do { try await Http.file(vm, to: v) { d, t in if t > 0 { show(share * Double(d) / Double(t)) } } }
                catch let e as Http.Bad where Links.tiktok(page) && !photo {
                    guard let key = vm["key"] as? String, !key.isEmpty else { throw e }
                    FileManager.default.createFile(atPath: v.path, contents: nil); let f = try FileHandle(forWritingTo: v); defer { try? f.close() }
                    _ = try await Page.run(page, script: "tt", grab: key, mode: "max", to: f) { d, t in if t > 0 { show(Double(d) / Double(t)) } }
                }
                var ready = v
                if let au { try await Http.file(au, to: a) { d, t in if t > 0 { show(0.9 + 0.08 * Double(d) / Double(t)) } }; edit(id) { $0.step = "Соединяю со звуком…" }; try await Media.merge(v, a, to: m); ready = m }
                if photo { guard UIImage(contentsOfFile: ready.path) != nil else { throw Fail("Сайт прислал не фото") } } else if !(await Media.playable(ready)) { throw Fail("файл повреждён") }
                let name = id.uuidString + (photo ? ".jpg" : ".mp4"), to = Store.dir.appendingPathComponent(name); try? FileManager.default.removeItem(at: to); try FileManager.default.moveItem(at: ready, to: to)
                let q = (c["q"] as? NSNumber)?.intValue ?? 0; var note = ""
                if saveToPhotos { do { try await Media.photos(to, photo: photo); note = "ok" } catch { note = error.localizedDescription } }
                withAnimation(.spring()) { edit(id) { $0.file = name; $0.photo = photo; $0.quality = photo ? "Фото" : q > 0 ? "\(q)p" : "Видео"; $0.state = .done; $0.inPhotos = note == "ok"; $0.error = note == "ok" ? "" : note } }
                UINotificationFeedbackGenerator().notificationOccurred(.success); return
            } catch { last = error }
        }
        throw last
    }
}

/// Анонимный счётчик, тот же, что у Android. Ссылки и видео не передаются.
@MainActor enum Stats {
    private static let d = UserDefaults.standard
    static var on = true
    static func count(_ ok: Bool) { let k = ok ? "n_ok" : "n_bad"; d.set(d.integer(forKey: k) + 1, forKey: k) }
    static var blocked: String? { d.bool(forKey: "stop") ? "Загрузки временно остановлены. Попробуйте позже" : nil }
    static func sync() {
        guard on, Date().timeIntervalSince1970 - d.double(forKey: "ping") > 20 else { return }; d.set(Date().timeIntervalSince1970, forKey: "ping")
        let id = d.string(forKey: "uid") ?? UUID().uuidString.lowercased(); d.set(id, forKey: "uid"); let ok = d.integer(forKey: "n_ok"), bad = d.integer(forKey: "n_bad")
        var q = URLRequest(url: URL(string: "https://bdsfbibhqbsnmfjclqlv.supabase.co/rest/v1/rpc/lovi_ping")!); q.httpMethod = "POST"
        q.setValue("sb_publishable_yoEt__dLjfCV-DzZmbPWbQ_wXg_68nf", forHTTPHeaderField: "apikey"); q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        q.httpBody = try? JSONSerialization.data(withJSONObject: ["p_id": id, "p_ver": "1.0", "p_os": 99, "p_ok": ok, "p_bad": bad] as [String: Any])
        Task {
            guard let (b, r) = try? await URLSession.shared.data(for: q), (r as? HTTPURLResponse)?.statusCode == 200 else { return }
            d.set(max(0, d.integer(forKey: "n_ok") - ok), forKey: "n_ok"); d.set(max(0, d.integer(forKey: "n_bad") - bad), forKey: "n_bad")
            if let j = try? JSONSerialization.jsonObject(with: b) as? [String: Any] { d.set(j["stop"] as? Bool ?? false, forKey: "stop"); d.set(j["msg"] as? String ?? "", forKey: "msg") }
        }
    }
}
