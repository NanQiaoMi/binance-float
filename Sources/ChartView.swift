import SwiftUI

extension Notification.Name {
    static let chartRangeChanged = Notification.Name("BNFChartRangeChanged")
}

enum ChartRange: String, CaseIterable, Identifiable, Hashable {
    case hour1 = "1h"
    case hour6 = "6h"
    case hour24 = "24h"
    case day7 = "7d"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hour1: return "1H"
        case .hour6: return "6H"
        case .hour24: return "24H"
        case .day7: return "7D"
        }
    }

    var helpText: String {
        switch self {
        case .hour1: return "1 小时"
        case .hour6: return "6 小时"
        case .hour24: return "24 小时"
        case .day7: return "7 天"
        }
    }

    var seconds: TimeInterval {
        switch self {
        case .hour1: return 3600
        case .hour6: return 6 * 3600
        case .hour24: return 86400
        case .day7: return 7 * 86400
        }
    }
}

enum ChartMetric: String, CaseIterable, Identifiable {
    case equity = "equity"
    case pnl = "pnl"

    var id: String { rawValue }
    var label: String { self == .equity ? "权益" : "浮盈" }
}

struct ChartSample {
    let t: TimeInterval
    let e: Double
    let p: Double

    var date: Date { Date(timeIntervalSince1970: t) }
    func value(_ metric: ChartMetric) -> Double { metric == .equity ? e : p }
}

struct ChartData {
    let metric: ChartMetric
    let range: ChartRange
    let samples: [ChartSample]
    let series: ChartSeries
    let yMin: Double
    let yMax: Double
    let baseline: Double
    let delta: Double
    let deltaPct: Double
    let start: Date
    let end: Date
    let sourceCount: Int

    var lastValue: Double { samples.last?.value(metric) ?? 0 }
    var span: TimeInterval { max(0, end.timeIntervalSince(start)) }
    var isUp: Bool { metric == .equity ? delta >= 0 : lastValue >= 0 }

    static func build(history: [HistoryPoint], range: ChartRange, metric: ChartMetric,
                      now: Date = Date()) -> ChartData? {
        let nowT = now.timeIntervalSince1970
        let cutoff = nowT - range.seconds
        let filtered = history
            .filter { $0.t >= cutoff && $0.t <= nowT + 30 }
            .sorted { $0.t < $1.t }
        guard filtered.count >= 2, let first = filtered.first, let last = filtered.last,
              last.t - first.t > 0.5 else { return nil }

        let count = ChartSeries.pointCount
        var samples: [ChartSample] = []
        samples.reserveCapacity(count)
        var j = 0
        let start = first.t
        let end = last.t
        for i in 0..<count {
            let target = start + (end - start) * Double(i) / Double(count - 1)
            while j + 1 < filtered.count && filtered[j + 1].t <= target { j += 1 }
            if target <= first.t {
                samples.append(ChartSample(t: target, e: first.e, p: first.p))
            } else if j + 1 >= filtered.count {
                samples.append(ChartSample(t: target, e: last.e, p: last.p))
            } else {
                let a = filtered[j]
                let b = filtered[j + 1]
                let f = b.t > a.t ? max(0, min(1, (target - a.t) / (b.t - a.t))) : 0
                samples.append(ChartSample(t: target,
                                           e: a.e + (b.e - a.e) * f,
                                           p: a.p + (b.p - a.p) * f))
            }
        }

        let values = samples.map { $0.value(metric) }
        var displayValues = values
        if displayValues.count > 2 {
            var smoothed = displayValues
            for i in 1..<(displayValues.count - 1) {
                smoothed[i] = displayValues[i - 1] * 0.22
                            + displayValues[i] * 0.56
                            + displayValues[i + 1] * 0.22
            }
            displayValues = smoothed
        }
        guard let minV = values.min(), let maxV = values.max() else { return nil }
        var lo = minV
        var hi = maxV
        if metric == .pnl {
            lo = min(lo, 0)
            hi = max(hi, 0)
        }
        let center = (hi + lo) / 2
        var span = hi - lo
        let minimumSpan = max(abs(center) * 0.0015, 0.02)
        if span < minimumSpan {
            span = minimumSpan
            lo = center - span / 2
            hi = center + span / 2
        }
        let padding = span * 0.12
        lo -= padding
        hi += padding
        let domain = hi - lo
        guard domain > 0 else { return nil }

        let normalized = displayValues.map { min(1, max(0, ($0 - lo) / domain)) }
        let baseline = metric == .equity ? values[0] : 0
        let delta = values[values.count - 1] - values[0]
        let deltaPct = metric == .equity && values[0] != 0 ? delta / values[0] * 100 : 0

        return ChartData(metric: metric, range: range, samples: samples,
                         series: ChartSeries(values: normalized),
                         yMin: lo, yMax: hi, baseline: baseline,
                         delta: delta, deltaPct: deltaPct,
                         start: Date(timeIntervalSince1970: start),
                         end: Date(timeIntervalSince1970: end),
                         sourceCount: filtered.count)
    }
}

