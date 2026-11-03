import AppKit
import Combine

final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let model: AppModel
    private let isPanelVisible: () -> Bool
    private let showPanel: () -> Void
    private let hidePanel: () -> Void
    private let openSettings: () -> Void
    private var cancellables = Set<AnyCancellable>()
    private let timeFormatter: DateFormatter

    init(model: AppModel,
         isPanelVisible: @escaping () -> Bool,
         showPanel: @escaping () -> Void,
         hidePanel: @escaping () -> Void,
         openSettings: @escaping () -> Void) {
        self.model = model
        self.isPanelVisible = isPanelVisible
        self.showPanel = showPanel
        self.hidePanel = hidePanel
        self.openSettings = openSettings
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        self.timeFormatter = formatter
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "chart.line.uptrend.xyaxis", accessibilityDescription: "币安合约")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            button.toolTip = "币安仓位悬浮窗"
        }

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        model.$portfolio
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateTitle() }
            .store(in: &cancellables)
        model.$status
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateTitle() }
            .store(in: &cancellables)
        model.$settings
            .map { $0.privacyMode }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateTitle() }
            .store(in: &cancellables)

        updateTitle()
    }

    private func updateTitle() {
        guard let button = statusItem.button else { return }
        let text: String
        let color: NSColor

        if model.settings.privacyMode {
            if model.portfolio == nil {
                switch model.status {
                case .failed:
                    text = "离线"
                    color = NSColor.systemRed
                case .connecting:
                    text = "连接中"
                    color = NSColor.secondaryLabelColor
                default:
                    text = "••••"
                    color = NSColor.labelColor
                }
            } else {
                text = "••••"
                color = NSColor.labelColor
            }
        } else if let account = model.portfolio?.account {
            if abs(account.unrealizedPnL) >= 10_000 {
                let compact = Fmt.compactMoney(account.unrealizedPnL)
                text = account.unrealizedPnL > 0 ? "+" + compact : compact
            } else {
                text = Fmt.money(account.unrealizedPnL, signed: true)
            }
            color = model.status == .degraded
                ? NSColor.systemOrange
                : (account.unrealizedPnL >= 0 ? NSColor(calibratedRed: 0.118, green: 0.478, blue: 0.216, alpha: 1)
                                              : NSColor(calibratedRed: 0.843, green: 0.0, blue: 0.082, alpha: 1))
        } else if model.status == .connecting {
            text = "连接中"
            color = NSColor.secondaryLabelColor
        } else if model.status == .failed {
            text = "离线"
            color = NSColor.systemRed
        } else {
            text = "—"
            color = NSColor.secondaryLabelColor
        }

        button.attributedTitle = NSAttributedString(string: " " + text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium),
            .foregroundColor: color,
        ])

        let exName = model.settings.exchange.displayName
        if model.settings.privacyMode {
            button.toolTip = "\(exName)合约 · 隐私模式"
        } else if let account = model.portfolio?.account {
            let positions = model.portfolio?.positions.count ?? 0
            let mode = model.settings.testnet ? "模拟盘" : "实盘"
            let streamTag = model.isRealTimeStreamConnected ? " · ⚡️实时推流" : ""
            button.toolTip = String(format: "%@合约 %@ · 权益 %.2f USDT · 浮盈 %+.2f USDT · %d 个持仓%@%@",
                                    exName, mode, account.equity, account.unrealizedPnL, positions,
                                    streamTag,
                                    model.status == .degraded ? " · 数据可能已过期" : "")
        } else {
            button.toolTip = "\(exName)仓位悬浮窗" + (model.lastError.map { " · " + $0 } ?? "")
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let streamTag = model.isRealTimeStreamConnected ? " · ⚡️实时" : ""
        let header = NSMenuItem(title: "\(model.settings.exchange.displayName)合约 · \(model.settings.testnet ? "模拟盘" : "实盘")\(streamTag)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let switchEx = NSMenuItem(title: "切换平台（当前：\(model.settings.exchange.displayName)）",
                                  action: #selector(toggleExchangeAction), keyEquivalent: "")
        switchEx.target = self
        menu.addItem(switchEx)

        if model.settings.privacyMode {
            let hidden = NSMenuItem(title: "隐私模式 · 金额已隐藏", action: nil, keyEquivalent: "")
            hidden.isEnabled = false
            menu.addItem(hidden)
        } else if let portfolio = model.portfolio {
            let account = portfolio.account
            let summary = String(format: "权益 %.2f USDT · 浮盈 %+.2f", account.equity, account.unrealizedPnL)
            let summaryItem = NSMenuItem(title: summary, action: nil, keyEquivalent: "")
            summaryItem.isEnabled = false
            menu.addItem(summaryItem)

            let detail = "\(portfolio.positions.count) 个持仓 · 更新 \(timeFormatter.string(from: portfolio.updatedAt)) · \(portfolio.latencyMS) ms"
            let detailItem = NSMenuItem(title: detail, action: nil, keyEquivalent: "")
            detailItem.isEnabled = false
            menu.addItem(detailItem)
        } else if let error = model.lastError {
            let errorItem = NSMenuItem(title: String(error.prefix(48)), action: nil, keyEquivalent: "")
            errorItem.isEnabled = false
            menu.addItem(errorItem)
        }

        if let portfolio = model.portfolio, !portfolio.positions.isEmpty {
            menu.addItem(.separator())
            let posHeader = NSMenuItem(title: "持仓明细（点击跳转交易）", action: nil, keyEquivalent: "")
            posHeader.isEnabled = false
            menu.addItem(posHeader)

            let isOKX = model.settings.exchange == .okx
            let isTestnet = model.settings.testnet
            for pos in portfolio.positions.prefix(8) {
                let sideTag = pos.side == .long ? "🟢 多" : "🔴 空"
                let pnlText = model.settings.privacyMode ? "••••" : String(format: "%+.2f", pos.unrealizedPnL)
                let roeText = model.settings.privacyMode ? "••" : String(format: "%+.1f%%", pos.roe)
                var liqText = ""
                if let dist = pos.liquidationDistancePct {
                    if dist < 10 {
                        liqText = String(format: " · ⚠️距 %.1f%%", dist)
                    } else if dist < 20 {
                        liqText = String(format: " · 距 %.0f%%", dist)
                    }
                }
                let title = "\(sideTag) \(pos.displaySymbol) \(pos.leverage)x  \(pnlText) (\(roeText))\(liqText)"
                let item = NSMenuItem(title: title, action: #selector(openPositionAction(_:)), keyEquivalent: "")
                item.target = self

                let urlString: String
                if isOKX {
                    let sym = pos.symbol.lowercased()
                    urlString = isTestnet ? "https://www.okx.com/zh-hans/trade-swap/\(sym)?demo=1" : "https://www.okx.com/zh-hans/trade-swap/\(sym)"
                } else {
                    urlString = isTestnet ? "https://testnet.binancefuture.com/en/futures/\(pos.symbol)" : "https://www.binance.com/zh-CN/futures/\(pos.symbol)"
                }
                item.representedObject = urlString
                menu.addItem(item)
            }

            if portfolio.positions.count > 8 {
                let more = NSMenuItem(title: "  ...还有 \(portfolio.positions.count - 8) 个持仓", action: nil, keyEquivalent: "")
                more.isEnabled = false
                menu.addItem(more)
            }
        }
        menu.addItem(.separator())

        let visibility = NSMenuItem(title: isPanelVisible() ? "隐藏悬浮窗" : "显示悬浮窗",
                                    action: #selector(toggleVisibility), keyEquivalent: "h")
        visibility.target = self
        menu.addItem(visibility)

        let refresh = NSMenuItem(title: model.isRefreshing ? "正在刷新…" : "立即刷新",
                                 action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        refresh.isEnabled = !model.isRefreshing
        menu.addItem(refresh)

        menu.addItem(.separator())

        let privacy = NSMenuItem(title: "隐私模式", action: #selector(togglePrivacy), keyEquivalent: "")
        privacy.target = self
        privacy.state = model.settings.privacyMode ? .on : .off
        menu.addItem(privacy)

        let compact = NSMenuItem(title: "紧凑模式", action: #selector(toggleCompact), keyEquivalent: "")
        compact.target = self
        compact.state = model.settings.compact ? .on : .off
        menu.addItem(compact)

        let top = NSMenuItem(title: "始终置顶", action: #selector(toggleTop), keyEquivalent: "")
        top.target = self
        top.state = model.settings.alwaysOnTop ? .on : .off
        menu.addItem(top)

        menu.addItem(.separator())

        let settings = NSMenuItem(title: "设置…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        let login = NSMenuItem(title: "开机自动启动", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = model.settings.launchAtLogin ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出\(model.settings.exchange.displayName)悬浮窗", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func openPositionAction(_ sender: NSMenuItem) {
        guard let urlString = sender.representedObject as? String,
              let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func toggleExchangeAction() {
        Task { @MainActor in
            self.model.switchExchange(self.model.settings.exchange == .binance ? .okx : .binance)
        }
    }

    @objc private func toggleVisibility() {
        if isPanelVisible() { hidePanel() } else { showPanel() }
    }

    @objc private func refreshNow() {
        Task { await model.refresh(force: true) }
    }

    @objc private func togglePrivacy() {
        model.togglePrivacy()
    }

    @objc private func toggleCompact() {
        model.toggleCompact()
    }

    @objc private func toggleTop() {
        model.settings.alwaysOnTop.toggle()
    }

    @objc private func toggleLogin() {
        model.settings.launchAtLogin.toggle()
    }

    @objc private func openSettingsAction() {
        openSettings()
    }

    @objc private func quitApp() {
        model.quit()
    }
}
