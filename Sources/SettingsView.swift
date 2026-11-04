import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var confirmClearHistory = false
    @State private var showAnomalyHistory = false
    @State private var showGuideSheet = false
    @State private var showManualSheet = false
    @State private var confirmClearCredentials = false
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
                    Group {
                        header
                        dataCard
                        dataProvenanceCard
                        historyCard
                        appearanceCard
                        anomalyCard
                    }
                    Group {
                        riskAlertCard
                        tradingCard
                        networkCard
                        credentialsCard
                        systemCard
                        about
                    }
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
        .alert("清除当前密钥？", isPresented: $confirmClearCredentials) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) {
                model.clearCredentials(for: model.settings.exchange, testnet: model.settings.testnet)
            }
        } message: {
            Text("将清除 \(model.settings.exchange.displayName)\(model.settings.testnet ? "模拟盘" : "实盘") 保存在本机的 API 密钥。")
        }
        .sheet(isPresented: $showAnomalyHistory) {
            AnomalyHistoryView(model: model)
        }
        .sheet(isPresented: $showGuideSheet) {
            CredentialGuideSheet(initialExchange: model.settings.exchange)
        }
        .sheet(isPresented: $showManualSheet) {
            ManualCredentialSheet(model: model)
        }
        .onChange(of: model.showCredentialGuide) { show in
            if show {
                showGuideSheet = true
                model.showCredentialGuide = false
            }
        }
        .onChange(of: model.showManualCredentialSheet) { show in
            if show {
                showManualSheet = true
                model.showManualCredentialSheet = false
            }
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

    private var riskAlertCard: some View {
        SettingsCard(title: "风控与极端行情预警") {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $model.settings.enableRiskAlerts) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("启用实时风控预警")
                            .font(.system(size: 11.5))
                            .foregroundColor(Theme.text)
                        Text("强平距离逼近、ADL 高风险排队或高资金费率交割临近时提醒")
                            .font(.system(size: 9.5))
                            .foregroundColor(Theme.dim)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                if model.settings.enableRiskAlerts {
                    Toggle(isOn: $model.settings.enableSoundAlert) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("系统警报音效 (Funk / Basso)")
                                .font(.system(size: 11.5))
                                .foregroundColor(Theme.text)
                            Text("触发极危时自动播放 macOS 原生音效并节流（60秒最多一次）")
                                .font(.system(size: 9.5))
                                .foregroundColor(Theme.dim)
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    HStack(spacing: 10) {
                        Text("强平预警距离")
                            .font(.system(size: 11.5))
                            .frame(width: 82, alignment: .leading)
                        Slider(value: $model.settings.liquidationAlertThresholdPct, in: 2.0...15.0, step: 0.5)
                        Text(String(format: "≤ %.1f%%", model.settings.liquidationAlertThresholdPct))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(Theme.red)
                            .frame(width: 50, alignment: .trailing)
                    }

                    Text("当持仓价格距强平价小于此阈值时，自动触发视觉红框脉冲与警报音。")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.dim)
                }
            }
        }
    }

    private var tradingCard: some View {
        SettingsCard(title: "快捷交易与委托操作") {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $model.settings.enableQuickTrading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("启用快捷平仓与止盈止损控制台")
                            .font(.system(size: 11.5))
                            .foregroundColor(Theme.text)
                        Text("开启后可在持仓详情页底部呼出平仓滑块与止盈止损条件单面板；关闭时保持纯净看盘界面并防止误触")
                            .font(.system(size: 9.5))
                            .foregroundColor(Theme.dim)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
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
            VStack(alignment: .leading, spacing: 10) {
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
                    Button {
                        showManualSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "square.and.pencil")
                                .font(.system(size: 9))
                            Text("手动配置")
                        }
                    }

                    Button {
                        Task { await model.importFromClipboard() }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.clipboard")
                                .font(.system(size: 9))
                            Text(model.isImporting ? "导入中…" : "从剪贴板导入")
                        }
                    }
                    .disabled(model.isImporting)

                    Menu {
                        Button("选择密钥文件…") { chooseFile() }
                        Button("重新导入 bitance.txt") {
                            Task { await model.reimportDefault() }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "folder")
                                .font(.system(size: 9))
                            Text("文件导入")
                        }
                    }
                    .disabled(model.isImporting)

                    Spacer()

                    Button {
                        showGuideSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "questionmark.circle.fill")
                                .font(.system(size: 9.5))
                            Text("配置指引")
                        }
                        .foregroundColor(Theme.green)
                    }
                }

                if model.credentialsOK {
                    HStack {
                        Button("清除当前密钥…") {
                            confirmClearCredentials = true
                        }
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.red)

                        Spacer()
                    }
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