// MARK: - Animatable series

/// Fixed-length normalized series so SwiftUI can interpolate the curve when a
/// new history point arrives or the range/metric is switched.
struct ChartSeries: VectorArithmetic, Equatable {
    static let pointCount = 96
    var values: [Double]

    static var zero: ChartSeries {
        ChartSeries(values: Array(repeating: 0, count: pointCount))
    }

    static func + (lhs: ChartSeries, rhs: ChartSeries) -> ChartSeries {
        var result = lhs.values
        let n = min(result.count, rhs.values.count)
        for i in 0..<n { result[i] += rhs.values[i] }
        return ChartSeries(values: result)
    }

    static func - (lhs: ChartSeries, rhs: ChartSeries) -> ChartSeries {
        var result = lhs.values
        let n = min(result.count, rhs.values.count)
        for i in 0..<n { result[i] -= rhs.values[i] }
        return ChartSeries(values: result)
    }

    mutating func scale(by rhs: Double) {
        for i in values.indices { values[i] *= rhs }
    }

    var magnitudeSquared: Double {
        values.reduce(0) { $0 + $1 * $1 }
    }
}

// MARK: - Geometry

enum ChartGeometry {
    static func points(_ values: [Double], in rect: CGRect) -> [CGPoint] {
        guard values.count > 1 else { return [] }
        let insetX: CGFloat = 2
        let insetY: CGFloat = 4
        let width = max(1, rect.width - insetX * 2)
        let height = max(1, rect.height - insetY * 2)
        return values.enumerated().map { index, value in
            let x = rect.minX + insetX + width * CGFloat(index) / CGFloat(values.count - 1)
            let y = rect.maxY - insetY - height * CGFloat(min(1, max(0, value)))
            return CGPoint(x: x, y: y)
        }
    }

    static func linePath(_ values: [Double], in rect: CGRect) -> Path {
        let pts = points(values, in: rect)
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: first)
        if pts.count == 2 {
            path.addLine(to: pts[1])
            return path
        }
        guard pts.count > 2 else { return path }

        let n = pts.count
        var slopes = [CGFloat](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) {
            let dx = max(0.0001, pts[i + 1].x - pts[i].x)
            slopes[i] = (pts[i + 1].y - pts[i].y) / dx
        }
        var tangents = [CGFloat](repeating: 0, count: n)
        tangents[0] = slopes[0]
        tangents[n - 1] = slopes[n - 2]
        for i in 1..<(n - 1) {
            if slopes[i - 1] * slopes[i] <= 0 {
                tangents[i] = 0
            } else {
                tangents[i] = (slopes[i - 1] + slopes[i]) / 2
            }
        }
        for i in 0..<(n - 1) {
            guard slopes[i] != 0 else {
                tangents[i] = 0
                tangents[i + 1] = 0
                continue
            }
            let a = tangents[i] / slopes[i]
            let b = tangents[i + 1] / slopes[i]
            let magnitude = sqrt(a * a + b * b)
            if magnitude > 3 {
                let scale = 3 / magnitude
                tangents[i] = scale * a * slopes[i]
                tangents[i + 1] = scale * b * slopes[i]
            }
        }
        for i in 0..<(n - 1) {
            let dx = pts[i + 1].x - pts[i].x
            let c1 = CGPoint(x: pts[i].x + dx / 3, y: pts[i].y + tangents[i] * dx / 3)
            let c2 = CGPoint(x: pts[i + 1].x - dx / 3, y: pts[i + 1].y - tangents[i + 1] * dx / 3)
            path.addCurve(to: pts[i + 1], control1: c1, control2: c2)
        }
        return path
    }
}

