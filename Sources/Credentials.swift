import Foundation

struct CredentialCandidate {
    let key: String
    let secret: String
    var passphrase: String? = nil
    var exchange: Exchange? = nil
    let label: String
    let isTestnet: Bool

    var pair: KeyPair { KeyPair(key: key, secret: secret, passphrase: passphrase, source: label) }
}

enum CredentialStoreError: LocalizedError {
    case fileMissing(String)
    case unreadable(String)
    case noKeys(String)
    case invalidFormat(String)

    var errorDescription: String? {
        switch self {
        case .fileMissing(let path): return "找不到密钥文件：\(path)"
        case .unreadable(let why): return "无法读取密钥文件：\(why)"
        case .noKeys(let path): return "在 \(path) 中没有找到有效密钥（支持币安 64 位密钥、OKX API Key/Secret/Passphrase 或 JSON 格式）。"
        case .invalidFormat(let why): return "密钥格式错误：\(why)"
        }
    }
}

/// Loads API credentials, imports them from user-supplied text/JSON files or clipboard,
/// and persists them in Application Support with owner-only (0600) permissions.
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

    /// Parses text or JSON into credential candidates for Binance and OKX.
    func parseCandidates(text: String) -> [CredentialCandidate] {
        var results: [CredentialCandidate] = []

        // 1. Try JSON parsing
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) {
            if let data = trimmed.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) {
                func parseDict(_ d: [String: Any]) -> CredentialCandidate? {
                    let key = (d["apiKey"] ?? d["key"] ?? d["api_key"]) as? String
                    let secret = (d["secretKey"] ?? d["secret"] ?? d["secret_key"]) as? String
                    let pass = (d["passphrase"] ?? d["password"] ?? d["apiPassword"]) as? String
                    let exStr = (d["exchange"] ?? d["platform"]) as? String
                    let isTest = (d["testnet"] ?? d["isTestnet"] ?? d["simulated"]) as? Bool ?? false
                    let label = (d["label"] ?? d["name"]) as? String ?? (isTest ? "模拟盘密钥" : "实盘密钥")

                    guard let k = key, let s = secret, !k.isEmpty, !s.isEmpty else { return nil }
                    var ex: Exchange? = nil
                    if let exStr {
                        if exStr.lowercased().contains("okx") { ex = .okx }
                        else if exStr.lowercased().contains("binance") { ex = .binance }
                    }
                    if ex == nil {
                        if k.contains("-") || pass != nil { ex = .okx }
                        else { ex = .binance }
                    }
                    return CredentialCandidate(key: k, secret: s, passphrase: pass, exchange: ex, label: label, isTestnet: isTest)
                }

                if let dict = obj as? [String: Any] {
                    if let binanceDict = dict["binance"] as? [String: Any], let c = parseDict(binanceDict) {
                        var cand = c; cand.exchange = .binance; results.append(cand)
                    }
                    if let okxDict = dict["okx"] as? [String: Any], let c = parseDict(okxDict) {
                        var cand = c; cand.exchange = .okx; results.append(cand)
                    }
                    if results.isEmpty, let c = parseDict(dict) {
                        results.append(c)
                    }
                } else if let arr = obj as? [[String: Any]] {
                    for d in arr {
                        if let c = parseDict(d) { results.append(c) }
                    }
                }
                if !results.isEmpty { return results }
            }
        }

        let rawLines = text.components(separatedBy: "\n")
        let lines = rawLines.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\r")) }

        // 2. OKX UUID + 32-char hex detection
        let uuidRegex = try! NSRegularExpression(pattern: "\\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\\b")
        let hex32Regex = try! NSRegularExpression(pattern: "\\b[0-9a-fA-F]{32}\\b")

        var okxUUIDs: [(value: String, line: Int)] = []
        var okxSecrets: [(value: String, line: Int)] = []
        var passphrases: [(value: String, line: Int)] = []

        for (index, line) in lines.enumerated() {
            let ns = line as NSString
            let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedLine.isEmpty { continue }

            for m in uuidRegex.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                okxUUIDs.append((ns.substring(with: m.range), index))
            }
            for m in hex32Regex.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                okxSecrets.append((ns.substring(with: m.range), index))
            }

            // Check for explicit passphrase lines
            let lower = trimmedLine.lowercased()
            if lower.contains("passphrase") || lower.contains("口令") || lower.contains("密码") {
                if let colon = trimmedLine.firstIndex(of: ":") ?? trimmedLine.firstIndex(of: "：") {
                    let val = String(trimmedLine[trimmedLine.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !val.isEmpty { passphrases.append((val, index)) }
                }
            } else if trimmedLine.hasPrefix("@") && trimmedLine.count >= 6 && trimmedLine.count <= 32 {
                passphrases.append((trimmedLine, index))
            }
        }

        if !okxUUIDs.isEmpty && !okxSecrets.isEmpty {
            for u in okxUUIDs {
                if let s = okxSecrets.first(where: { $0.line >= u.line && $0.line <= u.line + 8 }) ??
                          okxSecrets.first(where: { abs($0.line - u.line) <= 8 }) {
                    var label = ""
                    var isTestnet = false
                    var j = u.line - 1
                    while j >= 0 && j >= u.line - 4 {
                        let prev = lines[j].trimmingCharacters(in: .whitespacesAndNewlines)
                        if !prev.isEmpty {
                            label = prev + " " + label
                            if prev.contains("模拟") || prev.lowercased().contains("testnet") || prev.lowercased().contains("simulated") {
                                isTestnet = true
                            }
                        }
                        j -= 1
                    }
                    label = label.trimmingCharacters(in: .whitespacesAndNewlines)
                    if label.isEmpty {
                        label = isTestnet ? "OKX 模拟盘" : "OKX 实盘"
                    }

                    var pass: String? = nil
                    if let p = passphrases.first(where: { abs($0.line - u.line) <= 25 || abs($0.line - s.line) <= 25 }) {
                        pass = p.value
                    } else if passphrases.count == 1 {
                        pass = passphrases.first?.value
                    }

                    // Check for orphan string near OKX key/secret if pass is still nil
                    if pass == nil {
                        for offset in [1, 2, -1, -2] {
                            let lineIdx = s.line + offset
                            if lineIdx >= 0 && lineIdx < lines.count {
                                let candidateLine = lines[lineIdx].trimmingCharacters(in: .whitespacesAndNewlines)
                                if candidateLine.count >= 6 && candidateLine.count <= 32 &&
                                   !candidateLine.contains(" ") &&
                                   !candidateLine.contains("http") &&
                                   !candidateLine.contains("密钥") &&
                                   !candidateLine.contains("key") &&
                                   !candidateLine.contains("secret") &&
                                   candidateLine != u.value &&
                                   candidateLine != s.value {
                                    pass = candidateLine
                                    break
                                }
                            }
                        }
                    }

                    results.append(CredentialCandidate(
                        key: u.value,
                        secret: s.value,
                        passphrase: pass,
                        exchange: .okx,
                        label: label,
                        isTestnet: isTestnet
                    ))
                }
            }
        }

        // 3. Binance 64-character consecutive token pattern
        let bRegex = try! NSRegularExpression(pattern: "\\b[A-Za-z0-9]{64}\\b")
        var bTokens: [(value: String, line: Int)] = []

        for (index, line) in lines.enumerated() {
            let ns = line as NSString
            for match in bRegex.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                bTokens.append((ns.substring(with: match.range), index))
            }
        }

        var i = 0
        while i + 1 < bTokens.count {
            let keyToken = bTokens[i]
            let secretToken = bTokens[i + 1]
            var labelLines: [String] = []
            var j = keyToken.line - 1
            var collected = 0
            while j >= 0 && collected < 3 {
                let t = lines[j].trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty {
                    labelLines.insert(t, at: 0)
                    collected += 1
                    if t.contains("密钥") || t.lowercased().contains("key") || t.lowercased().contains("secret") {
                        break
                    }
                }
                j -= 1
            }
            let label = labelLines.joined(separator: " ")
            let lowered = label.lowercased()
            let isTestnet = label.contains("模拟") || lowered.contains("testnet") || lowered.contains("test net")
            results.append(CredentialCandidate(
                key: keyToken.value,
                secret: secretToken.value,
                passphrase: nil,
                exchange: .binance,
                label: label.isEmpty ? (isTestnet ? "币安模拟盘" : "币安实盘") : label,
                isTestnet: isTestnet
            ))
            i += 2
        }

        return results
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

    func candidates(fromText text: String) throws -> [CredentialCandidate] {
        let candidates = parseCandidates(text: text)
        guard !candidates.isEmpty else { throw CredentialStoreError.noKeys("剪贴板 / 输入文本") }
        return candidates
    }
}
