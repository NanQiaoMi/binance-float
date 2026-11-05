import SwiftUI
import AppKit

struct WidgetActions {
    var hide: () -> Void
    var openSettings: () -> Void
}

enum WidgetMetrics {
    static let expandedWidth: CGFloat = 424
    static let compactWidth: CGFloat = 288
    static let rowHeight: CGFloat = 48
    static let maxRows = 8
    static let emptyHeight: CGFloat = 64
    static let compactHeight: CGFloat = 64
    static let chartHeight: CGFloat = 196
    static let bannerHeight: CGFloat = 44
    static var detailHeight: CGFloat { 566 }
    static func detailHeight(showTrading: Bool, isChartExpanded: Bool = false, isVolumeTrayExpanded: Bool = false, is10Depth: Bool = false, hasPosition: Bool = true) -> CGFloat {
        var base: CGFloat = hasPosition ? 566 : 460
        if isChartExpanded { base += 55 }
        if isVolumeTrayExpanded { base += 28 }
        if is10Depth { base += 70 }
        if hasPosition && showTrading { base += 195 }
        return base
    }

    static func contentHeight(count: Int, hasError: Bool, compact: Bool) -> CGFloat {
        if compact { return compactHeight }
        let list = count == 0 ? emptyHeight : CGFloat(min(count, maxRows)) * rowHeight
        var height: CGFloat = 14 + 24 + 58 + 24 + 208 + 34 + list + 28 + 16
        if hasError { height += (8 + bannerHeight) }
        return height
    }
}

struct WidgetView: View {
    @ObservedObject var model: AppModel
    let actions: WidgetActions
    @AppStorage("AlwaysAnimateTransitions") private var alwaysAnimateTransitions = true

    var body: some View {
        let accent: Color = {
            if model.settings.privacyMode { return Theme.blue }
            guard let pnl = model.portfolio?.account.unrealizedPnL else { return Theme.blue }
            return pnl >= 0 ? Theme.green : Theme.red
        }()
        Group {
            if let symbol = model.selectedSymbol {
                SymbolDetailView(symbol: symbol, model: model, onBack: {
                    withAnimation(.easeInOut(duration: 0.20)) {
                        model.selectedSymbol = nil
                    }
                })
                .id(symbol)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .move(edge: .trailing).combined(with: .opacity)))
            } else if model.settings.compact {
                CompactWidgetView(model: model, actions: actions)
                    .transition(.opacity)
            } else {
                ExpandedWidgetView(model: model, actions: actions)
                    .transition(.opacity)
            }
        }
        .opacity(model.isTransitioning ? 0 : 1)
        .animation(.easeInOut(duration: 0.18), value: model.isTransitioning)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(alwaysAnimateTransitions ? Motion.panel : .linear(duration: 0.01), value: model.settings.compact)
        .background(WidgetBackground(tint: model.settings.opacity, accent: accent))
        .clipShape(RoundedRectangle(cornerRadius: Radius.shell, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.shell, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.95), Color.black.opacity(0.09), Color.black.opacity(0.035)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.9
                )
        )
        .overlay(alignment: .top) {
            WindowDragStrip(onDoubleClick: {
                model.toggleCompact()
            })
            .frame(height: 10)
        }
        .preferredColorScheme(.light)
        .contextMenu {
            Group {
                Button("立即刷新") { Task { await model.refresh(force: true) } }
                Button(model.settings.privacyMode ? "显示金额" : "隐藏金额") { model.togglePrivacy() }
                Button(model.settings.compact ? "展开悬浮窗" : "收起为小窗") { model.toggleCompact() }
                Divider()
                Button(model.settings.exchange == .binance ? "切换至 OKX 合约" : "切换至 币安合约") {
                    model.switchExchange(model.settings.exchange == .binance ? .okx : .binance)
                }
                Button(model.settings.testnet ? "切换至 实盘" : "切换至 模拟盘") {
                    model.settings.testnet.toggle()
                }
            }
            Group {
                Divider()
                Button("设置…") { actions.openSettings() }
                Button("隐藏悬浮窗") { actions.hide() }
                Divider()
                Button("退出") { model.quit() }
            }
        }
    }
}

// MARK: - Expanded

enum ListTab: String, CaseIterable, Identifiable {
    case positions
    case watchlist

    var id: String { rawValue }
}

struct ExpandedWidgetView: View {
    @ObservedObject var model: AppModel
    let actions: WidgetActions
    @State private var hoveredPositionID: String?
    @State private var selectedListTab: ListTab = .positions
    @State private var showAddWatchlistInput: Bool = false
    @State private var newWatchlistSymbolText: String = ""
    @State private var hoveredWatchlistSymbol: String? = nil
    @AppStorage("PositionSortV1") private var positionSortRaw = PositionSort.exchange.rawValue

    private var positionSort: PositionSort {
        PositionSort(rawValue: positionSortRaw) ?? .exchange
    }

    private var positions: [Position] {
        let list = model.portfolio?.positions ?? []
        switch positionSort {
        case .exchange:
            return list
        case .pnl:
            return list.sorted { abs($0.unrealizedPnL) > abs($1.unrealizedPnL) }
        case .roe:
            return list.sorted { abs($0.roe) > abs($1.roe) }
        case .liquidation:
            return list.sorted {
                ($0.liquidationDistancePct ?? Double.greatestFiniteMagnitude) <
                ($1.liquidationDistancePct ?? Double.greatestFiniteMagnitude)
            }
        case .symbol:
            return list.sorted {
                $0.displaySymbol.localizedStandardCompare($1.displaySymbol) == .orderedAscending
            }
        }
    }

    private var statusColor: Color {
        switch model.status {
        case .live: return Theme.green
        case .connecting: return Theme.amber
        case .failed, .degraded: return Theme.red
        case .idle: return Theme.dim
        }
    }

    private var bannerText: String? {
        guard hasCredentials else { return nil }
        guard model.status == .failed || model.status == .degraded else { return nil }
        let text = model.lastError ?? "连接异常"
        return model.autoRetryScheduled ? "\(text) · 稍后自动重试" : text
    }