struct ChartLineShape: Shape {
    var series: ChartSeries

    var animatableData: ChartSeries {
        get { series }
        set { series = newValue }
    }

    func path(in rect: CGRect) -> Path {
        ChartGeometry.linePath(series.values, in: rect)
    }
}

struct ChartDotPatternShape: Shape {
    var spacing: CGFloat = 4.0
    var radius: CGFloat = 0.7

    // The pattern only depends on size/spacing/radius; rebuilding ~3k dots on
    // every 3s portfolio publish is avoidable.
    private static var pathCache: [String: Path] = [:]

    func path(in rect: CGRect) -> Path {
        let key = "\(Int(rect.width.rounded()))x\(Int(rect.height.rounded())):\(spacing):\(radius)"
        if let cached = Self.pathCache[key] { return cached }
        var path = Path()
        guard spacing > 0, rect.height > 0 else { return path }
        var y = rect.minY + spacing * 0.5
        var row = 0
        while y < rect.maxY {
            // Offset every other row: a softer halftone instead of a screen-door grid.
            let rowOffset = row % 2 == 0 ? 0 : spacing * 0.5
            let progress = min(1, max(0, (y - rect.minY) / rect.height))
            let r = radius * (1 - 0.25 * progress)
            var x = rect.minX + spacing * 0.5 + rowOffset
            while x < rect.maxX {
                path.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                x += spacing
            }
            y += spacing
            row += 1
        }
        Self.pathCache[key] = path
        return path
    }
}

struct ChartAreaShape: Shape {
    var series: ChartSeries

