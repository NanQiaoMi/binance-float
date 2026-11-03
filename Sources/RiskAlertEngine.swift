import AppKit
import Foundation
import UserNotifications

@MainActor
final class RiskAlertEngine {
    static let shared = RiskAlertEngine()

    private var lastAlertTimestamps: [String: Date] = [:]
    private let alertCooldown: TimeInterval = 60.0 // 60s per alert key to avoid repeated ringing

    private init() {
        requestNotificationPermissionIfNeeded()
    }

    func requestNotificationPermissionIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func checkPositions(_ positions: [Position], settings: AppSettings) {
        guard settings.enableRiskAlerts else { return }

        for pos in positions {
            if let dist = pos.liquidationDistancePct, dist <= settings.liquidationAlertThresholdPct {
                let key = "\(pos.symbol)_liq"
                let title = "⚠️ 强平极危警报 · \(pos.displaySymbol)"
                let distStr = String(format: "%.1f%%", dist)
                let body = "当前价格距离预估强平线仅剩 \(distStr)！请立即关注仓位风控。"
                triggerAlert(key: key, title: title, body: body, playSound: settings.enableSoundAlert)
            } else if pos.adlRanking >= 4 {
                let key = "\(pos.symbol)_adl"
                let title = "⚠️ ADL 自动减仓预警 · \(pos.displaySymbol)"
                let body = "仓位已升至 ADL 队列第 \(pos.adlRanking) 档，极端穿仓时存在被动平仓风险！"
                triggerAlert(key: key, title: title, body: body, playSound: settings.enableSoundAlert)
            }
        }
    }

    func checkFunding(symbol: String, fundingRate: Double?, nextFundingTime: Date?, settings: AppSettings) {
        guard settings.enableRiskAlerts, let rate = fundingRate, let next = nextFundingTime else { return }
        let remain = next.timeIntervalSinceNow
        // Alert when remaining < 15 mins (900s) and absolute funding rate is high (>= 0.05%)
        if remain > 0 && remain <= 900 && abs(rate) >= 0.0005 {
            let key = "\(symbol)_funding"
            let mins = max(1, Int(remain / 60))
            let rateStr = String(format: "%+.3f%%", rate * 100)
            let title = "⏳ 资金费率交割预警 · \(symbol)"
            let body = "距离费率结算剩余约 \(mins) 分钟，费率高达 \(rateStr)，请注意交割支出。"
            triggerAlert(key: key, title: title, body: body, playSound: false)
        }
    }

    private func triggerAlert(key: String, title: String, body: String, playSound: Bool) {
        let now = Date()
        if let last = lastAlertTimestamps[key], now.timeIntervalSince(last) < alertCooldown {
            return
        }
        lastAlertTimestamps[key] = now

        if playSound {
            if let sound = NSSound(named: "Funk") {
                sound.play()
            } else if let sound = NSSound(named: "Basso") {
                sound.play()
            } else {
                NSSound.beep()
            }
        }

        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = playSound ? .default : nil
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        center.add(request, withCompletionHandler: nil)
    }
}