    private var hasCredentials: Bool {
        model.hasConfiguredCredentials
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let bannerText {
                let isPermOrKeyError = bannerText.contains("权限") || bannerText.contains("白名单") || bannerText.contains("密钥") || bannerText.contains("口令")
                ErrorBanner(text: bannerText,
                            retry: { Task { await model.refresh(force: true) } },
                            openSettings: { actions.openSettings() },
                            openGuide: isPermOrKeyError ? {
                                model.showCredentialGuide = true
                                actions.openSettings()
                            } : nil)
                    .padding(.top, 8)
            }
            hero.padding(.top, 10)
            statsRow.padding(.top, 8)
            EquityChartCard(model: model)
                .padding(.top, 12)
            positionsSection.padding(.top, 14)
            footer.padding(.top, 8)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .background(alignment: .topTrailing) {
            RadialGradient(colors: [heroGlow, .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 220)
                .frame(width: 340, height: 260)
                .offset(x: 56, y: -96)
                .allowsHitTesting(false)
                .animation(.easeInOut(duration: 0.7), value: heroGlow)
        }
        .overlay(alignment: .bottom) {
            if let batch = model.activeAnomaly {
                AnomalyToast(batch: batch,
                             privacy: model.settings.privacyMode,
                             onClose: { model.dismissAnomaly() })
                    .id(batch.id)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.activeAnomaly?.id)
    }

    private func anomaly(for position: Position) -> AnomalyItem? {
        model.activeAnomaly?.items.first {
            $0.symbol == position.displaySymbol && $0.side == position.side
        }
    }

    private var heroGlow: Color {
        guard model.portfolio?.account != nil else { return Color.clear }
        return pnlColor.opacity(model.settings.privacyMode ? 0.03 : 0.08)
    }

    private var header: some View {
        HStack(spacing: 4) {
            StatusIndicator(status: model.status)
            Menu {
                Button("币安合约") { model.switchExchange(.binance) }
                Button("OKX 合约") { model.switchExchange(.okx) }
            } label: {
                HStack(spacing: 2) {
                    Text(model.settings.exchange.displayName + "合约")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Theme.text)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 6.5, weight: .bold))
                        .foregroundColor(Theme.dim)
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("点击切换交易所（币安 / OKX）")

            Text(model.settings.testnet ? "模拟" : "实盘")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundColor(model.settings.testnet ? Theme.amber : Theme.green)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(
                    Capsule().fill((model.settings.testnet ? Theme.amber : Theme.green).opacity(0.13))
                )
            Spacer(minLength: 4)
            IconButton(symbol: model.settings.privacyMode ? "eye.slash" : "eye",
                       help: model.settings.privacyMode ? "显示金额" : "隐藏金额",
                       active: model.settings.privacyMode) {
                model.togglePrivacy()
            }
            IconButton(symbol: "arrow.clockwise",
                       help: model.isRefreshing ? "正在刷新…" : "立即刷新",
                       active: model.isRefreshing,
                       spinning: model.isRefreshing) {
                Task { await model.refresh(force: true) }
            }
            IconButton(symbol: model.settings.alwaysOnTop ? "pin.fill" : "pin",
                       help: model.settings.alwaysOnTop ? "取消置顶" : "始终置顶",
                       active: model.settings.alwaysOnTop) {
                model.settings.alwaysOnTop.toggle()
            }
            IconButton(symbol: "gearshape", help: "设置") {
                actions.openSettings()
            }
            IconButton(symbol: "chevron.down", help: "收起为小窗（或双击顶部）") {
                model.toggleCompact()
            }
            IconButton(symbol: "xmark", help: "隐藏悬浮窗（仍在菜单栏运行）") {
                actions.hide()
            }
        }
        .frame(height: 24)
        .contentShape(Rectangle())
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                model.toggleCompact()
            }
        )
    }

    private var hero: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("合约权益")
                    .font(.system(size: 10.5))
                    .foregroundColor(Theme.sub)
                    .help(equityHelp)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if model.settings.privacyMode {
                        Text("••••")
                            .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundColor(Theme.text)
                    } else if let account = model.portfolio?.account {
                        AnimatedMoneyText(value: account.equity, enableTickFlash: true, hero: true)
                            .font(.system(size: 27, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundColor(Theme.text)
                            .minimumScaleFactor(0.72)
                        Text("USDT")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundColor(Theme.dim)
                    } else {
                        Text("——")
                            .font(.system(size: 27, weight: .semibold, design: .rounded))
                            .foregroundColor(Theme.dim)
                        Text("USDT")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundColor(Theme.dim.opacity(0.45))
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(heroEquityLabel)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text("浮动盈亏")
                    .font(.system(size: 10.5))
                    .foregroundColor(Theme.sub)
                    .help(pnlHelp)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if model.settings.privacyMode {
                        Text("••••")
                            .font(.system(size: 18, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundColor(pnlColor)
                    } else if let account = model.portfolio?.account {
                        AnimatedMoneyText(value: account.unrealizedPnL, signed: true, enableTickFlash: true)
                            .font(.system(size: 18, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundColor(pnlColor)
                            .minimumScaleFactor(0.78)
                        AnimatedPercentText(value: account.pnlPct, enableTickFlash: true)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundColor(pnlColor)
                            .minimumScaleFactor(0.8)
                            .frame(width: 54, alignment: .center)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(pnlColor.opacity(0.10)))
                            .help("浮动盈亏 ÷ 钱包余额，账户级收益率；不是单个仓位的 ROE。")
                    } else {
                        Text("——")
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
                            .foregroundColor(Theme.dim)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(heroPnLLabel)
        }
        .frame(height: 48)
        .animation(.easeInOut(duration: 0.3), value: pnlColor)
    }

    private var equityHelp: String {
        guard !model.settings.privacyMode,
              let account = model.portfolio?.account else {
            return "USDⓈ-M 合约权益 = 钱包余额 + 未实现盈亏；不含现货、资金账户、理财。"
        }
        return "USDⓈ-M 合约权益 \(Fmt.money(account.equity)) = 钱包余额 \(Fmt.money(account.walletBalance)) + 未实现盈亏 \(Fmt.money(account.unrealizedPnL))；不含现货、资金账户、理财。"
    }

    private var pnlHelp: String {
        guard !model.settings.privacyMode,
              let account = model.portfolio?.account else {
            return "仅当前持仓未实现盈亏；不含资金费、手续费和已实现盈亏。"
        }
        return "仅当前持仓未实现盈亏 \(Fmt.money(account.unrealizedPnL, signed: true))；不含资金费、手续费和已实现盈亏。逐仓合计可能因精度差 0.0x。"
    }

    private var heroEquityLabel: String {
        if model.settings.privacyMode { return "合约权益已隐藏" }
        guard let account = model.portfolio?.account else { return "合约权益正在加载" }
        return "合约权益 \(Fmt.money(account.equity)) USDT"
    }

    private var heroPnLLabel: String {
        if model.settings.privacyMode { return "浮动盈亏已隐藏" }
        guard let account = model.portfolio?.account else { return "浮动盈亏正在加载" }
        return "浮动盈亏 \(Fmt.money(account.unrealizedPnL, signed: true))，\(Fmt.pct(account.pnlPct))"
    }

    private var statsRow: some View {
        HStack(spacing: 0) {
            let account = model.portfolio?.account
            StatItem(label: "可用", value: account?.availableBalance, style: .money,
                     privacy: model.settings.privacyMode)
                .frame(width: 95, alignment: .leading)
            StatDivider()
            StatItem(label: "占用", value: account?.initialMargin, style: .money,
                     privacy: model.settings.privacyMode)
                .frame(width: 95, alignment: .leading)
            StatDivider()
            StatItem(label: "风险率", value: account.map { $0.marginRatio }, style: .percent,
                     color: riskColor, privacy: model.settings.privacyMode)
                .frame(width: 95, alignment: .leading)
            Spacer(minLength: 4)
            Text(updateAgeText)
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundColor(ageColor)
                .frame(width: 54, alignment: .trailing)
        }
        .frame(height: 16)
        .help("可用 + 占用 ≈ 权益；占用包含持仓与挂单保证金。风险率 = 维持保证金 ÷ 权益。")
        .animation(.easeInOut(duration: 0.3), value: riskColor)
    }

    private var positionsSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                // Tab switcher
                HStack(spacing: 2) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            selectedListTab = .positions
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text("持仓")
                                .font(.system(size: 10, weight: selectedListTab == .positions ? .bold : .medium))
                            Text("\(positions.count)")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 3.5)
                                .padding(.vertical, 0.5)
                                .background(Capsule().fill(selectedListTab == .positions ? Theme.selectedFill : Theme.controlFill))
                        }
                        .foregroundColor(selectedListTab == .positions ? Theme.text : Theme.sub)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(selectedListTab == .positions ? Theme.controlFill : Color.clear))
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            selectedListTab = .watchlist
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text("自选")
                                .font(.system(size: 10, weight: selectedListTab == .watchlist ? .bold : .medium))
                            Text("\(model.settings.watchlistSymbols.count)")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 3.5)
                                .padding(.vertical, 0.5)
                                .background(Capsule().fill(selectedListTab == .watchlist ? Theme.selectedFill : Theme.controlFill))
                        }
                        .foregroundColor(selectedListTab == .watchlist ? Theme.text : Theme.sub)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(selectedListTab == .watchlist ? Theme.controlFill : Color.clear))
                    }
                    .buttonStyle(.plain)
                }
                .padding(2)
                .background(Capsule().fill(Theme.controlFill.opacity(0.6)))

                Spacer()

                if selectedListTab == .positions {
                    Menu {
                        ForEach(PositionSort.allCases) { sort in
                            Button {
                                positionSortRaw = sort.rawValue
                            } label: {
                                if sort == positionSort {
                                    Label(sort.label, systemImage: "checkmark")
                                } else {
                                    Text(sort.label)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(positionSort.label)
                                .font(.system(size: 9.5))
                                .foregroundColor(Theme.sub)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 6, weight: .bold))
                                .foregroundColor(Theme.dim)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("选择持仓排序方式")

                    if let portfolio = model.portfolio, !positions.isEmpty {
                        Text(model.settings.privacyMode ? "名义 ••••" : "名义 \(Fmt.compactMoney(portfolio.totalPositionNotional))")
                            .font(.system(size: 9.5).monospacedDigit())
                            .foregroundColor(Theme.dim)
                    }
                } else {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            showAddWatchlistInput.toggle()
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: showAddWatchlistInput ? "xmark" : "plus")
                                .font(.system(size: 8.5, weight: .bold))
                            Text(showAddWatchlistInput ? "取消" : "添加")
                                .font(.system(size: 9.5, weight: .medium))
                        }
                        .foregroundColor(Theme.blue)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.blue.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .help("添加或搜索交易对进入自选关注")
                }
            }
            .frame(height: 20)
            .padding(.bottom, 4)

            if selectedListTab == .positions {
                listBody
            } else {
                watchlistBody
            }
        }
    }

    private var watchlistBody: some View {
        VStack(spacing: 0) {
            if showAddWatchlistInput {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10))
                        .foregroundColor(Theme.dim)
                    TextField("输入交易对 (如 DOGEUSDT / SOLUSDT)", text: $newWatchlistSymbolText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .onSubmit {
                            addWatchlistSymbol()
                        }
                    Button("添加") {
                        addWatchlistSymbol()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Theme.blue)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Theme.blue.opacity(0.18)))
                    .disabled(newWatchlistSymbolText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.controlFill))
                .padding(.bottom, 6)
            }

            if model.settings.watchlistSymbols.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "star")
                        .font(.system(size: 18))
                        .foregroundColor(Theme.dim)
                    Text("暂无自选币种")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Theme.sub)
                    Text("点击右上角「+ 添加」即可快速加入心仪盯盘交易对")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.dim)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 100)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(Array(model.settings.watchlistSymbols.enumerated()), id: \.element) { idx, sym in
                            watchlistRow(for: sym)
                            if idx < model.settings.watchlistSymbols.count - 1 {
                                Rectangle().fill(Theme.separator).frame(height: 0.5)
                            }
                        }
                    }
                }
            }
        }
    }

    private func addWatchlistSymbol() {
        let clean = newWatchlistSymbolText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !clean.isEmpty else { return }
        model.addToWatchlist(clean)
        newWatchlistSymbolText = ""
        showAddWatchlistInput = false
    }

    private func watchlistRow(for sym: String) -> some View {
        let isHovered = hoveredWatchlistSymbol == sym
        let pos = model.portfolio?.positions.first { $0.symbol == sym }

        return HStack(spacing: 8) {
            Image(systemName: "star.fill")
                .font(.system(size: 10))
                .foregroundColor(Theme.amber)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(sym)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.text)
                    if pos != nil {
                        Text("持仓中")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundColor(Theme.green)
                            .padding(.horizontal, 3.5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Theme.green.opacity(0.14)))
                    }
                }
                Text("永续合约")
                    .font(.system(size: 8.5))
                    .foregroundColor(Theme.dim)
            }

            Spacer()

            if let p = pos {
                VStack(alignment: .trailing, spacing: 2) {
                    AnimatedPriceText(value: p.markPrice)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundColor(Theme.text)
                    Text(p.roe >= 0 ? "ROE +\(String(format: "%.1f%%", p.roe))" : "ROE \(String(format: "%.1f%%", p.roe))")
                        .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                        .foregroundColor(p.pnlColor)
                }
            } else {
                Text("进入看板 ➔")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(isHovered ? Theme.blue : Theme.dim)
            }

            if isHovered {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        model.removeFromWatchlist(sym)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(Theme.sub)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Theme.controlFill))
                }
                .buttonStyle(.plain)
                .help("移出自选")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: WidgetMetrics.rowHeight)
        .background(isHovered ? Theme.hover : Color.clear)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hoveredWatchlistSymbol = sym }
            else if hoveredWatchlistSymbol == sym { hoveredWatchlistSymbol = nil }
        }
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.20)) {
                model.selectedSymbol = sym
            }
        }
    }

    private var listBody: some View {
        Group {
            if positions.isEmpty {
                emptyState
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(Array(positions.enumerated()), id: \.element.id) { index, position in
                                let _ = index
                                PositionRow(position: position,
                                            series: model.positionSeries[position.symbol] ?? [],
                                            seriesLoading: model.positionSeriesLoading.contains(position.symbol),
                                            anomaly: anomaly(for: position),
                                            rangeLabel: model.positionSeriesRangeLabel,
                                            privacy: model.settings.privacyMode,
                                            isTestnet: model.settings.testnet,
                                            hovered: hoveredPositionID == position.id,
                                            onHover: { inside in
                                                if inside {
                                                    hoveredPositionID = position.id
                                                } else if hoveredPositionID == position.id {
                                                    hoveredPositionID = nil
                                                }
                                            },
                                            onSelect: {
                                                withAnimation(.easeInOut(duration: 0.20)) {
                                                    model.selectedSymbol = position.symbol
                                                }
                                            })
                                    .equatable()
                                if index < positions.count - 1 {
                                    Rectangle()
                                        .fill(Theme.separator)
                                        .frame(height: 0.5)
                                        .padding(.horizontal, 12)
                                }
                            }
                        }
                        .id("positions-top")
                    }
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                            proxy.scrollTo("positions-top", anchor: .top)
                        }
                    }
                    .onChange(of: positions.count) { _ in
                        DispatchQueue.main.async {
                            proxy.scrollTo("positions-top", anchor: .top)
                        }
                    }
                    .onChange(of: positionSortRaw) { _ in
                        DispatchQueue.main.async {
                            proxy.scrollTo("positions-top", anchor: .top)
                        }
                    }
                }
                .frame(height: CGFloat(min(positions.count, WidgetMetrics.maxRows)) * WidgetMetrics.rowHeight)
            }
        }
        .frame(height: positions.isEmpty ? WidgetMetrics.emptyHeight : CGFloat(min(positions.count, WidgetMetrics.maxRows)) * WidgetMetrics.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .shadow(color: Color.black.opacity(0.10), radius: 14, y: 4)
    }

    private var emptyState: some View {
        HStack(spacing: 10) {
            if model.status == .connecting && model.portfolio == nil {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.8)
                Text("正在连接币安…")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.sub)
            } else if !hasCredentials {
                Image(systemName: "key.fill")
                    .font(.system(size: 15))
                    .foregroundColor(Theme.dim)
                VStack(alignment: .leading, spacing: 2) {
                    Text("未配置 API 密钥")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Theme.sub)
                    Text("支持币安与 OKX · 仅需只读权限")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.dim)
                }
            } else if model.status == .failed || model.status == .degraded {
                Image(systemName: "tray")
                    .font(.system(size: 15))
                    .foregroundColor(Theme.dim)
                VStack(alignment: .leading, spacing: 2) {
                    Text("暂时无法获取持仓")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Theme.sub)
                    Text("请检查网络与密钥权限，连接成功后将自动同步")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.dim)
                }
            } else {
                Image(systemName: "tray")
                    .font(.system(size: 15))
                    .foregroundColor(Theme.dim)
                VStack(alignment: .leading, spacing: 2) {
                    Text("当前没有持仓")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Theme.sub)
                    Text("开仓后会自动显示在这里")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.dim)
                }
            }
            Spacer(minLength: 6)
            if !hasCredentials {
                HStack(spacing: 5) {
                    Button("查看指引") {
                        model.showCredentialGuide = true
                        actions.openSettings()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(Theme.sub)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule()
                            .fill(Theme.controlFill)
                            .overlay(Capsule().strokeBorder(Theme.controlStroke, lineWidth: 0.6))
                    )

                    Button("配置密钥") {
                        actions.openSettings()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(Theme.text)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule()
                            .fill(Theme.selectedFill)
                            .overlay(Capsule().strokeBorder(Theme.controlStroke, lineWidth: 0.6))
                    )
                }
            } else if model.status == .failed || model.status == .degraded {
                Button("重试") {
                    Task { await model.refresh(force: true) }
                }
                .buttonStyle(.plain)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(Theme.text)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(
                    Capsule()
                        .fill(Theme.selectedFill)
                        .overlay(Capsule().strokeBorder(Theme.controlStroke, lineWidth: 0.6))
                )
            }
        }
        .padding(.horizontal, 14)
        .frame(height: WidgetMetrics.emptyHeight)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill")
                .font(.system(size: 8))
                .foregroundColor(Theme.dim.opacity(0.85))
            Text("只读模式")
                .font(.system(size: 9.5))
                .foregroundColor(Theme.dim)
            Circle()
                .fill(Theme.dim.opacity(0.4))
                .frame(width: 2.5, height: 2.5)
            if model.isRealTimeStreamConnected {
                HStack(spacing: 3) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8))
                        .foregroundColor(Theme.green)
                    Text("实时推流")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(Theme.green)
                }
            } else {
                Text("每 \(Int(model.settings.refreshInterval)) 秒刷新")
                    .font(.system(size: 9.5))
                    .foregroundColor(Theme.dim)
            }
            Spacer()
            if let portfolio = model.portfolio {
                Text("\(portfolio.latencyMS) ms")
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundColor(latencyColor)
            }
        }
        .frame(height: 20)
    }

    private var latencyColor: Color {
        guard let latency = model.portfolio?.latencyMS else { return Theme.dim }
        if latency >= 1000 { return Theme.red }
        if latency >= 500 { return Theme.amber }
        return Theme.dim
    }

    private var pnlColor: Color {
        guard let account = model.portfolio?.account else { return Theme.dim }
        return account.unrealizedPnL >= 0 ? Theme.green : Theme.red
    }

    private var riskColor: Color {
        guard let account = model.portfolio?.account else { return Theme.text }
        if account.marginRatio >= 60 { return Theme.red }
        if account.marginRatio >= 30 { return Theme.amber }
        return Theme.text
    }

    private var updateAgeText: String {
        guard let date = model.lastUpdated else {
            return model.status == .connecting ? "连接中…" : ""
        }
        return Fmt.age(Date().timeIntervalSince(date))
    }

    private var ageColor: Color {
        guard let date = model.lastUpdated else { return Theme.dim }
        if model.status == .failed { return Theme.red }
        let age = Date().timeIntervalSince(date)
        let interval = max(3, model.settings.refreshInterval)
        if age > interval * 5 { return Theme.red }
        if age > interval * 2.5 { return Theme.amber }
        return Theme.dim
    }

}