    var animatableData: ChartSeries {
        get { series }
        set { series = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let pts = ChartGeometry.points(series.values, in: rect)
        var path = ChartGeometry.linePath(series.values, in: rect)
        guard let first = pts.first, let last = pts.last else { return path }
        path.addLine(to: CGPoint(x: last.x, y: rect.maxY))
        path.addLine(to: CGPoint(x: first.x, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Formatting

enum ChartFormat {
    private static let axisTime: DateFormatter = formatter("HH:mm")
    private static let axisDay: DateFormatter = formatter("MM/dd")
    private static let hoverTime: DateFormatter = formatter("HH:mm:ss")
    private static let hoverDateTime: DateFormatter = formatter("MM/dd HH:mm")

    static func axis(_ date: Date, range: ChartRange) -> String {
        (range == .day7 ? axisDay : axisTime).string(from: date)
    }

    static func hover(_ date: Date, range: ChartRange) -> String {
        (range == .day7 ? hoverDateTime : hoverTime).string(from: date)
    }

    static func value(_ value: Double, metric: ChartMetric) -> String {
        Fmt.money(value, decimals: abs(value) >= 100 ? 2 : 3, signed: metric == .pnl)
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = format
        return f
    }
}

// MARK: - Card

struct EquityChartCard: View {
    @ObservedObject var model: AppModel

    @AppStorage("ChartRangeV1") private var rangeRaw = ChartRange.hour1.rawValue
    @AppStorage("ChartMetricV1") private var metricRaw = ChartMetric.pnl.rawValue
    @AppStorage("ShowChartDotsV1") private var showChartDots = true
    @State private var hoverX: CGFloat?
    @State private var reveal: CGFloat = 0
    @State private var dotPulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var metricNamespace
    @Namespace private var rangeNamespace

    private var range: ChartRange { ChartRange(rawValue: rangeRaw) ?? .hour1 }
    private var metric: ChartMetric { ChartMetric(rawValue: metricRaw) ?? .equity }
    private var privacy: Bool { model.settings.privacyMode }

    var body: some View {
        let data = ChartData.build(history: model.history, range: range, metric: metric)
        VStack(spacing: 0) {
            header(data)
            plot(data)
                .frame(height: 122)
                .padding(.top, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(chartLabel(data))
            footer(data)
                .frame(height: 12)
                .padding(.top, 6)
        }
        .padding(12)
        .frame(height: WidgetMetrics.chartHeight)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.cardFill)
        )
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.10), radius: 14, y: 4)
        .animation(Motion.chart, value: data?.series)
        .animation(.easeInOut(duration: 0.22), value: privacy)
        .onChange(of: privacy) { _ in hoverX = nil }
        .onAppear {
            if reduceMotion {
                reveal = 1
            } else {
                reveal = 0
                withAnimation(.easeOut(duration: 0.65)) { reveal = 1 }
            }
        }
        .onChange(of: data?.series) { _ in
            if !reduceMotion { pulseEndpoint() }
        }
    }

    private func chartLabel(_ data: ChartData?) -> String {
        if privacy { return "隐私模式，曲线已隐藏" }
        guard let data else { return "曲线正在积累数据" }
        let current = ChartFormat.value(data.lastValue, metric: metric)
        let delta = Fmt.money(data.delta, signed: true)
        return "\(metric.label)曲线，\(range.title)，当前 \(current)，区间变化 \(delta)"
    }

    private func pulseEndpoint() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.65)) { dotPulse = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { dotPulse = false }
        }
    }

    // MARK: Header

    private func header(_ data: ChartData?) -> some View {
        HStack(spacing: 8) {
            metricControl
            rangeControl
            Spacer(minLength: 4)
            deltaView(data)
        }
        .frame(height: 24)
    }

    private var metricControl: some View {
        HStack(spacing: 1) {
            ForEach(ChartMetric.allCases) { item in
                Button {
                    withAnimation(reduceMotion ? .linear(duration: 0.01) : Motion.chip) {
                        metricRaw = item.rawValue
                        hoverX = nil
                    }
                } label: {
                    Text(item.label)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(metric == item ? Theme.text : Theme.sub)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background {
                            if metric == item {
                                Capsule()
                                    .fill(Theme.selectedFill)
                                    .overlay(Capsule().strokeBorder(Theme.controlStroke, lineWidth: 0.5))
                                    .matchedGeometryEffect(id: "metricThumb", in: metricNamespace)
                                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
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

    private var rangeControl: some View {
        HStack(spacing: 1) {
            ForEach(ChartRange.allCases) { item in
                Button {
                    withAnimation(reduceMotion ? .linear(duration: 0.01) : Motion.chip) {
                        rangeRaw = item.rawValue
                        NotificationCenter.default.post(name: .chartRangeChanged, object: nil)
                        hoverX = nil
                    }
                } label: {
                    Text(item.title)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(range == item ? Theme.text : Theme.sub)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .background {
                            if range == item {
                                Capsule()
                                    .fill(Theme.selectedFill)
                                    .overlay(Capsule().strokeBorder(Theme.controlStroke, lineWidth: 0.5))
                                    .matchedGeometryEffect(id: "rangeThumb", in: rangeNamespace)
                                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("最近 \(item.helpText)")
            }
        }
        .padding(2)
        .background(Capsule().fill(Theme.controlFill))
    }

    @ViewBuilder
    private func deltaView(_ data: ChartData?) -> some View {
        if privacy {
            HStack(spacing: 4) {
                Image(systemName: "lock.fill").font(.system(size: 7.5))
                Text("已隐藏").font(.system(size: 8.5))
            }
            .foregroundColor(Theme.dim)
        } else if let data {
            let color = data.isUp ? Theme.green : Theme.red
            HStack(spacing: 3) {
                Text(metric == .equity ? "区间" : "当前")
                    .font(.system(size: 8))
                    .foregroundColor(Theme.dim)
                if metric == .equity {
                    AnimatedMoneyText(value: data.delta, signed: true, enableTickFlash: true)
                    AnimatedPercentText(value: data.deltaPct, enableTickFlash: true)
                } else {
                    AnimatedMoneyText(value: data.lastValue, signed: true, enableTickFlash: true)
                }
            }
            .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundColor(color)
        } else {
            Text("记录中…")
                .font(.system(size: 8.5))
                .foregroundColor(Theme.dim)
        }
    }

    // MARK: Plot

    private func plot(_ data: ChartData?) -> some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                if let data {
                    chartContent(data, size: size)
                } else {
                    emptyPlot
                }
            }
            .blur(radius: privacy ? 7 : 0)
            .overlay {
                if privacy {
                    privacyOverlay
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                guard !privacy, data != nil else { return }
                switch phase {
                case .active(let location):
                    hoverX = min(max(location.x, 0), size.width)
                case .ended:
                    hoverX = nil
                }
            }
            .clipped()
        }
        .frame(height: 122)
    }

    private func chartContent(_ data: ChartData, size: CGSize) -> some View {
        let color = data.isUp ? Theme.green : Theme.red
        let last = data.samples.last
        let endX = max(2, size.width - 2)
        let endY = last.map { yPosition($0.value(metric), data: data, height: size.height) } ?? size.height / 2
        let baselineY = yPosition(data.baseline, data: data, height: size.height)

        return ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: 2, y: baselineY))
                path.addLine(to: CGPoint(x: size.width - 2, y: baselineY))
            }
            .stroke(color.opacity(0.12), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))
            .opacity(0.35 + 0.65 * reveal)

            ChartAreaShape(series: data.series)
                .fill(LinearGradient(colors: [color.opacity(0.14), color.opacity(0.01)],
                                     startPoint: .top, endPoint: .bottom))
                .opacity(reveal)

            if showChartDots {
                ChartDotPatternShape(spacing: 4.0, radius: 0.7)
                    .fill(LinearGradient(colors: [color.opacity(0.22), color.opacity(0.04)],
                                         startPoint: .top, endPoint: .bottom))
                    .mask(ChartAreaShape(series: data.series).fill(Color.white))
                    .drawingGroup()
                    .opacity(reveal)
            }

            ChartLineShape(series: data.series)
                .trim(from: 0, to: reveal)
                .stroke(color.opacity(0.08), style: StrokeStyle(lineWidth: 3.0, lineCap: .round, lineJoin: .round))
                .blur(radius: 2.5)

            ChartLineShape(series: data.series)
                .trim(from: 0, to: reveal)
                .stroke(color, style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))

            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .overlay(Circle().stroke(Color.white.opacity(0.9), lineWidth: 1))
                .shadow(color: color.opacity(0.45), radius: 2.5)
                .scaleEffect(dotPulse ? 1.45 : 1)
                .opacity(reveal)
                .position(x: endX, y: endY)

            if let hoverX {
                hoverOverlay(data: data, size: size, color: color, x: hoverX)
            }
        }
        .animation(Motion.chart, value: data.series)
        .animation(.easeOut(duration: 0.12), value: hoverX)
    }

    private func hoverOverlay(data: ChartData, size: CGSize, color: Color, x: CGFloat) -> some View {
        let index = nearestIndex(x: x, data: data, width: size.width)
        let sample = data.samples[index]
        let px = xPosition(index: index, width: size.width)
        let py = yPosition(sample.value(metric), data: data, height: size.height)
        let tooltipX = min(max(px, 58), size.width - 58)

        return ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: px, y: 0))
                path.addLine(to: CGPoint(x: px, y: size.height))
            }
            .stroke(Color.white.opacity(0.16), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))

            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
                .overlay(Circle().stroke(Color.white, lineWidth: 0.8))
                .position(x: px, y: py)

            VStack(alignment: .leading, spacing: 1) {
                Text(ChartFormat.hover(sample.date, range: range))
                    .font(.system(size: 7.5))
                    .foregroundColor(Theme.sub)
                HStack(spacing: 3) {
                    Circle().fill(color).frame(width: 3, height: 3)
                    Text("\(metric.label) \(ChartFormat.value(sample.value(metric), metric: metric))")
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundColor(color)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: Radius.tooltip, style: .continuous)
                    .fill(Theme.tooltip.opacity(0.98))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.tooltip, style: .continuous)
                    .strokeBorder(Theme.controlStroke, lineWidth: 0.8)
            )
            .position(x: tooltipX, y: 28)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private func grid(_ size: CGSize) -> some View {
        Path { path in
            for fraction in [0.25, 0.5, 0.75] {
                let y = size.height * fraction
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
        .stroke(Color.white.opacity(0.035), style: StrokeStyle(lineWidth: 0.6, dash: [2, 4]))
    }

    private var emptyPlot: some View {
        VStack(spacing: 8) {
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 24, y: 26))
                    path.addCurve(to: CGPoint(x: 180, y: 18),
                                  control1: CGPoint(x: 70, y: 10),
                                  control2: CGPoint(x: 130, y: 38))
                    path.addCurve(to: CGPoint(x: 340, y: 22),
                                  control1: CGPoint(x: 230, y: 2),
                                  control2: CGPoint(x: 290, y: 32))
                }
                .stroke(Theme.controlStroke.opacity(0.85), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round, dash: [4, 6]))
                .frame(height: 40)

                HStack(spacing: 6) {
                    Circle()
                        .fill(Theme.green)
                        .frame(width: 5, height: 5)
                    Text("正在积累曲线数据…")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(Theme.sub)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Theme.selectedFill)
                        .overlay(Capsule().strokeBorder(Theme.controlStroke, lineWidth: 0.5))
                )
            }
            Text("每 10 秒自动记录一次采样点")
                .font(.system(size: 8.5))
                .foregroundColor(Theme.dim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var privacyOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .fill(Theme.tooltip.opacity(0.65))
            HStack(spacing: 5) {
                Image(systemName: "lock.fill").font(.system(size: 8.5))
                Text("隐私模式").font(.system(size: 9, weight: .medium))
            }
            .foregroundColor(Theme.sub)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .transition(.opacity)
    }

    // MARK: Footer

    private func footer(_ data: ChartData?) -> some View {
        HStack(spacing: 6) {
            Text(data.map { ChartFormat.axis($0.start, range: range) } ?? "")
            Spacer(minLength: 2)
            if let data {
                Text("记录 \(Fmt.duration(data.span))")
            }
            Spacer(minLength: 2)
            Text(data.map { ChartFormat.axis($0.end, range: range) } ?? "")
        }
        .font(.system(size: 8.5).monospacedDigit())
        .foregroundColor(Theme.dim)
        .frame(height: 12)
    }

    // MARK: Geometry helpers

    private func yPosition(_ value: Double, data: ChartData, height: CGFloat) -> CGFloat {
        let n = min(1, max(0, (value - data.yMin) / (data.yMax - data.yMin)))
        let inset: CGFloat = 4
        return height - inset - CGFloat(n) * (height - inset * 2)
    }

    private func xPosition(index: Int, width: CGFloat) -> CGFloat {
        let inset: CGFloat = 2
        let n = CGFloat(min(max(index, 0), ChartSeries.pointCount - 1)) / CGFloat(ChartSeries.pointCount - 1)
        return inset + (width - inset * 2) * n
    }

    private func nearestIndex(x: CGFloat, data: ChartData, width: CGFloat) -> Int {
        let inset: CGFloat = 2
        let usable = max(1, width - inset * 2)
        let fraction = min(1, max(0, (x - inset) / usable))
        return min(ChartSeries.pointCount - 1, max(0, Int((fraction * CGFloat(ChartSeries.pointCount - 1)).rounded())))
    }
}

