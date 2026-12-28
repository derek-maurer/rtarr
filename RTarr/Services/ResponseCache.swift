import Foundation
import CryptoKit

/// Tiny disk cache for RT responses (browse lists, title pages, searches) with a per-request TTL.
actor ResponseCache {
    private struct Entry: Codable {
        let savedAt: Date
        let data: Data
    }

    private let directory: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("rt-responses", isDirectory: true)
        self.directory = base
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    func data(for key: String, maxAge: TimeInterval) -> Data? {
        guard let raw = try? Data(contentsOf: fileURL(for: key)),
              let entry = try? JSONDecoder().decode(Entry.self, from: raw),
              Date().timeIntervalSince(entry.savedAt) < maxAge
        else { return nil }
        return entry.data
    }

    func store(_ data: Data, for key: String) {
        let entry = Entry(savedAt: Date(), data: data)
        guard let raw = try? JSONEncoder().encode(entry) else { return }
        try? raw.write(to: fileURL(for: key), options: .atomic)
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func fileURL(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return directory.appendingPathComponent(digest)
    }
}