// MARK: - Compact

struct CompactWidgetView: View {
    @ObservedObject var model: AppModel
    let actions: WidgetActions

    private var account: AccountSnapshot? { model.portfolio?.account }
    private var latencyColor: Color {
        guard let latency = model.portfolio?.latencyMS else { return Theme.dim }
        if latency >= 1000 { return Theme.red }
        if latency >= 500 { return Theme.amber }
        return Theme.dim
    }

    private var pnlColor: Color {
        guard let account else { return Theme.dim }
        return account.unrealizedPnL >= 0 ? Theme.green : Theme.red
    }

    var body: some View {
        HStack(spacing: 8) {
            StatusIndicator(status: model.status)

            if model.activeAnomaly != nil {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundColor(Theme.amber)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("浮盈")
                        .font(.system(size: 9))
                        .foregroundColor(Theme.sub)
                    if model.settings.privacyMode {
                        Text("••••")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundColor(pnlColor)
                    } else if let account {
                        AnimatedMoneyText(value: account.unrealizedPnL, signed: true, enableTickFlash: true)
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundColor(pnlColor)
                        AnimatedPercentText(value: account.pnlPct, enableTickFlash: true)
                            .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundColor(pnlColor)
                    } else {
                        Text("——")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundColor(Theme.dim)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 8.5).monospacedDigit())
                    .foregroundColor(Theme.dim)
                    .lineLimit(1)
            }
            Spacer(minLength: 2)
            if !model.settings.privacyMode, model.history.count > 1 {
                MiniSparkline(history: model.history, privacy: model.settings.privacyMode)
                    .transition(.opacity)
            }
            IconButton(symbol: "chevron.up", help: "展开悬浮窗") {
                model.toggleCompact()
            }
        }
        .padding(.horizontal, 14)
        .frame(width: WidgetMetrics.compactWidth, height: WidgetMetrics.compactHeight)
        .contentShape(Rectangle())
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                model.toggleCompact()
            }
        )
        .onTapGesture {
            switch model.status {
            case .failed, .degraded:
                if keyError {
                    actions.openSettings()
                } else {
                    Task { await model.refresh(force: true) }
                }
            case .live:
                if model.activeAnomaly != nil { model.toggleCompact() }
            default:
                break
            }
        }
        .animation(.easeInOut(duration: 0.25), value: pnlColor)
        .animation(.easeInOut(duration: 0.25), value: model.settings.privacyMode)
        .contextMenu {
            Button("立即刷新") { Task { await model.refresh(force: true) } }
            Button("展开悬浮窗") { model.toggleCompact() }
            Button("设置…") { actions.openSettings() }
            Button("隐藏悬浮窗") { actions.hide() }
            Divider()
            Button("退出") { model.quit() }
        }
    }

    private var statusColor: Color {
        switch model.status {
        case .live: return Theme.green
        case .connecting: return Theme.amber
        case .failed, .degraded: return Theme.red
        case .idle: return Theme.dim
        }
    }

    private var keyError: Bool {
        (model.lastError ?? "").contains("密钥")
    }

    private var subtitle: String {
        if model.status == .failed, model.portfolio == nil {
            return keyError ? "未导入密钥 · 点开设置" : "连接失败 · 点按重试"
        }
        if model.status == .degraded { return "数据可能已过期 · 点按重试" }
        if let first = model.activeAnomaly?.items.first, model.status == .live {
            return "异动 \(first.symbol) \(String(format: "%+.2f%%", first.priceChangePct)) · 点开查看"
        }
        guard let account else { return "正在连接币安…" }
        let count = model.portfolio?.positions.count ?? 0
        let equity = model.settings.privacyMode ? "••••" : Fmt.money(account.equity)
        return "权益 \(equity) · \(count) 个持仓"
    }
}

