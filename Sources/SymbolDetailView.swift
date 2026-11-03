import SwiftUI
import AppKit

struct SymbolDetailView: View {
    let symbol: String
    @ObservedObject var model: AppModel
    let onBack: () -> Void

    @AppStorage("SymbolDetailRangeV1") private var selectedRangeRaw = ChartRange.hour24.rawValue
    @State private var hoverPoint: Double? = nil
    @State private var hoveredCandle: CandleBar? = nil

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
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    tickerRibbon
                    heroSection
                    chartCard
                    metricsGrid
                    riskAndLiquidationCard
                    actionFooter
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
        }
        .frame(width: WidgetMetrics.expandedWidth)
        .onAppear {
            model.refreshPositionSeriesIfNeeded(force: false)
            model.fetchSelectedTicker(symbol: symbol)
            model.fetchSymbolCandles(symbol: symbol)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .bold))
                    Text("持仓列表")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundColor(Theme.sub)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(Theme.controlFill))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("返回持仓概览（或按 ESC）")

            Spacer()

            if let position {
                IconButton(symbol: "arrow.up.forward.app", help: "在浏览器中打开交易终端") {
                    openTradeURL(for: position)
                }

                IconButton(symbol: "doc.on.doc", help: "复制仓位信息") {
                    copyPositionInfo(position)
                }
            }

            IconButton(symbol: model.settings.privacyMode ? "eye.slash" : "eye",
                       help: model.settings.privacyMode ? "显示金额" : "隐藏金额",
                       active: model.settings.privacyMode) {
                model.togglePrivacy()
            }

            IconButton(symbol: "xmark", help: "关闭详情") {
                onBack()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .frame(height: 38)
    }

    // MARK: - Ticker Ribbon (交易所级实时行情带)

    private var tickerRibbon: some View {
        let ticker = model.selectedTicker
        let currentMark = position?.markPrice ?? ticker?.markPrice ?? 0
        let lastPrice = (ticker?.lastPrice ?? 0) > 0 ? (ticker?.lastPrice ?? currentMark) : currentMark
        let changePct = ticker?.priceChangePercent24h ?? 0
        let changeAmt = ticker?.priceChange24h ?? 0
        let indexPrice = ticker?.indexPrice ?? (currentMark > 0 ? currentMark : 0)
        let basis = ticker?.basis ?? (indexPrice > 0 && lastPrice > 0 ? lastPrice - indexPrice : 0)
        let basisRate = ticker?.basisRate ?? (indexPrice > 0 && lastPrice > 0 ? (lastPrice - indexPrice) / indexPrice * 100 : 0)

        return VStack(spacing: 8) {
            // Upper: Price & 24h Stats
            HStack(alignment: .top, spacing: 10) {
                // Left: Last Price & 24h Change
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        AnimatedPriceText(value: lastPrice, enableTickFlash: true)
                            .font(.system(size: 21, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundColor(Theme.text)

                        if changePct != 0 {
                            HStack(spacing: 2) {
                                Image(systemName: changePct >= 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                                    .font(.system(size: 6.5))
                                Text(String(format: "%+.2f%%", changePct))
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                            }
                            .foregroundColor(changePct >= 0 ? Theme.green : Theme.red)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill((changePct >= 0 ? Theme.green : Theme.red).opacity(0.14))
                            )
                        }
                    }

                    if changeAmt != 0 {
                        let sign = changeAmt >= 0 ? "+" : "-"
                        Text("24h 涨跌: \(sign)\(Fmt.price(abs(changeAmt)))")
                            .font(.system(size: 8.5, design: .monospaced).monospacedDigit())
                            .foregroundColor(changeAmt >= 0 ? Theme.green.opacity(0.85) : Theme.red.opacity(0.85))
                    }
                }

                Spacer(minLength: 4)

                // Right: 24h High, Low & Turnover
                VStack(alignment: .trailing, spacing: 2) {
                    if let ticker, ticker.high24h > 0 {
                        HStack(spacing: 4) {
                            Text("24h高")
                                .font(.system(size: 8.5))
                                .foregroundColor(Theme.dim)
                            Text(Fmt.price(ticker.high24h))
                                .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundColor(Theme.sub)
                        }
                        HStack(spacing: 4) {
                            Text("24h低")
                                .font(.system(size: 8.5))
                                .foregroundColor(Theme.dim)
                            Text(Fmt.price(ticker.low24h))
                                .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundColor(Theme.sub)
                        }
                        if ticker.quoteVolume24h > 0 {
                            HStack(spacing: 4) {
                                Text("24h额")
                                    .font(.system(size: 8.5))
                                    .foregroundColor(Theme.dim)
                                Text("\(Fmt.compactTurnover(ticker.quoteVolume24h)) U")
                                    .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
                                    .foregroundColor(Theme.sub)
                            }
                        }
                    } else if model.isTickerLoading {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.65)
                    } else {
                        Text("24h 行情获取中…")
                            .font(.system(size: 9))
                            .foregroundColor(Theme.dim)
                    }
                }
            }

            Divider()
                .background(Theme.cardBorder)

            // Lower: Three-Price System (Mark, Index, Basis) & Funding Rate
            HStack(spacing: 8) {
                // Three-Price Items
                HStack(spacing: 7) {
                    HStack(spacing: 3) {
                        Text("标记")
                            .font(.system(size: 8.5))
                            .foregroundColor(Theme.dim)
                        Text(Fmt.price(currentMark))
                            .font(.system(size: 9, weight: .semibold, design: .monospaced).monospacedDigit())
                            .foregroundColor(Theme.sub)
                    }

                    if indexPrice > 0 {
                        HStack(spacing: 3) {
                            Text("指数")
                                .font(.system(size: 8.5))
                                .foregroundColor(Theme.dim)
                            Text(Fmt.price(indexPrice))
                                .font(.system(size: 9, weight: .medium, design: .monospaced).monospacedDigit())
                                .foregroundColor(Theme.dim)
                        }

                        HStack(spacing: 2) {
                            Text("基差")
                                .font(.system(size: 8.5))
                                .foregroundColor(Theme.dim)
                            let basisSign = basis >= 0 ? "+" : "-"
                            Text("\(basisSign)\(Fmt.price(abs(basis)))")
                                .font(.system(size: 8.5, design: .monospaced).monospacedDigit())
                                .foregroundColor(abs(basisRate) > 0.3 ? Theme.amber : Theme.dim)
                        }
                    }
                }

                Spacer(minLength: 4)

                // Funding Rate & Countdown
                HStack(spacing: 5) {
                    if let rate = ticker?.fundingRate {
                        Text(Fmt.fundingRate(rate))
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundColor(rate >= 0 ? Theme.amber : Theme.green)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill((rate >= 0 ? Theme.amber : Theme.green).opacity(0.12))
                            )
                    }

                    FundingCountdownText(targetTime: ticker?.nextFundingTime)
                }
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
        )
    }

    // MARK: - Hero Section (持仓盈亏状态)

    private var heroSection: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(displaySymbol)
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.text)

                    if let pos = position {
                        Text(pos.side == .long ? "多" : "空")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(pos.side == .long ? Theme.green : Theme.red)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill((pos.side == .long ? Theme.green : Theme.red).opacity(0.14))
                            )

                        Text("\(pos.leverage)x")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundColor(Theme.sub)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Theme.controlFill))

                        Text(pos.isolated ? "逐仓" : "全仓")
                            .font(.system(size: 8.5))
                            .foregroundColor(Theme.dim)
                    }
                }

                Text(symbolFullName)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(Theme.dim)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text("未实现盈亏")
                    .font(.system(size: 9.5))
                    .foregroundColor(Theme.dim)

                if model.settings.privacyMode {
                    Text("••••")
                        .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundColor(pnlColor)
                    Text("••••")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundColor(pnlColor)
                } else if let pos = position {
                    AnimatedMoneyText(value: pos.unrealizedPnL, signed: true, enableTickFlash: true)
                        .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundColor(pnlColor)
                        .minimumScaleFactor(0.8)

                    HStack(spacing: 3) {
                        Text("ROE")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundColor(pnlColor.opacity(0.85))
                        AnimatedROEText(value: pos.roe, enableTickFlash: true)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundColor(pnlColor)
                    }
                } else {
                    Text("已平仓")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Theme.dim)
                }
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
        )
    }

    // MARK: - Price Chart Card (专业微型蜡烛图与量价走势)

    private var chartCard: some View {
        VStack(spacing: 7) {
            // 1. Controls Toolbar: Left (Style toggle & title) + Right (Intervals)
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Text("行情图表")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.sub)

                    if model.isCandlesLoading {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.60)
                    }
                }

                // Chart Style Toggle (蜡烛图 vs 折线)
                HStack(spacing: 2) {
                    ForEach(CandleChartStyle.allCases) { style in
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                model.candleChartStyle = style
                            }
                        } label: {
                            Image(systemName: style.icon)
                                .font(.system(size: 9))
                                .foregroundColor(model.candleChartStyle == style ? Theme.text : Theme.dim)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 2.5)
                                .background {
                                    if model.candleChartStyle == style {
                                        Capsule().fill(Theme.selectedFill)
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help(style.title)
                    }
                }
                .padding(2)
                .background(Capsule().fill(Theme.controlFill.opacity(0.8)))

                Spacer()

                // Interval Picker (15m, 1H, 4H, 1D)
                HStack(spacing: 2) {
                    ForEach(CandleInterval.allCases) { inter in
                        Button {
                            model.candleInterval = inter
                            model.fetchSymbolCandles(symbol: symbol, interval: inter)
                        } label: {
                            Text(inter.title)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(model.candleInterval == inter ? Theme.text : Theme.sub)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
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
                .padding(2)
                .background(Capsule().fill(Theme.controlFill))
            }

            // 2. Crosshair Inspector HUD
            crosshairHUD

            // 3. Chart Canvas
            if !model.symbolCandles.isEmpty {
                if model.candleChartStyle == .candle {
                    CandlestickChartView(candles: model.symbolCandles,
                                         entryPrice: position?.entryPrice ?? 0,
                                         liquidationPrice: position?.liquidationPrice ?? 0,
                                         isLong: (position?.side ?? .long) == .long,
                                         hoveredCandle: $hoveredCandle)
                        .frame(height: 136)
                        .padding(.vertical, 2)
                } else {
                    let closes = model.symbolCandles.map(\.close)
                    SymbolKLinePlot(prices: closes,
                                    entryPrice: position?.entryPrice ?? 0,
                                    isLong: (position?.side ?? .long) == .long)
                        .frame(height: 136)
                        .padding(.vertical, 2)
                }
            } else if series.count > 1 {
                SymbolKLinePlot(prices: series,
                                entryPrice: position?.entryPrice ?? 0,
                                isLong: (position?.side ?? .long) == .long)
                    .frame(height: 136)
                    .padding(.vertical, 2)
            } else {
                HStack(spacing: 6) {
                    Circle().fill(Theme.amber).frame(width: 5, height: 5)
                    Text(model.isCandlesLoading ? "正在获取专业 K 线数据…" : "暂无走势数据")
                        .font(.system(size: 10))
                        .foregroundColor(Theme.dim)
                }
                .frame(height: 136)
            }

            // 4. Legend & Reference lines footer
            HStack(spacing: 6) {
                if let pos = position, pos.entryPrice > 0 {
                    HStack(spacing: 3) {
                        Rectangle()
                            .stroke(Theme.amber, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                            .frame(width: 10, height: 1)
                        Text("成本 \(Fmt.price(pos.entryPrice))")
                            .font(.system(size: 8.5))
                            .foregroundColor(Theme.amber.opacity(0.85))
                    }
                }

                if let pos = position, pos.liquidationPrice > 0, pos.liquidationPrice < 1e12 {
                    HStack(spacing: 3) {
                        Rectangle()
                            .stroke(Theme.red, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                            .frame(width: 10, height: 1)
                        Text("强平 \(Fmt.price(pos.liquidationPrice))")
                            .font(.system(size: 8.5))
                            .foregroundColor(Theme.red.opacity(0.85))
                    }
                }

                Spacer()

                if let first = model.symbolCandles.first, let last = model.symbolCandles.last, first.open > 0 {
                    let change = (last.close / first.open - 1) * 100
                    Text("当前周期 \(String(format: "%+.2f%%", change))")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundColor(change >= 0 ? Theme.green : Theme.red)
                }
            }
            .padding(.top, 2)
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
        )
    }

    // MARK: - Crosshair Inspector HUD

    private var crosshairHUD: some View {
        HStack(spacing: 6) {
            if let c = hoveredCandle {
                HStack(spacing: 5) {
                    Text(c.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundColor(Theme.sub)

                    HStack(spacing: 2) {
                        Text("开")
                            .font(.system(size: 8))
                            .foregroundColor(Theme.dim)
                        Text(Fmt.price(c.open))
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced).monospacedDigit())
                            .foregroundColor(Theme.sub)
                    }

                    HStack(spacing: 2) {
                        Text("高")
                            .font(.system(size: 8))
                            .foregroundColor(Theme.dim)
                        Text(Fmt.price(c.high))
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced).monospacedDigit())
                            .foregroundColor(Theme.sub)
                    }

                    HStack(spacing: 2) {
                        Text("低")
                            .font(.system(size: 8))
                            .foregroundColor(Theme.dim)
                        Text(Fmt.price(c.low))
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced).monospacedDigit())
                            .foregroundColor(Theme.sub)
                    }

                    HStack(spacing: 2) {
                        Text("收")
                            .font(.system(size: 8))
                            .foregroundColor(Theme.dim)
                        Text(Fmt.price(c.close))
                            .font(.system(size: 8.5, weight: .semibold, design: .monospaced).monospacedDigit())
                            .foregroundColor(c.isUp ? Theme.green : Theme.red)
                    }

                    Text(String(format: "%+.2f%%", c.changePct))
                        .font(.system(size: 8, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundColor(c.isUp ? Theme.green : Theme.red)

                    Spacer(minLength: 2)

                    if c.volume > 0 {
                        HStack(spacing: 2) {
                            Text("量")
                                .font(.system(size: 8))
                                .foregroundColor(Theme.dim)
                            Text(Fmt.compactTurnover(c.volume))
                                .font(.system(size: 8.5, design: .monospaced).monospacedDigit())
                                .foregroundColor(Theme.dim)
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Text("周期: \(model.candleInterval.title)")
                        .font(.system(size: 8.5))
                        .foregroundColor(Theme.dim)
                    Text("移动鼠标至蜡烛柱查看精确 OHLCV 与量价")
                        .font(.system(size: 8.5))
                        .foregroundColor(Theme.dim.opacity(0.8))
                    Spacer()
                }
            }
        }
        .frame(height: 14)
    }

    // MARK: - Metrics Grid

    private var metricsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            metricItem(title: "持仓数量",
                       value: position.map { "\(Fmt.qty($0.quantity))" } ?? "--",
                       sub: position.map { "名义 \(Fmt.compactMoney($0.notional))" } ?? nil)

            metricItem(title: "开仓均价",
                       value: position.map { Fmt.price($0.entryPrice) } ?? "--",
                       sub: "USDT")

            metricItem(title: "占用保证金",
                       value: position.map { Fmt.money($0.initialMargin) } ?? "--",
                       sub: "USDT")

            metricItem(title: "强平价格",
                       value: position.map { $0.liquidationPrice > 0 && $0.liquidationPrice < 1e12 ? Fmt.price($0.liquidationPrice) : "无风险" } ?? "--",
                       sub: nil,
                       valueColor: liqColor)

            metricItem(title: "强平安全距离",
                       value: position?.liquidationDistancePct.map { String(format: "%.1f%%", $0) } ?? "--",
                       sub: distanceStatusText,
                       valueColor: liqColor)

            metricItem(title: "当前名义价值",
                       value: position.map { Fmt.money($0.notional) } ?? "--",
                       sub: "USDT")
        }
    }

    private func metricItem(title: String, value: String, sub: String? = nil, valueColor: Color = Theme.text) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundColor(Theme.dim)

            if model.settings.privacyMode && (title.contains("数量") || title.contains("价值") || title.contains("保证金")) {
                Text("••••")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundColor(valueColor)
            } else {
                Text(value)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundColor(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            if let sub {
                Text(sub)
                    .font(.system(size: 8.5))
                    .foregroundColor(Theme.dim)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .fill(Theme.controlFill.opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(Theme.controlStroke, lineWidth: 0.5)
        )
    }

    // MARK: - Risk & Buffer Card

    private var riskAndLiquidationCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 11))
                    .foregroundColor(liqColor)
                Text("风险与强平监控")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.sub)
                Spacer()
                if let dist = position?.liquidationDistancePct {
                    if dist < 10 {
                        Text("极度危险")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(Theme.red)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Theme.red.opacity(0.18)))
                    } else if dist < 20 {
                        Text("中度风险")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(Theme.amber)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Theme.amber.opacity(0.18)))
                    } else {
                        Text("安全区间")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundColor(Theme.green)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Theme.green.opacity(0.14)))
                    }
                }
            }

            if let pos = position, pos.liquidationPrice > 0, pos.liquidationPrice < 1e12 {
                let diff = abs(pos.markPrice - pos.liquidationPrice)
                let directionText = pos.side == .long ? "下跌" : "上涨"
                Text("当前标记价距离强平价还需\(directionText) \(Fmt.price(diff)) USDT，安全缓冲比例为 \(String(format: "%.2f%%", pos.liquidationDistancePct ?? 0))。")
                    .font(.system(size: 9.5))
                    .foregroundColor(Theme.sub)
                    .lineSpacing(2)
            } else {
                Text("当前仓位杠杆倍数低或保证金充裕，暂无强平风险。")
                    .font(.system(size: 9.5))
                    .foregroundColor(Theme.dim)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
        )
    }

    // MARK: - Action Footer

    private var actionFooter: some View {
        Button {
            if let pos = position {
                openTradeURL(for: pos)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 11, weight: .semibold))
                Text("在 \(model.settings.exchange.displayName) 打开 \(displaySymbol) 交易终端")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(Color.accentColor)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        if dist < 10 { return "⚠️ 危险" }
        if dist < 20 { return "注意" }
        return "安全"
    }

    private func openTradeURL(for pos: Position) {
        let isTestnet = model.settings.testnet
        let isOKX = model.settings.exchange == .okx
        let urlString: String
        if isOKX {
            let sym = pos.symbol.lowercased()
            urlString = isTestnet ? "https://www.okx.com/zh-hans/trade-swap/\(sym)?demo=1" : "https://www.okx.com/zh-hans/trade-swap/\(sym)"
        } else {
            urlString = isTestnet ? "https://testnet.binancefuture.com/en/futures/\(pos.symbol)" : "https://www.binance.com/zh-CN/futures/\(pos.symbol)"
        }
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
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
                    HStack(spacing: 2.5) {
                        Image(systemName: "clock")
                            .font(.system(size: 7.5))
                            .foregroundColor(isUrgent ? Theme.amber : Theme.dim)
                        Text("\(timeStr) 结算")
                            .font(.system(size: 8.5, weight: isUrgent ? .bold : .medium, design: .monospaced))
                            .foregroundColor(isUrgent ? Theme.amber : Theme.sub)
                    }
                } else {
                    Text("结算中…")
                        .font(.system(size: 8.5))
                        .foregroundColor(Theme.amber)
                }
            } else {
                Text("8h 结算")
                    .font(.system(size: 8.5))
                    .foregroundColor(Theme.dim)
            }
        }
    }
}

