import AVFoundation
import Foundation
import Photos

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest, completionHandler done: @escaping (URLRequest?) -> Void) { done(nil) }
}

enum Http {
    static let bare: URLSessionConfiguration = { let c = URLSessionConfiguration.ephemeral; c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCache = nil; c.timeoutIntervalForRequest = 30; return c }()
    private static let plain = URLSession(configuration: bare, delegate: NoRedirect(), delegateQueue: nil)
    static let files = URLSession(configuration: bare)

    /// Запрос от движка: cookies и переходы он ведёт сам.
    static func engine(_ json: String) async -> String {
        func out(_ o: [String: Any]) -> String { (try? JSONSerialization.data(withJSONObject: o)).flatMap { String(data: $0, encoding: .utf8) } ?? "{\"error\":\"json\"}" }
        guard let r = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any], let s = r["url"] as? String, let u = URL(string: s), u.scheme?.hasPrefix("http") == true else { return out(["error": "bad url"]) }
        var q = URLRequest(url: u); q.httpMethod = r["method"] as? String ?? "GET"; q.timeoutInterval = (r["timeout"] as? Double ?? 25000) / 1000
        for (k, v) in r["headers"] as? [String: String] ?? [:] where !["accept-encoding", "content-length", "host", "connection"].contains(k.lowercased()) { q.setValue(v, forHTTPHeaderField: k) }
        if let b = r["body"] as? String { q.httpBody = Data(base64Encoded: b) }
        var last = ""
        for _ in 0..<2 { do {
            let (d, p) = try await plain.data(for: q); let h = p as! HTTPURLResponse; var hs: [[String]] = []
            for (k, v) in h.allHeaderFields { let k = "\(k)", v = "\(v)"; let l = k.lowercased()
                if l == "content-encoding" || l == "content-length" || l == "transfer-encoding" { continue }
                if l == "set-cookie" { // iOS склеивает несколько cookies через запятую
                    let m = v.replacingOccurrences(of: #",\s*(?=[^;,=\s]+=)"#, with: "\u{1}", options: .regularExpression)
                    for c in m.components(separatedBy: "\u{1}") { hs.append([k, c]) }
                } else { hs.append([k, v]) } }
            return out(["status": h.statusCode, "headers": hs, "body": d.base64EncodedString()])
        } catch { last = error.localizedDescription } }
        return out(["error": "connection: " + last])
    }

    struct Bad: LocalizedError { let code: Int; var errorDescription: String? { "HTTP \(code)" } }

    /// Большие файлы берём частями: YouTube иначе замедляет скачивание.
    static func file(_ m: [String: Any], to f: URL, progress: @escaping (Int64, Int64) -> Void) async throws {
        guard let u = URL(string: m["url"] as? String ?? "") else { throw Fail("нет адреса") }
        FileManager.default.createFile(atPath: f.path, contents: nil); let h = try FileHandle(forWritingTo: f); defer { try? h.close() }
        let part: Int64 = 4 << 20; var at: Int64 = 0, total: Int64 = (m["size"] as? NSNumber)?.int64Value ?? 0, tries = 0
        while true {
            try Task.checkCancellation()
            var q = URLRequest(url: u); for (k, v) in m["headers"] as? [String: String] ?? [:] where k.lowercased() != "accept-encoding" { q.setValue(v, forHTTPHeaderField: k) }
            q.setValue("bytes=\(at)-\(at + part - 1)", forHTTPHeaderField: "Range")
            let d: Data, p: HTTPURLResponse
            do { let (a, b) = try await files.data(for: q); d = a; p = b as! HTTPURLResponse; tries = 0 }
            catch { tries += 1; if tries > 4 { throw error }; try await Task.sleep(nanoseconds: UInt64(tries) * 1_000_000_000); continue }
            if p.statusCode == 416, at > 0 { return }
            guard p.statusCode == 206 || p.statusCode == 200 else { throw Bad(code: p.statusCode) }
            if at == 0, let t = p.value(forHTTPHeaderField: "Content-Type"), t.hasPrefix("text/") { throw Bad(code: 403) }
            try h.write(contentsOf: d); at += Int64(d.count)
            if p.statusCode == 200 { progress(at, at); return }
            if let c = p.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last, let n = Int64(c) { total = n }
            progress(at, total); if d.isEmpty || (total > 0 && at >= total) || (total == 0 && d.count < part) { return }
        }
    }
}

enum Media {
    /// Соединяет картинку и звук без перекодирования.
    static func merge(_ v: URL, _ a: URL, to out: URL) async throws {
        let c = AVMutableComposition(), va = AVURLAsset(url: v), aa = AVURLAsset(url: a)
        guard let vt = try await va.loadTracks(withMediaType: .video).first, let at = try await aa.loadTracks(withMediaType: .audio).first else { throw Fail("файл повреждён") }
        let vd = try await va.load(.duration), ad = try await aa.load(.duration)
        let cv = c.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!, ca = c.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
        try cv.insertTimeRange(CMTimeRange(start: .zero, duration: vd), of: vt, at: .zero); cv.preferredTransform = try await vt.load(.preferredTransform)
        try ca.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(vd, ad)), of: at, at: .zero)
        try? FileManager.default.removeItem(at: out)
        guard let e = AVAssetExportSession(asset: c, presetName: AVAssetExportPresetPassthrough) else { throw Fail("не удалось соединить звук") }
        e.outputURL = out; e.outputFileType = .mp4; e.shouldOptimizeForNetworkUse = true; await e.export()
        if e.status != .completed { throw e.error ?? Fail("не удалось соединить звук") }
    }
    static func playable(_ f: URL) async -> Bool { let a = AVURLAsset(url: f); let t = (try? await a.loadTracks(withMediaType: .video)) ?? []; let p = (try? await a.load(.isPlayable)) ?? false; return !t.isEmpty && p }

    static func photos(_ f: URL, photo: Bool) async throws {
        let s = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard s == .authorized || s == .limited else { throw Fail("Нет доступа к «Фото». Файл остался в «Лови»") }
        try await PHPhotoLibrary.shared().performChanges { let r = PHAssetCreationRequest.forAsset(); r.addResource(with: photo ? .photo : .video, fileURL: f, options: nil) }
    }
}
