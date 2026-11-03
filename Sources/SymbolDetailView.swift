import SwiftUI
import AppKit

struct SymbolDetailView: View {
    let symbol: String
    @ObservedObject var model: AppModel
    let onBack: () -> Void

    @AppStorage("SymbolDetailRangeV1") private var selectedRangeRaw = ChartRange.hour24.rawValue
    @State private var hoverPoint: Double? = nil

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
                VStack(spacing: 12) {
                    heroSection
                    chartCard
                    metricsGrid
                    riskAndLiquidationCard
                    actionFooter
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 16)
            }
        }
        .frame(width: WidgetMetrics.expandedWidth)
        .onAppear {
            model.refreshPositionSeriesIfNeeded(force: false)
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

    // MARK: - Hero Section

    private var heroSection: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(displaySymbol)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.text)

                    if let pos = position {
                        Text(pos.side == .long ? "多" : "空")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(pos.side == .long ? Theme.green : Theme.red)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill((pos.side == .long ? Theme.green : Theme.red).opacity(0.14))
                            )

                        Text("\(pos.leverage)x")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundColor(Theme.sub)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Theme.controlFill))

                        Text(pos.isolated ? "逐仓" : "全仓")
                            .font(.system(size: 9))
                            .foregroundColor(Theme.dim)
                    }
                }

                Text(symbolFullName)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(Theme.dim)

                if let pos = position {
                    HStack(spacing: 4) {
                        Text("标记价")
                            .font(.system(size: 10))
                            .foregroundColor(Theme.dim)
                        AnimatedPriceText(value: pos.markPrice, enableTickFlash: true)
                            .font(.system(size: 15, weight: .bold, design: .monospaced).monospacedDigit())
                            .foregroundColor(Theme.text)
                    }
                    .padding(.top, 2)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text("未实现盈亏")
                    .font(.system(size: 10))
                    .foregroundColor(Theme.dim)

                if model.settings.privacyMode {
                    Text("••••")
                        .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundColor(pnlColor)
                    Text("••••")
                        .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundColor(pnlColor)
                } else if let pos = position {
                    AnimatedMoneyText(value: pos.unrealizedPnL, signed: true, enableTickFlash: true)
                        .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundColor(pnlColor)
                        .minimumScaleFactor(0.8)

                    HStack(spacing: 3) {
                        Text("ROE")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(pnlColor.opacity(0.85))
                        AnimatedROEText(value: pos.roe, enableTickFlash: true)
                            .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundColor(pnlColor)
                    }
                } else {
                    Text("已平仓")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(Theme.dim)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
        )
    }

    // MARK: - Price Chart Card

    private var chartCard: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("价格走势")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.sub)

                if isLoadingSeries {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.65)
                }

                Spacer()

                HStack(spacing: 2) {
                    ForEach(ChartRange.allCases) { range in
                        Button {
                            selectedRangeRaw = range.rawValue
                            NotificationCenter.default.post(name: .chartRangeChanged, object: nil)
                        } label: {
                            Text(range.title)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(selectedRange == range ? Theme.text : Theme.sub)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background {
                                    if selectedRange == range {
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

            if series.count > 1 {
                SymbolKLinePlot(prices: series,
                                entryPrice: position?.entryPrice ?? 0,
                                isLong: (position?.side ?? .long) == .long)
                    .frame(height: 120)
                    .padding(.vertical, 4)
            } else {
                HStack(spacing: 6) {
                    Circle().fill(Theme.amber).frame(width: 5, height: 5)
                    Text(isLoadingSeries ? "正在获取 K 线数据…" : "暂无走势数据")
                        .font(.system(size: 10))
                        .foregroundColor(Theme.dim)
                }
                .frame(height: 120)
            }

            if let pos = position, pos.entryPrice > 0 {
                HStack(spacing: 4) {
                    Rectangle()
                        .stroke(Theme.amber, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .frame(width: 14, height: 1)
                    Text("虚线代表开仓成本均价 (\(Fmt.price(pos.entryPrice)))")
                        .font(.system(size: 9))
                        .foregroundColor(Theme.dim)
                    Spacer()
                    if let first = series.first, let last = series.last, first > 0 {
                        let change = (last / first - 1) * 100
                        Text("区间 \(String(format: "%+.2f%%", change))")
                            .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                            .foregroundColor(change >= 0 ? Theme.green : Theme.red)
                    }
                }
                .padding(.top, 2)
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
