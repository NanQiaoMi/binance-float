import Foundation

@main
struct AnomalyCheck {
    static func main() {
        let now = Date()
        let old = Portfolio(
            account: AccountSnapshot(equity: 734, walletBalance: 696, unrealizedPnL: 38, availableBalance: 555,
                                     maintenanceMargin: 16, positionMargin: 179, initialMargin: 179, multiAssetMode: false),
            positions: [
                Position(symbol: "ETHUSDT", side: .short, quantity: 0.249, entryPrice: 2402, markPrice: 2300,
                         unrealizedPnL: 10, liquidationPrice: 5189, leverage: 150, isolated: false),
                Position(symbol: "BCHUSDT", side: .short, quantity: 2.117, entryPrice: 283, markPrice: 280,
                         unrealizedPnL: 6, liquidationPrice: 618, leverage: 75, isolated: false),
                Position(symbol: "SOLUSDT", side: .short, quantity: 5.73, entryPrice: 104, markPrice: 100,
                         unrealizedPnL: 20, liquidationPrice: 270, leverage: 100, isolated: false),
            ],
            updatedAt: now.addingTimeInterval(-3), latencyMS: 120)
        let current = Portfolio(
            account: AccountSnapshot(equity: 734, walletBalance: 696, unrealizedPnL: 38, availableBalance: 555,
                                     maintenanceMargin: 16, positionMargin: 179, initialMargin: 179, multiAssetMode: false),
            positions: [
                Position(symbol: "ETHUSDT", side: .short, quantity: 0.249, entryPrice: 2402, markPrice: 2340,
                         unrealizedPnL: 15, liquidationPrice: 5189, leverage: 150, isolated: false),
                Position(symbol: "BCHUSDT", side: .short, quantity: 2.117, entryPrice: 283, markPrice: 280.1,
                         unrealizedPnL: 6.01, liquidationPrice: 618, leverage: 75, isolated: false),
                Position(symbol: "SOLUSDT", side: .short, quantity: 5.73, entryPrice: 104, markPrice: 100.1,
                         unrealizedPnL: 30, liquidationPrice: 270, leverage: 100, isolated: false),
            ],
            updatedAt: now, latencyMS: 118)
        let result = AnomalyDetector.detect(previous: old, current: current, lastAlerts: [:], now: now, config: .standard)
        print("detected \(result.items.count)")
        for item in result.items {
            print(String(format: "%@ %@ %+.2f%% pnl%+.2f %@ %@",
                         item.symbol, item.side.label, item.priceChangePct,
                         item.pnlDelta, item.kind.rawValue, item.favorable ? "顺向" : "逆向"))
        }
        let cooldown = AnomalyDetector.detect(previous: old, current: current, lastAlerts: result.lastAlerts, now: now, config: .standard)
        print("cooldown detected \(cooldown.items.count)")

        // liquidation crossing test
        let oldRisk = Portfolio(
            account: old.account,
            positions: [Position(symbol: "XRPUSDT", side: .long, quantity: 1, entryPrice: 1, markPrice: 1,
                                 unrealizedPnL: 0, liquidationPrice: 0.85, leverage: 10, isolated: false)],
            updatedAt: now.addingTimeInterval(-3), latencyMS: 100)
        let newRisk = Portfolio(
            account: old.account,
            positions: [Position(symbol: "XRPUSDT", side: .long, quantity: 1, entryPrice: 1, markPrice: 0.88,
                                 unrealizedPnL: -0.12, liquidationPrice: 0.85, leverage: 10, isolated: false)],
            updatedAt: now, latencyMS: 100)
        let risk = AnomalyDetector.detect(previous: oldRisk, current: newRisk, lastAlerts: [:], now: now, config: .standard)
        print("risk detected \(risk.items.count) " + (risk.items.first.map { "\($0.kind.rawValue) liq \($0.liquidationDistancePct ?? -1)" } ?? ""))
    }
}