// MARK: - Compact sparkline

struct MiniSparkline: View {
    let history: [HistoryPoint]
    let privacy: Bool
    var metric: ChartMetric = .pnl

    var body: some View {
        GeometryReader { geo in
            if let data = ChartData.build(history: history, range: .hour1, metric: metric) {
                let color = data.isUp ? Theme.green : Theme.red
                ZStack {
                    ChartAreaShape(series: data.series)
                        .fill(LinearGradient(colors: [color.opacity(0.22), Color.clear],
                                             startPoint: .top, endPoint: .bottom))
                    ChartLineShape(series: data.series)
                        .stroke(color.opacity(0.95),
                                style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
                    if let last = ChartGeometry.points(data.series.values,
                                                       in: CGRect(origin: .zero, size: geo.size)).last {
                        Circle()
                            .fill(color)
                            .frame(width: 2.6, height: 2.6)
                            .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 0.5))
                            .position(last)
                    }
                }
                .padding(.vertical, 2)
                .animation(.easeInOut(duration: 0.5), value: data.series)
            }
        }
        .frame(width: 46, height: 24)
        .opacity(privacy ? 0 : 1)
        .accessibilityHidden(true)
    }
}


// MARK: - Per-position mini chart

private struct PositionSparkData {
    let series: ChartSeries
    let zero: Double
    let zeroInRange: Bool
}

