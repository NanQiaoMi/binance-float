import SwiftUI

enum PositionSide: String, Codable {
    case long = "LONG"
    case short = "SHORT"

    var label: String { self == .long ? "多" : "空" }
    var color: Color { self == .long ? Theme.green : Theme.red }
}

struct Position: Identifiable, Equatable {
    let symbol: String
    let side: PositionSide
    let quantity: Double
    let entryPrice: Double
    let markPrice: Double
    let unrealizedPnL: Double
    let liquidationPrice: Double
    let leverage: Int
    let isolated: Bool

    var id: String { symbol + "-" + side.rawValue }

    var displaySymbol: String {
        var s = symbol
        if s.contains("-") {
            // OKX 格式如 BTC-USDT-SWAP
            let parts = s.components(separatedBy: "-")
            if let first = parts.first, !first.isEmpty { return first }
        }
        if let r = s.range(of: "_") { s = String(s[..<r.lowerBound]) }
        let quotes = ["USDT", "USDC", "FDUSD", "BUSD", "TUSD", "USD1", "DAI"]
        for q in quotes where s.hasSuffix(q) && s.count > q.count {
            s.removeLast(q.count)
            break
        }
        return s
    }

    var notional: Double { abs(quantity) * markPrice }
    var initialMargin: Double { leverage > 0 ? abs(quantity) * entryPrice / Double(leverage) : 0 }

    var roe: Double {
        guard initialMargin > 0 else { return 0 }
        return unrealizedPnL / initialMargin * 100
    }

    var pnlPctOfNotional: Double {
        guard notional > 0 else { return 0 }
        return unrealizedPnL / notional * 100
    }

    var liquidationDistancePct: Double? {
        guard liquidationPrice > 0, markPrice > 0, liquidationPrice < 1e12 else { return nil }
        return abs(liquidationPrice - markPrice) / markPrice * 100
    }

    var isProfit: Bool { unrealizedPnL >= 0 }
    var pnlColor: Color { isProfit ? Theme.green : Theme.red }

    func updating(markPrice newPrice: Double) -> Position {
        let newPnl: Double
        if symbol.contains("-") {
            // OKX SWAP
            let diff = newPrice - self.markPrice
            let direction: Double = side == .long ? 1 : -1
            let coinQty = self.markPrice > 0 ? notional / self.markPrice : quantity
            newPnl = unrealizedPnL + (diff * coinQty * direction)
        } else {
            // Binance USDⓈ-M Futures
            newPnl = side == .long ? (newPrice - entryPrice) * quantity : (entryPrice - newPrice) * quantity
        }
        return Position(symbol: symbol,
                        side: side,
                        quantity: quantity,
                        entryPrice: entryPrice,
                        markPrice: newPrice,
                        unrealizedPnL: newPnl,
                        liquidationPrice: liquidationPrice,
                        leverage: leverage,
                        isolated: isolated)
    }
}

/// Comprehensive real-time market ticker and 24h stats for a specific symbol.
struct MarketTicker: Equatable {
    let symbol: String
    var lastPrice: Double
    var markPrice: Double
    var indexPrice: Double
    var priceChange24h: Double
    var priceChangePercent24h: Double
    var high24h: Double
    var low24h: Double
    var volume24h: Double
    var quoteVolume24h: Double
    var fundingRate: Double?
    var nextFundingTime: Date?
    var lastUpdated: Date

    var basis: Double {
        (indexPrice > 0 && lastPrice > 0) ? (lastPrice - indexPrice) : 0
    }

    var basisRate: Double {
        (indexPrice > 0 && lastPrice > 0) ? ((lastPrice - indexPrice) / indexPrice * 100) : 0
    }
}

enum CandleInterval: String, CaseIterable, Identifiable, Codable {
    case m15 = "15m"
    case h1 = "1h"
    case h4 = "4h"
    case d1 = "1d"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .m15: return "15m"
        case .h1: return "1H"
        case .h4: return "4H"
        case .d1: return "1D"
        }
    }

    var binanceInterval: String {
        switch self {
        case .m15: return "15m"
        case .h1: return "1h"
        case .h4: return "4h"
        case .d1: return "1d"
        }
    }

    var okxBar: String {
        switch self {
        case .m15: return "15m"
        case .h1: return "1H"
        case .h4: return "4H"
        case .d1: return "1D"
        }
    }
}

