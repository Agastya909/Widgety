import AppKit
import CryptoKit
import Observation
import SwiftUI

/// The cover shown for the current track: the player's small image first, then a sharp one from YouTube Music.
@Observable
final class Artwork {
    private(set) var image: NSImage? {
        didSet { if image !== oldValue { colors = image.map(AlbumGlow.colors) ?? [] } }
    }
    private(set) var colors: [Color.Resolved] = []
    /// True while a fetched cover waits for the user's yes or no.
    private(set) var needsAnswer = false

    @ObservationIgnored private var playerImage: NSImage?
    @ObservationIgnored private var key = ""
    @ObservationIgnored private var isSharp = false
    private let cache: ArtworkCache

    init(cache: ArtworkCache = ArtworkCache()) { self.cache = cache }

    func show(_ track: Track?) {
        // Without a length there is nothing to match on; the next update usually has it.
        let newKey = track.map { ArtworkCache.key(for: $0) } ?? ""
        if newKey != key {
            key = newKey
            isSharp = false
            needsAnswer = false
            image = nil
            playerImage = nil
            if let track, track.duration > 0, !cache.isRejected(newKey) { load(track, key: newKey) }
        }
        if let art = track?.art { playerImage = NSImage(data: art) }
        if !isSharp { image = playerImage }
    }

    func show(sample: NSImage?) { image = sample }

    func answer(isCorrect: Bool) {
        needsAnswer = false
        if isCorrect {
            cache.confirm(key)
        } else {
            cache.reject(key)
            isSharp = false
            image = playerImage
        }
    }

    private func load(_ track: Track, key: String) {
        if let data = cache.read(key) { return useSharp(data) }
        Task { @MainActor in
            guard let data = await YouTubeMusic.cover(for: track), NSImage(data: data) != nil else { return }
            cache.write(data, key)
            if key == self.key { useSharp(data) }
        }
    }

    private func useSharp(_ data: Data) {
        guard let sharp = NSImage(data: data) else { return }
        image = sharp
        isSharp = true
        needsAnswer = !cache.isConfirmed(key)
    }
}

/// Covers on disk, plus the user's yes / no answers.
struct ArtworkCache {
    var folder = URL.cachesDirectory.appending(path: "\(Bundle.main.bundleIdentifier ?? "Widgety")/Artwork")
    var limit = 100_000_000
    var defaults = UserDefaults.standard

    static func key(for track: Track) -> String {
        let text = "\(track.title)|\(track.artist)|\(Int(track.duration.rounded()))"
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func read(_ key: String) -> Data? { try? Data(contentsOf: folder.appending(path: key)) }

    func write(_ data: Data, _ key: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appending(path: key))
        var files = self.files().sorted { $0.date > $1.date }
        var total = files.reduce(0) { $0 + $1.size }
        while total > limit, let oldest = files.popLast() {
            try? FileManager.default.removeItem(at: oldest.url)
            total -= oldest.size
        }
    }

    var size: Int { files().reduce(0) { $0 + $1.size } }

    func clear() { files().forEach { try? FileManager.default.removeItem(at: $0.url) } }

    func isConfirmed(_ key: String) -> Bool { keys("confirmedArt").contains(key) }
    func isRejected(_ key: String) -> Bool { keys("rejectedArt").contains(key) }
    func confirm(_ key: String) { defaults.set(keys("confirmedArt") + [key], forKey: "confirmedArt") }
    func reject(_ key: String) {
        defaults.set(keys("rejectedArt") + [key], forKey: "rejectedArt")
        try? FileManager.default.removeItem(at: folder.appending(path: key))
    }

    private func keys(_ name: String) -> [String] { defaults.stringArray(forKey: name) ?? [] }

    private func files() -> [(url: URL, size: Int, date: Date)] {
        let wanted: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(wanted))) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: wanted) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
    }
}

/// YouTube Music's own search. Unofficial: if it changes, covers fall back to the player's image.
enum YouTubeMusic {
    private static let songs = "EgWKAQIIAWoKEAkQBRAKEAMQBA=="
    private static let videos = "EgWKAQIQAWoKEAkQChAFEAMQBA=="

    static func cover(for track: Track) async -> Data? {
        for filter in [songs, videos] {
            guard let results = await search("\(track.title) \(track.artist)", filter: filter),
                  let url = coverURL(in: results, for: track),
                  let (image, _) = try? await URLSession.shared.data(from: url) else { continue }
            return image
        }
        return nil
    }

    private static func search(_ query: String, filter: String) async -> Data? {
        var request = URLRequest(url: URL(string: "https://music.youtube.com/youtubei/v1/search?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20260101.01.00"]],
            "query": query, "params": filter,
        ])
        return try? await URLSession.shared.data(for: request).0
    }

    /// The first result whose title, artist and length all match the track.
    static func coverURL(in results: Data, for track: Track) -> URL? {
        guard let json = try? JSONSerialization.jsonObject(with: results) else { return nil }
        for item in items(in: json) {
            let columns = (item["flexColumns"] as? [Any] ?? []).map(texts)
            guard columns.count > 1,
                  normalized(columns[0].joined()) == normalized(track.title),
                  columns[1].contains(where: { !normalized($0).isEmpty && normalized(track.artist).contains(normalized($0)) }),
                  let length = columns[1].compactMap(seconds).last, abs(length - track.duration) <= 3,
                  let address = urls(in: item["thumbnail"] ?? [:]).last else { continue }
            return URL(string: address.replacing(#/=w\d+-h\d+/#, with: "=w800-h800"))
        }
        return nil
    }

    static func normalized(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func seconds(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":").map { Double($0) }
        guard parts.count > 1, !parts.contains(nil) else { return nil }
        return parts.reduce(0) { $0 * 60 + $1! }
    }

    private static func items(in json: Any) -> [[String: Any]] {
        if let object = json as? [String: Any] {
            if let item = object["musicResponsiveListItemRenderer"] as? [String: Any] { return [item] }
            return object.values.flatMap(items)
        }
        return (json as? [Any])?.flatMap(items) ?? []
    }

    private static func texts(in json: Any) -> [String] {
        if let object = json as? [String: Any] {
            return (object["text"] as? String).map { [$0] } ?? object.values.flatMap(texts)
        }
        return (json as? [Any])?.flatMap(texts) ?? []
    }

    private static func urls(in json: Any) -> [String] {
        if let object = json as? [String: Any] {
            return (object["url"] as? String).map { [$0] } ?? object.values.flatMap(urls)
        }
        return (json as? [Any])?.flatMap(urls) ?? []
    }
}
