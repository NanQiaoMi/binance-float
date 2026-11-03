import Foundation

@main
struct PortfolioCheck {
    static func main() async {
        guard let stored = CredentialStore.shared.load(), let pair = stored.live else {
            print("no live credentials")
            return
        }
        let api = BinanceAPI(settings: AppSettings())
        do {
            let p = try await api.fetchPortfolio(pair: pair, testnet: false)
            print(String(format: "ok positions=%d equity=%.2f pnl=%.2f updated=%@",
                         p.positions.count, p.account.equity, p.account.unrealizedPnL,
                         ISO8601DateFormatter().string(from: p.updatedAt)))
        } catch {
            print("error: " + BinanceAPIError.friendlyNetwork(error))
        }
    }
}