// MARK: - Candlestick Chart View (原生微型蜡烛图 + 成交量柱)

struct CandlestickChartView: View {
    let candles: [CandleBar]
    let entryPrice: Double
    let liquidationPrice: Double
    let isLong: Bool
    @Binding var hoveredCandle: CandleBar?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            let prices = candles.flatMap { [$0.high, $0.low] }
            let minP = prices.min() ?? 0
            let maxP = prices.max() ?? 1
            let pRange = max(0.000001, maxP - minP)
            let paddedMin = max(0, minP - pRange * 0.08)
            let paddedMax = maxP + pRange * 0.12
            let totalRange = paddedMax - paddedMin

            let priceAreaHeight = h * 0.76
            let volAreaHeight = h * 0.20

            let maxVol = candles.map(\.volume).max() ?? 1
            let safeMaxVol = maxVol > 0 ? maxVol : 1

            let count = candles.count
            let spacing = w / CGFloat(max(1, count))
            let barWidth = max(2.5, spacing * 0.68)

            ZStack(alignment: .topLeading) {
                // Background separation line between price area and volume area
                Path { p in
                    p.move(to: CGPoint(x: 0, y: priceAreaHeight + 2))
                    p.addLine(to: CGPoint(x: w, y: priceAreaHeight + 2))
                }
                .stroke(Theme.controlStroke.opacity(0.4), lineWidth: 0.5)

                // Entry Price Baseline (if in visible range)
                if entryPrice >= paddedMin && entryPrice <= paddedMax {
                    let y = priceAreaHeight - CGFloat((entryPrice - paddedMin) / totalRange) * priceAreaHeight
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: w, y: y))
                    }
                    .stroke(Theme.amber, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                    Text("开仓 \(Fmt.price(entryPrice))")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundColor(Theme.amber)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.cardFill).overlay(Capsule().strokeBorder(Theme.amber, lineWidth: 0.6)))
                        .position(x: w - 38, y: max(8, y - 8))
                }

                // Liquidation Price Line (if in visible range)
                if liquidationPrice >= paddedMin && liquidationPrice <= paddedMax && liquidationPrice < 1e12 {
                    let y = priceAreaHeight - CGFloat((liquidationPrice - paddedMin) / totalRange) * priceAreaHeight
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: w, y: y))
                    }
                    .stroke(Theme.red, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                    Text("强平 \(Fmt.price(liquidationPrice))")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundColor(Theme.red)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.cardFill).overlay(Capsule().strokeBorder(Theme.red, lineWidth: 0.6)))
                        .position(x: w - 38, y: max(8, y - 8))
                }

                // Candlestick bars & Volume bars
                ForEach(Array(candles.enumerated()), id: \.element.id) { idx, candle in
                    let cx = CGFloat(idx) * spacing + spacing / 2
                    let isUp = candle.isUp
                    let color = isUp ? Theme.green : Theme.red

                    // Price Y values
                    let highY = priceAreaHeight - CGFloat((candle.high - paddedMin) / totalRange) * priceAreaHeight
                    let lowY = priceAreaHeight - CGFloat((candle.low - paddedMin) / totalRange) * priceAreaHeight
                    let openY = priceAreaHeight - CGFloat((candle.open - paddedMin) / totalRange) * priceAreaHeight
                    let closeY = priceAreaHeight - CGFloat((candle.close - paddedMin) / totalRange) * priceAreaHeight

                    let bodyTop = min(openY, closeY)
                    let bodyHeight = max(1.5, abs(openY - closeY))

                    // Wick Line
                    Path { p in
                        p.move(to: CGPoint(x: cx, y: highY))
                        p.addLine(to: CGPoint(x: cx, y: lowY))
                    }
                    .stroke(color, lineWidth: 1.0)

                    // Body Rectangle
                    RoundedRectangle(cornerRadius: 1)
                        .fill(color)
                        .frame(width: barWidth, height: bodyHeight)
                        .position(x: cx, y: bodyTop + bodyHeight / 2)

                    // Volume Bar (at bottom)
                    let vHeight = max(1.5, CGFloat(candle.volume / safeMaxVol) * volAreaHeight)
                    RoundedRectangle(cornerRadius: 0.5)
                        .fill(color.opacity(0.38))
                        .frame(width: barWidth, height: vHeight)
                        .position(x: cx, y: h - vHeight / 2)
                }

                // High / Low Peak Badges
                if let maxIdx = candles.firstIndex(where: { $0.high == maxP }),
                   let minIdx = candles.firstIndex(where: { $0.low == minP }) {
                    let highX = CGFloat(maxIdx) * spacing + spacing / 2
                    let highY = priceAreaHeight - CGFloat((maxP - paddedMin) / totalRange) * priceAreaHeight
                    Text("高 \(Fmt.price(maxP))")
                        .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(Theme.sub)
                        .padding(.horizontal, 3.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.controlFill.opacity(0.85)))
                        .position(x: min(max(40, highX), w - 40), y: max(7, highY - 9))

                    let lowX = CGFloat(minIdx) * spacing + spacing / 2
                    let lowY = priceAreaHeight - CGFloat((minP - paddedMin) / totalRange) * priceAreaHeight
                    Text("低 \(Fmt.price(minP))")
                        .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(Theme.dim)
                        .padding(.horizontal, 3.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.controlFill.opacity(0.85)))
                        .position(x: min(max(40, lowX), w - 40), y: min(priceAreaHeight - 6, lowY + 9))
                }

                // Crosshair Cursor & Highlight Dot
                if let hovered = hoveredCandle,
                   let hoverIdx = candles.firstIndex(where: { $0.id == hovered.id }) {
                    let hx = CGFloat(hoverIdx) * spacing + spacing / 2
                    let hy = priceAreaHeight - CGFloat((hovered.close - paddedMin) / totalRange) * priceAreaHeight

                    Path { p in
                        p.move(to: CGPoint(x: hx, y: 0))
                        p.addLine(to: CGPoint(x: hx, y: h))
                        p.move(to: CGPoint(x: 0, y: hy))
                        p.addLine(to: CGPoint(x: w, y: hy))
                    }
                    .stroke(Theme.text.opacity(0.35), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))

                    Circle()
                        .fill(hovered.isUp ? Theme.green : Theme.red)
                        .frame(width: 5, height: 5)
                        .position(x: hx, y: hy)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        let x = val.location.x
                        let idx = Int(x / spacing)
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
