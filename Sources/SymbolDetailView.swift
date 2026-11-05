import SwiftUI
import AppKit

enum TradeTab: String, CaseIterable, Identifiable {
    case close = "快捷平仓"
    case tpsl = "止盈止损"
    var id: String { rawValue }
}

enum MiddleTab: String, CaseIterable, Identifiable {
    case orderbook = "盘口深度"
    case risk = "仓位风控"
    var id: String { rawValue }
}

enum CloseMode: String, CaseIterable, Identifiable {
    case market = "市价"
    case limit = "限价"
    var id: String { rawValue }
}

struct SymbolDetailView: View {
    let symbol: String
    @ObservedObject var model: AppModel
    let onBack: () -> Void

    @AppStorage("SymbolDetailRangeV1") private var selectedRangeRaw = ChartRange.hour24.rawValue
    @State private var hoverPoint: Double? = nil
    @State private var hoveredCandle: CandleBar? = nil
    @State private var pulseWarning: Bool = false
    @AppStorage("KlineVisibleZoomBars") private var candleZoomBars: Int = 48
    private var isVolumeTrayExpanded: Bool {
        get { model.isVolumeTrayExpanded }
        nonmutating set { model.isVolumeTrayExpanded = newValue }
    }
    private var isChartExpanded: Bool {
        get { model.isChartExpanded }
        nonmutating set { model.isChartExpanded = newValue }
    }
    @State private var isSymbolSearchOpen: Bool = (ProcessInfo.processInfo.environment["BNF_SEARCH"] == "1")
    @State private var symbolSearchText: String = ""
    @State private var middleTab: MiddleTab = (ProcessInfo.processInfo.environment["BNF_MIDDLE_TAB"] == "orderbook") ? .orderbook : .risk
    @State private var showEnableTradingDialog: Bool = false

    // Quick Trade & TP/SL States
    @State private var takeProfitPrice: Double? = nil
    @State private var stopLossPrice: Double? = nil
    @State private var takeProfitROE: Double? = nil
    @State private var stopLossROE: Double? = nil
    @State private var showMA: Bool = true
    @State private var activeTradeTab: TradeTab = (ProcessInfo.processInfo.environment["BNF_TRADE_TAB"] == "tpsl") ? .tpsl : .close
    @State private var closePercent: Double = 100.0
    @State private var closeMode: CloseMode = .market
    @State private var confirmCloseAll: Bool = false
    @State private var isSubmittingTrade: Bool = false
    @State private var tradeFeedbackMessage: String? = nil
    @State private var isTradeSuccess: Bool = true

    private var selectedRange: ChartRange {
        ChartRange(rawValue: selectedRangeRaw) ?? .hour24
    }

    private var position: Position? {
        model.portfolio?.positions.first { $0.symbol == symbol }
    }

    private var series: [Double] {
        model.positionSeries[symbol] ?? []
    }

