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
    var enableRiskAlerts: Bool = true
    var enableSoundAlert: Bool = true
    var liquidationAlertThresholdPct: Double = 5.0
    var watchlistSymbols: [String] = ["BTCUSDT", "ETHUSDT", "SOLUSDT"]
    var enableQuickTrading: Bool = false

    enum CodingKeys: String, CodingKey {
        case exchange, refreshInterval, opacity, alwaysOnTop, privacyMode
        case testnet, launchAtLogin, proxyMode, proxyHost, proxyPort, compact
        case enableRiskAlerts, enableSoundAlert, liquidationAlertThresholdPct, watchlistSymbols
        case enableQuickTrading
    }

    init(
        exchange: Exchange = .binance,
        refreshInterval: Double = 3,
        opacity: Double = 0.72,
        alwaysOnTop: Bool = true,
        privacyMode: Bool = false,
        testnet: Bool = false,
        launchAtLogin: Bool = false,
        proxyMode: ProxyMode = .system,
        proxyHost: String = "127.0.0.1",
        proxyPort: Int = 7897,
        compact: Bool = false,
        enableRiskAlerts: Bool = true,
        enableSoundAlert: Bool = true,
        liquidationAlertThresholdPct: Double = 5.0,
        watchlistSymbols: [String] = ["BTCUSDT", "ETHUSDT", "SOLUSDT"],
        enableQuickTrading: Bool = false
    ) {
        self.exchange = exchange
        self.refreshInterval = refreshInterval
        self.opacity = opacity
        self.alwaysOnTop = alwaysOnTop
        self.privacyMode = privacyMode
        self.testnet = testnet
        self.launchAtLogin = launchAtLogin
        self.proxyMode = proxyMode
        self.proxyHost = proxyHost
        self.proxyPort = proxyPort
        self.compact = compact
        self.enableRiskAlerts = enableRiskAlerts
        self.enableSoundAlert = enableSoundAlert
        self.liquidationAlertThresholdPct = liquidationAlertThresholdPct
        self.watchlistSymbols = watchlistSymbols
        self.enableQuickTrading = enableQuickTrading
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        exchange = try container.decodeIfPresent(Exchange.self, forKey: .exchange) ?? .binance
        refreshInterval = try container.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? 3
        opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 0.72
        alwaysOnTop = try container.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? true
        privacyMode = try container.decodeIfPresent(Bool.self, forKey: .privacyMode) ?? false
        testnet = try container.decodeIfPresent(Bool.self, forKey: .testnet) ?? false
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        proxyMode = try container.decodeIfPresent(ProxyMode.self, forKey: .proxyMode) ?? .system
        proxyHost = try container.decodeIfPresent(String.self, forKey: .proxyHost) ?? "127.0.0.1"
        proxyPort = try container.decodeIfPresent(Int.self, forKey: .proxyPort) ?? 7897
        compact = try container.decodeIfPresent(Bool.self, forKey: .compact) ?? false
        enableRiskAlerts = try container.decodeIfPresent(Bool.self, forKey: .enableRiskAlerts) ?? true
        enableSoundAlert = try container.decodeIfPresent(Bool.self, forKey: .enableSoundAlert) ?? true
        liquidationAlertThresholdPct = try container.decodeIfPresent(Double.self, forKey: .liquidationAlertThresholdPct) ?? 5.0
        watchlistSymbols = try container.decodeIfPresent([String].self, forKey: .watchlistSymbols) ?? ["BTCUSDT", "ETHUSDT", "SOLUSDT"]
        enableQuickTrading = try container.decodeIfPresent(Bool.self, forKey: .enableQuickTrading) ?? false
    }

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
