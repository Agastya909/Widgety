import AppKit
import CryptoKit
import Observation
import SwiftUI

/// The cover shown for the current track: the player's own image first, then a sharp one if the app can give it.
@Observable
final class Artwork {
    private(set) var image: NSImage? {
        didSet {
            guard image !== oldValue else { return }
            if image != nil { isLoading = false }
            updateColors()
        }
    }
    /// True until the first cover arrives, or for 3 seconds if there is none.
    private(set) var isLoading = false
    /// The old song's colours stay until the new cover is known, so the card fades from one to the other.
    private(set) var colors: [Color.Resolved] = []

    @ObservationIgnored private var playerImage: NSImage?
    @ObservationIgnored private var key = ""
    @ObservationIgnored private var isSharp = false
    private let cache: ArtworkCache

    init(cache: ArtworkCache = ArtworkCache()) { self.cache = cache }

    func show(_ track: Track?) {
        // A new song's length arrives just after its title, and is part of the key.
        let newKey = track.map { ArtworkCache.key(for: $0) } ?? ""
        if newKey != key {
            key = newKey
            isSharp = false
            isLoading = track != nil
            image = nil
            playerImage = nil
            if let track, track.duration > 0 { load(track, key: newKey) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, key == newKey, isLoading else { return }
                isLoading = false
                updateColors()
            }
        }
        if let art = track?.art { playerImage = NSImage(data: art) }
        if !isSharp { image = playerImage }
    }

    private func updateColors() {
        if let image { colors = AlbumGlow.colors(of: image) } else if !isLoading { colors = [] }
    }

    func show(sample: NSImage?) { image = sample }

    private func load(_ track: Track, key: String) {
        if cache.isConfirmed(key), let data = cache.read(key) { return useSharp(data) }
        guard UserDefaults.standard.bool(forKey: "appVolume"), let app = AppVolume.all.first(where: { $0.bundleIDs.contains(track.app) }) else { return }
        Task { @MainActor in
            guard case let .playing(_, _, cover?) = await app.send(track.title, nil),
                  let (data, _) = try? await URLSession.shared.data(from: cover), NSImage(data: data) != nil else { return }
            cache.write(data, key)
            cache.confirm(key)
            if key == self.key { useSharp(data) }
        }
    }

    private func useSharp(_ data: Data) {
        guard let sharp = NSImage(data: data) else { return }
        image = sharp
        isSharp = true
    }
}

/// Covers on disk. Only confirmed ones are used: earlier versions also saved guesses.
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

    func isConfirmed(_ key: String) -> Bool { confirmed.contains(key) }
    func confirm(_ key: String) { if !isConfirmed(key) { defaults.set(confirmed + [key], forKey: "confirmedArt") } }

    private var confirmed: [String] { defaults.stringArray(forKey: "confirmedArt") ?? [] }

    private func files() -> [(url: URL, size: Int, date: Date)] {
        let wanted: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(wanted))) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: wanted) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
    }
}