struct PositionSparkline: View, Equatable {
    let prices: [Double]
    let position: Position
    let rangeLabel: String

    static func == (lhs: PositionSparkline, rhs: PositionSparkline) -> Bool {
        lhs.prices == rhs.prices
            && lhs.rangeLabel == rhs.rangeLabel
            && lhs.position.entryPrice == rhs.position.entryPrice
            && lhs.position.side == rhs.position.side
            && lhs.position.leverage == rhs.position.leverage
            && lhs.position.pnlColor == rhs.position.pnlColor
    }

    var body: some View {
        GeometryReader { geo in
            if let data = sparkData {
                PositionSparklinePlot(series: data.series,
                                      zero: data.zero,
                                      zeroInRange: data.zeroInRange,
                                      color: sparkColor,
                                      rect: CGRect(origin: .zero, size: geo.size))
            } else {
                Rectangle()
                    .fill(Theme.separator)
                    .frame(height: 0.5)
                    .frame(maxHeight: .infinity, alignment: .center)
            }
        }
        .clipped()
        .help("24 小时涨跌幅（按持仓方向，绿色对持仓有利）")
        .accessibilityHidden(true)
    }

    private var sparkColor: Color {
        guard let first = prices.first, first > 0, let last = prices.last else { return Theme.dim }
        let direction: Double = position.side == .long ? 1 : -1
        return (last / first - 1) * direction >= 0 ? Theme.green : Theme.red
    }