// MARK: - Credential Guide Sheet

struct CredentialGuideSheet: View {
    var initialExchange: Exchange = .binance
    @State private var selectedExchange: Exchange = .binance
    @State private var selectedTemplateTab: String = "binance"
    @State private var copiedTemplate: String? = nil
    @Environment(\.dismiss) private var dismiss

    init(initialExchange: Exchange = .binance) {
        self.initialExchange = initialExchange
        _selectedExchange = State(initialValue: initialExchange)
        _selectedTemplateTab = State(initialValue: initialExchange == .binance ? "binance" : "okx")
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.green.opacity(0.12))
                    Image(systemName: "key.horizontal.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Theme.green)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text("API 申请与配置指引")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.text)
                    Text("官方只读接口配置 · 资产 100% 隔离安全")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.dim)
                }

                Spacer()

                Button("完成") { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(Theme.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: Radius.tag).fill(Theme.controlFill))
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            // Segmented platform picker
            Picker("交易所", selection: $selectedExchange) {
                Text("币安 (Binance)").tag(Exchange.binance)
                Text("OKX (欧易)").tag(Exchange.okx)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
            .onChange(of: selectedExchange) { ex in
                selectedTemplateTab = ex == .binance ? "binance" : "okx"
            }

            Divider().overlay(Theme.separator)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    securityCallout

                    if selectedExchange == .binance {
                        binanceSteps
                    } else {
                        okxSteps
                    }

                    templateSection

                    troubleshootingSection
                }
                .padding(16)
            }
        }
        .frame(width: 500, height: 600)
        .background(Theme.settingsBackground)
        .preferredColorScheme(.light)
    }

    private var securityCallout: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.shield.fill")
                    .foregroundColor(Theme.green)
                    .font(.system(size: 12))
                Text("安全保障：为什么只需只读权限？")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.text)
            }
            VStack(alignment: .leading, spacing: 4) {
                securityPoint("只读接口（GET）", "本应用仅调用 /account 与持仓风险接口读取数据，绝不发起下单、资金划转或提现请求。")
                securityPoint("切勿开启交易/提现", "在交易所创建 API 时，切勿勾选「允许交易」、「允许划转」或「允许提现」，从源头彻底杜绝资金风险！")
                securityPoint("本地私密存储", "密钥仅保存在本机 Application Support/BinanceFloat/config.json，系统权限 0600，绝不上传任何云端。")
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.green.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Theme.green.opacity(0.25), lineWidth: 0.8)
        )
    }

    private func securityPoint(_ label: String, _ desc: String) -> some View {
        HStack(alignment: .top, spacing: 4) {
            Text("•")
                .foregroundColor(Theme.green)
                .font(.system(size: 10, weight: .bold))
            (Text(label + "：").font(.system(size: 9.5, weight: .semibold)).foregroundColor(Theme.text) +
             Text(desc).font(.system(size: 9.5)).foregroundColor(Theme.sub))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var binanceSteps: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("币安 API 配置步骤")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.text)

            stepItem(number: 1, title: "打开 API 管理页面", desc: "登录币安官网，点击右上角头像 ->「API 管理」。") {
                Button("在浏览器打开币安 API 管理 ↗") {
                    if let url = URL(string: "https://www.binance.com/zh-CN/my/settings/api-management") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .font(.system(size: 9.5))
            }

            stepItem(number: 2, title: "创建 API Key", desc: "点击「创建 API」，密钥类型选择「系统生成（System generated）」，填写标签名（例如 BinanceFloat）。")

            stepItem(number: 3, title: "设置核心权限（必看）", desc: "• 默认已勾选「允许只读（Read-Only）」。\n• 务必勾选「允许合约（Enable Futures）查询」。\n• 请勿勾选现货杠杆交易、合约交易、允许划转、允许提现！")

            stepItem(number: 4, title: "IP 访问限制", desc: "• 若为家用宽带/动态 IP：可选择「无限制」（需每 90 天在币安后台确认延期）。\n• 若使用固定代理 IP：选择「限制只对受信任 IP 的访问」并填入代理 IP。")

            stepItem(number: 5, title: "获取并填入密钥", desc: "复制生成的 64 位 API Key 与 Secret Key。在设置中点击「手动配置」填入，或保存为文本文件导入。")
        }
    }

    private var okxSteps: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("OKX (欧易) API 配置步骤")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.text)

            stepItem(number: 1, title: "打开 API 申请页面", desc: "登录 OKX 官网，点击右上角个人中心 -> API ->「API 申请」。") {
                Button("在浏览器打开 OKX API 申请 ↗") {
                    if let url = URL(string: "https://www.okx.com/account/my-api") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .font(.system(size: 9.5))
            }

            stepItem(number: 2, title: "申请 V5 API", desc: "点击「申请 V5 API」，选择用途为「API 交易」，备注名自定（如 BinanceFloat）。")

            stepItem(number: 3, title: "设定 API 口令 (Passphrase，必填！)", desc: "OKX 请求需包含 Passphrase（API 口令）。由您在创建时自定义设定（包含大小写字母与数字），请务必妥善记录！")

            stepItem(number: 4, title: "设置权限（只读）", desc: "权限仅勾选「读取（Read）」！切勿勾选「交易（Trade）」或「划转」权限！")

            stepItem(number: 5, title: "模拟盘说明", desc: "OKX 模拟盘需在 OKX 页面先切换为「模拟交易」，再申请模拟盘专属 API Key。")
        }
    }

    private func stepItem(number: Int, title: String, desc: String, @ViewBuilder extra: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle().fill(Theme.controlFill)
                Text("\(number)")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(Theme.sub)
            }
            .frame(width: 18, height: 18)
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(Theme.text)
                Text(desc)
                    .font(.system(size: 9.5))
                    .foregroundColor(Theme.sub)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                extra()
            }
        }
        .padding(.vertical, 2)
    }

    private var templateSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("推荐文本格式与模板")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.text)
                Spacer()
                Picker("", selection: $selectedTemplateTab) {
                    Text("币安文本").tag("binance")
                    Text("OKX 文本").tag("okx")
                    Text("JSON 格式").tag("json")
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }

            ZStack(alignment: .topTrailing) {
                Text(currentTemplateText)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(Theme.text)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.cardFill)
                    .cornerRadius(Radius.card)
                    .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Theme.cardBorder, lineWidth: 0.8))

                Button {
                    copyToClipboard(currentTemplateText)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copiedTemplate == currentTemplateText ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9))
                        Text(copiedTemplate == currentTemplateText ? "已复制" : "复制模板")
                            .font(.system(size: 9))
                    }
                    .foregroundColor(copiedTemplate == currentTemplateText ? Theme.green : Theme.sub)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: Radius.tag).fill(Theme.controlFill))
                }
                .buttonStyle(.plain)
                .padding(6)
            }

            Text("复制模板填入您的密钥后，可保存为文本文件导入，或在设置中点击「从剪贴板导入」。")
                .font(.system(size: 9))
                .foregroundColor(Theme.dim)
        }
    }

    private var currentTemplateText: String {
        switch selectedTemplateTab {
        case "okx":
            return """
            # OKX 实盘密钥（只读）
            API Key: YOUR_OKX_UUID_KEY
            Secret: YOUR_OKX_32_CHAR_HEX_SECRET
            Passphrase: YOUR_CUSTOM_PASSPHRASE
            """
        case "json":
            return """
            {
              "exchange": "\(selectedExchange.rawValue)",
              "apiKey": "YOUR_API_KEY",
              "secretKey": "YOUR_SECRET_KEY",
              "passphrase": "YOUR_PASSPHRASE",
              "testnet": false
            }
            """
        default:
            return """
            # 币安实盘密钥（只读）
            API密钥:
            YOUR_BINANCE_API_KEY_64_CHARS
            密钥:
            YOUR_BINANCE_SECRET_KEY_64_CHARS
            """
        }
    }

    private func copyToClipboard(_ str: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(str, forType: .string)
        copiedTemplate = str
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if copiedTemplate == str { copiedTemplate = nil }
        }
    }

    private var troubleshootingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("常见问题与排错")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.text)

            troubleItem(q: "提示“密钥无权访问 / 签名失败”？",
                        a: "• 币安：请检查 API 权限中是否勾选了「允许合约（Futures）」查询。\n• OKX：请检查是否仅勾选了「读取」权限，并核对 API 口令（Passphrase）是否完全匹配。\n• 两者均需检查 IP 白名单：若出口 IP 变动，请在交易所后台添加新 IP 或临时设为无限制。")

            troubleItem(q: "提示“时间戳偏差 / Timestamp error”？",
                        a: "交易所鉴权对本地时钟偏差非常敏感（>1000ms 即拒绝）。请在 macOS「系统设置 -> 通用 -> 日期与时间」中确保开启「自动设置日期与时间」。")

            troubleItem(q: "提示“网络连接超时 / Connection timeout”？",
                        a: "若所在地区无法直接访问币安或 OKX 接口，请前往「设置 -> 网络」，开启代理模式（支持自动使用系统 Clash/Surge 代理或自定义 HTTP 代理）。")
        }
    }

    private func troubleItem(q: String, a: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Q: " + q)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(Theme.text)
            Text(a)
                .font(.system(size: 9))
                .foregroundColor(Theme.sub)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill)
        .cornerRadius(Radius.tag)
        .overlay(RoundedRectangle(cornerRadius: Radius.tag).strokeBorder(Theme.cardBorder, lineWidth: 0.6))
    }
}