// MARK: - Components

struct PositionRow: View, Equatable {
    let position: Position
    let series: [Double]
    let seriesLoading: Bool
    var anomaly: AnomalyItem? = nil
    let rangeLabel: String
    let privacy: Bool
    let isTestnet: Bool
    let hovered: Bool
    let onHover: (Bool) -> Void
    var onSelect: (() -> Void)? = nil

    static func == (lhs: PositionRow, rhs: PositionRow) -> Bool {
        lhs.position == rhs.position
            && lhs.series == rhs.series
            && lhs.seriesLoading == rhs.seriesLoading
            && lhs.anomaly == rhs.anomaly
            && lhs.rangeLabel == rhs.rangeLabel
            && lhs.privacy == rhs.privacy
            && lhs.isTestnet == rhs.isTestnet
            && lhs.hovered == rhs.hovered
    }

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Text(shortSymbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.tail)
                    .frame(maxWidth: 52, alignment: .leading)
                    .layoutPriority(1)
                Text(position.side.label)
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(position.side.color)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: Radius.tag).fill(position.side.color.opacity(0.12)))
                    .fixedSize(horizontal: true, vertical: false)
                if position.isolated {
                    Text("逐仓")
                        .font(.system(size: 8))
                        .foregroundColor(Theme.dim)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                Text("\(position.leverage)x")
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundColor(Theme.dim)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 4)
                if privacy {
                    Color.clear
                        .frame(width: 54, height: 16)
                    Text("••")
                        .font(.system(size: 8, weight: .medium).monospacedDigit())
                        .foregroundColor(Theme.dim)
                        .frame(width: 50, alignment: .trailing)
                } else if series.count > 1 {
                    Group {
                    PositionSparkline(prices: series, position: position, rangeLabel: rangeLabel)
                        .equatable()
                        .id(rangeLabel)
                        .transition(.opacity)
                        .frame(width: 54, height: 16)
                    Text(changeText)
                        .font(.system(size: 8, weight: .medium).monospacedDigit())
                        .foregroundColor((change ?? 0) >= 0 ? Theme.green : Theme.red)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.opacity)
                        .frame(width: 50, alignment: .trailing)
                    }
                    .animation(.easeInOut(duration: 0.30), value: rangeLabel)
                } else {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Theme.separator)
                        .frame(width: 54, height: 1.5)
                    Text(seriesLoading ? "···" : "--")
                        .font(.system(size: 8, weight: .medium).monospacedDigit())
                        .foregroundColor(Theme.dim)
                        .lineLimit(1)
                        .frame(width: 50, alignment: .trailing)
                }
                if privacy {
                    Text("••••")
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        .foregroundColor(position.pnlColor)
                        .frame(width: 70, alignment: .trailing)
                } else {
                    AnimatedMoneyText(value: position.unrealizedPnL, signed: true, enableTickFlash: true)
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        .foregroundColor(position.pnlColor)
                        .minimumScaleFactor(0.8)
                        .frame(width: 70, alignment: .trailing)
                }
                if privacy {
                    Text("••")
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .foregroundColor(position.pnlColor.opacity(0.9))
                        .frame(width: 46, alignment: .trailing)
                } else {
                    AnimatedROEText(value: position.roe, enableTickFlash: true)
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .foregroundColor(position.pnlColor.opacity(0.9))
                        .minimumScaleFactor(0.75)
                        .frame(width: 46, alignment: .trailing)
                }
            }
            HStack(spacing: 4) {
                if privacy {
                    Text("•••• @ •••• → ••••")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(Theme.sub)
                        .lineLimit(1)
                } else {
                    HStack(spacing: 3) {
                        Text("\(Fmt.qty(position.quantity)) @ \(Fmt.price(position.entryPrice)) →")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundColor(Theme.sub)
                        AnimatedPriceText(value: position.markPrice, enableTickFlash: true)
                            .font(.system(size: 9.5, design: .monospaced).monospacedDigit())
                            .foregroundColor(Theme.text)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 6)
                if position.liquidationPrice > 0, position.liquidationPrice < 1e12 {
                    if privacy {
                        Text("强平 ••••")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(Theme.dim)
                            .minimumScaleFactor(0.8)
                            .lineLimit(1)
                    } else if let distance = position.liquidationDistancePct, distance < 10 {
                        HStack(spacing: 3) {
                            Text("⚠️ 距 \(String(format: "%.1f%%", distance))")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundColor(Theme.red)
                                .padding(.horizontal, 3.5)
                                .padding(.vertical, 0.5)
                                .background(Capsule().fill(Theme.red.opacity(0.18)))
                            Text("强平")
                                .font(.system(size: 8.5, design: .monospaced))
                                .foregroundColor(Theme.red.opacity(0.85))
                            AnimatedPriceText(value: position.liquidationPrice)
                                .font(.system(size: 8.5, design: .monospaced).monospacedDigit())
                                .foregroundColor(Theme.red)
                        }
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                    } else if let distance = position.liquidationDistancePct, distance < 20 {
                        HStack(spacing: 2) {
                            Text("距 \(String(format: "%.0f%%", distance))")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(Theme.amber)
                            Text("· 强平")
                                .font(.system(size: 8.5, design: .monospaced))
                                .foregroundColor(Theme.amber.opacity(0.85))
                            AnimatedPriceText(value: position.liquidationPrice)
                                .font(.system(size: 8.5, design: .monospaced).monospacedDigit())
                                .foregroundColor(Theme.amber)
                        }
                        .minimumScaleFactor(0.8)
                        .lineLimit(1)
                    } else {
                        HStack(spacing: 2) {
                            Text("强平")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundColor(liqColor.opacity(0.85))
                            AnimatedPriceText(value: position.liquidationPrice)
                                .font(.system(size: 9, design: .monospaced).monospacedDigit())
                                .foregroundColor(liqColor)
                        }
                        .minimumScaleFactor(0.8)
                        .lineLimit(1)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: WidgetMetrics.rowHeight)
        .background(anomaly != nil ? Theme.amber.opacity(0.10) : (hovered ? Theme.hover : Color.clear))
        .overlay(alignment: .leading) {
            if position.isCriticalRisk {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Theme.red)
                    .frame(width: 3, height: 26)
                    .padding(.leading, 2)
            } else if anomaly != nil {
                RoundedRectangle(cornerRadius: 1)
                    .fill(Theme.amber)
                    .frame(width: 2, height: 26)
                    .padding(.leading, 2)
            }
        }
        .animation(.easeOut(duration: 0.12), value: hovered)
        .animation(.easeInOut(duration: 0.18), value: anomaly?.id)
        .contentShape(Rectangle())
        .onHover { onHover($0) }
        .onTapGesture {
            if let onSelect {
                onSelect()
            } else {
                openTradeURL()
            }
        }
        .help(helpText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowAccessibilityLabel)
        .accessibilityHint(isTestnet ? "查看模拟盘合约详情" : "查看合约专属详情")
        .accessibilityAddTraits(.isButton)
    }

    private func openTradeURL() {
        let urlString: String
        if position.symbol.contains("-") {
            let sym = position.symbol.lowercased()
            urlString = isTestnet ? "https://www.okx.com/zh-hans/trade-swap/\(sym)?demo=1" : "https://www.okx.com/zh-hans/trade-swap/\(sym)"
        } else {
            urlString = isTestnet ? "https://testnet.binancefuture.com/en/futures/\(position.symbol)" : "https://www.binance.com/zh-CN/futures/\(position.symbol)"
        }
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    private var change: Double? {
        guard series.count > 1, let first = series.first, first > 0, let last = series.last else { return nil }
        let direction: Double = position.side == .long ? 1 : -1
        return (last / first - 1) * 100 * direction
    }

    private var changeText: String {
        guard let change = change else { return "" }
        return "\(rangeLabel) \(String(format: "%+.2f%%", change))"
    }

    private var shortSymbol: String {
        let symbol = position.displaySymbol
        guard symbol.count > 9 else { return symbol }
        return String(symbol.prefix(8)) + "…"
    }

    private var helpText: String {
        var base = (isTestnet ? "模拟盘 · " : "") + "点击在浏览器中打开 \(position.symbol) 交易终端"
        if let dist = position.liquidationDistancePct {
            base += "（强平价 \(Fmt.price(position.liquidationPrice))，距当前价 \(String(format: "%.1f%%", dist))）"
        }
        guard let anomaly else { return base }
        let price = String(format: "%+.2f%%", anomaly.priceChangePct)
        let pnl = privacy ? "浮盈已隐藏" : "浮盈变化 \(Fmt.money(anomaly.pnlDelta, signed: true))"
        return base + "\n异动：\(anomaly.symbol) \(anomaly.side.label) \(anomaly.intervalText) \(price) · \(pnl)"
    }

    private var rowAccessibilityLabel: String {
        if privacy {
            var value = "\(position.displaySymbol) 持仓，隐私模式已隐藏"
            if let anomaly { value += "，检测到异动 \(anomaly.intervalText) \(String(format: "%+.2f%%", anomaly.priceChangePct))" }
            return value
        }
        let pnl = Fmt.money(position.unrealizedPnL, signed: true)
        let roe = Fmt.roe(position.roe)
        var value = "\(position.displaySymbol)，\(position.side.label) \(position.leverage)倍，数量 \(Fmt.qty(position.quantity))，开仓价 \(Fmt.price(position.entryPrice))，标记价 \(Fmt.price(position.markPrice))，浮动盈亏 \(pnl)，收益率 \(roe)"
        if let anomaly {
            value += "，检测到异动 \(anomaly.intervalText) \(String(format: "%+.2f%%", anomaly.priceChangePct))"
        }
        return value
    }

    private var liqColor: Color {
        if let distance = position.liquidationDistancePct, distance < 15 { return Theme.red }
        if let distance = position.liquidationDistancePct, distance < 35 { return Theme.amber }
        return Theme.dim
    }
}

struct StatusIndicator: View {
    let status: LoadStatus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    private var statusColor: Color {
        switch status {
        case .live: return Theme.green
        case .connecting: return Theme.amber
        case .failed, .degraded: return Theme.red
        case .idle: return Theme.dim
        }
    }

    var body: some View {
        ZStack {
            if !reduceMotion && status == .live {
                Circle()
                    .stroke(Theme.green.opacity(pulsing ? 0 : 0.45), lineWidth: 1.2)
                    .frame(width: 10, height: 10)
                    .scaleEffect(pulsing ? 1.55 : 0.9)
            } else if !reduceMotion && status == .connecting {
                Circle()
                    .fill(Theme.amber.opacity(pulsing ? 0.15 : 0.45))
                    .frame(width: 10, height: 10)
                    .scaleEffect(pulsing ? 1.3 : 0.9)
            }
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)
                .shadow(color: statusColor.opacity(0.85), radius: 3)
        }
        .frame(width: 12, height: 12)
        .onAppear {
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                    pulsing = true
                }
            }
        }
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    var active: Bool = false
    var activeColor: Color = Theme.green
    var spinning: Bool = false
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(active ? activeColor : (hovered ? Theme.text : Theme.sub))
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .animation(spinning ? .linear(duration: 0.85).repeatForever(autoreverses: false) : .default, value: spinning)
                .frame(width: 24, height: 24)
                .background(
                    Circle().fill(hovered ? Theme.hover : Color.clear)
                )
                .scaleEffect(hovered ? 1.06 : 1.0)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.24, dampingFraction: 0.8), value: hovered)
        .animation(.easeInOut(duration: 0.16), value: active)
        .onHover { hovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct StatItem: View {
    enum Style {
        case money
        case percent
    }

    let label: String
    let value: Double?
    let style: Style
    var color: Color = Theme.text
    let privacy: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 9.5))
                .foregroundColor(Theme.dim)
            if privacy {
                Text("••••")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundColor(color)
            } else if let value {
                switch style {
                case .money:
                    if abs(value) >= 1_000_000 {
                        Text(Fmt.compactMoney(value))
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundColor(color)
                    } else {
                        AnimatedMoneyText(value: value)
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundColor(color)
                            .minimumScaleFactor(0.8)
                    }
                case .percent:
                    AnimatedPercentText(value: value, signed: false)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundColor(color)
                }
            } else {
                Text("——")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundColor(Theme.dim)
            }
        }
    }
}

