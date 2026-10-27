import Foundation

private struct AnomalyHistoryFile: Codable {
    var version: Int = 1
    var items: [AnomalyItem] = []
}

/// Local, bounded history of the last anomaly alerts. Stored next to the
/// credentials with owner-only permissions; nothing leaves the machine.
final class AnomalyHistoryStore {
    static let shared = AnomalyHistoryStore()
    static let maxEntries = 50

    private let fm = FileManager.default
    private let encoder = JSONEncoder()

    var directory: URL { CredentialStore.shared.supportDirectory }
    var fileURL: URL { directory.appendingPathComponent("anomalies.json") }

    func load() -> [AnomalyItem] {
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder().decode(AnomalyHistoryFile.self, from: data) else {
            return []
        }
        return Array(file.items.prefix(Self.maxEntries))
    }

    @discardableResult
    func save(_ items: [AnomalyItem]) -> Bool {
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            let data = try encoder.encode(AnomalyHistoryFile(version: 1, items: Array(items.prefix(Self.maxEntries))))
            try data.write(to: fileURL, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            return true
        } catch {
            return false
        }
    }

    func clear() {
        try? fm.removeItem(at: fileURL)
    }
}