enum CandleChartStyle: String, CaseIterable, Identifiable, Codable {
    case candle = "candle"
    case line = "line"

    var id: String { rawValue }
    var title: String { self == .candle ? "蜡烛图" : "折线" }
    var icon: String { self == .candle ? "chart.bar.xaxis" : "chart.xyaxis.line" }
}

struct CandleBar: Identifiable, Equatable {
    var id: Double { timestamp.timeIntervalSince1970 }
    let timestamp: Date
    let open: Double
    var high: Double
    var low: Double
    var close: Double
    var volume: Double

    var isUp: Bool { close >= open }
    var change: Double { close - open }
    var changePct: Double { open > 0 ? (close - open) / open * 100 : 0 }

    mutating func update(latestPrice: Double) {
        guard latestPrice > 0 else { return }
        if latestPrice > high { high = latestPrice }
        if latestPrice < low { low = latestPrice }
        close = latestPrice
    }
}

enum PositionSort: String, CaseIterable, Identifiable {
    case exchange
    case pnl
    case roe
    case liquidation
    case symbol

    var id: String { rawValue }

    var label: String {
        switch self {
        case .exchange: return "默认顺序"
        case .pnl: return "按浮盈大小"
        case .roe: return "按 ROE 大小"
        case .liquidation: return "按强平距离"
        case .symbol: return "按品种名"
        }
    }
}

struct AccountSnapshot {
    let equity: Double
    let walletBalance: Double
    let unrealizedPnL: Double
    let availableBalance: Double
    let maintenanceMargin: Double
    let positionMargin: Double
    let initialMargin: Double
    let multiAssetMode: Bool

    var pnlPct: Double { walletBalance > 0 ? unrealizedPnL / walletBalance * 100 : 0 }
    var marginRatio: Double { equity > 0 ? maintenanceMargin / equity * 100 : 0 }
}

struct Portfolio {
    let account: AccountSnapshot
    let positions: [Position]
    let updatedAt: Date
    let latencyMS: Int

    var totalPositionNotional: Double { positions.reduce(0) { $0 + $1.notional } }

    func updating(positions updatedPositions: [Position]) -> Portfolio {
        let totalUnrealized = updatedPositions.reduce(0.0) { $0 + $1.unrealizedPnL }
        let newEquity = account.walletBalance + totalUnrealized
        let newAvail = max(0, newEquity - account.initialMargin)
        let updatedAccount = AccountSnapshot(equity: newEquity,
                                             walletBalance: account.walletBalance,
                                             unrealizedPnL: totalUnrealized,
                                             availableBalance: newAvail,
                                             maintenanceMargin: account.maintenanceMargin,
                                             positionMargin: account.positionMargin,
                                             initialMargin: account.initialMargin,
                                             multiAssetMode: account.multiAssetMode)
        return Portfolio(account: updatedAccount,
                         positions: updatedPositions,
                         updatedAt: Date(),
                         latencyMS: latencyMS)
    }
}

enum Exchange: String, Codable, CaseIterable, Identifiable, Sendable {
    case binance = "binance"
    case okx = "okx"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .binance: return "币安"
        case .okx: return "OKX"
        }
    }
}

enum LoadStatus: Equatable {
    case idle
    case connecting
    case live
    case degraded
    case failed

    var isError: Bool { self == .degraded || self == .failed }
}

struct KeyPair: Codable, Equatable {
    var key: String
    var secret: String
    var passphrase: String? = nil
    var source: String? = nil

    var maskedKey: String {
        guard key.count > 10 else { return "••••" }
        return key.prefix(6) + "…" + key.suffix(4)
    }
}

struct StoredCredentials: Codable {
    var live: KeyPair?
    var testnet: KeyPair?
    var okxLive: KeyPair?
    var okxTestnet: KeyPair?
    var importedAt: Date?
    var sourceFile: String?

    func pair(for exchange: Exchange, testnet: Bool) -> KeyPair? {
        switch exchange {
        case .binance: return testnet ? self.testnet : live
        case .okx: return testnet ? okxTestnet : okxLive
        }
    }

    mutating func setPair(_ pair: KeyPair?, for exchange: Exchange, testnet: Bool) {
        switch exchange {
        case .binance:
            if testnet { self.testnet = pair } else { self.live = pair }
        case .okx:
            if testnet { self.okxTestnet = pair } else { self.okxLive = pair }
        }
    }
}
