import Foundation

enum ProxyMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case custom

    var id: String { rawValue }
    var label: String { self == .system ? "跟随系统" : "自定义代理" }
}

struct AppSettings: Codable, Equatable, Sendable {
    var exchange: Exchange = .binance
    var refreshInterval: Double = 3
    var opacity: Double = 0.72
    var alwaysOnTop: Bool = true
    var privacyMode: Bool = false
    var testnet: Bool = false
    var launchAtLogin: Bool = false
    var proxyMode: ProxyMode = .system
    var proxyHost: String = "127.0.0.1"
    var proxyPort: Int = 7897
    var compact: Bool = false

    static let refreshChoices: [Double] = [1, 2, 3, 5, 10, 30]

    var proxyDescription: String {
        proxyMode == .custom ? "\(proxyHost):\(proxyPort)" : "系统代理"
    }

    static func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: "AppSettingsV1"),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: "AppSettingsV1")
    }
}

enum PanelDefaults {
    static let right = "PanelRight"
    static let top = "PanelTop"
    static let hasAnchor = "PanelHasAnchor"
}
