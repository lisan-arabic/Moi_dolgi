import Foundation

enum Links {
    private static let re = try! NSRegularExpression(pattern: #"https?://(?:(?:[\w-]+\.)?(?:instagram\.com|instagr\.am)/(?:(?:[\w.]+/)?(?:p|reel|reels|tv)/[\w-]+|share/[\w/-]+|stories/[\w.]+(?:/\d+)?)|youtu\.be/[\w-]{11}|(?:[\w-]+\.)?youtube\.com/(?:watch\?[^\s]*v=[\w-]{11}|shorts/[\w-]{11}|live/[\w-]{11})|(?:vm|vt)\.tiktok\.com/[\w-]+|(?:[\w-]+\.)?tiktok\.com/(?:@[^/\s]*/(?:video|photo)/\d+|(?:v|embed|embed/v2|share/video)/\d+|t/[\w-]+))[^\s"'<>]*"#, options: .caseInsensitive)

    static func video(_ s: String?) -> String? {
        guard let s, s.count < 4000, let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s) else { return nil }
        return String(s[r]).replacingOccurrences(of: #"[)\].,;!]+$"#, with: "", options: .regularExpression)
    }
    static func host(_ u: String, _ names: String...) -> Bool { guard let h = URL(string: u)?.host?.lowercased() else { return false }; return names.contains { h == $0 || h.hasSuffix("." + $0) } }
    static func tiktok(_ u: String) -> Bool { host(u, "tiktok.com") }
    static func insta(_ u: String) -> Bool { host(u, "instagram.com", "instagr.am") }

    static func human(_ m: String) -> String {
        let l = m.lowercased()
        if m == "LOGIN" { return "Instagram просит войти. Войдите один раз и нажмите «Повторить»." }
        if m == "TT_LOGIN" { return "TikTok показывает этот ролик только после входа в аккаунт" }
        if m == "TT_HOME" { return "TikTok не открыл ролик: он удалён или ссылка не работает в вашей стране" }
        if m == "TT_EMPTY" { return "TikTok не отдал страницу. Попробуйте чуть позже или смените сеть" }
        if m.contains("(TikTok ") { return "Ролик удалён или закрыт для вашей страны" }
        if l.contains("no_video") || l.contains("no video in this post") { return "По этой ссылке нет видео или фото" }
        if l.contains("bad_link") { return "Это не ссылка на видео" }
        if l.contains("private video") { return "Это закрытое видео" }
        if l.contains("not a bot") { return "YouTube временно ограничил этот интернет-адрес. Смените сеть или повторите позже" }
        if l.contains("confirm your age") || l.contains("age-restricted") { return "Видео 18+: YouTube отдаёт его только после входа" }
        if l.contains("country") { return "Видео недоступно в этой стране" }
        if l.contains("unavailable") || l.contains("removed") { return "Видео удалено или недоступно" }
        if l.contains("timed out") || l.contains("timeout") || l.contains("offline") || l.contains("connection") { return "Нет связи с сайтом. Проверьте интернет и повторите" }
        return "Не получилось: " + String(m.prefix(200))
    }
}

struct Fail: LocalizedError { let text: String; init(_ t: String) { text = t }; var errorDescription: String? { text } }
