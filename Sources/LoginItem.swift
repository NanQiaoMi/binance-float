import Foundation

enum LoginItem {
    static let label = "com.mimi.binancefloat"

    static var plistURL: URL {
        if let override = ProcessInfo.processInfo.environment["BNF_LAUNCHAGENTS_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
                .appendingPathComponent("\(label).plist")
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func refreshIfEnabled() {
        guard isEnabled else { return }
        _ = setEnabled(true)
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        let fm = FileManager.default
        if enabled {
            guard let executable = Bundle.main.executablePath else { return false }
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [executable],
                "RunAtLoad": true,
                "KeepAlive": false,
                "ProcessType": "Interactive",
                "LimitLoadToSessionType": "Aqua",
            ]
            guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) else { return false }
            do {
                try fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: plistURL, options: .atomic)
            } catch {
                return false
            }
            return fm.fileExists(atPath: plistURL.path)
        } else {
            try? fm.removeItem(at: plistURL)
            return !fm.fileExists(atPath: plistURL.path)
        }
    }
}