struct StatDivider: View {
    var body: some View {
        Rectangle()
            .fill(Theme.controlFill)
            .frame(width: 0.5, height: 9)
            .padding(.horizontal, 7)
    }
}

struct ErrorBanner: View {
    let text: String
    let retry: () -> Void
    var openSettings: (() -> Void)? = nil
    var openGuide: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundColor(Theme.red)
                .frame(width: 14)
            Text(text)
                .font(.system(size: 9.5))
                .lineSpacing(2)
                .foregroundColor(Theme.text.opacity(0.88))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                if let openGuide {
                    Button(action: openGuide) {
                        Text("指引")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundColor(Theme.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule()
                                    .fill(Theme.green.opacity(0.12))
                                    .overlay(Capsule().strokeBorder(Theme.green.opacity(0.3), lineWidth: 0.6))
                            )
                    }
                    .buttonStyle(.plain)
                }
                if let openSettings {
                    Button(action: openSettings) {
                        Text("设置")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundColor(Theme.text)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule()
                                    .fill(Theme.selectedFill)
                                    .overlay(Capsule().strokeBorder(Theme.controlStroke, lineWidth: 0.6))
                            )
                    }
                    .buttonStyle(.plain)
                }
                Button(action: retry) {
                    Text("重试")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(
                            Capsule()
                                .fill(Theme.selectedFill)
                                .overlay(Capsule().strokeBorder(Theme.controlStroke, lineWidth: 0.6))
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(height: WidgetMetrics.bannerHeight)
        .background(
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .fill(Theme.red.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(Theme.red.opacity(0.18), lineWidth: 0.8)
        )
    }
}

struct AnomalyToast: View {
    let batch: AnomalyBatch
    let privacy: Bool
    let onClose: () -> Void
    @State private var expanded: Bool

    init(batch: AnomalyBatch, privacy: Bool, onClose: @escaping () -> Void, initiallyExpanded: Bool = false) {
        self.batch = batch
        self.privacy = privacy
        self.onClose = onClose
        self._expanded = State(initialValue: initiallyExpanded)
    }

    private var first: AnomalyItem? { batch.items.first }
    private var extraCount: Int { max(0, batch.items.count - 1) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Theme.amber)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Theme.amber.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .lineLimit(1)
                    Text(subline)
                        .font(.system(size: 8.5))
                        .foregroundColor(Theme.sub)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if batch.items.count > 1 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
                    } label: {
                        Text(expanded ? "收起" : "全部 \(batch.items.count)")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundColor(Theme.amber)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.amber.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundColor(Theme.dim)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .frame(height: 42)

            if expanded {
                Divider().overlay(Theme.separator)
                VStack(spacing: 0) {
                    ForEach(Array(batch.items.prefix(5))) { item in
                        detailRow(item)
                    }
                    if batch.items.count > 5 {
                        Text("还有 \(batch.items.count - 5) 个异动")
                            .font(.system(size: 8))
                            .foregroundColor(Theme.dim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.97))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.amber.opacity(0.32), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.16), radius: 18, y: 6)
    }

    private var headline: String {
        guard let first else { return "异动" }
        let price = String(format: "%+.2f%%", first.priceChangePct)
        let extra = extraCount > 0 ? " · 另 \(extraCount) 个" : ""
        return "异动 · \(first.symbol) \(first.side.label) · \(first.intervalText) \(price)\(extra)"
    }

    private var subline: String {
        guard let first else { return "" }
        let pnl = privacy ? "浮盈 ••••" : "浮盈 \(Fmt.money(first.pnlDelta, signed: true))"
        if first.kind == .liquidation, let dist = first.liquidationDistancePct {
            return "\(pnl) · 距强平 \(String(format: "%.1f%%", dist))"
        }
        return "\(pnl) · \(first.favorable ? "顺向" : "逆向")"
    }

    private func detailRow(_ item: AnomalyItem) -> some View {
        HStack(spacing: 6) {
            Text(item.symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(Theme.text)
                .frame(width: 58, alignment: .leading)
                .lineLimit(1)
            Text(item.side.label)
                .font(.system(size: 8, weight: .bold))
                .foregroundColor(item.side.color)
            Text(String(format: "%+.2f%%", item.priceChangePct))
                .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                .foregroundColor(item.favorable ? Theme.green : Theme.red)
                .frame(width: 58, alignment: .trailing)
            Spacer(minLength: 4)
            Text(privacy ? "••••" : Fmt.money(item.pnlDelta, signed: true))
                .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                .foregroundColor(item.pnlDelta >= 0 ? Theme.green : Theme.red)
                .frame(width: 62, alignment: .trailing)
            if item.kind == .liquidation, let dist = item.liquidationDistancePct {
                Text("强平 " + String(format: "%.1f%%", dist))
                    .font(.system(size: 8, weight: .medium).monospacedDigit())
                    .foregroundColor(Theme.amber)
                    .frame(width: 58, alignment: .trailing)
            }
            Text(item.intervalText)
                .font(.system(size: 8).monospacedDigit())
                .foregroundColor(Theme.dim)
                .frame(width: 24, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .frame(height: 20)
    }
}

struct WidgetBackground: View {
    var tint: Double
    var accent: Color = Theme.green

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if reduceTransparency {
                Theme.bg
            } else {
                VisualEffectView(material: .popover, blendingMode: .behindWindow)
            }
            Theme.bg.opacity(min(1, max(0, tint)))
            // Cool ambient in the upper-left.
            RadialGradient(colors: [Theme.blue.opacity(0.035), Color.clear],
                           center: .topLeading, startRadius: 0, endRadius: 320)
            // Data-colored ambient in the upper-right: green for profit, red for loss.
            RadialGradient(colors: [accent.opacity(0.022), Color.clear],
                           center: .topTrailing, startRadius: 0, endRadius: 320)
            // Soft gray vignette on light glass.
            RadialGradient(colors: [Color.clear, Color.black.opacity(0.045)],
                           center: .center, startRadius: 120, endRadius: 500)
            LinearGradient(stops: [
                .init(color: Color.white.opacity(0.55), location: 0.00),
                .init(color: Color.clear, location: 0.40),
                .init(color: Color.black.opacity(0.035), location: 1.00)
            ], startPoint: .top, endPoint: .bottom)
            GrainOverlay()
            VStack(spacing: 0) {
                LinearGradient(colors: [Color.white.opacity(0.85), Color.white.opacity(0.10), Color.clear],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(height: 0.8)
                Spacer(minLength: 0)
            }
        }
    }
}

private struct GrainOverlay: View {
    var body: some View {
        Canvas { context, size in
            var rng = SeededGenerator(seed: 0x9E3779B9)
            for _ in 0..<220 {
                let x = CGFloat.random(in: 0...max(1, size.width), using: &rng)
                let y = CGFloat.random(in: 0...max(1, size.height), using: &rng)
                let alpha = Double.random(in: 0.008...0.026, using: &rng)
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1, height: 1)),
                             with: .color(.black.opacity(alpha * 0.16)))
            }
        }
        .blendMode(.overlay)
        .drawingGroup()
        .allowsHitTesting(false)
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.appearance = NSAppearance(named: .aqua)
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = false
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.appearance = NSAppearance(named: .aqua)
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}

struct WindowDragStrip: NSViewRepresentable {
    var onDoubleClick: (() -> Void)? = nil

    final class DragView: NSView {
        var onDoubleClick: (() -> Void)?

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                onDoubleClick?()
                return
            }
            window?.performDrag(with: event)
        }
        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }
    }

    func makeNSView(context: Context) -> DragView {
        let v = DragView()
        v.onDoubleClick = onDoubleClick
        return v
    }
    func updateNSView(_ nsView: DragView, context: Context) {
        nsView.onDoubleClick = onDoubleClick
    }
}
