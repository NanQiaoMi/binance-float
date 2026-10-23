import Foundation

enum SelfTest {
    static func run() async -> Int32 {
        var settings = AppSettings.load()
        if ProcessInfo.processInfo.environment["BNF_TESTNET"] == "1" { settings.testnet = true }

        let store = CredentialStore.shared
        var stored = store.load()
        if stored == nil {
            do {
                let candidates = try store.candidates(from: store.defaultImportURL)
                let live = candidates.first(where: { !$0.isTestnet })?.pair
                let testnet = candidates.first(where: { $0.isTestnet })?.pair
                stored = StoredCredentials(live: live, testnet: testnet,
                                           importedAt: Date(),
                                           sourceFile: store.defaultImportURL.path)
                if let stored { _ = try? store.save(stored) }
            } catch {
                print("CREDENTIALS ERROR: \(error.localizedDescription)")
                return 2
            }
        }

        guard let stored else {
            print("CREDENTIALS ERROR: no stored credentials")
            return 2
        }
        guard let pair = settings.testnet ? stored.testnet : stored.live else {
            print("CREDENTIALS ERROR: missing \(settings.testnet ? "testnet" : "live") key pair")
            return 2
        }

        print("mode: \(settings.testnet ? "testnet" : "live")")
        print("key: \(pair.maskedKey)")
        print("config: \(store.configURL.path)")

        let api = BinanceAPI(settings: settings)
        do {
            let portfolio = try await api.fetchPortfolio(pair: pair, testnet: settings.testnet)
            let a = portfolio.account
            print(String(format: "equity=%.2f wallet=%.2f upnl=%+.2f (%.2f%%) available=%.2f margin=%.2f risk=%.2f%% positions=%d latency=%dms",
                         a.equity, a.walletBalance, a.unrealizedPnL, a.pnlPct,
                         a.availableBalance, a.positionMargin, a.marginRatio,
                         portfolio.positions.count, portfolio.latencyMS))
            for p in portfolio.positions {
                print(String(format: "  %-12@ %-5@ qty=%-10.6f entry=%-12.4f mark=%-12.4f pnl=%+8.2f roe=%+7.2f%% lev=%dx liq=%.4f",
                             p.symbol as NSString,
                             p.side.rawValue as NSString,
                             p.quantity, p.entryPrice, p.markPrice, p.unrealizedPnL, p.roe,
                             p.leverage, p.liquidationPrice))
            }
            return 0
        } catch {
            print("API ERROR: \(BinanceAPIError.friendlyNetwork(error))")
            return 1
        }
    }
}
