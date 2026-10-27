import Foundation

/// One detected abnormal move between two polls.
enum AnomalyKind: String, Equatable {
    case price = "价格波动"
    case pnl = "浮盈波动"
    case priceAndPnl = "价格 + 浮盈"
    case liquidation = "接近强平"
}

struct AnomalyItem: Identifiable, Equatable {
    let id: UUID
    let symbol: String
    let side: PositionSide
    let priceChangePct: Double
    let pnlDelta: Double
    let interval: TimeInterval
    let liquidationDistancePct: Double?
    let kind: AnomalyKind
    let at: Date

    init(id: UUID = UUID(),
         symbol: String,
         side: PositionSide,
         priceChangePct: Double,
         pnlDelta: Double,
         interval: TimeInterval,
         liquidationDistancePct: Double?,
         kind: AnomalyKind,
         at: Date) {
        self.id = id
        self.symbol = symbol
        self.side = side
        self.priceChangePct = priceChangePct
        self.pnlDelta = pnlDelta
        self.interval = interval
        self.liquidationDistancePct = liquidationDistancePct
        self.kind = kind
        self.at = at
    }

    /// Whether the move is in the position's favor.
    var favorable: Bool {
        side == .long ? priceChangePct >= 0 : priceChangePct <= 0
    }

    var intervalText: String {
        "\(max(1, Int(interval.rounded())))s"
    }
}

struct AnomalyBatch: Identifiable, Equatable {
    let id: UUID
    let items: [AnomalyItem]
    let at: Date

    init(id: UUID = UUID(), items: [AnomalyItem], at: Date) {
        self.id = id
        self.items = items
        self.at = at
    }
}

/// Pure comparison logic, kept separate from AppModel so it can be tested
/// without network or UI.
enum AnomalyDetector {
    static let priceThresholdPct = 0.8
    static let minPnLDelta: Double = 8
    static let equityPnLRatio = 0.003
    static let cooldown: TimeInterval = 20
    static let maxPollInterval: TimeInterval = 90

    static func detect(previous: Portfolio,
                       current: Portfolio,
                       lastAlerts: [String: Date],
                       now: Date) -> (items: [AnomalyItem], lastAlerts: [String: Date]) {
        let interval = current.updatedAt.timeIntervalSince(previous.updatedAt)
        guard interval >= 0.5, interval <= maxPollInterval, !previous.positions.isEmpty else {
            return ([], lastAlerts)
        }

        var oldByID: [String: Position] = [:]
        for p in previous.positions { oldByID[p.id] = p }

        let pnlThreshold = max(minPnLDelta, current.account.equity * equityPnLRatio)
        var items: [AnomalyItem] = []
        var updated = lastAlerts

        for p in current.positions {
            guard let old = oldByID[p.id], old.markPrice > 0 else { continue }
            if let last = lastAlerts[p.id], now.timeIntervalSince(last) < cooldown { continue }

            let pricePct = (p.markPrice - old.markPrice) / old.markPrice * 100
            let pnlDelta = p.unrealizedPnL - old.unrealizedPnL
            let oldDist = old.liquidationDistancePct
            let newDist = p.liquidationDistancePct
            let crossedIntoRisk = newDist.map { $0 < 10 && (oldDist == nil || oldDist! >= 10) } ?? false
            let droppedRisk = (oldDist != nil && newDist != nil) ? (oldDist! - newDist!) >= 5 : false
            let riskHit = crossedIntoRisk || droppedRisk

            let priceHit = abs(pricePct) >= priceThresholdPct
            let pnlHit = abs(pnlDelta) >= pnlThreshold
            guard priceHit || pnlHit || riskHit else { continue }

            updated[p.id] = now
            let kind: AnomalyKind
            if riskHit {
                kind = .liquidation
            } else if priceHit && pnlHit {
                kind = .priceAndPnl
            } else if priceHit {
                kind = .price
            } else {
                kind = .pnl
            }
            items.append(AnomalyItem(symbol: p.displaySymbol,
                                     side: p.side,
                                     priceChangePct: pricePct,
                                     pnlDelta: pnlDelta,
                                     interval: interval,
                                     liquidationDistancePct: newDist,
                                     kind: kind,
                                     at: now))
        }

        items.sort { abs($0.priceChangePct) > abs($1.priceChangePct) }
        return (items, updated)
    }
}