    private var isLoadingSeries: Bool {
        model.positionSeriesLoading.contains(symbol)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if isSymbolSearchOpen {
                symbolSearchSheetContent
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    integratedHeroCard
                    chartCard
                    middleSectionCard
                    tradingSection
                }
                .padding(.horizontal, 14)
                .padding(.top, 4)
                .padding(.bottom, (position != nil && model.isTradingDrawerExpanded && model.settings.enableQuickTrading) ? 14 : 8)
            }
        }
        .frame(width: WidgetMetrics.expandedWidth)
        .background {
            // Invisible keyboard shortcut handlers (split into subgroups to stay within 10-child ViewBuilder limit)
            Group {
                Group {
                    Button("") { onBack() }
                        .keyboardShortcut(.escape, modifiers: [])
                    Button("") {
                        model.candleInterval = .m15
                        model.fetchSymbolCandles(symbol: symbol, interval: .m15)
                    }
                    .keyboardShortcut("1", modifiers: [])
                    Button("") {
                        model.candleInterval = .h1
                        model.fetchSymbolCandles(symbol: symbol, interval: .h1)
                    }
                    .keyboardShortcut("2", modifiers: [])
                    Button("") {
                        model.candleInterval = .h4
                        model.fetchSymbolCandles(symbol: symbol, interval: .h4)
                    }
                    .keyboardShortcut("3", modifiers: [])
                    Button("") {
                        model.candleInterval = .d1
                        model.fetchSymbolCandles(symbol: symbol, interval: .d1)
                    }
                    .keyboardShortcut("4", modifiers: [])
                    Button("") {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            model.candleChartStyle = (model.candleChartStyle == .candle ? .line : .candle)
                        }
                    }
                    .keyboardShortcut("c", modifiers: [])
                }
                Group {
                    // K-Line Zoom Shortcuts (Instant 120 FPS scaling without animation interpolation)
                    Button("") {
                        let step = candleZoomBars <= 50 ? 8 : (candleZoomBars <= 120 ? 16 : 32)
                        candleZoomBars = max(16, candleZoomBars - step)
                    }
                    .keyboardShortcut("=", modifiers: [])

                    Button("") {
                        let step = candleZoomBars <= 50 ? 8 : (candleZoomBars <= 120 ? 16 : 32)
                        candleZoomBars = max(16, candleZoomBars - step)
                    }
                    .keyboardShortcut("+", modifiers: [])

                    Button("") {
                        let step = candleZoomBars < 50 ? 8 : (candleZoomBars < 120 ? 16 : 32)
                        let total = max(32, model.symbolCandles.count)
                        candleZoomBars = min(total, candleZoomBars + step)
                    }
                    .keyboardShortcut("-", modifiers: [])

                    Button("") {
                        candleZoomBars = 48
                    }
                    .keyboardShortcut("0", modifiers: [])

                    // Navigation Paging Shortcuts
                    Button("") {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            model.switchToAdjacentSymbol(offset: -1)
                        }
                    }
                    .keyboardShortcut(.leftArrow, modifiers: [])

                    Button("") {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            model.switchToAdjacentSymbol(offset: 1)
                        }
                    }
                    .keyboardShortcut(.rightArrow, modifiers: [])

                    Button("") {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            model.switchToAdjacentSymbol(offset: -1)
                        }
                    }
                    .keyboardShortcut("[", modifiers: [])

                    Button("") {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            model.switchToAdjacentSymbol(offset: 1)
                        }
                    }
                    .keyboardShortcut("]", modifiers: [])
                }
            }
            .opacity(0)
            .frame(width: 0, height: 0)
        }
        .alert("开启快捷平仓控制台？", isPresented: $showEnableTradingDialog) {
            Button("取消", role: .cancel) {}
            Button("确认开启") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    model.settings.enableQuickTrading = true
                    model.isTradingDrawerExpanded = true
                }
            }
        } message: {
            Text("开启后可在详情页直接执行市价平仓、比例减仓与止盈止损条件单。请确保已了解杠杆交易风险。")
        }
        .onAppear {
            if ProcessInfo.processInfo.environment["BNF_EXPAND_TRADE"] == "1" {
                model.settings.enableQuickTrading = true
                model.isTradingDrawerExpanded = true
            }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulseWarning = true
            }
            model.refreshPositionSeriesIfNeeded(force: false)
            model.fetchSelectedTicker(symbol: symbol)
            model.fetchSymbolCandles(symbol: symbol)
            model.fetchSelectedOrderBook(symbol: symbol)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 6) {
            Button(action: onBack) {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("列表")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundColor(Theme.sub)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(Capsule().fill(Theme.controlFill))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("返回持仓概览（或按 ESC）")

            Spacer()

            symbolPagerView

            Spacer()

            // Grouped Right Action Toolbar
            HStack(spacing: 1) {
                IconButton(
                    symbol: model.isWatched(symbol) ? "star.fill" : "star",
                    help: model.isWatched(symbol) ? "从自选关注中移除" : "添加至自选关注",
                    active: model.isWatched(symbol),
                    activeColor: Theme.amber
                ) {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        model.toggleWatchlist(symbol)
                    }
                }

                IconButton(symbol: model.settings.privacyMode ? "eye.slash" : "eye",
                           help: model.settings.privacyMode ? "显示金额" : "隐藏金额",
                           active: model.settings.privacyMode) {
                    model.togglePrivacy()
                }

                IconButton(symbol: "arrow.up.forward.app", help: "在浏览器中打开交易终端") {
                    openTradeURL(symbol: symbol)
                }

                IconButton(symbol: "xmark", help: "关闭详情") {
                    onBack()
                }
            }
            .padding(.horizontal, 3)
            .frame(height: 24)
            .background(Capsule().fill(Theme.controlFill))
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .frame(height: 38)
    }

    private var symbolPagerView: some View {
        let symbols = model.availableSymbols
        let count = symbols.count
        let currentIndex = symbols.firstIndex(of: symbol) ?? 0

        return HStack(spacing: 3) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    model.switchToAdjacentSymbol(offset: -1)
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(count > 1 ? Theme.text : Theme.sub.opacity(0.3))
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Theme.controlFill.opacity(count > 1 ? 0.9 : 0.4)))
            }
            .buttonStyle(.plain)
            .disabled(count <= 1)
            .help("上一个持仓 (按 ← 或 [ )")

            Button {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                    isSymbolSearchOpen.toggle()
                }
            } label: {
                HStack(spacing: 3.5) {
                    Text("\(currentIndex + 1)/\(max(1, count))")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(Theme.sub)
                    
                    Text(symbol)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundColor(isSymbolSearchOpen ? Theme.blue : Theme.text)
                        .lineLimit(1)

                    Image(systemName: isSymbolSearchOpen ? "chevron.up" : "magnifyingglass")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundColor(isSymbolSearchOpen ? Theme.blue : Theme.dim)
                }
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(
                    Capsule().fill(isSymbolSearchOpen ? Theme.blue.opacity(0.12) : Theme.controlFill.opacity(0.85))
                )
                .overlay(
                    Capsule().strokeBorder(isSymbolSearchOpen ? AnyShapeStyle(Theme.blue.opacity(0.35)) : AnyShapeStyle(Theme.cardBorder), lineWidth: 0.6)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("点击搜索并切换任意币种 (支持按需懒加载)")

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    model.switchToAdjacentSymbol(offset: 1)
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(count > 1 ? Theme.text : Theme.sub.opacity(0.3))
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Theme.controlFill.opacity(count > 1 ? 0.9 : 0.4)))
            }
            .buttonStyle(.plain)
            .disabled(count <= 1)
            .help("下一个持仓 (按 → 或 ] )")
        }
    }

    private var symbolSearchSheetContent: some View {
        VStack(alignment: .leading, spacing: 7) {
            // Search Input Row
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Theme.dim)

                TextField("输入币种快速拉取 (如 DOGE, SOL, PEPE, BTC)...", text: $symbolSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.text)
                    .onSubmit {
                        submitSymbolSearch()
                    }

                if !symbolSearchText.isEmpty {
                    Button {
                        symbolSearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundColor(Theme.dim)
                    }
                    .buttonStyle(.plain)

                    Button {
                        submitSymbolSearch()
                    } label: {
                        Text("直达")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(Theme.blue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.blue.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.controlFill))

            // Popular Hot Contracts Quick Chips
            VStack(alignment: .leading, spacing: 3.5) {
                Text("热门主流 / 合约一键拉取 (按需懒加载)")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundColor(Theme.dim)

                let hotCoins = ["BTC", "ETH", "SOL", "BNB", "DOGE", "SUI", "PEPE", "XRP", "APT", "NEAR"]
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(hotCoins, id: \.self) { coin in
                            let isCurrent = symbol.uppercased().hasPrefix(coin)
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    model.selectCustomSymbol(coin)
                                    isSymbolSearchOpen = false
                                    symbolSearchText = ""
                                }
                            } label: {
                                Text(coin)
                                    .font(.system(size: 8, weight: isCurrent ? .bold : .medium, design: .rounded))
                                    .foregroundColor(isCurrent ? Theme.blue : Theme.text)
                                    .padding(.horizontal, 6)
                                    .frame(height: 19)
                                    .background(
                                        Capsule().fill(isCurrent ? Theme.blue.opacity(0.14) : Theme.controlFill)
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(isCurrent ? AnyShapeStyle(Theme.blue.opacity(0.3)) : AnyShapeStyle(Theme.cardBorder), lineWidth: 0.5)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Recent Custom Symbols
            if !model.customSearchSymbols.isEmpty {
                VStack(alignment: .leading, spacing: 3.5) {
                    HStack {
                        Text("最近浏览")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundColor(Theme.dim)
                        Spacer()
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(model.customSearchSymbols, id: \.self) { sym in
                                let isCurrent = (symbol == sym)
                                Button {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        model.selectCustomSymbol(sym)
                                        isSymbolSearchOpen = false
                                        symbolSearchText = ""
                                    }
                                } label: {
                                    HStack(spacing: 3) {
                                        Text(sym)
                                            .font(.system(size: 8, weight: isCurrent ? .bold : .medium, design: .rounded))
                                            .foregroundColor(isCurrent ? Theme.blue : Theme.text)
                                    }
                                    .padding(.horizontal, 6)
                                    .frame(height: 19)
                                    .background(
                                        Capsule().fill(isCurrent ? Theme.blue.opacity(0.14) : Theme.controlFill)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Theme.cardFill)
                .shadow(color: Color.black.opacity(0.04), radius: 3, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
    }

    private func submitSymbolSearch() {
        let clean = symbolSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            model.selectCustomSymbol(clean)
            isSymbolSearchOpen = false
            symbolSearchText = ""
        }
    }

    // MARK: - Integrated Hero Card (行情与持仓盈亏一体化卡片)

    private var integratedHeroCard: some View {
        let ticker = model.selectedTicker
        let currentMark = position?.markPrice ?? ticker?.markPrice ?? 0
        let lastPrice = (ticker?.lastPrice ?? 0) > 0 ? (ticker?.lastPrice ?? currentMark) : currentMark
        let changePct = ticker?.priceChangePercent24h ?? 0

        return VStack(spacing: 7) {
            // Row 1: Symbol & Direction/Leverage (Left) + Unrealized PnL & ROE (Right)
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(displaySymbol)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.text)

                        if let pos = position {
                            Text(pos.side == .long ? "多" : "空")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundColor(pos.side == .long ? Theme.green : Theme.red)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill((pos.side == .long ? Theme.green : Theme.red).opacity(0.12)))

                            Text("\(pos.leverage)x \(pos.isolated ? "逐仓" : "全仓")")
                                .font(.system(size: 8.5, weight: .medium, design: .rounded))
                                .foregroundColor(Theme.dim)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Theme.controlFill))
                        }
                    }

                    Text(symbolFullName)
                        .font(.system(size: 8))
                        .foregroundColor(Theme.dim.opacity(0.85))
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 1.5) {
                    if model.settings.privacyMode {
                        Text("••••")
                            .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundColor(pnlColor)
                        Text("••••")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundColor(pnlColor)
                    } else if let pos = position {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("浮盈")
                                .font(.system(size: 8))
                                .foregroundColor(Theme.dim)
                            AnimatedMoneyText(value: pos.unrealizedPnL, signed: true, enableTickFlash: true)
                                .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundColor(pnlColor)
                                .minimumScaleFactor(0.8)
                        }

                        HStack(spacing: 3) {
                            Text("ROE")
                                .font(.system(size: 7.5, weight: .medium))
                                .foregroundColor(pnlColor.opacity(0.85))
                            AnimatedROEText(value: pos.roe, enableTickFlash: true)
                                .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundColor(pnlColor)
                        }
                    } else {
                        Text("未持仓")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Theme.dim)
                    }
                }
            }

            // Row 2: Price & 24h Change (Left) + Cost & Liq Price (Right)
            HStack(alignment: .center, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    AnimatedPriceText(value: lastPrice, enableTickFlash: true)
                        .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundColor(Theme.text)

                    if changePct != 0 {
                        HStack(spacing: 2) {
                            Image(systemName: changePct >= 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                                .font(.system(size: 5.5))
                            Text(String(format: "%+.2f%%", changePct))
                                .font(.system(size: 8.5, weight: .bold, design: .rounded).monospacedDigit())
                        }
                        .foregroundColor(changePct >= 0 ? Theme.green : Theme.red)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill((changePct >= 0 ? Theme.green : Theme.red).opacity(0.12)))
                    }
                }

                Spacer()

                if let pos = position {
                    HStack(spacing: 5) {
                        HStack(spacing: 2) {
                            Text("成本").font(.system(size: 8)).foregroundColor(Theme.dim)
                            Text(Fmt.price(pos.entryPrice)).font(.system(size: 8.5, weight: .semibold, design: .monospaced).monospacedDigit()).foregroundColor(Theme.sub)
                        }
                        if pos.liquidationPrice > 0 && pos.liquidationPrice < 1e12 {
                            Text("·").font(.system(size: 8, weight: .bold)).foregroundColor(Theme.dim.opacity(0.4))
                            HStack(spacing: 2) {
                                Text("强平").font(.system(size: 8)).foregroundColor(Theme.dim)
                                Text(Fmt.price(pos.liquidationPrice)).font(.system(size: 8.5, weight: .semibold, design: .monospaced).monospacedDigit()).foregroundColor(liqColor)
                            }
                        }
                    }
                } else if let ticker, ticker.high24h > 0 {
                    HStack(spacing: 5) {
                        HStack(spacing: 2) {
                            Text("高").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                            Text(Fmt.price(ticker.high24h)).font(.system(size: 8, weight: .medium, design: .monospaced).monospacedDigit()).foregroundColor(Theme.sub)
                        }
                        HStack(spacing: 2) {
                            Text("低").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                            Text(Fmt.price(ticker.low24h)).font(.system(size: 8, weight: .medium, design: .monospaced).monospacedDigit()).foregroundColor(Theme.sub)
                        }
                    }
                }
            }

            // Row 3: Minimalist Financial Ticket Sub-Strip
            HStack(spacing: 0) {
                HStack(spacing: 2.5) {
                    Text("标记").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                    Text(Fmt.price(currentMark)).font(.system(size: 8, weight: .semibold, design: .monospaced).monospacedDigit()).foregroundColor(Theme.sub)
                }

                if let ticker, let rate = ticker.fundingRate {
                    Text("·").font(.system(size: 8, weight: .bold)).foregroundColor(Theme.dim.opacity(0.35)).padding(.horizontal, 5)
                    HStack(spacing: 2.5) {
                        Text("费率").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                        Text(String(format: "%+.4f%%", rate * 100))
                            .font(.system(size: 7.5, weight: .bold, design: .monospaced).monospacedDigit())
                            .foregroundColor(rate >= 0 ? Theme.amber : Theme.green)
                    }
                }

                Text("·").font(.system(size: 8, weight: .bold)).foregroundColor(Theme.dim.opacity(0.35)).padding(.horizontal, 5)
                FundingCountdownText(targetTime: ticker?.nextFundingTime)

                Spacer(minLength: 4)

                if let pos = position {
                    HStack(spacing: 6) {
                        adlIndicator(ranking: pos.adlRanking)
                        Text("·").font(.system(size: 8, weight: .bold)).foregroundColor(Theme.dim.opacity(0.35))
                        marginRiskGauge(pos: pos)
                    }
                }
            }
            .padding(.top, 2)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.cardFill)
                .shadow(color: Color.black.opacity(0.025), radius: 2, y: 1)
        )
        .overlay {
            if position?.isCriticalRisk == true && model.settings.enableRiskAlerts {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Theme.red.opacity(pulseWarning ? 0.9 : 0.3), lineWidth: 1.5)
            } else if position?.isWarningRisk == true && model.settings.enableRiskAlerts {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Theme.amber.opacity(0.8), lineWidth: 1.2)
            } else {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
            }
        }
    }

    private func adlIndicator(ranking: Int) -> some View {
        HStack(spacing: 3) {
            Text("ADL")
                .font(.system(size: 7.5, weight: .bold))
                .foregroundColor(Theme.dim)

            HStack(spacing: 1.5) {
                ForEach(1...5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 0.8)
                        .fill(adlDotColor(level: level, ranking: ranking))
                        .frame(width: 3, height: 6.5)
                }
            }
        }
        .fixedSize()
        .help("自动减仓 (ADL) 队列优先级：1-5 档，当前第 \(ranking) 档")
    }

    private func adlDotColor(level: Int, ranking: Int) -> Color {
        if level <= ranking {
            return ranking >= 4 ? Theme.amber : Theme.green
        }
        return Theme.dim.opacity(0.3)
    }

    private func marginRiskGauge(pos: Position) -> some View {
        let risk = pos.marginRiskPct
        let level = pos.marginRiskLevel

        return HStack(spacing: 4) {
            HStack(spacing: 2) {
                Text("风控")
                    .font(.system(size: 7.5))
                    .foregroundColor(Theme.dim)
                Text(String(format: "%.1f%%", risk))
                    .font(.system(size: 8, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundColor(level.color)
                Text("[\(level.label)]")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundColor(level.color)
            }

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.controlFill)
                    .frame(width: 26, height: 3)
                Capsule()
                    .fill(level.color)
                    .frame(width: max(2, min(26, 26 * CGFloat(risk / 100.0))), height: 3)
            }
        }
        .fixedSize()
    }

    // MARK: - Price Chart Card (专业微型蜡烛图与量价走势)

    private var chartCard: some View {
        let visibleCandles = Array(model.symbolCandles.suffix(candleZoomBars))
        let chartHeight: CGFloat = isChartExpanded ? 190 : 135

        return VStack(spacing: 5) {
            // 1. Controls Toolbar: Left (Intervals) + Center/Right (Zoom Stepper & Tools)
            HStack(spacing: 5) {
                // Interval Picker (15m, 1H, 4H, 1D)
                HStack(spacing: 2) {
                    ForEach(CandleInterval.allCases) { inter in
                        Button {
                            model.candleInterval = inter
                            model.fetchSymbolCandles(symbol: symbol, interval: inter)
                        } label: {
                            Text(inter.title)
                                .font(.system(size: 8.5, weight: model.candleInterval == inter ? .bold : .medium))
                                .foregroundColor(model.candleInterval == inter ? Theme.text : Theme.dim)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background {
                                    if model.candleInterval == inter {
                                        Capsule().fill(Theme.selectedFill)
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(1.5)
                .background(Capsule().fill(Theme.controlFill))

                if model.isCandlesLoading {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.55)
                }

                Spacer()

                // Zoom Stepper Controls: [-] [48根 ▾] [+]
                HStack(spacing: 1.5) {
                    // Minus: Decrease visible bars (zoom in)
                    Button {
                        let step = candleZoomBars <= 40 ? 8 : (candleZoomBars <= 100 ? 16 : 32)
                        candleZoomBars = max(16, candleZoomBars - step)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundColor(Theme.sub)
                            .frame(width: 17, height: 19)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("减少K线根数 (放大细节)")

                    // Center: Data Volume Badge & Tray Toggle
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                            isVolumeTrayExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Text("\(min(candleZoomBars, max(1, model.symbolCandles.count)))根")
                                .font(.system(size: 8, weight: .semibold, design: .monospaced).monospacedDigit())
                                .foregroundColor(isVolumeTrayExpanded ? Theme.blue : Theme.text)
                            Image(systemName: isVolumeTrayExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 5.5, weight: .bold))
                                .foregroundColor(isVolumeTrayExpanded ? Theme.blue : Theme.dim)
                        }
                        .padding(.horizontal, 3.5)
                        .frame(height: 19)
                        .background(
                            isVolumeTrayExpanded ? Capsule().fill(Theme.blue.opacity(0.12)) : Capsule().fill(Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("点击展开/收起数据量调节面板 (预设档位、滑动条与历史拉取量)")

                    // Plus: Increase visible bars (zoom out)
                    Button {
                        let step = candleZoomBars < 40 ? 8 : (candleZoomBars < 100 ? 16 : 32)
                        let total = max(32, model.symbolCandles.count)
                        candleZoomBars = min(total, candleZoomBars + step)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundColor(Theme.sub)
                            .frame(width: 17, height: 19)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("增加K线根数 (查看更多历史)")
                }
                .padding(.horizontal, 2)
                .background(Capsule().fill(Theme.controlFill))

                // Minimal Tools: Style, MA, Height
                HStack(spacing: 3) {
                    // Chart Style (Candle vs Line)
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            model.candleChartStyle = (model.candleChartStyle == .candle ? .line : .candle)
                        }
                    } label: {
                        Image(systemName: model.candleChartStyle.icon)
                            .font(.system(size: 8))
                            .foregroundColor(Theme.sub)
                            .frame(width: 19, height: 19)
                            .background(Circle().fill(Theme.controlFill))
                    }
                    .buttonStyle(.plain)
                    .help(model.candleChartStyle == .candle ? "切换为分时折线" : "切换为专业烛台")

                    // MA Button
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            showMA.toggle()
                        }
                    } label: {
                        Text("MA")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(showMA ? Theme.text : Theme.dim)
                            .frame(width: 22, height: 19)
                            .background(Capsule().fill(showMA ? Theme.selectedFill : Theme.controlFill))
                    }
                    .buttonStyle(.plain)
                    .help(showMA ? "隐藏 MA 均线" : "显示 MA7 / MA25 均线")

                    // Height Toggle
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            isChartExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: isChartExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 8))
                            .foregroundColor(isChartExpanded ? Theme.text : Theme.dim)
                            .frame(width: 19, height: 19)
                            .background(Circle().fill(isChartExpanded ? Theme.selectedFill : Theme.controlFill))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(isChartExpanded ? "还原默认高度 (135pt)" : "放大图表高度 (190pt)")
                }
            }

            // Inline Data Volume Tray (Unfolds inside card right below toolbar)
            if isVolumeTrayExpanded {
                dataVolumeTrayContent
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            // 2. Crosshair Inspector HUD
            crosshairHUD

            // 3. Chart Canvas
            if let error = model.symbolFetchError {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(Theme.amber)
                    Text(error)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(Theme.sub)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                    Button {
                        model.fetchSelectedTicker(symbol: symbol)
                        model.fetchSymbolCandles(symbol: symbol)
                        model.fetchSelectedOrderBook(symbol: symbol)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 8, weight: .bold))
                            Text("重试拉取")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundColor(Theme.blue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Theme.blue.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .frame(height: chartHeight)
            } else if !visibleCandles.isEmpty {
                if model.candleChartStyle == .candle {
                    CandlestickChartView(candles: visibleCandles,
                                         entryPrice: position?.entryPrice ?? 0,
                                         liquidationPrice: position?.liquidationPrice ?? 0,
                                         isLong: (position?.side ?? .long) == .long,
                                         showMA: showMA,
                                         takeProfitPrice: takeProfitPrice,
                                         stopLossPrice: stopLossPrice,
                                         hoveredCandle: $hoveredCandle)
                        .frame(height: chartHeight)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { scale in
                                    if scale > 1.05 {
                                        candleZoomBars = max(16, candleZoomBars - 1)
                                    } else if scale < 0.95 {
                                        let total = max(32, model.symbolCandles.count)
                                        candleZoomBars = min(total, candleZoomBars + 1)
                                    }
                                }
                        )
                } else {
                    let closes = visibleCandles.map(\.close)
                    SymbolKLinePlot(prices: closes,
                                    entryPrice: position?.entryPrice ?? 0,
                                    isLong: (position?.side ?? .long) == .long)
                        .frame(height: chartHeight)
                }
            } else if series.count > 1 {
                SymbolKLinePlot(prices: series,
                                entryPrice: position?.entryPrice ?? 0,
                                isLong: (position?.side ?? .long) == .long)
                    .frame(height: chartHeight)
            } else {
                HStack(spacing: 6) {
                    Circle().fill(Theme.amber).frame(width: 5, height: 5)
                    Text(model.isCandlesLoading ? "正在获取专业 K 线数据…" : "暂无走势数据")
                        .font(.system(size: 10))
                        .foregroundColor(Theme.dim)
                }
                .frame(height: chartHeight)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.cardFill)
                .shadow(color: Color.black.opacity(0.025), radius: 2, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
        )
    }

    // MARK: - In-Card Data Volume Tray View (Refined Ultra-Compact Single Row)

    private var dataVolumeTrayContent: some View {
        HStack(spacing: 5) {
            // Presets (Instant 120 FPS range switching)
            let presets: [(label: String, count: Int)] = [
                ("30", 30),
                ("60", 60),
                ("120", 120),
                ("300", 300),
                ("1000", 1000)
            ]

            HStack(spacing: 2.5) {
                ForEach(presets, id: \.label) { p in
                    let isSelected = (candleZoomBars == p.count)
                    Button {
                        if p.count > model.candleFetchLimit {
                            model.candleFetchLimit = min(1000, p.count)
                        }
                        candleZoomBars = p.count
                    } label: {
                        Text(p.label)
                            .font(.system(size: 8, weight: isSelected ? .bold : .medium, design: .monospaced).monospacedDigit())
                            .foregroundColor(isSelected ? Theme.blue : Theme.text)
                            .padding(.horizontal, 4.5)
                            .frame(height: 18)
                            .background(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(isSelected ? Theme.blue.opacity(0.15) : Theme.controlFill)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Rectangle()
                .fill(Theme.separator)
                .frame(width: 0.5, height: 11)

            // Precision Mini Slider
            Slider(
                value: Binding<Double>(
                    get: { Double(candleZoomBars) },
                    set: {
                        let val = Int($0)
                        if val > model.candleFetchLimit {
                            model.candleFetchLimit = min(1000, val + 100)
                        }
                        candleZoomBars = val
                    }
                ),
                in: 16...Double(max(100, model.candleFetchLimit)),
                step: 1
            )
            .controlSize(.mini)

            Text("\(candleZoomBars)根")
                .font(.system(size: 8, weight: .bold, design: .monospaced).monospacedDigit())
                .foregroundColor(Theme.blue)
                .frame(width: 32, alignment: .trailing)

            if model.isCandlesLoading {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.45)
                    .frame(width: 12)
            }

            // Close button
            Button {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                    model.isVolumeTrayExpanded = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 6.5, weight: .bold))
                    .foregroundColor(Theme.dim)
                    .frame(width: 15, height: 15)
                    .background(Circle().fill(Theme.controlFill))
            }
            .buttonStyle(.plain)
            .help("收起调节栏")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3.5)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Theme.controlFill.opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.5)
        )
    }

    // MARK: - Crosshair Inspector HUD

    private var crosshairHUD: some View {
        let ma7 = CandleBar.computeSMA(candles: model.symbolCandles, period: 7)
        let ma25 = CandleBar.computeSMA(candles: model.symbolCandles, period: 25)

        return HStack(spacing: 5) {
            if let c = hoveredCandle {
                let hoverIdx = model.symbolCandles.firstIndex(where: { $0.id == c.id })
                HStack(spacing: 4) {
                    Text(c.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundColor(Theme.sub)

                    HStack(spacing: 1.5) {
                        Text("开").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                        Text(Fmt.price(c.open)).font(.system(size: 8, weight: .medium, design: .monospaced).monospacedDigit()).foregroundColor(Theme.sub)
                    }

                    HStack(spacing: 1.5) {
                        Text("高").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                        Text(Fmt.price(c.high)).font(.system(size: 8, weight: .medium, design: .monospaced).monospacedDigit()).foregroundColor(Theme.sub)
                    }

                    HStack(spacing: 1.5) {
                        Text("低").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                        Text(Fmt.price(c.low)).font(.system(size: 8, weight: .medium, design: .monospaced).monospacedDigit()).foregroundColor(Theme.sub)
                    }

                    HStack(spacing: 1.5) {
                        Text("收").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                        Text(Fmt.price(c.close)).font(.system(size: 8, weight: .semibold, design: .monospaced).monospacedDigit()).foregroundColor(c.isUp ? Theme.green : Theme.red)
                    }

                    if showMA, let idx = hoverIdx {
                        if idx < ma7.count, let v7 = ma7[idx] {
                            Text("MA7:\(Fmt.price(v7))")
                                .font(.system(size: 7.5, weight: .medium, design: .monospaced).monospacedDigit())
                                .foregroundColor(Color(hex: 0x38bdf8))
                        }
                        if idx < ma25.count, let v25 = ma25[idx] {
                            Text("MA25:\(Fmt.price(v25))")
                                .font(.system(size: 7.5, weight: .medium, design: .monospaced).monospacedDigit())
                                .foregroundColor(Color(hex: 0xfbbf24))
                        }
                    }

                    Spacer(minLength: 2)

                    if c.volume > 0 {
                        HStack(spacing: 1.5) {
                            Text("量").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                            Text(Fmt.compactTurnover(c.volume)).font(.system(size: 8, design: .monospaced).monospacedDigit()).foregroundColor(Theme.dim)
                        }
                    }
                }
            } else {
                HStack(spacing: 6) {
                    Text("周期: \(model.candleInterval.title)")
                        .font(.system(size: 8))
                        .foregroundColor(Theme.dim)

                    if showMA {
                        if let v7 = ma7.last ?? nil {
                            HStack(spacing: 2) {
                                Circle().fill(Color(hex: 0x38bdf8)).frame(width: 4, height: 4)
                                Text("MA7: \(Fmt.price(v7))")
                                    .font(.system(size: 8, weight: .medium, design: .monospaced).monospacedDigit())
                                    .foregroundColor(Theme.sub)
                            }
                        }
                        if let v25 = ma25.last ?? nil {
                            HStack(spacing: 2) {
                                Circle().fill(Color(hex: 0xfbbf24)).frame(width: 4, height: 4)
                                Text("MA25: \(Fmt.price(v25))")
                                    .font(.system(size: 8, weight: .medium, design: .monospaced).monospacedDigit())
                                    .foregroundColor(Theme.sub)
                            }
                        }
                    }

                    Spacer()

                    if let last = model.symbolCandles.last {
                        HStack(spacing: 4) {
                            Text("收盘:").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                            Text(Fmt.price(last.close))
                                .font(.system(size: 8, weight: .bold, design: .monospaced).monospacedDigit())
                                .foregroundColor(last.isUp ? Theme.green : Theme.red)
                            Text("量:").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                            Text(Fmt.compactTurnover(last.volume))
                                .font(.system(size: 8, design: .monospaced).monospacedDigit())
                                .foregroundColor(Theme.sub)
                        }
                    }
                }
            }
        }
        .frame(height: 14)
    }

    // MARK: - Middle Section Card (切换式深度与风控卡片)

    private var middleSectionCard: some View {
        VStack(spacing: 6) {
            // Header: Segmented Tab [ 盘口深度 ] [ 仓位风控 ] + Status Badge
            HStack(spacing: 4) {
                HStack(spacing: 2) {
                    ForEach(MiddleTab.allCases) { tab in
                        Button {
                            withAnimation(.easeInOut(duration: 0.14)) {
                                middleTab = tab
                            }
                        } label: {
                            Text(tab.rawValue)
                                .font(.system(size: 8.5, weight: middleTab == tab ? .bold : .medium))
                                .foregroundColor(middleTab == tab ? Theme.text : Theme.dim)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background {
                                    if middleTab == tab {
                                        Capsule().fill(Theme.selectedFill)
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(1.5)
                .background(Capsule().fill(Theme.controlFill))

                Spacer()

                // Dynamic Right Header Tag
                if middleTab == .orderbook {
                    HStack(spacing: 6) {
                        // Depth Selector: 5档 / 10档
                        HStack(spacing: 2) {
                            ForEach([5, 10], id: \.self) { d in
                                Button {
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        model.orderBookDepthLimit = d
                                    }
                                } label: {
                                    Text("\(d)档")
                                        .font(.system(size: 7.5, weight: model.orderBookDepthLimit == d ? .bold : .medium, design: .monospaced))
                                        .foregroundColor(model.orderBookDepthLimit == d ? Theme.text : Theme.dim)
                                        .padding(.horizontal, 4)
                                        .frame(height: 16)
                                        .background(
                                            Capsule().fill(model.orderBookDepthLimit == d ? Theme.selectedFill : Color.clear)
                                        )
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(1)
                        .background(Capsule().fill(Theme.controlFill))

                        if let ob = model.symbolOrderBook, let rate = ob.spreadRate {
                            HStack(spacing: 2) {
                                Text("点差").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                                Text(String(format: "%.3f%%", rate))
                                    .font(.system(size: 8, weight: .semibold, design: .monospaced).monospacedDigit())
                                    .foregroundColor(Theme.sub)
                            }
                        }
                    }
                } else if let pos = position {
                    if let dist = pos.liquidationDistancePct {
                        Text(dist < 10 ? "极度危险" : (dist < 20 ? "中度风险" : "安全区间"))
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundColor(dist < 10 ? Theme.red : (dist < 20 ? Theme.amber : Theme.green))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill((dist < 10 ? Theme.red : (dist < 20 ? Theme.amber : Theme.green)).opacity(0.14))
                            )
                    }
                }
            }

            // Tab Content
            if middleTab == .orderbook {
                MicroOrderBookView(orderBook: model.symbolOrderBook, isLoading: model.isOrderBookLoading, showCardContainer: false)
            } else {
                positionRiskCockpit
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.cardFill)
                .shadow(color: Color.black.opacity(0.025), radius: 2, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
        )
    }

    private var positionRiskCockpit: some View {
        VStack(spacing: 6) {
            if let pos = position {
                // 2x2 Grid of Clean Metrics
                HStack(spacing: 6) {
                    riskCardItem(title: "开仓均价", value: Fmt.price(pos.entryPrice), sub: "USDT", color: Theme.text)
                    riskCardItem(title: "持仓数量", value: Fmt.qty(pos.quantity), sub: "名义 \(Fmt.compactMoney(pos.notional))", color: Theme.text)
                }

                HStack(spacing: 6) {
                    riskCardItem(
                        title: "预估强平",
                        value: pos.liquidationPrice > 0 && pos.liquidationPrice < 1e12 ? Fmt.price(pos.liquidationPrice) : "无风险",
                        sub: pos.liquidationPrice > 0 && pos.liquidationPrice < 1e12 ? "距强平 \(String(format: "%.1f%%", pos.liquidationDistancePct ?? 0))" : "安全",
                        color: liqColor
                    )
                    riskCardItem(title: "占用保证金", value: Fmt.money(pos.initialMargin), sub: "USDT", color: Theme.text)
                }

                // Bottom Buffer Analysis Bar
                if pos.liquidationPrice > 0 && pos.liquidationPrice < 1e12 {
                    let diff = abs(pos.markPrice - pos.liquidationPrice)
                    let dir = pos.side == .long ? "下跌" : "上涨"
                    HStack(spacing: 4) {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.system(size: 8))
                            .foregroundColor(liqColor)
                        Text("强平缓冲")
                            .font(.system(size: 7.5, weight: .medium))
                            .foregroundColor(Theme.dim)
                        Spacer()
                        Text("还差\(dir) \(Fmt.price(diff)) USDT 触发强平")
                            .font(.system(size: 8, weight: .semibold, design: .monospaced).monospacedDigit())
                            .foregroundColor(liqColor)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.controlFill.opacity(0.4)))
                }
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "shield.slash")
                        .font(.system(size: 16))
                        .foregroundColor(Theme.dim)
                    Text("当前未持有该币种合约仓位")
                        .font(.system(size: 9))
                        .foregroundColor(Theme.dim)
                }
                .frame(height: 90)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func riskCardItem(title: String, value: String, sub: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(title)
                .font(.system(size: 7.5))
                .foregroundColor(Theme.dim)

            if model.settings.privacyMode && (title.contains("数量") || title.contains("保证金")) {
                Text("••••")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced).monospacedDigit())
                    .foregroundColor(color)
            } else {
                Text(value)
                    .font(.system(size: 11, weight: .bold, design: .monospaced).monospacedDigit())
                    .foregroundColor(color)
                    .lineLimit(1)
            }

            Text(sub)
                .font(.system(size: 7, design: .monospaced))
                .foregroundColor(Theme.dim.opacity(0.85))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 5.5)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Theme.controlFill.opacity(0.4))
        )
    }

    // MARK: - Trading Section (可独立开启/折叠的交易控制台)

    private var tradingSection: some View {
        VStack(spacing: 6) {
            if position == nil {
                // When watching a custom symbol without position: Clean, informative footer
                HStack(spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            model.toggleWatchlist(symbol)
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: model.isWatched(symbol) ? "star.fill" : "star")
                                .font(.system(size: 8))
                                .foregroundColor(model.isWatched(symbol) ? Theme.amber : Theme.sub)
                            Text(model.isWatched(symbol) ? "已在自选关注" : "加入自选关注")
                                .font(.system(size: 8.5, weight: .medium))
                                .foregroundColor(Theme.sub)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(Theme.controlFill))
                    }
                    .buttonStyle(.plain)
                    .help("将 \(symbol) 加入自选盯盘列表")

                    Spacer()

                    externalTerminalLink
                }
                .padding(.horizontal, 2)
                .padding(.top, 2)
            } else if !model.settings.enableQuickTrading {
                // When Quick Trading is disabled: Clean, compact footer
                HStack(spacing: 6) {
                    Button {
                        showEnableTradingDialog = true
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "bolt")
                                .font(.system(size: 8))
                                .foregroundColor(Theme.sub)
                            Text("开启快捷平仓")
                                .font(.system(size: 8.5, weight: .medium))
                                .foregroundColor(Theme.sub)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(Theme.controlFill))
                    }
                    .buttonStyle(.plain)
                    .help("点击开启快捷平仓与止盈止损控制台")

                    Spacer()

                    externalTerminalLink
                }
                .padding(.horizontal, 2)
                .padding(.top, 2)
            } else {
                // When Quick Trading is enabled: Collapsible Drawer
                if model.isTradingDrawerExpanded {
                    VStack(spacing: 6) {
                        tradingActionCard

                        HStack {
                            Spacer()
                            externalTerminalLink
                            Spacer()
                        }
                        .padding(.top, 2)
                    }
                } else {
                    HStack(spacing: 6) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                model.isTradingDrawerExpanded = true
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 8))
                                    .foregroundColor(Theme.amber)
                                Text("快捷平仓 / 止盈止损")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundColor(Theme.text)
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 7.5, weight: .bold))
                                    .foregroundColor(Theme.dim)
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 22)
                            .background(Capsule().fill(Theme.controlFill))
                            .overlay(Capsule().strokeBorder(Theme.cardBorder, lineWidth: 0.6))
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        externalTerminalLink
                    }
                    .padding(.horizontal, 2)
                    .padding(.top, 2)
                }
            }
        }
    }

    private var externalTerminalLink: some View {
        Button {
            openTradeURL(symbol: symbol)
        } label: {
            HStack(spacing: 2.5) {
                Text("在 \(model.settings.exchange.displayName) 打开完整交易终端")
                    .font(.system(size: 8))
                    .foregroundColor(Theme.dim)
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 7))
                    .foregroundColor(Theme.dim)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Trading Action Card (快捷平仓与止盈止损控制台)

    private var tradingActionCard: some View {
        VStack(spacing: 7) {
            // 1. Integrated Header: Tab Switcher (Left) + Subtle Collapse Button (Right)
            HStack(alignment: .center) {
                // Segmented Tabs
                HStack(spacing: 2) {
                    ForEach(TradeTab.allCases) { tab in
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                activeTradeTab = tab
                            }
                        } label: {
                            Text(tab.rawValue)
                                .font(.system(size: 9, weight: activeTradeTab == tab ? .bold : .medium))
                                .foregroundColor(activeTradeTab == tab ? Theme.text : Theme.dim)
                                .padding(.horizontal, 9)
                                .frame(height: 20)
                                .background {
                                    if activeTradeTab == tab {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(Theme.selectedFill)
                                            .shadow(color: Color.black.opacity(0.04), radius: 1, y: 0.5)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.controlFill))

                Spacer()

                // Integrated Collapse Button
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        model.isTradingDrawerExpanded = false
                    }
                } label: {
                    HStack(spacing: 2.5) {
                        Text("收起")
                            .font(.system(size: 8))
                            .foregroundColor(Theme.dim)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundColor(Theme.dim)
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 20)
                    .background(Capsule().fill(Theme.controlFill.opacity(0.7)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("收起快捷交易控制台")
            }

            // Tab Content
            if let pos = position {
                if activeTradeTab == .close {
                    quickCloseView(pos: pos)
                } else {
                    tpslSetupView(pos: pos)
                }
            } else {
                noPositionView
            }

            // Feedback Alert Banner
            if let feedback = tradeFeedbackMessage {
                HStack(spacing: 5) {
                    Image(systemName: isTradeSuccess ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundColor(isTradeSuccess ? Theme.green : Theme.amber)
                        .font(.system(size: 10))

                    Text(feedback)
                        .font(.system(size: 8.5))
                        .foregroundColor(Theme.text)
                        .lineLimit(2)

                    Spacer(minLength: 4)

                    Button {
                        tradeFeedbackMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundColor(Theme.dim)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill((isTradeSuccess ? Theme.green : Theme.amber).opacity(0.12))
                )
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.cardFill)
                .shadow(color: Color.black.opacity(0.025), radius: 2, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
        )
    }

    private func quickCloseView(pos: Position) -> some View {
        let closeQty = pos.quantity * (closePercent / 100.0)
        let freedMargin = pos.initialMargin * (closePercent / 100.0)
        let estPnL = pos.unrealizedPnL * (closePercent / 100.0)
        let isFullClose = closePercent >= 99.5

        return VStack(spacing: 6.5) {
            // Row 1: Fused Header (Title + Quick Presets + Percentage Readout)
            HStack(alignment: .center, spacing: 4) {
                Text("平仓比例")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundColor(Theme.dim)

                Spacer(minLength: 4)

                HStack(spacing: 3) {
                    ForEach([25.0, 50.0, 75.0, 100.0], id: \.self) { pct in
                        Button {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                closePercent = pct
                                if pct < 99.5 {
                                    confirmCloseAll = false
                                }
                            }
                        } label: {
                            Text(pct == 100.0 ? "全平" : "\(Int(pct))%")
                                .font(.system(size: 8, weight: closePercent == pct ? .bold : .medium))
                                .foregroundColor(closePercent == pct ? Theme.text : Theme.dim)
                                .padding(.horizontal, 6)
                                .frame(height: 17)
                                .background {
                                    if closePercent == pct {
                                        Capsule()
                                            .fill(Theme.selectedFill)
                                            .overlay(Capsule().strokeBorder(Theme.controlStroke, lineWidth: 0.6))
                                    } else {
                                        Capsule().fill(Theme.controlFill.opacity(0.65))
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text(isFullClose ? "100%" : "\(Int(closePercent))%")
                    .font(.system(size: 11, weight: .bold, design: .monospaced).monospacedDigit())
                    .foregroundColor(isFullClose ? Theme.amber : Theme.text)
                    .frame(minWidth: 32, alignment: .trailing)
            }

            // Row 2: Tactile Slider directly below
            ModernPercentageSlider(percentage: $closePercent)
                .frame(height: 14)

            // Row 3: Transparent Receipt Data Line (No Box, Pure Typography)
            HStack(spacing: 0) {
                HStack(spacing: 2.5) {
                    Text("减仓").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                    Text(Fmt.qty(closeQty))
                        .font(.system(size: 8, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundColor(Theme.sub)
                }

                Text("·")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(Theme.dim.opacity(0.45))
                    .padding(.horizontal, 5)

                HStack(spacing: 2.5) {
                    Text("释放").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                    Text(model.settings.privacyMode ? "••••" : "$\(Fmt.money(freedMargin))")
                        .font(.system(size: 8, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundColor(Theme.sub)
                }

                Spacer(minLength: 4)

                HStack(spacing: 2.5) {
                    Text("预估").font(.system(size: 7.5)).foregroundColor(Theme.dim)
                    Text(model.settings.privacyMode ? "••••" : "\(Fmt.money(estPnL, signed: true)) USDT")
                        .font(.system(size: 8, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundColor(estPnL >= 0 ? Theme.green : Theme.red)
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 1)

            // Row 4: Mode Switcher & Execution CTA
            HStack(spacing: 5) {
                // Order Mode Switcher (市价 / 限价)
                HStack(spacing: 1.5) {
                    ForEach(CloseMode.allCases) { mode in
                        Button {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                closeMode = mode
                            }
                        } label: {
                            Text(mode.rawValue)
                                .font(.system(size: 8.5, weight: closeMode == mode ? .bold : .medium))
                                .foregroundColor(closeMode == mode ? Theme.text : Theme.dim)
                                .padding(.horizontal, 8)
                                .frame(height: 25)
                                .background {
                                    if closeMode == mode {
                                        RoundedRectangle(cornerRadius: 4).fill(Theme.selectedFill)
                                            .shadow(color: Color.black.opacity(0.04), radius: 1, y: 0.5)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(1.5)
                .background(RoundedRectangle(cornerRadius: 5).fill(Theme.controlFill))

                // Primary Action Button
                Button {
                    if isFullClose && !confirmCloseAll {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            confirmCloseAll = true
                        }
                        Task {
                            try? await Task.sleep(nanoseconds: 3_500_000_000)
                            await MainActor.run {
                                withAnimation { confirmCloseAll = false }
                            }
                        }
                    } else {
                        executeClose(pos: pos, qty: isFullClose ? pos.quantity : closeQty)
                    }
                } label: {
                    HStack(spacing: 3.5) {
                        if isSubmittingTrade {
                            ProgressView().controlSize(.small).scaleEffect(0.55)
                        }
                        Text(confirmCloseAll
                             ? "确认全平？再次点击执行"
                             : (isFullClose ? "市价全平 (100%)" : "\(closeMode.rawValue)平仓 \(Int(closePercent))%"))
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 27)
                    .background(
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                            .fill(confirmCloseAll ? Theme.red : Color.accentColor)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isSubmittingTrade)
            }
        }
    }

    private func tpslSetupView(pos: Position) -> some View {
        let isLong = pos.side == .long
        let tpPresets: [Double] = [10, 25, 50, 100, 200]
        let slPresets: [Double] = [-5, -10, -15, -20, -30]

        // Check if Stop Loss exceeds Liquidation price
        let slExceedsLiq: Bool = {
            guard let sl = stopLossPrice, pos.liquidationPrice > 0, pos.liquidationPrice < 1e12 else { return false }
            return isLong ? (sl <= pos.liquidationPrice) : (sl >= pos.liquidationPrice)
        }()

        return VStack(spacing: 5) {
            // 1. Take-Profit Presets
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("止盈目标 (ROE%)")
                        .font(.system(size: 8))
                        .foregroundColor(Theme.dim)
                    Spacer()
                    if let tp = takeProfitPrice, let roe = takeProfitROE {
                        Text("目标 \(Fmt.price(tp)) (+\(Int(roe))%)")
                            .font(.system(size: 8.5, weight: .semibold, design: .monospaced).monospacedDigit())
                            .foregroundColor(Theme.green)
                    }
                }

                HStack(spacing: 3.5) {
                    ForEach(tpPresets, id: \.self) { roe in
                        Button {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                if takeProfitROE == roe {
                                    takeProfitROE = nil
                                    takeProfitPrice = nil
                                } else {
                                    takeProfitROE = roe
                                    takeProfitPrice = TPSLPlan.calculatePrice(entryPrice: pos.entryPrice, leverage: pos.leverage, isLong: isLong, targetROE: roe)
                                }
                            }
                        } label: {
                            Text("+\(Int(roe))%")
                                .font(.system(size: 8, weight: takeProfitROE == roe ? .bold : .medium))
                                .foregroundColor(takeProfitROE == roe ? Theme.green : Theme.sub)
                                .frame(maxWidth: .infinity)
                                .frame(height: 18)
                                .background {
                                    if takeProfitROE == roe {
                                        Capsule()
                                            .fill(Theme.green.opacity(0.16))
                                            .overlay(Capsule().strokeBorder(Theme.green.opacity(0.6), lineWidth: 0.6))
                                    } else {
                                        Capsule().fill(Theme.controlFill)
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 2. Stop-Loss Presets
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("止损目标 (ROE%)")
                        .font(.system(size: 8))
                        .foregroundColor(Theme.dim)
                    Spacer()
                    if let sl = stopLossPrice, let roe = stopLossROE {
                        HStack(spacing: 3) {
                            if slExceedsLiq {
                                Text("超强平价")
                                    .font(.system(size: 7.5, weight: .bold))
                                    .foregroundColor(Theme.red)
                            }
                            Text("目标 \(Fmt.price(sl)) (\(Int(roe))%)")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced).monospacedDigit())
                                .foregroundColor(Theme.red)
                        }
                    }
                }

                HStack(spacing: 3.5) {
                    ForEach(slPresets, id: \.self) { roe in
                        Button {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                if stopLossROE == roe {
                                    stopLossROE = nil
                                    stopLossPrice = nil
                                } else {
                                    stopLossROE = roe
                                    stopLossPrice = TPSLPlan.calculatePrice(entryPrice: pos.entryPrice, leverage: pos.leverage, isLong: isLong, targetROE: roe)
                                }
                            }
                        } label: {
                            Text("\(Int(roe))%")
                                .font(.system(size: 8, weight: stopLossROE == roe ? .bold : .medium))
                                .foregroundColor(stopLossROE == roe ? Theme.red : Theme.sub)
                                .frame(maxWidth: .infinity)
                                .frame(height: 18)
                                .background {
                                    if stopLossROE == roe {
                                        Capsule()
                                            .fill(Theme.red.opacity(0.16))
                                            .overlay(Capsule().strokeBorder(Theme.red.opacity(0.6), lineWidth: 0.6))
                                    } else {
                                        Capsule().fill(Theme.controlFill)
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 3. Execution Action Buttons
            HStack(spacing: 6) {
                if takeProfitPrice != nil || stopLossPrice != nil {
                    Button {
                        withAnimation(.easeInOut(duration: 0.12)) {
                            takeProfitPrice = nil
                            takeProfitROE = nil
                            stopLossPrice = nil
                            stopLossROE = nil
                        }
                    } label: {
                        Text("清除预设")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundColor(Theme.dim)
                            .frame(width: 60)
                            .frame(height: 25)
                            .background(Capsule().fill(Theme.controlFill).overlay(Capsule().strokeBorder(Theme.controlStroke, lineWidth: 0.6)))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    executeTPSL(pos: pos)
                } label: {
                    HStack(spacing: 3) {
                        if isSubmittingTrade {
                            ProgressView().controlSize(.small).scaleEffect(0.55)
                        }
                        Text("下达止盈止损条件单")
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundColor((takeProfitPrice != nil || stopLossPrice != nil) ? .white : Theme.dim)
                    .frame(maxWidth: .infinity)
                    .frame(height: 25)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill((takeProfitPrice != nil || stopLossPrice != nil) ? Color.accentColor : Theme.controlFill.opacity(0.8))
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isSubmittingTrade || (takeProfitPrice == nil && stopLossPrice == nil))
            }
        }
    }

    private var noPositionView: some View {
        VStack(spacing: 6) {
            Text("当前未持有 \(displaySymbol) 仓位")
                .font(.system(size: 9.5))
                .foregroundColor(Theme.dim)

            Button {
                if let url = URL(string: "https://www.binance.com/zh-CN/futures/\(symbol)") {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                Text("前往交易所开仓交易")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(Color.accentColor)
            }
            .buttonStyle(.plain)
        }
        .frame(height: 50)
        .frame(maxWidth: .infinity)
    }

    private func executeClose(pos: Position, qty: Double) {
        isSubmittingTrade = true
        tradeFeedbackMessage = nil
        confirmCloseAll = false
        Task {
            let (ok, msg) = await model.closePosition(
                symbol: pos.symbol,
                side: pos.side,
                quantity: qty,
                isMarket: closeMode == .market
            )
            await MainActor.run {
                self.isSubmittingTrade = false
                self.isTradeSuccess = ok
                self.tradeFeedbackMessage = msg
            }
        }
    }

    private func executeTPSL(pos: Position) {
        isSubmittingTrade = true
        tradeFeedbackMessage = nil
        Task {
            let (ok, msg) = await model.setTPSL(
                symbol: pos.symbol,
                position: pos,
                tpPrice: takeProfitPrice,
                slPrice: stopLossPrice
            )
            await MainActor.run {
                self.isSubmittingTrade = false
                self.isTradeSuccess = ok
                self.tradeFeedbackMessage = msg
            }
        }
    }

    // MARK: - Helpers

    private var displaySymbol: String {
        position?.displaySymbol ?? symbol
    }

    private var symbolFullName: String {
        if symbol.contains("-") {
            return "\(model.settings.exchange.displayName) · \(symbol)"
        } else {
            return "\(model.settings.exchange.displayName) · \(symbol) 永续合约"
        }
    }

    private var pnlColor: Color {
        guard let pos = position else { return Theme.dim }
        return pos.unrealizedPnL >= 0 ? Theme.green : Theme.red
    }

    private var liqColor: Color {
        guard let dist = position?.liquidationDistancePct else { return Theme.dim }
        if dist < 10 { return Theme.red }
        if dist < 20 { return Theme.amber }
        return Theme.dim
    }

    private var distanceStatusText: String {
        guard let dist = position?.liquidationDistancePct else { return "安全" }
        if dist < 10 { return "极高风险" }
        if dist < 20 { return "注意" }
        return "安全"
    }

    private func openTradeURL(symbol: String) {
        let isTestnet = model.settings.testnet
        let isOKX = model.settings.exchange == .okx
        let urlString: String
        if isOKX {
            let sym = symbol.lowercased()
            urlString = isTestnet ? "https://www.okx.com/zh-hans/trade-swap/\(sym)?demo=1" : "https://www.okx.com/zh-hans/trade-swap/\(sym)"
        } else {
            urlString = isTestnet ? "https://testnet.binancefuture.com/en/futures/\(symbol)" : "https://www.binance.com/zh-CN/futures/\(symbol)"
        }
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    private func openTradeURL(for pos: Position) {
        openTradeURL(symbol: pos.symbol)
    }

    private func copyPositionInfo(_ pos: Position) {
        let sideText = pos.side == .long ? "多" : "空"
        let pnlText = Fmt.money(pos.unrealizedPnL, signed: true)
        let roeText = Fmt.roe(pos.roe)
        let info = """
        【\(model.settings.exchange.displayName)合约】\(pos.displaySymbol) \(sideText) \(pos.leverage)x
        数量: \(Fmt.qty(pos.quantity)) | 均价: \(Fmt.price(pos.entryPrice)) | 标记价: \(Fmt.price(pos.markPrice))
        浮盈: \(pnlText) USDT (\(roeText))
        强平价: \(Fmt.price(pos.liquidationPrice))
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(info, forType: .string)
    }
}

// MARK: - Symbol KLine Plot View

struct SymbolKLinePlot: View {
    let prices: [Double]
    let entryPrice: Double
    let isLong: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let minP = prices.min() ?? 0
            let maxP = prices.max() ?? 1
            let range = max(0.000001, maxP - minP)

            let points: [CGPoint] = prices.enumerated().map { idx, val in
                let x = CGFloat(idx) / CGFloat(max(1, prices.count - 1)) * w
                let y = h - CGFloat((val - minP) / range) * (h - 16) - 8
                return CGPoint(x: x, y: y)
            }

            let entryY: CGFloat? = {
                guard entryPrice >= minP && entryPrice <= maxP else { return nil }
                return h - CGFloat((entryPrice - minP) / range) * (h - 16) - 8
            }()

            ZStack(alignment: .topLeading) {
                // Background Area
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: CGPoint(x: first.x, y: h))
                    p.addLine(to: first)
                    for pt in points.dropFirst() { p.addLine(to: pt) }
                    p.addLine(to: CGPoint(x: points.last?.x ?? w, y: h))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Theme.blue.opacity(0.12), Theme.blue.opacity(0.01)],
                                     startPoint: .top, endPoint: .bottom))

                // Price line
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: first)
                    for pt in points.dropFirst() { p.addLine(to: pt) }
                }
                .stroke(Theme.blue, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))

                // Entry Price Baseline (if within visible range)
                if let entryY {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: entryY))
                        p.addLine(to: CGPoint(x: w, y: entryY))
                    }
                    .stroke(Theme.amber, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                    Text("开仓均价")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(Theme.amber)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.cardFill).overlay(Capsule().strokeBorder(Theme.amber, lineWidth: 0.6)))
                        .position(x: w - 32, y: max(8, entryY - 8))
                }

                // Endpoint Dot
                if let last = points.last {
                    Circle()
                        .fill(Theme.blue)
                        .frame(width: 5, height: 5)
                        .position(last)
                }
            }
        }
    }
}

// MARK: - Funding Countdown Text

struct FundingCountdownText: View {
    let targetTime: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
            if let targetTime {
                let diff = targetTime.timeIntervalSince(timeline.date)
                if diff > 0 {
                    let totalSec = Int(diff)
                    let h = totalSec / 3600
                    let m = (totalSec % 3600) / 60
                    let s = totalSec % 60
                    let timeStr = String(format: "%02d:%02d:%02d", h, m, s)
                    let isUrgent = diff < 900
                    HStack(spacing: 2) {
                        Image(systemName: "clock")
                            .font(.system(size: 7))
                            .foregroundColor(isUrgent ? Theme.amber : Theme.dim)
                        Text(timeStr)
                            .font(.system(size: 8, weight: isUrgent ? .bold : .medium, design: .monospaced))
                            .foregroundColor(isUrgent ? Theme.amber : Theme.sub)
                    }
                    .fixedSize()
                    .help("资金费率结算倒计时: \(timeStr)")
                } else {
                    Text("结算中…")
                        .font(.system(size: 8))
                        .foregroundColor(Theme.amber)
                        .fixedSize()
                }
            } else {
                Text("8h 结算")
                    .font(.system(size: 8))
                    .foregroundColor(Theme.dim)
                    .fixedSize()
            }
        }
    }
}

// MARK: - Modern Percentage Slider (平滑触感百分比滑杆)

struct ModernPercentageSlider: View {
    @Binding var percentage: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let progress = max(0.01, min(1.0, CGFloat(percentage / 100.0)))
            let knobSize: CGFloat = 12
            let knobX = progress * (w - knobSize) + knobSize / 2

            ZStack(alignment: .leading) {
                // Background Track
                Capsule()
                    .fill(Theme.controlFill)
                    .frame(height: 4)

                // Filled Active Track (Unified Accent)
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(4, progress * w), height: 4)

                // Tactile Knob
                Circle()
                    .fill(Color.white)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: Color.black.opacity(0.18), radius: 1.5, x: 0, y: 0.8)
                    .overlay(
                        Circle()
                            .strokeBorder(Theme.cardBorder, lineWidth: 0.7)
                    )
                    .position(x: knobX, y: h / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        let locationX = max(0, min(w, val.location.x))
                        let ratio = max(0.01, min(1.0, locationX / w))
                        percentage = round(Double(ratio * 100))
                    }
            )
        }
        .frame(height: 14)
    }
}

// MARK: - Candlestick Chart View (原生微型蜡烛图 + 成交量柱)

struct CandlestickChartView: View {
    let candles: [CandleBar]
    let entryPrice: Double
    let liquidationPrice: Double
    let isLong: Bool
    let showMA: Bool
    let takeProfitPrice: Double?
    let stopLossPrice: Double?
    @Binding var hoveredCandle: CandleBar?

    private func computeBounds() -> (paddedMin: Double, paddedMax: Double, totalRange: Double, cMin: Double, cMax: Double, ma7: [Double?], ma25: [Double?]) {
        let ma7 = showMA ? CandleBar.computeSMA(candles: candles, period: 7) : []
        let ma25 = showMA ? CandleBar.computeSMA(candles: candles, period: 25) : []

        let candleHighs = candles.map(\.high)
        let candleLows = candles.map(\.low)
        let cMin = candleLows.min() ?? 0
        let cMax = candleHighs.max() ?? 1

        var boundsMin = cMin
        var boundsMax = cMax

        if showMA {
            for val in (ma7 + ma25).compactMap({ $0 }) {
                if val > 0 {
                    boundsMin = min(boundsMin, val)
                    boundsMax = max(boundsMax, val)
                }
            }
        }

        // Comfortable proportional padding
        let cRange = max(0.000001, boundsMax - boundsMin)
        let pad = cRange * 0.08
        let paddedMin = max(0, boundsMin - pad)
        let paddedMax = boundsMax + pad * 1.15
        let totalRange = max(0.000001, paddedMax - paddedMin)
        return (paddedMin, paddedMax, totalRange, cMin, cMax, ma7, ma25)
    }

    var body: some View {
        let bounds = computeBounds()
        let paddedMin = bounds.paddedMin
        let paddedMax = bounds.paddedMax
        let totalRange = bounds.totalRange
        let cMin = bounds.cMin
        let cMax = bounds.cMax
        let ma7Values = bounds.ma7
        let ma25Values = bounds.ma25

        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            let priceAreaHeight = h * 0.77
            let volAreaHeight = h * 0.19

            let maxVol = candles.map(\.volume).max() ?? 1
            let safeMaxVol = maxVol > 0 ? maxVol : 1

            let labelWidth: CGFloat = 52
            let labelX = w - labelWidth / 2
            let chartPlotWidth = max(40, w - labelWidth)

            let count = candles.count
            let spacing = chartPlotWidth / CGFloat(max(1, count))
            let barWidth = max(1.0, min(14.0, spacing * 0.72))
            let wickWidth: CGFloat = max(1.0, min(1.8, barWidth * 0.16))

            let curY: CGFloat? = {
                guard let last = candles.last else { return nil }
                return priceAreaHeight - CGFloat((last.close - paddedMin) / totalRange) * priceAreaHeight
            }()

            let gridLevels: [(price: Double, yRatio: CGFloat)] = [
                (paddedMax, 0.06),
                (paddedMin + totalRange * 0.66, 0.36),
                (paddedMin + totalRange * 0.33, 0.67),
                (paddedMin, 0.94)
            ]

            ZStack(alignment: .topLeading) {
                // High-Performance Metal-Accelerated Canvas for all K-line and Volume rendering
                Canvas { context, size in
                    // 1. Grid Lines
                    for level in gridLevels {
                        let y = priceAreaHeight * level.yRatio
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: chartPlotWidth, y: y))
                        context.stroke(p, with: .color(Theme.controlStroke.opacity(0.25)), style: StrokeStyle(lineWidth: 0.5, dash: [4, 4]))
                    }

                    // Separation line between price area and volume area
                    var sep = Path()
                    sep.move(to: CGPoint(x: 0, y: priceAreaHeight + 1.5))
                    sep.addLine(to: CGPoint(x: chartPlotWidth, y: priceAreaHeight + 1.5))
                    context.stroke(sep, with: .color(Theme.controlStroke.opacity(0.35)), lineWidth: 0.5)

                    // 2. Baselines (Entry, Liq, TP, SL)
                    if entryPrice >= paddedMin && entryPrice <= paddedMax {
                        let y = priceAreaHeight - CGFloat((entryPrice - paddedMin) / totalRange) * priceAreaHeight
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: max(0, chartPlotWidth - 3), y: y))
                        context.stroke(p, with: .color(Theme.amber), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    }

                    if liquidationPrice >= paddedMin && liquidationPrice <= paddedMax && liquidationPrice < 1e12 {
                        let y = priceAreaHeight - CGFloat((liquidationPrice - paddedMin) / totalRange) * priceAreaHeight
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: max(0, chartPlotWidth - 3), y: y))
                        context.stroke(p, with: .color(Theme.red), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    }

                    if let tp = takeProfitPrice, tp >= paddedMin && tp <= paddedMax {
                        let y = priceAreaHeight - CGFloat((tp - paddedMin) / totalRange) * priceAreaHeight
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: max(0, chartPlotWidth - 3), y: y))
                        context.stroke(p, with: .color(Theme.green), style: StrokeStyle(lineWidth: 1.1, dash: [3, 2]))
                    }

                    if let sl = stopLossPrice, sl >= paddedMin && sl <= paddedMax {
                        let y = priceAreaHeight - CGFloat((sl - paddedMin) / totalRange) * priceAreaHeight
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: max(0, chartPlotWidth - 3), y: y))
                        context.stroke(p, with: .color(Theme.red), style: StrokeStyle(lineWidth: 1.1, dash: [3, 2]))
                    }

                    // 3. Batched Candlesticks (Wicks, Bodies, Volumes)
                    var upWicks = Path()
                    var downWicks = Path()
                    var upBodies = Path()
                    var downBodies = Path()
                    var upVols = Path()
                    var downVols = Path()

                    let corner = max(0.5, min(1.8, barWidth * 0.12))

                    for (idx, candle) in candles.enumerated() {
                        let cx = CGFloat(idx) * spacing + spacing / 2
                        let isUp = candle.isUp

                        let highY = priceAreaHeight - CGFloat((candle.high - paddedMin) / totalRange) * priceAreaHeight
                        let lowY = priceAreaHeight - CGFloat((candle.low - paddedMin) / totalRange) * priceAreaHeight
                        let openY = priceAreaHeight - CGFloat((candle.open - paddedMin) / totalRange) * priceAreaHeight
                        let closeY = priceAreaHeight - CGFloat((candle.close - paddedMin) / totalRange) * priceAreaHeight

                        let bodyTop = min(openY, closeY)
                        let bodyHeight = max(1.5, abs(openY - closeY))
                        let bodyRect = CGRect(x: cx - barWidth / 2, y: bodyTop, width: barWidth, height: bodyHeight)

                        let vHeight = max(1.5, CGFloat(candle.volume / safeMaxVol) * volAreaHeight)
                        let volRect = CGRect(x: cx - barWidth / 2, y: h - vHeight, width: barWidth, height: vHeight)

                        if isUp {
                            upWicks.move(to: CGPoint(x: cx, y: highY))
                            upWicks.addLine(to: CGPoint(x: cx, y: lowY))
                            upBodies.addRoundedRect(in: bodyRect, cornerSize: CGSize(width: corner, height: corner))
                            upVols.addRoundedRect(in: volRect, cornerSize: CGSize(width: 0.5, height: 0.5))
                        } else {
                            downWicks.move(to: CGPoint(x: cx, y: highY))
                            downWicks.addLine(to: CGPoint(x: cx, y: lowY))
                            downBodies.addRoundedRect(in: bodyRect, cornerSize: CGSize(width: corner, height: corner))
                            downVols.addRoundedRect(in: volRect, cornerSize: CGSize(width: 0.5, height: 0.5))
                        }
                    }

                    // Execute batch draw calls
                    context.stroke(upWicks, with: .color(Theme.green), lineWidth: wickWidth)
                    context.stroke(downWicks, with: .color(Theme.red), lineWidth: wickWidth)
                    context.fill(upBodies, with: .color(Theme.green))
                    context.fill(downBodies, with: .color(Theme.red))
                    context.fill(upVols, with: .color(Theme.green.opacity(0.35)))
                    context.fill(downVols, with: .color(Theme.red.opacity(0.35)))

                    // 4. Moving Averages
                    if showMA && !ma7Values.isEmpty {
                        var ma7Path = Path()
                        var started = false
                        for (idx, valOpt) in ma7Values.enumerated() {
                            guard let val = valOpt else { continue }
                            let x = CGFloat(idx) * spacing + spacing / 2
                            let y = priceAreaHeight - CGFloat((val - paddedMin) / totalRange) * priceAreaHeight
                            if !started {
                                ma7Path.move(to: CGPoint(x: x, y: y))
                                started = true
                            } else {
                                ma7Path.addLine(to: CGPoint(x: x, y: y))
                            }
                        }
                        context.stroke(ma7Path, with: .color(Color(hex: 0x38bdf8)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                    }

                    if showMA && !ma25Values.isEmpty {
                        var ma25Path = Path()
                        var started = false
                        for (idx, valOpt) in ma25Values.enumerated() {
                            guard let val = valOpt else { continue }
                            let x = CGFloat(idx) * spacing + spacing / 2
                            let y = priceAreaHeight - CGFloat((val - paddedMin) / totalRange) * priceAreaHeight
                            if !started {
                                ma25Path.move(to: CGPoint(x: x, y: y))
                                started = true
                            } else {
                                ma25Path.addLine(to: CGPoint(x: x, y: y))
                            }
                        }
                        context.stroke(ma25Path, with: .color(Color(hex: 0xfbbf24)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                    }

                    // 5. Live Market Price Dashed Pointer
                    if let lastCandle = candles.last {
                        let lastY = priceAreaHeight - CGFloat((lastCandle.close - paddedMin) / totalRange) * priceAreaHeight
                        let cursorColor = lastCandle.isUp ? Theme.green : Theme.red
                        var p = Path()
                        p.move(to: CGPoint(x: max(0, chartPlotWidth - 25), y: lastY))
                        p.addLine(to: CGPoint(x: chartPlotWidth, y: lastY))
                        context.stroke(p, with: .color(cursorColor.opacity(0.6)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 2]))
                    }

                    // 6. Crosshair Cursor & Dot
                    if let hovered = hoveredCandle,
                       let hoverIdx = candles.firstIndex(where: { $0.id == hovered.id }) {
                        let hx = CGFloat(hoverIdx) * spacing + spacing / 2
                        let hy = priceAreaHeight - CGFloat((hovered.close - paddedMin) / totalRange) * priceAreaHeight

                        var cross = Path()
                        cross.move(to: CGPoint(x: hx, y: 0))
                        cross.addLine(to: CGPoint(x: hx, y: h))
                        cross.move(to: CGPoint(x: 0, y: hy))
                        cross.addLine(to: CGPoint(x: chartPlotWidth, y: hy))
                        context.stroke(cross, with: .color(Theme.text.opacity(0.35)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))

                        let dotRect = CGRect(x: hx - 2.5, y: hy - 2.5, width: 5, height: 5)
                        context.fill(Path(ellipseIn: dotRect), with: .color(hovered.isUp ? Theme.green : Theme.red))
                    }
                }

                // Overlay Text Badges & Axis Labels
                Group {
                    // Grid Right Axis Price Labels
                    ForEach(gridLevels, id: \.price) { level in
                        let y = priceAreaHeight * level.yRatio
                        let isNearCursor = (curY != nil) && abs(y - curY!) < 11
                        if !isNearCursor {
                            Text(Fmt.price(level.price))
                                .font(.system(size: 6.5, design: .monospaced).monospacedDigit())
                                .foregroundColor(Theme.dim.opacity(0.70))
                                .position(x: labelX, y: max(5, min(priceAreaHeight - 5, y)))
                        }
                    }

                    // Entry Price Badge
                    if entryPrice >= paddedMin && entryPrice <= paddedMax {
                        let y = priceAreaHeight - CGFloat((entryPrice - paddedMin) / totalRange) * priceAreaHeight
                        HStack(spacing: 1.5) {
                            Text("成本").font(.system(size: 6.5, weight: .bold))
                            Text(Fmt.price(entryPrice)).font(.system(size: 7, weight: .semibold, design: .monospaced).monospacedDigit())
                        }
                        .foregroundColor(Theme.amber)
                        .padding(.horizontal, 3)
                        .frame(height: 12)
                        .background(RoundedRectangle(cornerRadius: 2).fill(Theme.cardFill).overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.amber, lineWidth: 0.6)))
                        .position(x: labelX, y: max(6, min(priceAreaHeight - 6, y)))
                    } else if entryPrice > paddedMax {
                        HStack(spacing: 1.5) {
                            Image(systemName: "arrow.up").font(.system(size: 5.5, weight: .bold))
                            Text("成本").font(.system(size: 6.5, weight: .bold))
                            Text(Fmt.price(entryPrice)).font(.system(size: 7, weight: .semibold, design: .monospaced).monospacedDigit())
                        }
                        .foregroundColor(Theme.amber)
                        .padding(.horizontal, 3)
                        .frame(height: 12)
                        .background(RoundedRectangle(cornerRadius: 2).fill(Theme.cardFill).overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.amber.opacity(0.8), lineWidth: 0.6)))
                        .position(x: labelX, y: 7)
                    }

                    // Liquidation Price Badge
                    if liquidationPrice >= paddedMin && liquidationPrice <= paddedMax && liquidationPrice < 1e12 {
                        let y = priceAreaHeight - CGFloat((liquidationPrice - paddedMin) / totalRange) * priceAreaHeight
                        HStack(spacing: 1.5) {
                            Text("强平").font(.system(size: 6.5, weight: .bold))
                            Text(Fmt.price(liquidationPrice)).font(.system(size: 7, weight: .semibold, design: .monospaced).monospacedDigit())
                        }
                        .foregroundColor(Theme.red)
                        .padding(.horizontal, 3)
                        .frame(height: 12)
                        .background(RoundedRectangle(cornerRadius: 2).fill(Theme.cardFill).overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.red, lineWidth: 0.6)))
                        .position(x: labelX, y: max(6, min(priceAreaHeight - 6, y)))
                    }

                    // Take Profit Badge
                    if let tp = takeProfitPrice {
                        if tp >= paddedMin && tp <= paddedMax {
                            let y = priceAreaHeight - CGFloat((tp - paddedMin) / totalRange) * priceAreaHeight
                            HStack(spacing: 1.5) {
                                Text("止盈").font(.system(size: 6.5, weight: .bold))
                                Text(Fmt.price(tp)).font(.system(size: 7, weight: .semibold, design: .monospaced).monospacedDigit())
                            }
                            .foregroundColor(Theme.green)
                            .padding(.horizontal, 3)
                            .frame(height: 12)
                            .background(RoundedRectangle(cornerRadius: 2).fill(Theme.cardFill).overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.green, lineWidth: 0.6)))
                            .position(x: labelX, y: max(6, min(priceAreaHeight - 6, y)))
                        } else if tp > paddedMax {
                            HStack(spacing: 1.5) {
                                Image(systemName: "arrow.up").font(.system(size: 5.5, weight: .bold))
                                Text("止盈").font(.system(size: 6.5, weight: .bold))
                                Text(Fmt.price(tp)).font(.system(size: 7, weight: .semibold, design: .monospaced).monospacedDigit())
                            }
                            .foregroundColor(Theme.green)
                            .padding(.horizontal, 3)
                            .frame(height: 12)
                            .background(RoundedRectangle(cornerRadius: 2).fill(Theme.cardFill).overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.green.opacity(0.8), lineWidth: 0.6)))
                            .position(x: labelX, y: 7)
                        }
                    }

                    // Stop Loss Badge
                    if let sl = stopLossPrice {
                        if sl >= paddedMin && sl <= paddedMax {
                            let y = priceAreaHeight - CGFloat((sl - paddedMin) / totalRange) * priceAreaHeight
                            HStack(spacing: 1.5) {
                                Text("止损").font(.system(size: 6.5, weight: .bold))
                                Text(Fmt.price(sl)).font(.system(size: 7, weight: .semibold, design: .monospaced).monospacedDigit())
                            }
                            .foregroundColor(Theme.red)
                            .padding(.horizontal, 3)
                            .frame(height: 12)
                            .background(RoundedRectangle(cornerRadius: 2).fill(Theme.cardFill).overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.red, lineWidth: 0.6)))
                            .position(x: labelX, y: max(6, min(priceAreaHeight - 6, y)))
                        } else if sl < paddedMin {
                            HStack(spacing: 1.5) {
                                Image(systemName: "arrow.down").font(.system(size: 5.5, weight: .bold))
                                Text("止损").font(.system(size: 6.5, weight: .bold))
                                Text(Fmt.price(sl)).font(.system(size: 7, weight: .semibold, design: .monospaced).monospacedDigit())
                            }
                            .foregroundColor(Theme.red)
                            .padding(.horizontal, 3)
                            .frame(height: 12)
                            .background(RoundedRectangle(cornerRadius: 2).fill(Theme.cardFill).overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.red.opacity(0.8), lineWidth: 0.6)))
                            .position(x: labelX, y: priceAreaHeight - 7)
                        }
                    }

                    // Live Price Badge on Right Axis
                    if let lastCandle = candles.last {
                        let lastClose = lastCandle.close
                        let lastY = priceAreaHeight - CGFloat((lastClose - paddedMin) / totalRange) * priceAreaHeight
                        let cursorColor = lastCandle.isUp ? Theme.green : Theme.red

                        Text(Fmt.price(lastClose))
                            .font(.system(size: 7, weight: .bold, design: .monospaced).monospacedDigit())
                            .foregroundColor(.white)
                            .padding(.horizontal, 3)
                            .frame(height: 13)
                            .background(
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .fill(cursorColor)
                                    .shadow(color: cursorColor.opacity(0.25), radius: 1, y: 0.5)
                            )
                            .position(x: labelX, y: max(7, min(priceAreaHeight - 7, lastY)))
                    }

                    // High / Low Peak Labels
                    if let maxIdx = candles.firstIndex(where: { $0.high == cMax }),
                       let minIdx = candles.firstIndex(where: { $0.low == cMin }) {
                        let highX = CGFloat(maxIdx) * spacing + spacing / 2
                        let highY = priceAreaHeight - CGFloat((cMax - paddedMin) / totalRange) * priceAreaHeight
                        HStack(spacing: 1.5) {
                            Text("高").font(.system(size: 6.5)).foregroundColor(Theme.dim)
                            Text(Fmt.price(cMax)).font(.system(size: 7, weight: .semibold, design: .monospaced).monospacedDigit()).foregroundColor(Theme.sub)
                        }
                        .position(x: min(max(30, highX), chartPlotWidth - 30), y: max(6, highY - 7))

                        let lowX = CGFloat(minIdx) * spacing + spacing / 2
                        let lowY = priceAreaHeight - CGFloat((cMin - paddedMin) / totalRange) * priceAreaHeight
                        HStack(spacing: 1.5) {
                            Text("低").font(.system(size: 6.5)).foregroundColor(Theme.dim)
                            Text(Fmt.price(cMin)).font(.system(size: 7, weight: .semibold, design: .monospaced).monospacedDigit()).foregroundColor(Theme.sub)
                        }
                        .position(x: min(max(30, lowX), chartPlotWidth - 30), y: min(priceAreaHeight - 5, lowY + 7))
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                    let idx = min(candles.count - 1, max(0, Int(loc.x / spacing)))
                    if idx >= 0 && idx < candles.count {
                        hoveredCandle = candles[idx]
                    }
                case .ended:
                    hoveredCandle = nil
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        let x = val.location.x
                        let idx = min(candles.count - 1, max(0, Int(x / spacing)))
                        if idx >= 0 && idx < candles.count {
                            hoveredCandle = candles[idx]
                        }
                    }
                    .onEnded { _ in
                        hoveredCandle = nil
                    }
            )
        }
    }
}

// MARK: - Micro Orderbook View (微型买卖盘口深度梯子)

struct MicroOrderBookView: View {
    let orderBook: OrderBook?
    let isLoading: Bool
    var showCardContainer: Bool = true

    var body: some View {
        let content = VStack(spacing: 3) {
            // Header (only shown when standalone card container)
            if showCardContainer {
                HStack(spacing: 3) {
                    Image(systemName: "chart.bar.doc.horizontal")
                        .font(.system(size: 8.5))
                        .foregroundColor(Theme.sub)
                    Text("微型盘口 (Top \(orderBook?.bids.count ?? 5))")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(Theme.sub)
                    Spacer()
                    if isLoading && orderBook == nil {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.55)
                    } else if let ob = orderBook {
                        Text(ob.lastUpdated.formatted(date: .omitted, time: .standard))
                            .font(.system(size: 7.5, design: .monospaced))
                            .foregroundColor(Theme.dim.opacity(0.7))
                    }
                }
                .padding(.bottom, 1)
            }

            if let ob = orderBook, !ob.asks.isEmpty, !ob.bids.isEmpty {
                VStack(spacing: 2) {
                    // Asks (5 levels: Ask 5 at top down to Ask 1)
                    ForEach(ob.asks) { level in
                        orderBookRow(level: level, isBid: false)
                    }

                    // Spread Line
                    HStack(spacing: 4) {
                        Rectangle()
                            .fill(Theme.cardBorder)
                            .frame(height: 0.6)

                        if let spread = ob.spread {
                            HStack(spacing: 2.5) {
                                Text("价差")
                                    .font(.system(size: 7.5))
                                    .foregroundColor(Theme.dim)
                                Text(Fmt.price(spread))
                                    .font(.system(size: 8, weight: .semibold, design: .monospaced).monospacedDigit())
                                    .foregroundColor(Theme.sub)
                                if let rate = ob.spreadRate {
                                    Text(String(format: "(%.2f%%)", rate))
                                        .font(.system(size: 7.5, design: .monospaced).monospacedDigit())
                                        .foregroundColor(Theme.dim)
                                }
                            }
                            .lineLimit(1)
                            .fixedSize()
                        }

                        Rectangle()
                            .fill(Theme.cardBorder)
                            .frame(height: 0.6)
                    }
                    .padding(.vertical, 1.5)

                    // Bids (5 levels: Bid 1 down to Bid 5)
                    ForEach(ob.bids) { level in
                        orderBookRow(level: level, isBid: true)
                    }
                }
            } else {
                VStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.65)
                    Text("正在同步交易所盘口…")
                        .font(.system(size: 8.5))
                        .foregroundColor(Theme.dim)
                }
                .frame(height: 120)
                .frame(maxWidth: .infinity)
            }
        }

        if showCardContainer {
            content
                .padding(9)
                .background(
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .fill(Theme.cardFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
                )
        } else {
            content
        }
    }

    private func orderBookRow(level: OrderBookLevel, isBid: Bool) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .trailing) {
                // Subtle Depth Bar from right edge
                Rectangle()
                    .fill(isBid ? Theme.green.opacity(0.08) : Theme.red.opacity(0.08))
                    .frame(width: max(0, min(geo.size.width, geo.size.width * CGFloat(level.depthPercent))))

                // Row Text Content
                HStack(spacing: 4) {
                    Text(Fmt.price(level.price))
                        .font(.system(size: 8.5, weight: .medium, design: .monospaced).monospacedDigit())
                        .foregroundColor(isBid ? Theme.green : Theme.red)

                    Spacer()

                    Text(Fmt.compactTurnover(level.quantity))
                        .font(.system(size: 8, design: .monospaced).monospacedDigit())
                        .foregroundColor(Theme.sub)
                }
                .padding(.horizontal, 4)
            }
        }
        .frame(height: 13.5)
        .cornerRadius(2)
    }
}