// MARK: - Manual Credential Sheet

struct ManualCredentialSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var exchange: Exchange
    @State private var isTestnet: Bool
    @State private var apiKey: String = ""
    @State private var secretKey: String = ""
    @State private var passphrase: String = ""
    @State private var isTesting = false
    @State private var resultMessage: String? = nil
    @State private var isSuccess = false
    @State private var showSecret = false
    @State private var showPassphrase = false

    init(model: AppModel) {
        self.model = model
        _exchange = State(initialValue: model.settings.exchange)
        _isTestnet = State(initialValue: model.settings.testnet)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("手动配置 API 密钥")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.text)
                    Text("直接输入或粘贴密钥，即时测试并保存")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.dim)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10))
                    .foregroundColor(Theme.sub)
            }
            .padding(16)

            Divider().overlay(Theme.separator)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    // Platform & Account
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("交易平台").font(.system(size: 9.5, weight: .medium)).foregroundColor(Theme.sub)
                            Picker("", selection: $exchange) {
                                ForEach(Exchange.allCases) { ex in
                                    Text(ex.displayName).tag(ex)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("账户类型").font(.system(size: 9.5, weight: .medium)).foregroundColor(Theme.sub)
                            Picker("", selection: $isTestnet) {
                                Text("实盘").tag(false)
                                Text("模拟盘").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                    }

                    // Pre-fill existing if any
                    if let existing = model.getStoredPair(for: exchange, testnet: isTestnet) {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(Theme.green)
                                .font(.system(size: 10))
                            Text("当前已保存：\(existing.maskedKey)")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundColor(Theme.sub)
                            Spacer()
                            Button("载入") {
                                apiKey = existing.key
                                secretKey = existing.secret
                                passphrase = existing.passphrase ?? ""
                            }
                            .font(.system(size: 9))
                        }
                        .padding(6)
                        .background(Theme.controlFill)
                        .cornerRadius(Radius.tag)
                    }

                    // API Key field
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("API Key").font(.system(size: 10, weight: .medium)).foregroundColor(Theme.text)
                            Spacer()
                            Button("粘贴") {
                                if let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) {
                                    apiKey = text
                                }
                            }
                            .font(.system(size: 9))
                        }
                        TextField(exchange == .okx ? "OKX UUID 格式 Key" : "币安 64 位 API Key", text: $apiKey)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 10, design: .monospaced))
                    }

                    // Secret Key field
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Secret Key").font(.system(size: 10, weight: .medium)).foregroundColor(Theme.text)
                            Spacer()
                            Button(showSecret ? "隐藏" : "显示") {
                                showSecret.toggle()
                            }
                            .font(.system(size: 9))
                            Button("粘贴") {
                                if let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) {
                                    secretKey = text
                                }
                            }
                            .font(.system(size: 9))
                        }
                        if showSecret {
                            TextField(exchange == .okx ? "OKX 32 位 Secret" : "币安 64 位 Secret Key", text: $secretKey)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 10, design: .monospaced))
                        } else {
                            SecureField(exchange == .okx ? "OKX 32 位 Secret" : "币安 64 位 Secret Key", text: $secretKey)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 10, design: .monospaced))
                        }
                    }

                    // Passphrase field (for OKX)
                    if exchange == .okx {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("API 口令 (Passphrase)").font(.system(size: 10, weight: .medium)).foregroundColor(Theme.text)
                                Text("(OKX 必填)").font(.system(size: 8.5)).foregroundColor(Theme.amber)
                                Spacer()
                                Button(showPassphrase ? "隐藏" : "显示") {
                                    showPassphrase.toggle()
                                }
                                .font(.system(size: 9))
                                Button("粘贴") {
                                    if let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) {
                                        passphrase = text
                                    }
                                }
                                .font(.system(size: 9))
                            }
                            if showPassphrase {
                                TextField("申请 API 时设置的口令", text: $passphrase)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 10, design: .monospaced))
                            } else {
                                SecureField("申请 API 时设置的口令", text: $passphrase)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 10, design: .monospaced))
                            }
                        }
                    }

                    // Result message banner
                    if let resultMessage {
                        HStack(spacing: 6) {
                            Image(systemName: isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundColor(isSuccess ? Theme.green : Theme.red)
                                .font(.system(size: 10))
                            Text(resultMessage)
                                .font(.system(size: 9.5))
                                .foregroundColor(isSuccess ? Theme.green : Theme.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isSuccess ? Theme.green.opacity(0.08) : Theme.red.opacity(0.08))
                        .cornerRadius(Radius.tag)
                    }

                    Text("安全提示：请确保在交易所仅勾选了「读取」权限，切勿开启交易或提现。")
                        .font(.system(size: 9))
                        .foregroundColor(Theme.dim)
                }
                .padding(16)
            }

            Divider().overlay(Theme.separator)

            // Bottom action buttons
            HStack(spacing: 10) {
                Button("仅保存") {
                    let pair = KeyPair(key: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                                       secret: secretKey.trimmingCharacters(in: .whitespacesAndNewlines),
                                       passphrase: passphrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : passphrase.trimmingCharacters(in: .whitespacesAndNewlines),
                                       source: "手动输入")
                    model.updateCredentials(pair: pair, for: exchange, testnet: isTestnet)
                    dismiss()
                }
                .font(.system(size: 10))
                .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || secretKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()

                Button {
                    Task {
                        isTesting = true
                        resultMessage = nil
                        let res = await model.testAndSaveManual(
                            exchange: exchange,
                            testnet: isTestnet,
                            key: apiKey,
                            secret: secretKey,
                            passphrase: passphrase
                        )
                        isTesting = false
                        isSuccess = res.ok
                        resultMessage = res.message
                        if res.ok {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                                dismiss()
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if isTesting { ProgressView().controlSize(.small).scaleEffect(0.7) }
                        Text(isTesting ? "测试中…" : "测试并保存")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                }
                .disabled(isTesting || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || secretKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(14)
        }
        .frame(width: 440, height: 480)
        .background(Theme.settingsBackground)
        .preferredColorScheme(.light)
    }
}
