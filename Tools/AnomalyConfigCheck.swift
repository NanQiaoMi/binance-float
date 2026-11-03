import Foundation

@main
struct AnomalyConfigCheck {
    static func main() {
        let now = Date()
        let acct = AccountSnapshot(equity: 734, walletBalance: 696, unrealizedPnL: 38, availableBalance: 555,
                                   maintenanceMargin: 16, positionMargin: 179, initialMargin: 179, multiAssetMode: false)
        let old = Portfolio(account: acct, positions: [
            Position(symbol: "ETHUSDT", side: .long, quantity: 0.25, entryPrice: 2400, markPrice: 2300,
                     unrealizedPnL: 0, liquidationPrice: 0, leverage: 10, isolated: false)
        ], updatedAt: now.addingTimeInterval(-3), latencyMS: 100)
        let current = Portfolio(account: acct, positions: [
            Position(symbol: "ETHUSDT", side: .long, quantity: 0.25, entryPrice: 2400, markPrice: 2311.5,
                     unrealizedPnL: 5, liquidationPrice: 0, leverage: 10, isolated: false)
        ], updatedAt: now, latencyMS: 100)
        for (name, config) in [("灵敏", AnomalyConfig.sensitive), ("标准", AnomalyConfig.standard), ("保守", AnomalyConfig.conservative)] {
            let r = AnomalyDetector.detect(previous: old, current: current, lastAlerts: [:], now: now, config: config)
            print("\(name): \(r.items.count) 条 " + (r.items.first.map { String(format: "%+.2f%% / %+.2f", $0.priceChangePct, $0.pnlDelta) } ?? ""))
        }
    }
}
