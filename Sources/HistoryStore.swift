import Foundation

struct HistoryPoint: Codable, Identifiable, Equatable {
    /// Unix seconds.
    var t: TimeInterval
    /// Total margin balance (equity).
    var e: Double
    /// Unrealized PnL.
    var p: Double

    var id: TimeInterval { t }
    var date: Date { Date(timeIntervalSince1970: t) }
}

private struct HistoryFile: Codable {
    var version: Int = 1
    var points: [HistoryPoint] = []
}

/// Stores the local equity / PnL curve.
///
/// Sampling cadence is 10 seconds while the app is running. Points older than
/// one hour are aggregated to one minute, points older than one day to ten
/// minutes, and everything older than seven days is discarded. This keeps the
/// file small (a few thousand points) while still powering 1H/6H/24H/7D views.
final class HistoryStore {
    static let shared = HistoryStore()

    static let sampleInterval: TimeInterval = 10
    static let rawWindow: TimeInterval = 3600
    static let retention: TimeInterval = 7 * 86400

    private let fm = FileManager.default

    var directory: URL { CredentialStore.shared.supportDirectory }

    func fileURL(exchange: Exchange = .binance, testnet: Bool) -> URL {
        let prefix = exchange == .okx ? "history-okx" : "history"
        return directory.appendingPathComponent(testnet ? "\(prefix)-testnet.json" : "\(prefix)-live.json")
    }

    func load(exchange: Exchange = .binance, testnet: Bool) -> [HistoryPoint] {
        let url = fileURL(exchange: exchange, testnet: testnet)
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(HistoryFile.self, from: data) else {
            return []
        }
        return Self.compact(file.points)
    }

    @discardableResult
    func save(_ points: [HistoryPoint], exchange: Exchange = .binance, testnet: Bool) -> Bool {
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            let encoder = JSONEncoder()
            let data = try encoder.encode(HistoryFile(version: 1, points: points))
            let url = fileURL(exchange: exchange, testnet: testnet)
            try data.write(to: url, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }

    func clear(exchange: Exchange = .binance, testnet: Bool) {
        try? fm.removeItem(at: fileURL(exchange: exchange, testnet: testnet))
    }

    // MARK: - Compaction

    static func compact(_ points: [HistoryPoint], now: TimeInterval = Date().timeIntervalSince1970) -> [HistoryPoint] {
        let cutoff = now - retention
        let sorted = points.filter { $0.t >= cutoff && $0.t <= now + 60 }.sorted { $0.t < $1.t }
        guard sorted.count > 2 else { return sorted }

        var recent: [HistoryPoint] = []
        var middle: [HistoryPoint] = []
        var old: [HistoryPoint] = []
        for point in sorted {
            if point.t > now - rawWindow {
                recent.append(point)
            } else if point.t > now - 86400 {
                middle.append(point)
            } else {
                old.append(point)
            }
        }

        func bucket(_ items: [HistoryPoint], seconds: TimeInterval) -> [HistoryPoint] {
            guard !items.isEmpty else { return [] }
            var result: [HistoryPoint] = []
            var key = Int64(items[0].t / seconds)
            var sumE = 0.0
            var sumP = 0.0
            var count = 0.0
            var lastT = items[0].t
            for point in items {
                let pointKey = Int64(point.t / seconds)
                if pointKey != key {
                    if count > 0 {
                        result.append(HistoryPoint(t: lastT, e: sumE / count, p: sumP / count))
                    }
                    key = pointKey
                    sumE = 0
                    sumP = 0
                    count = 0
                }
                sumE += point.e
                sumP += point.p
                count += 1
                lastT = point.t
            }
            if count > 0 {
                result.append(HistoryPoint(t: lastT, e: sumE / count, p: sumP / count))
            }
            return result
        }

        var merged = recent + bucket(middle, seconds: 60) + bucket(old, seconds: 600)
        merged.sort { $0.t < $1.t }
        if let last = sorted.last, merged.last?.t != last.t {
            merged.append(last)
        }
        return merged
    }
}