    private var sparkData: PositionSparkData? {
        guard prices.count > 1, let first = prices.first, first > 0 else { return nil }
        let direction: Double = position.side == .long ? 1 : -1
        let changes: [Double] = prices.map { price in (price / first - 1) * 100.0 * direction }
        guard let minChange = changes.min(), let maxChange = changes.max() else { return nil }
        let rawSpan = max(maxChange - minChange, 0.000_1)
        let pad = max(rawSpan * 0.12, 0.05)
        let low = minChange - pad
        let high = maxChange + pad
        let span = max(high - low, 0.000_1)
        let values: [Double] = changes.map { value in (value - low) / span }
        return PositionSparkData(series: ChartSeries(values: values),
                                 zero: (0 - low) / span,
                                 zeroInRange: low <= 0 && high >= 0)
    }
}

private struct PositionSparklinePlot: View {
    let series: ChartSeries
    let zero: Double
    let zeroInRange: Bool
    let color: Color
    let rect: CGRect

    var body: some View {
        ZStack {
            ChartAreaShape(series: series)
                .fill(LinearGradient(colors: [color.opacity(0.10), color.opacity(0.01)],
                                     startPoint: .top, endPoint: .bottom))
            ChartLineShape(series: series)
                .stroke(color.opacity(0.9),
                        style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
            if zeroInRange {
                Path { path in
                    let y = rect.maxY - 4 - (rect.height - 8) * zero
                    path.move(to: CGPoint(x: 2, y: y))
                    path.addLine(to: CGPoint(x: rect.maxX - 2, y: y))
                }
                .stroke(Theme.dim.opacity(0.32),
                        style: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
            }
            if let last = ChartGeometry.points(series.values, in: rect).last {
                Circle()
                    .fill(color)
                    .frame(width: 2.4, height: 2.4)
                    .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 0.4))
                    .position(last)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: series)
    }
}
