import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var confirmClearHistory = false
    @State private var showAnomalyHistory = false
    @AppStorage("ShowChartDotsV1") private var showChartDots = true
    @AppStorage("AlwaysAnimateTransitions") private var alwaysAnimateTransitions = true
    @AppStorage("AnomalyAlertsV1") private var anomalyAlerts = true
    @AppStorage("AnomalySensitivityV1") private var anomalySensitivity = "standard"
    @AppStorage("AnomalyPriceThresholdV1") private var anomalyPriceThreshold = 0.8
    @AppStorage("AnomalyPnLThresholdV1") private var anomalyPnLThreshold = 8.0
    @AppStorage("AnomalyCooldownV1") private var anomalyCooldown = 20.0

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    dataCard
                    dataProvenanceCard
                    historyCard
                    appearanceCard
                    anomalyCard
                    networkCard
                    credentialsCard
                    systemCard
                    about
                }
                .padding(16)
                .id("settings-top")
            }
            .onAppear {
                DispatchQueue.main.async {
                    proxy.scrollTo("settings-top", anchor: .top)
                }
            }
        }
        .frame(width: 468, height: 668)
        .background(Theme.settingsBackground)
        .preferredColorScheme(.light)
        .alert("清除本地曲线记录？", isPresented: $confirmClearHistory) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) { model.clearHistory() }
        } message: {
            Text("曲线将从下一次采样重新开始，已记录的历史无法恢复。")
        }
        .sheet(isPresented: $showAnomalyHistory) {
            AnomalyHistoryView(model: model)
        }
    }

    private var dataProvenanceCard: some View {
        SettingsCard(title: "数据口径") {
            VStack(alignment: .leading, spacing: 8) {
                provenance("合约权益", "钱包余额 + 未实现盈亏；不含现货、资金账户、理财。")
                provenance("浮动盈亏", "仅当前持仓未实现盈亏；不含资金费、手续费、已实现盈亏。")
                provenance("收益率", "浮动盈亏 ÷ 钱包余额，账户级；不是单个仓位的保证金收益率。")
                provenance("价格与刷新", "使用标记价格；每 3 秒轮询，平台为实时推送。")
                provenance("ROE", "按开仓名义 ÷ 杠杆估算；组合保证金账户可能与平台不同。")
            }
        }
    }

    private func provenance(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(Theme.sub)
            Text(text)
                .font(.system(size: 9.5))
                .foregroundColor(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var historyCard: some View {
        SettingsCard(title: "本地曲线") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("权益 / 浮盈历史")
                            .font(.system(size: 11.5))
                            .foregroundColor(Theme.text)
                        Text(model.historySummary)
                            .font(.system(size: 9.5).monospacedDigit())
                            .foregroundColor(Theme.sub)
                        Text("每 10 秒采样 · 最多保留 7 天 · 实盘/模拟分开保存")
                            .font(.system(size: 9))
                            .foregroundColor(Theme.dim)
                    }
                    Spacer(minLength: 8)
                    Button("清除…") { confirmClearHistory = true }
                        .disabled(model.historyPointCount < 2)
                }
                Text("只记录权益与浮盈数值，用于绘制曲线，不包含持仓明细；数据仅保存在本机。")
                    .font(.system(size: 9))
                    .foregroundColor(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.icon, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0xE6F6EA), Color(hex: 0xF4FBF6)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(Theme.green)
            }
            .frame(width: 48, height: 48)
            .overlay(RoundedRectangle(cornerRadius: Radius.icon, style: .continuous).strokeBorder(Theme.controlStroke))

            VStack(alignment: .leading, spacing: 3) {
                Text("币安仓位悬浮窗")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.text)
                Text("只读接口 · 持仓与浮动盈亏")
                    .font(.system(size: 10))
                    .foregroundColor(Theme.sub)
            }
            Spacer()
            statusPill
        }
    }

    private var statusPill: some View {
        HStack(spacing: 5) {
            Circle().fill(statusColor).frame(width: 6, height: 6)
            Text(statusLabel)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(Theme.sub)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Theme.controlFill))
        .overlay(Capsule().strokeBorder(Theme.controlStroke))
    }

    private var dataCard: some View {
        SettingsCard(title: "数据") {
            VStack(alignment: .leading, spacing: 10) {
                SettingRow(title: "交易平台", subtitle: "选择监控币安或 OKX 账户") {
                    Picker("", selection: $model.settings.exchange) {
                        ForEach(Exchange.allCases) { ex in
                            Text(ex.displayName).tag(ex)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 140)
                }
                Divider().overlay(Color.white.opacity(0.06))
                SettingRow(title: "交易账户", subtitle: "实盘与模拟盘独立保存凭据与曲线") {
                    Picker("", selection: $model.settings.testnet) {
                        Text("实盘").tag(false)
                        Text("模拟盘").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 140)
                }
                Divider().overlay(Color.white.opacity(0.06))
                SettingRow(title: "刷新频率", subtitle: "轮询账户与持仓的间隔") {
                    Picker("", selection: $model.settings.refreshInterval) {
                        ForEach(AppSettings.refreshChoices, id: \.self) { seconds in
                            Text("\(Int(seconds)) 秒").tag(seconds)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 100)
                }
                Divider().overlay(Color.white.opacity(0.06))
                Toggle(isOn: $model.settings.privacyMode) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("隐私模式").font(.system(size: 11.5))
                        Text("隐藏所有金额，适合截图或共享屏幕").font(.system(size: 9.5)).foregroundColor(Theme.dim)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                HStack(spacing: 8) {
                    Button {
                        Task { await model.testConnection() }
                    } label: {
                        HStack(spacing: 5) {
                            if model.isTesting { ProgressView().controlSize(.small).scaleEffect(0.7) }
                            Text(model.isTesting ? "测试中…" : "测试连接")
                        }
                    }
                    .disabled(model.isTesting || !model.credentialsOK)

                    Button("立即刷新") {
                        Task { await model.refresh(force: true) }
                    }
                    .disabled(model.isRefreshing)

                    Spacer()
                }
                .padding(.top, 2)

                if let message = model.testMessage {
                    Label(message, systemImage: message.contains("成功") ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.system(size: 9.5))
                        .foregroundColor(message.contains("成功") ? Theme.green : Theme.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var appearanceCard: some View {
        SettingsCard(title: "外观") {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $model.settings.alwaysOnTop) {
                    Text("始终置顶").font(.system(size: 11.5))
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle(isOn: Binding(
                    get: { model.settings.compact },
                    set: { _ in model.toggleCompact() }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("紧凑模式").font(.system(size: 11.5))
                        Text("只显示浮动盈亏，可随时展开").font(.system(size: 9.5)).foregroundColor(Theme.dim)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle(isOn: $alwaysAnimateTransitions) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("始终播放展开/收起动画").font(.system(size: 11.5))
                        Text("系统开启“减少动态效果”时仍然播放").font(.system(size: 9.5)).foregroundColor(Theme.dim)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle(isOn: $showChartDots) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("图表半调点阵").font(.system(size: 11.5))
                        Text("关闭后只保留渐变与曲线，更接近 Apple Stocks 的平静观感").font(.system(size: 9.5)).foregroundColor(Theme.dim)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                HStack(spacing: 10) {
                    Text("背景不透明度").font(.system(size: 11.5)).frame(width: 82, alignment: .leading)
                    Slider(value: $model.settings.opacity, in: 0.45...1.0)
                    Text("\(Int((model.settings.opacity * 100).rounded()))%")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundColor(Theme.sub)
                        .frame(width: 34, alignment: .trailing)
                }
                Text("只影响磨砂玻璃底板，文字始终完全清晰；数值越低越通透。")
                    .font(.system(size: 9.5))
                    .foregroundColor(Theme.dim)
            }
        }
    }

    private var anomalyCard: some View {
        SettingsCard(title: "异动提醒") {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $anomalyAlerts) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("轮询到大浮动时提示")
                            .font(.system(size: 11.5))
                            .foregroundColor(Theme.text)
                        Text("价格单次波动，或浮盈变化超过阈值时，在面板底部提示")
                            .font(.system(size: 9.5))
                            .foregroundColor(Theme.dim)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                if anomalyAlerts {
                    Picker("", selection: $anomalySensitivity) {
                        Text("灵敏").tag("sensitive")
                        Text("标准").tag("standard")
                        Text("保守").tag("conservative")
                        Text("自定义").tag("custom")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)

                    if anomalySensitivity == "custom" {
                        thresholdSlider("价格阈值", value: $anomalyPriceThreshold,
                                        range: 0.2...3.0, step: 0.1, format: "%.1f%%")
                        thresholdSlider("浮盈阈值", value: $anomalyPnLThreshold,
                                        range: 2...100, step: 1, format: "%.0f USDT")
                        thresholdSlider("冷却时间", value: $anomalyCooldown,
                                        range: 10...60, step: 5, format: "%.0f s")
                        Text("浮盈阈值同时受权益 0.3% 下限约束；数值越小越灵敏。")
                            .font(.system(size: 9))
                            .foregroundColor(Theme.dim)
                    } else {
                        Text(anomalyPresetSummary)
                            .font(.system(size: 9))
                            .foregroundColor(Theme.dim)
                    }
                }

                HStack(spacing: 6) {
                    Button {
                        showAnomalyHistory = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 9))
                            Text("最近异动")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundColor(Theme.text)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: Radius.tag).fill(Theme.controlFill))
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text("\(model.anomalyHistory.count) 条")
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundColor(Theme.dim)
                }

                Text("同一持仓在冷却时间内只提醒一次；详细异动显示在面板底部，隐私模式自动隐藏金额。")
                    .font(.system(size: 9))
                    .foregroundColor(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var anomalyPresetSummary: String {
        switch anomalySensitivity {
        case "sensitive":
            return "价格 ≥ 0.4% · 浮盈 ≥ 4 USDT · 冷却 10s"
        case "conservative":
            return "价格 ≥ 1.5% · 浮盈 ≥ 20 USDT · 冷却 30s"
        default:
            return "价格 ≥ 0.8% · 浮盈 ≥ 8 USDT · 冷却 20s"
        }
    }

    private func thresholdSlider(_ title: String,
                                 value: Binding<Double>,
                                 range: ClosedRange<Double>,
                                 step: Double,
                                 format: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundColor(Theme.sub)
                .frame(width: 52, alignment: .leading)
            Slider(value: value, in: range, step: step)
                .controlSize(.small)
            Text(String(format: format, value.wrappedValue))
                .font(.system(size: 9).monospacedDigit())
                .foregroundColor(Theme.text)
                .frame(width: 62, alignment: .trailing)
        }
    }

    private var networkCard: some View {
        SettingsCard(title: "网络") {
            VStack(alignment: .leading, spacing: 10) {
                SettingRow(title: "代理", subtitle: "币安在部分地区需要代理访问") {
                    Picker("", selection: $model.settings.proxyMode) {
                        ForEach(ProxyMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 130)
                }
                if model.settings.proxyMode == .custom {
                    HStack(spacing: 8) {
                        TextField("主机", text: $model.settings.proxyHost)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 150)
                        TextField("端口", value: $model.settings.proxyPort, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 76)
                        Text("HTTP 代理").font(.system(size: 9.5)).foregroundColor(Theme.dim)
                    }
                } else {
                    Text("使用 macOS 系统代理设置（如 Clash、Surge）。")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.dim)
                }
            }
        }
    }

    private var credentialsCard: some View {
        SettingsCard(title: "API 凭据") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: model.credentialsOK ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.system(size: 11))
                        .foregroundColor(model.credentialsOK ? Theme.green : Theme.red)
                    Text(model.credentialsStatusText)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(Theme.text)
                    Spacer()
                    Text("只读")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(Theme.green)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.green.opacity(0.12)))
                }

                Text("密钥来源：\(model.credentialSourcePath.isEmpty ? model.store.configURL.path : model.credentialSourcePath)")
                    .font(.system(size: 9))
                    .foregroundColor(Theme.dim)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 8) {
                    Button(model.isImporting ? "导入中…" : "重新导入 bitance.txt") {
                        Task { await model.reimportDefault() }
                    }
                    .disabled(model.isImporting)
                    Button("选择密钥文件…") { chooseFile() }
                        .disabled(model.isImporting)
                    Spacer()
                }

                if let warning = model.importWarning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text("仅调用账户与持仓查询接口（GET），不下单、不划转、不读取提币权限。密钥保存在本机 Application Support，权限 600。")
                    .font(.system(size: 9.5))
                    .foregroundColor(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var systemCard: some View {
        SettingsCard(title: "系统") {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $model.settings.launchAtLogin) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("开机自动启动").font(.system(size: 11.5))
                        Text("登录时自动打开悬浮窗（写入 ~/Library/LaunchAgents）").font(.system(size: 9.5)).foregroundColor(Theme.dim)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                if let warning = model.settingsWarning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    Button("打开配置目录") {
                        let folder = model.store.configURL.deletingLastPathComponent()
                        if FileManager.default.fileExists(atPath: model.store.configURL.path) {
                            NSWorkspace.shared.activateFileViewerSelecting([model.store.configURL])
                        } else {
                            NSWorkspace.shared.open(folder)
                        }
                    }
                    Button("打开币安合约") {
                        NSWorkspace.shared.open(URL(string: "https://www.binance.com/zh-CN/futures")!)
                    }
                    Spacer()
                    Button("退出应用") { model.quit() }
                        .foregroundColor(Theme.red)
                }
            }
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("版本 \(model.version) · 非官方工具")
                .font(.system(size: 9.5))
                .foregroundColor(Theme.dim)
            Text("数据来源：币安 USDⓈ-M 合约 /fapi/v2/account 与 /fapi/v2/positionRisk，仅读取。行情变动可能导致显示延迟，请以币安官方为准。")
                .font(.system(size: 9))
                .foregroundColor(Theme.dim.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    private var statusColor: Color {
        switch model.status {
        case .live: return Theme.green
        case .connecting: return Theme.amber
        case .degraded, .failed: return Theme.red
        case .idle: return Theme.dim
        }
    }

    private var statusLabel: String {
        switch model.status {
        case .live: return "已连接"
        case .connecting: return "连接中"
        case .degraded: return "数据可能过期"
        case .failed: return "未连接"
        case .idle: return "待启动"
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.plainText, .json, .text]
        panel.message = "选择包含 API Key / Secret 的文本文件"
        panel.prompt = "导入"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.importCredentials(from: url) }
    }
}

struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .tracking(0.8)
                .foregroundColor(Theme.dim)
            content()
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.cardBorder, lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.08), radius: 10, y: 3)
    }
}

struct SettingRow<Content: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder var content: () -> Content

    init(title: String, subtitle: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 11.5)).foregroundColor(Theme.text)
                if let subtitle {
                    Text(subtitle).font(.system(size: 9.5)).foregroundColor(Theme.dim)
                }
            }
            Spacer(minLength: 8)
            content()
        }
    }
}


// MARK: - Anomaly history

struct AnomalyHistoryView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("最近异动")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.text)
                    Text("\(model.anomalyHistory.count) 条 · 仅保存在本机")
                        .font(.system(size: 9))
                        .foregroundColor(Theme.dim)
                }
                Spacer()
                Button("清除") {
                    model.clearAnomalyHistory()
                }
                .buttonStyle(.plain)
                .font(.system(size: 9.5))
                .foregroundColor(Theme.red)
                .disabled(model.anomalyHistory.isEmpty)

                Button("完成") { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5))
                    .foregroundColor(Theme.text)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: Radius.tag).fill(Theme.controlFill))
            }
            .padding(16)

            Divider().overlay(Theme.separator)

            if model.anomalyHistory.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "bolt.slash")
                        .font(.system(size: 18))
                        .foregroundColor(Theme.dim)
                    Text("还没有异动记录")
                        .font(.system(size: 11))
                        .foregroundColor(Theme.sub)
                    Text("轮询检测到大浮动后会自动记录")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.dim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(model.anomalyHistory) { item in
                            historyRow(item)
                            Divider().overlay(Theme.separator).padding(.leading, 16)
                        }
                    }
                }
            }
        }
        .frame(width: 440, height: 480)
        .background(Theme.settingsBackground)
        .preferredColorScheme(.light)
    }

    private func historyRow(_ item: AnomalyItem) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(item.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.text)
                    Text(item.side.label)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(item.side.color)
                }
                Text(Self.timeFormatter.string(from: item.at))
                    .font(.system(size: 8).monospacedDigit())
                    .foregroundColor(Theme.dim)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(String(format: "%+.2f%%", item.priceChangePct))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundColor(item.favorable ? Theme.green : Theme.red)
                Text(item.intervalText + " · " + item.kind.rawValue)
                    .font(.system(size: 8))
                    .foregroundColor(Theme.dim)
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text(model.settings.privacyMode ? "••••" : Fmt.money(item.pnlDelta, signed: true))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundColor(item.pnlDelta >= 0 ? Theme.green : Theme.red)
                if item.kind == .liquidation, let dist = item.liquidationDistancePct {
                    Text(String(format: "强平 %.1f%%", dist))
                        .font(.system(size: 8).monospacedDigit())
                        .foregroundColor(Theme.amber)
                } else {
                    Text(item.favorable ? "顺向" : "逆向")
                        .font(.system(size: 8))
                        .foregroundColor(Theme.dim)
                }
            }
            .frame(width: 70, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f
    }()
}
