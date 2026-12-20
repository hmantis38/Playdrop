import Foundation

enum YouTube {
    static func id(_ url: URL?) -> String? {
        guard let url, ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host?.lowercased() else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        let candidate: String?
        if ["youtu.be", "www.youtu.be"].contains(host) {
            candidate = parts.first
        } else if ["www.youtube.com", "youtube.com", "m.youtube.com", "music.youtube.com"].contains(host) {
            if parts.first == "watch" {
                candidate = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first { $0.name == "v" }?.value
            } else if parts.count == 2 && ["shorts", "live", "embed"].contains(parts[0]) {
                candidate = parts[1]
            } else { return nil }
        } else { return nil }
        guard let candidate, candidate.range(of: "^[a-zA-Z0-9_-]{11}$", options: .regularExpression) != nil,
              candidate.utf8.count == 11 else { return nil }
        return candidate
    }

    static func links(_ text: String) -> [String] {
        var seen = Set<String>()
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        return detector?.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { id($0.url) }.filter { seen.insert($0).inserted } ?? []
    }

    static func page(_ input: String) -> URL {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = query.contains("://") ? query : "https://" + query
        if let url = URL(string: link), let host = url.host?.lowercased(),
           ["youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be", "music.youtube.com"].contains(host),
           ["http", "https"].contains(url.scheme) { return url }
        var search = URLComponents(string: "https://m.youtube.com/results")!
        search.queryItems = [URLQueryItem(name: "search_query", value: query)]
        return search.url!
    }
}

struct Folder: Identifiable, Codable {
    let id: UUID
    var name: String
}

struct Movie: Codable, Identifiable {
    let id: UUID
    var title: String
    let channel: String
    let videoID: String?
    let file: String
    let duration: Double
    let height: Int
    let bytes: Int64
    var folder: UUID?
    var position: Double = 0

    static var root: URL {
        URL.applicationSupportDirectory.appending(path: "Playdrop", directoryHint: .isDirectory)
    }
    var url: URL { Self.root.appendingPathComponent(file) }
    var poster: URL { Self.root.appendingPathComponent(id.uuidString + ".jpg") }
}

struct Download: Identifiable, Codable {
    let id: UUID
    let videoID: String
    let quality: Int
    let longQuality: Int
    var folder: UUID?
    var title: String
    var error: String?
}

struct LibraryData: Codable {
    var movies: [Movie] = []
    var folders: [Folder] = []
    var jobs: [Download] = []
}

let resolutions = [0, 1080, 720, 480, 360, 240, 144]
func resolution(_ n: Int) -> String { n < 0 ? "Use default" : n == 0 ? "Best available" : "Up to \(n)p" }

func clockTime(_ value: Double) -> String {
    guard value.isFinite, value > 0, value < 1e10 else { return "0:00" }
    let t = Int(value)
    if t >= 3600 { return String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) }
    return String(format: "%d:%02d", t / 60, t % 60)
}

func fileSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

struct AppError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}
