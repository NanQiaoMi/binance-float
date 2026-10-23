import Foundation

struct CredentialCandidate {
    let key: String
    let secret: String
    let label: String
    let isTestnet: Bool

    var pair: KeyPair { KeyPair(key: key, secret: secret, source: label) }
}

enum CredentialStoreError: LocalizedError {
    case fileMissing(String)
    case unreadable(String)
    case noKeys(String)

    var errorDescription: String? {
        switch self {
        case .fileMissing(let path): return "找不到密钥文件：\(path)"
        case .unreadable(let why): return "无法读取密钥文件：\(why)"
        case .noKeys(let path): return "在 \(path) 中没有找到 64 位 API Key / Secret 对。"
        }
    }
}

/// Loads API credentials, imports them from the user-supplied text file and
/// persists them in Application Support with owner-only permissions.
final class CredentialStore {
    static let shared = CredentialStore()

    private let fileManager = FileManager.default

    var supportDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["BNF_HOME"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("BinanceFloat", isDirectory: true)
    }

    var configURL: URL {
        if let override = ProcessInfo.processInfo.environment["BNF_CONFIG"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return supportDirectory.appendingPathComponent("config.json")
    }

    var defaultImportURL: URL {
        if let override = ProcessInfo.processInfo.environment["BNF_IMPORT"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents/bitance.txt")
    }

    func load() -> StoredCredentials? {
        guard let data = try? Data(contentsOf: configURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(StoredCredentials.self, from: data)
    }

    @discardableResult
    func save(_ credentials: StoredCredentials) throws -> URL {
        try fileManager.createDirectory(at: configURL.deletingLastPathComponent(),
                                        withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(credentials)
        try data.write(to: configURL, options: [.atomic])
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)
        return configURL
    }

    func deleteStored() {
        try? fileManager.removeItem(at: configURL)
    }

    // MARK: - Parsing

    /// Parses any text file that contains 64-character Binance key/secret pairs.
    /// The file is scanned in order; every two consecutive 64-char tokens form a pair.
    func parseCandidates(text: String) -> [CredentialCandidate] {
        let lines = text.components(separatedBy: .newlines)
        let regex = try! NSRegularExpression(pattern: "[A-Za-z0-9]{64}")
        var tokens: [(value: String, line: Int)] = []

        for (index, line) in lines.enumerated() {
            let ns = line as NSString
            for match in regex.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                tokens.append((ns.substring(with: match.range), index))
            }
        }

        var result: [CredentialCandidate] = []
        var i = 0
        while i + 1 < tokens.count {
            let keyToken = tokens[i]
            let secretToken = tokens[i + 1]
            var labelLines: [String] = []
            var j = keyToken.line - 1
            var collected = 0
            while j >= 0 && collected < 3 {
                let text = lines[j].trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    labelLines.insert(text, at: 0)
                    collected += 1
                    if text.contains("密钥") || text.lowercased().contains("key") || text.lowercased().contains("secret") {
                        break
                    }
                }
                j -= 1
            }
            let label = labelLines.joined(separator: " ")
            let lowered = label.lowercased()
            let isTestnet = label.contains("模拟") || lowered.contains("testnet") || lowered.contains("test net")
            result.append(CredentialCandidate(key: keyToken.value, secret: secretToken.value,
                                              label: label.isEmpty ? "未命名密钥" : label,
                                              isTestnet: isTestnet))
            i += 2
        }
        return result
    }

    func candidates(from url: URL) throws -> [CredentialCandidate] {
        guard fileManager.fileExists(atPath: url.path) else {
            throw CredentialStoreError.fileMissing(url.path)
        }
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else {
            throw CredentialStoreError.unreadable(url.path)
        }
        let candidates = parseCandidates(text: text)
        guard !candidates.isEmpty else { throw CredentialStoreError.noKeys(url.path) }
        return candidates
    }
}
