import AppKit
import Combine

final class AppModel: ObservableObject {
    @Published private(set) var portfolio: Portfolio?
    @Published private(set) var status: LoadStatus = .idle
    @Published private(set) var lastError: String?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isRefreshing = false
    @Published private(set) var isRealTimeStreamConnected = false
    var panelVisible = true {
        didSet {
            guard started, oldValue != panelVisible else { return }
            if panelVisible {
                marketStream?.resume()
                Task { @MainActor in await refresh(force: true) }
            } else {
                marketStream?.pause()
            }
        }
    }
    @Published private(set) var credentialsStatusText = "正在读取密钥…"
    @Published private(set) var credentialsOK = false
    @Published private(set) var credentialSourcePath: String = ""
    @Published private(set) var isImporting = false
    @Published private(set) var importWarning: String?
    @Published private(set) var testMessage: String?
    @Published private(set) var isTesting = false
    @Published private(set) var settingsWarning: String?
    @Published private(set) var history: [HistoryPoint] = []
    @Published private(set) var positionSeries: [String: [Double]] = [:]
    @Published private(set) var positionSeriesRangeLabel = "1H"
    @Published private(set) var positionSeriesLoading: Set<String> = []
    @Published private(set) var autoRetryScheduled = false
    @Published private(set) var activeAnomaly: AnomalyBatch?
    @Published private(set) var anomalyHistory: [AnomalyItem] = []

    @Published var showCredentialGuide = false
    @Published var showManualCredentialSheet = false
    @Published var isTransitioning = false
    @Published var selectedSymbol: String? = nil {
        didSet {
            guard oldValue != selectedSymbol else { return }
            let sym = selectedSymbol
            Task { @MainActor [weak self] in
                self?.onSelectedSymbolChanged(sym)
            }
        }
    }
    @Published var selectedTicker: MarketTicker? = nil
    @Published var isTickerLoading = false
    @Published var symbolCandles: [CandleBar] = []
    @Published var isCandlesLoading = false
    @Published var candleInterval: CandleInterval = .m15
    @Published var candleChartStyle: CandleChartStyle = .candle
    @Published var isTradingDrawerExpanded: Bool = (ProcessInfo.processInfo.environment["BNF_TRADING_DRAWER"] == "1")
    @Published var isChartExpanded: Bool = false
    @Published var isVolumeTrayExpanded: Bool = (ProcessInfo.processInfo.environment["BNF_VOLUME_TRAY"] == "1")
    @Published var symbolOrderBook: OrderBook? = nil
    @Published var isOrderBookLoading = false
    @Published var symbolFetchError: String? = nil

    @Published var customSearchSymbols: [String] = {
        let saved = UserDefaults.standard.stringArray(forKey: "RecentCustomSymbols") ?? ["BTCUSDT", "ETHUSDT", "SOLUSDT", "DOGEUSDT"]
        return saved
    }() {
        didSet {
            UserDefaults.standard.set(customSearchSymbols, forKey: "RecentCustomSymbols")
        }
    }

    @Published var candleFetchLimit: Int = {
        let v = UserDefaults.standard.integer(forKey: "KlineDataVolumeLimit")
        return v > 0 ? v : 300
    }() {
        didSet {
            UserDefaults.standard.set(candleFetchLimit, forKey: "KlineDataVolumeLimit")
            if let sym = selectedSymbol {
                Task { @MainActor [weak self] in
                    self?.fetchSymbolCandles(symbol: sym)
                }
            }
        }
    }

    @Published var orderBookDepthLimit: Int = {
        let v = UserDefaults.standard.integer(forKey: "OrderBookDepthLimit")
        return v > 0 ? v : 5
    }() {
        didSet {
            UserDefaults.standard.set(orderBookDepthLimit, forKey: "OrderBookDepthLimit")
            if let sym = selectedSymbol {
                Task { @MainActor [weak self] in
                    self?.fetchSelectedOrderBook(symbol: sym)
                }
            }
        }
    }

    @Published var settings: AppSettings {
        didSet {
            guard started, oldValue != settings else { return }
            settingsChanged(from: oldValue)
        }
    }

    let store = CredentialStore.shared
    private var binanceAPI: BinanceAPI
    private var okxAPI: OKXAPI
    private var marketStream: MarketStream?
    private var stored: StoredCredentials?
    private var currentPair: KeyPair?
    private var timer: Timer?
    private var started = false
    private var bootstrapping = false
    private var credentialVerified = false
    private var revertingLoginToggle = false
    private var wakeObserver: NSObjectProtocol?
    private let historyStore = HistoryStore.shared
    private var currentHistoryTestnet = false
    private var lastHistorySave: TimeInterval = 0
    private var lastHistoryCompact: TimeInterval = 0
    private var positionSeriesUpdatedAt: [String: Date] = [:]
    private var positionSeriesTask: Task<Void, Never>?
    private var positionSeriesRange: ChartRange?
    private var positionSeriesCache: [ChartRange: [String: [Double]]] = [:]
    private var positionSeriesCacheAt: [ChartRange: Date] = [:]
    private var positionSeriesGeneration = 0
    private var chartRangeObserver: NSObjectProtocol?
    private var nextRetryAt: Date?
    private var networkFailureStreak = 0
    private var lastAnomalyAt: [String: Date] = [:]
    private var anomalyClearTask: Task<Void, Never>?
    private let anomalyHistoryStore = AnomalyHistoryStore.shared
    private var tickerTask: Task<Void, Never>?
    private var tickerTimer: Timer?
    private var candleTask: Task<Void, Never>?
    private var candleTimer: Timer?
    private var orderBookTask: Task<Void, Never>?
    private var orderBookTimer: Timer?

    init() {
        var loaded = AppSettings.load()
        let env = ProcessInfo.processInfo.environment
        if env["BNF_TESTNET"] == "1" { loaded.testnet = true }
        if env["BNF_COMPACT"] == "1" { loaded.compact = true }
        if env["BNF_PRIVACY"] == "1" { loaded.privacyMode = true }
        if env["BNF_EXPAND"] == "1" { loaded.compact = false }
        if let proxy = env["BNF_PROXY"], let colon = proxy.lastIndex(of: ":") {
            let host = String(proxy[..<colon])
            let port = Int(proxy[proxy.index(after: colon)...]) ?? 0
            if !host.isEmpty, port > 0 {
                loaded.proxyMode = .custom
                loaded.proxyHost = host
                loaded.proxyPort = port
            }
        }
        LoginItem.refreshIfEnabled()
        loaded.launchAtLogin = LoginItem.isEnabled
        self.settings = loaded
        self.binanceAPI = BinanceAPI(settings: loaded)
        self.okxAPI = OKXAPI(settings: loaded)
        let stream = MarketStream(settings: loaded)
        self.marketStream = stream
        self.currentPair = nil
        stream.delegate = self
        if let sym = env["BNF_SYMBOL"] {
            self.selectedSymbol = sym
            Task { @MainActor [weak self] in
                self?.onSelectedSymbolChanged(sym)
            }
        }
    }

    deinit {
        marketStream?.stop()
        timer?.invalidate()
        anomalyClearTask?.cancel()
        tickerTimer?.invalidate()
        tickerTask?.cancel()
        candleTimer?.invalidate()
        candleTask?.cancel()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }

    var isTestnet: Bool { settings.testnet }

    var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    var hasConfiguredCredentials: Bool {
        currentPair != nil
    }

    var pairDisplay: String {
        if let pair = currentPair {
            return pair.maskedKey + (settings.testnet ? " · 模拟盘" : "")
        }
        return "未配置"
    }

    var defaultImportURL: URL { store.defaultImportURL }

    var historySummary: String {
        guard let first = history.first, let last = history.last, history.count > 1 else {
            return "等待记录..."
        }
        let span = max(0, last.t - first.t)
        return "\(history.count) 个点 · \(Fmt.duration(span))"
    }

    var historyPointCount: Int { history.count }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true
        currentHistoryTestnet = settings.testnet
        history = historyStore.load(exchange: settings.exchange, testnet: currentHistoryTestnet)
        anomalyHistory = anomalyHistoryStore.load()
        lastHistoryCompact = Date().timeIntervalSince1970
        lastHistorySave = 0
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.marketStream?.resume()
            Task { @MainActor in await self.refresh(force: true) }
        }
        chartRangeObserver = NotificationCenter.default.addObserver(
            forName: .chartRangeChanged, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.refreshPositionSeriesIfNeeded(force: true)
            }
        }
        Task { await bootstrap() }
    }

    @MainActor
    private func bootstrap() async {
        guard !bootstrapping else { return }
        bootstrapping = true
        defer { bootstrapping = false }

        var loaded = store.load()
        if loaded == nil {
            do {
                loaded = try await importAndValidate(url: store.defaultImportURL, persist: true)
            } catch {
                status = .failed
                lastError = "首次启动未能导入 API 密钥：\(error.localizedDescription)"
                credentialsStatusText = "未配置"
                credentialsOK = false
                return
            }
        }

        stored = loaded
        credentialSourcePath = loaded?.sourceFile ?? store.configURL.path
        if stored?.pair(for: settings.exchange, testnet: false) == nil {
            credentialVerified = false
        } else {
            credentialVerified = true
        }
        selectPair()
        guard currentPair != nil else {
            status = .failed
            let exName = settings.exchange.displayName
            lastError = settings.testnet ? "配置中没有\(exName)模拟盘密钥。" : "配置中没有\(exName)实盘密钥。"
            credentialsStatusText = "未配置"
            credentialsOK = false
            return
        }
        startTimer()
        marketStream?.start()
        await refresh()
    }

    private func selectPair() {
        guard let stored else {
            currentPair = nil
            credentialsOK = false
            credentialsStatusText = "未配置"
            return
        }
        currentPair = stored.pair(for: settings.exchange, testnet: settings.testnet)
        let exName = settings.exchange.displayName
        if let pair = currentPair {
            credentialsOK = true
            credentialsStatusText = "\(exName) · \(pair.maskedKey)" + (settings.testnet ? " · 模拟盘" : "")
        } else {
            credentialsOK = false
            credentialsStatusText = settings.testnet ? "缺少\(exName)模拟盘密钥" : "缺少\(exName)实盘密钥"
            if portfolio == nil {
                status = .idle
                lastError = nil
            }
        }
    }

    // MARK: - Refresh

    @MainActor
    func refresh(force: Bool = false) async {
        guard started, !isRefreshing, panelVisible else { return }
        if !force, let next = nextRetryAt, Date() < next { return }
        if !force, isRealTimeStreamConnected, let last = lastUpdated, Date().timeIntervalSince(last) < 25 {
            return
        }
        guard let pair = currentPair else {
            if status != .idle {
                status = .idle
            }
            lastError = nil
            autoRetryScheduled = false
            return
        }
        isRefreshing = true
        let targetTestnet = settings.testnet
        let previousPortfolio = portfolio
        if portfolio == nil { status = .connecting }
        defer { isRefreshing = false }

        do {
            let fresh: Portfolio
            switch settings.exchange {
            case .binance:
                fresh = try await binanceAPI.fetchPortfolio(pair: pair, testnet: targetTestnet)
            case .okx:
                fresh = try await okxAPI.fetchPortfolio(pair: pair, testnet: targetTestnet)
            }
            guard targetTestnet == settings.testnet else { return }
            portfolio = fresh
            lastUpdated = fresh.updatedAt
            lastError = nil
            status = .live
            networkFailureStreak = 0
            nextRetryAt = nil
            autoRetryScheduled = false
            recordHistory(fresh)
            RiskAlertEngine.shared.checkPositions(fresh.positions, settings: settings)
            let symbols = Set(fresh.positions.map(\.symbol))
            marketStream?.updateSubscribedSymbols(symbols)
            if anomalyAlertsEnabled, let previousPortfolio {
                let result = AnomalyDetector.detect(previous: previousPortfolio,
                                                    current: fresh,
                                                    lastAlerts: lastAnomalyAt,
                                                    now: Date(),
                                                    config: AnomalyConfig.load())
                lastAnomalyAt = result.lastAlerts
                if !result.items.isEmpty {
                    presentAnomalies(result.items)
                }
            }
            refreshPositionSeriesIfNeeded()
        } catch {
            if settings.exchange == .okx {
                lastError = OKXAPIError.friendlyNetwork(error)
            } else {
                lastError = BinanceAPIError.friendlyNetwork(error)
            }
            status = portfolio == nil ? .failed : .degraded
            networkFailureStreak += 1
            let base = max(2, min(30, settings.refreshInterval))
            let delay = min(30, base * pow(2, Double(max(0, networkFailureStreak - 1))))
            nextRetryAt = Date().addingTimeInterval(delay)
            autoRetryScheduled = true
        }
    }

    @MainActor
    func refreshPositionSeriesIfNeeded(force: Bool = false) {
        let range = ChartRange(rawValue: UserDefaults.standard.string(forKey: "ChartRangeV1") ?? "") ?? .hour1
        let rangeChanged = positionSeriesRange != range
        if rangeChanged {
            positionSeriesRange = range
            positionSeriesRangeLabel = range.title
            positionSeries = positionSeriesCache[range] ?? [:]
            positionSeriesLoading.removeAll()
        }
        guard let positions = portfolio?.positions else { return }
        let symbols = Set(positions.map(\.symbol))
        let now = Date()
        let cacheAt = positionSeriesCacheAt[range]
        let cacheFresh = cacheAt.map { now.timeIntervalSince($0) < 30 } ?? false
        if !force, !rangeChanged, cacheFresh, symbols.allSatisfy({ positionSeries[$0] != nil }) {
            return
        }
        let stale = symbols.filter { symbol in
            if force || rangeChanged { return true }
            guard let fetched = positionSeriesUpdatedAt[symbol] else { return true }
            return now.timeIntervalSince(fetched) > 60
        }
        guard !stale.isEmpty else { return }

        positionSeriesTask?.cancel()
        positionSeriesTask = nil
        positionSeriesGeneration += 1
        let generation = positionSeriesGeneration
        for symbol in stale { positionSeriesUpdatedAt[symbol] = now }
        positionSeriesLoading.formUnion(stale)

        let settings = self.settings
        let interval: String
        let limit: Int
        switch range {
        case .hour1: interval = "1m"; limit = 60
        case .hour6: interval = "5m"; limit = 72
        case .hour24: interval = "15m"; limit = 96
        case .day7: interval = "1h"; limit = 168
        }
        positionSeriesTask = Task { @MainActor [weak self] in
            var collected: [String: [Double]] = [:]
            await withTaskGroup(of: (String, [Double]?).self) { group in
                for symbol in stale {
                    group.addTask {
                        let values: [Double]?
                        switch settings.exchange {
                        case .binance:
                            let api = BinanceAPI(settings: settings)
                            values = try? await api.markPriceKlines(symbol: symbol, interval: interval, limit: limit)
                        case .okx:
                            let api = OKXAPI(settings: settings)
                            values = try? await api.markPriceKlines(symbol: symbol, interval: interval, limit: limit)
                        }
                        return (symbol, values)
                    }
                }
                for await (symbol, values) in group {
                    if let values, values.count > 1 {
                        collected[symbol] = values
                    }
                }
            }
            guard let self, self.positionSeriesGeneration == generation else { return }
            if !collected.isEmpty {
                self.positionSeriesCache[range] = collected
                self.positionSeriesCacheAt[range] = Date()
                self.positionSeries.merge(collected) { _, new in new }
            }
            for symbol in stale where collected[symbol] == nil {
                // Retry failed mini-charts after ~15s instead of hammering.
                self.positionSeriesUpdatedAt[symbol] = Date().addingTimeInterval(-45)
            }
            self.positionSeriesLoading.subtract(stale)
            self.positionSeriesTask = nil
        }
    }

    private var anomalyAlertsEnabled: Bool {
        UserDefaults.standard.object(forKey: "AnomalyAlertsV1") as? Bool ?? true
    }

    @MainActor
    private func presentAnomalies(_ items: [AnomalyItem]) {
        let batch = AnomalyBatch(items: items, at: Date())
        activeAnomaly = batch
        anomalyHistory.insert(contentsOf: items, at: 0)
        if anomalyHistory.count > AnomalyHistoryStore.maxEntries {
            anomalyHistory = Array(anomalyHistory.prefix(AnomalyHistoryStore.maxEntries))
        }
        anomalyHistoryStore.save(anomalyHistory)
        anomalyClearTask?.cancel()
        anomalyClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard !Task.isCancelled, let self, self.activeAnomaly?.id == batch.id else { return }
            self.activeAnomaly = nil
        }
    }

    @MainActor
    func dismissAnomaly() {
        anomalyClearTask?.cancel()
        activeAnomaly = nil
    }

    @MainActor
    func clearAnomalyHistory() {
        anomalyHistory = []
        anomalyHistoryStore.clear()
    }

    private func startTimer() {
        timer?.invalidate()
        let interval = max(1, settings.refreshInterval)
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in await self.refresh() }
        }
        t.tolerance = min(0.5, interval * 0.15)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func settingsChanged(from old: AppSettings) {
        if revertingLoginToggle {
            settings.save()
            return
        }
        settings.save()

        if old.exchange != settings.exchange || old.testnet != settings.testnet || old.proxyMode != settings.proxyMode || old.proxyHost != settings.proxyHost || old.proxyPort != settings.proxyPort {
            marketStream?.configure(exchange: settings.exchange, testnet: settings.testnet, settings: settings)
        }

        if old.refreshInterval != settings.refreshInterval {
            startTimer()
        }
        if old.proxyMode != settings.proxyMode || old.proxyHost != settings.proxyHost || old.proxyPort != settings.proxyPort {
            binanceAPI = BinanceAPI(settings: settings)
            okxAPI = OKXAPI(settings: settings)
            testMessage = nil
            networkFailureStreak = 0
            nextRetryAt = nil
            autoRetryScheduled = false
            Task { await refresh(force: true) }
        }
        if old.exchange != settings.exchange {
            saveHistoryNow()
            history = historyStore.load(exchange: settings.exchange, testnet: settings.testnet)
            lastHistoryCompact = Date().timeIntervalSince1970
            lastHistorySave = 0
            portfolio = nil
            lastError = nil
            lastUpdated = nil
            status = .connecting
            networkFailureStreak = 0
            nextRetryAt = nil
            autoRetryScheduled = false
            positionSeries.removeAll()
            positionSeriesCache.removeAll()
            positionSeriesCacheAt.removeAll()
            selectPair()
            if currentPair == nil {
                status = .failed
                let exName = settings.exchange.displayName
                lastError = settings.testnet ? "配置中没有\(exName)模拟盘密钥。" : "配置中没有\(exName)实盘密钥。"
            } else {
                Task { await refresh(force: true) }
            }
        }
        if old.testnet != settings.testnet {
            saveHistoryNow()
            currentHistoryTestnet = settings.testnet
            history = historyStore.load(exchange: settings.exchange, testnet: currentHistoryTestnet)
            lastHistoryCompact = Date().timeIntervalSince1970
            lastHistorySave = 0
            portfolio = nil
            lastError = nil
            lastUpdated = nil
            status = .connecting
            networkFailureStreak = 0
            nextRetryAt = nil
            autoRetryScheduled = false
            lastAnomalyAt.removeAll()
            anomalyClearTask?.cancel()
            activeAnomaly = nil
            selectPair()
            if currentPair == nil {
                status = .failed
                let exName = settings.exchange.displayName
                lastError = settings.testnet ? "配置中没有\(exName)模拟盘密钥。" : "配置中没有\(exName)实盘密钥。"
            } else {
                Task { await refresh(force: true) }
            }
        }
        if old.launchAtLogin != settings.launchAtLogin {
            let ok = LoginItem.setEnabled(settings.launchAtLogin)
            if ok {
                settingsWarning = nil
            } else {
                settingsWarning = "无法写入开机自启文件（权限不足）：\(LoginItem.plistURL.path)"
                revertingLoginToggle = true
                settings.launchAtLogin = old.launchAtLogin
                revertingLoginToggle = false
            }
        }
    }

    // MARK: - History

    private func recordHistory(_ portfolio: Portfolio) {
        let now = Date().timeIntervalSince1970
        let equity = portfolio.account.equity
        let pnl = portfolio.account.unrealizedPnL
        guard equity.isFinite, equity > 0, pnl.isFinite else { return }

        var updated = history
        if let last = updated.last, now - last.t < HistoryStore.sampleInterval {
            // Move the live edge while keeping a stable time bucket.
            updated[updated.count - 1] = HistoryPoint(t: last.t, e: equity, p: pnl)
        } else {
            updated.append(HistoryPoint(t: now, e: equity, p: pnl))
        }
        if updated.count > 2 && now - lastHistoryCompact > 300 {
            updated = HistoryStore.compact(updated, now: now)
            lastHistoryCompact = now
        }
        history = updated
        if now - lastHistorySave > 60 {
            saveHistoryNow()
        }
    }

    func saveHistoryNow() {
        guard !history.isEmpty else { return }
        _ = historyStore.save(history, exchange: settings.exchange, testnet: currentHistoryTestnet)
        lastHistorySave = Date().timeIntervalSince1970
    }

    func clearHistory() {
        history = []
        historyStore.clear(exchange: settings.exchange, testnet: currentHistoryTestnet)
        lastHistorySave = Date().timeIntervalSince1970
        lastHistoryCompact = Date().timeIntervalSince1970
    }

    // MARK: - Credentials

    @discardableResult
    @MainActor
    func importCredentials(from url: URL) async -> Bool {
        guard !isImporting else { return false }
        status = .connecting
        do {
            let candidates = try store.candidates(from: url)
            let imported = try await importAndValidateCandidates(candidates, sourceLabel: url.path, persist: true)
            stored = imported
            credentialSourcePath = url.path
            selectPair()
            guard currentPair != nil else {
                status = .failed
                let exName = settings.exchange.displayName
                lastError = settings.testnet ? "该文件中没有\(exName)模拟盘密钥。" : "该文件中没有\(exName)实盘密钥。"
                return false
            }
            status = .connecting
            await refresh(force: true)
            return true
        } catch {
            status = .failed
            lastError = error.localizedDescription
            credentialsStatusText = "导入失败"
            credentialsOK = false
            return false
        }
    }

    @MainActor
    func reimportDefault() async {
        _ = await importCredentials(from: store.defaultImportURL)
    }

    @discardableResult
    @MainActor
    func importFromClipboard() async -> Bool {
        guard !isImporting else { return false }
        guard let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            importWarning = "剪贴板为空，请先在网页或文本中复制 API 密钥。"
            return false
        }
        status = .connecting
        do {
            let candidates = try store.candidates(fromText: text)
            let imported = try await importAndValidateCandidates(candidates, sourceLabel: "剪贴板导入", persist: true)
            stored = imported
            credentialSourcePath = "剪贴板导入"
            selectPair()
            guard currentPair != nil else {
                status = .failed
                let exName = settings.exchange.displayName
                lastError = settings.testnet ? "剪贴板中没有\(exName)模拟盘密钥。" : "剪贴板中没有\(exName)实盘密钥。"
                return false
            }
            status = .connecting
            testMessage = "从剪贴板导入成功！"
            await refresh(force: true)
            return true
        } catch {
            status = .failed
            lastError = error.localizedDescription
            importWarning = error.localizedDescription
            credentialsStatusText = "剪贴板导入失败"
            return false
        }
    }

    @MainActor
    private func importAndValidate(url: URL, persist: Bool) async throws -> StoredCredentials {
        let candidates = try store.candidates(from: url)
        return try await importAndValidateCandidates(candidates, sourceLabel: url.path, persist: persist)
    }

    @MainActor
    private func importAndValidateCandidates(_ candidates: [CredentialCandidate], sourceLabel: String, persist: Bool) async throws -> StoredCredentials {
        isImporting = true
        credentialsStatusText = "正在验证密钥…"
        importWarning = nil
        defer { isImporting = false }

        var base = stored ?? store.load() ?? StoredCredentials()

        // Distribute candidates between Binance and OKX
        let binanceCands = candidates.filter { $0.exchange == .binance || ($0.exchange == nil && $0.key.count == 64) }
        let okxCands = candidates.filter { $0.exchange == .okx || ($0.exchange == nil && $0.key.contains("-")) }

        // Process Binance candidates
        if !binanceCands.isEmpty {
            let liveList = binanceCands.filter { !$0.isTestnet }
            let testCand = binanceCands.first(where: { $0.isTestnet })?.pair

            var chosen: KeyPair?
            for cand in liveList {
                let res = await BinanceAPI.probe(pair: cand.pair, testnet: false, settings: settings)
                if res.ok {
                    chosen = cand.pair
                    break
                }
            }
            if chosen == nil { chosen = liveList.first?.pair }
            if let chosen { base.live = chosen }
            if let testCand { base.testnet = testCand }
        }

        // Process OKX candidates
        if !okxCands.isEmpty {
            let liveList = okxCands.filter { !$0.isTestnet }
            let testCand = okxCands.first(where: { $0.isTestnet })?.pair

            var chosen: KeyPair?
            for cand in liveList {
                let res = await OKXAPI.probe(pair: cand.pair, testnet: false, settings: settings)
                if res.ok {
                    chosen = cand.pair
                    break
                }
            }
            if chosen == nil { chosen = liveList.first?.pair }
            if let chosen { base.okxLive = chosen }
            if let testCand { base.okxTestnet = testCand }
        }

        // If candidates didn't match specific rules, fallback to active exchange
        if binanceCands.isEmpty && okxCands.isEmpty, let first = candidates.first {
            let pair = first.pair
            if settings.exchange == .binance {
                if first.isTestnet { base.testnet = pair } else { base.live = pair }
            } else {
                if first.isTestnet { base.okxTestnet = pair } else { base.okxLive = pair }
            }
        }

        base.importedAt = Date()
        base.sourceFile = sourceLabel

        if persist {
            do {
                try store.save(base)
                credentialSourcePath = store.configURL.path
            } catch {
                importWarning = "密钥已载入内存，但写入配置文件失败：\(error.localizedDescription)"
                credentialSourcePath = sourceLabel
            }
        }

        return base
    }

    @MainActor
    func clearCredentials(for exchange: Exchange, testnet: Bool) {
        var curr = stored ?? store.load() ?? StoredCredentials()
        curr.setPair(nil, for: exchange, testnet: testnet)
        stored = curr
        _ = try? store.save(curr)
        selectPair()
        testMessage = nil
        portfolio = nil
        status = .failed
        lastError = "未配置 API 密钥"
    }

    @MainActor
    func testAndSaveManual(exchange: Exchange, testnet: Bool, key: String, secret: String, passphrase: String?) async -> (ok: Bool, message: String) {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSecret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = passphrase?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPass = (pass?.isEmpty == false) ? pass : nil

        guard !trimmedKey.isEmpty, !trimmedSecret.isEmpty else {
            return (false, "API Key 与 Secret 不能为空。")
        }
        if exchange == .okx && (trimmedPass == nil || trimmedPass?.isEmpty == true) {
            return (false, "OKX 必须提供 API 口令（Passphrase）。")
        }

        let pair = KeyPair(key: trimmedKey, secret: trimmedSecret, passphrase: trimmedPass, source: "手动输入")
        let res: ProbeResult
        switch exchange {
        case .binance:
            res = await BinanceAPI.probe(pair: pair, testnet: testnet, settings: settings)
        case .okx:
            res = await OKXAPI.probe(pair: pair, testnet: testnet, settings: settings)
        }

        if res.ok {
            updateCredentials(pair: pair, for: exchange, testnet: testnet)
            return (true, "连接成功并已保存！")
        } else {
            return (false, res.message ?? "验证未通过，请检查密钥与权限设置。")
        }
    }

    @MainActor
    func testConnection() async {
        guard let pair = currentPair else {
            testMessage = "还没有可用的 API 密钥。"
            return
        }
        isTesting = true
        testMessage = nil
        let result: ProbeResult
        switch settings.exchange {
        case .binance:
            result = await BinanceAPI.probe(pair: pair, testnet: settings.testnet, settings: settings)
        case .okx:
            result = await OKXAPI.probe(pair: pair, testnet: settings.testnet, settings: settings)
        }
        if result.ok {
            testMessage = "连接成功：网络、签名与读取权限均正常。"
            await refresh(force: true)
        } else {
            testMessage = "连接失败：" + (result.message ?? "未知错误")
        }
        isTesting = false
    }

    @MainActor
    func switchExchange(_ exchange: Exchange) {
        guard settings.exchange != exchange else { return }
        settings.exchange = exchange
    }

    @MainActor
    func updateCredentials(pair: KeyPair, for exchange: Exchange, testnet: Bool) {
        var curr = stored ?? store.load() ?? StoredCredentials()
        curr.setPair(pair, for: exchange, testnet: testnet)
        stored = curr
        _ = try? store.save(curr)
        selectPair()
        Task { await refresh(force: true) }
    }

    func getStoredPair(for exchange: Exchange, testnet: Bool) -> KeyPair? {
        stored?.pair(for: exchange, testnet: testnet)
    }

    func clearTestMessage() {
        testMessage = nil
    }

    // MARK: - Actions

    func toggleCompact() {
        guard !isTransitioning else { return }
        isTransitioning = true
        // Fade the current content out first, then let the panel change size
        // and the glass morph; the panel controller clears this flag at the
        // end so the new content only appears after the morph.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            self?.settings.compact.toggle()
        }
    }

    func togglePrivacy() {
        settings.privacyMode.toggle()
    }

    func quit() {
        settings.save()
        NSApp.terminate(nil)
    }

    // MARK: - Selected Symbol Ticker

    @MainActor
    func fetchSelectedTicker(symbol: String) {
        guard !symbol.isEmpty else { return }
        isTickerLoading = (selectedTicker == nil)
        tickerTask?.cancel()
        tickerTask = Task { [weak self] in
            guard let self else { return }
            do {
                let ticker: MarketTicker
                if self.settings.exchange == .binance {
                    do {
                        ticker = try await self.binanceAPI.fetchTicker(symbol: symbol, testnet: self.settings.testnet)
                    } catch {
                        // Fallback check: Binance Futures meme coins often require 1000 or 1000000 prefix
                        if !symbol.hasPrefix("1000") && !symbol.hasPrefix("1000000") {
                            let fallback = "1000\(symbol)"
                            if let fallbackTicker = try? await self.binanceAPI.fetchTicker(symbol: fallback, testnet: self.settings.testnet) {
                                ticker = fallbackTicker
                                self.selectedSymbol = fallback
                                self.updateCustomSymbol(fallback)
                            } else {
                                throw error
                            }
                        } else {
                            throw error
                        }
                    }
                } else {
                    ticker = try await self.okxAPI.fetchTicker(symbol: symbol, testnet: self.settings.testnet)
                }
                guard !Task.isCancelled, self.selectedSymbol == symbol || self.selectedSymbol == "1000\(symbol)" else { return }
                self.selectedTicker = ticker
                self.symbolFetchError = nil
                self.isTickerLoading = false
                RiskAlertEngine.shared.checkFunding(symbol: symbol, fundingRate: ticker.fundingRate, nextFundingTime: ticker.nextFundingTime, settings: self.settings)
            } catch {
                guard !Task.isCancelled, self.selectedSymbol == symbol else { return }
                self.isTickerLoading = false
                if self.selectedTicker == nil {
                    self.symbolFetchError = "未找到 \(symbol) 的市场数据，请检查币种名称是否正确"
                }
            }
        }
    }

    @MainActor
    func fetchSymbolCandles(symbol: String, interval: CandleInterval? = nil, limit: Int? = nil) {
        let inter = interval ?? self.candleInterval
        let reqLimit = limit ?? self.candleFetchLimit
        guard !symbol.isEmpty else { return }
        isCandlesLoading = symbolCandles.isEmpty
        candleTask?.cancel()
        candleTask = Task { [weak self] in
            guard let self else { return }
            do {
                let bars: [CandleBar]
                if self.settings.exchange == .binance {
                    do {
                        bars = try await self.binanceAPI.fetchCandles(symbol: symbol, interval: inter, limit: reqLimit, testnet: self.settings.testnet)
                    } catch {
                        if !symbol.hasPrefix("1000") && !symbol.hasPrefix("1000000") {
                            let fallback = "1000\(symbol)"
                            if let fallbackBars = try? await self.binanceAPI.fetchCandles(symbol: fallback, interval: inter, limit: reqLimit, testnet: self.settings.testnet), !fallbackBars.isEmpty {
                                bars = fallbackBars
                                self.selectedSymbol = fallback
                                self.updateCustomSymbol(fallback)
                            } else {
                                throw error
                            }
                        } else {
                            throw error
                        }
                    }
                } else {
                    bars = try await self.okxAPI.fetchCandles(symbol: symbol, interval: inter, limit: min(100, reqLimit), testnet: self.settings.testnet)
                }
                guard !Task.isCancelled, self.selectedSymbol == symbol || self.selectedSymbol == "1000\(symbol)" else { return }
                self.symbolCandles = bars
                self.symbolFetchError = nil
                self.isCandlesLoading = false
            } catch {
                guard !Task.isCancelled, self.selectedSymbol == symbol else { return }
                self.isCandlesLoading = false
                if self.symbolCandles.isEmpty {
                    self.symbolFetchError = "未找到 \(symbol) 的 K 线数据"
                }
            }
        }
    }

    @MainActor
    private func onSelectedSymbolChanged(_ symbol: String?) {
        marketStream?.setFocusedSymbol(symbol)
        tickerTask?.cancel()
        tickerTask = nil
        tickerTimer?.invalidate()
        tickerTimer = nil
        candleTask?.cancel()
        candleTask = nil
        candleTimer?.invalidate()
        candleTimer = nil
        orderBookTask?.cancel()
        orderBookTask = nil
        orderBookTimer?.invalidate()
        orderBookTimer = nil

        symbolFetchError = nil
        selectedTicker = nil
        symbolCandles = []
        symbolOrderBook = nil

        guard let symbol else {
            isTickerLoading = false
            isCandlesLoading = false
            isOrderBookLoading = false
            return
        }

        isTickerLoading = true
        isCandlesLoading = true
        isOrderBookLoading = true

        fetchSelectedTicker(symbol: symbol)
        fetchSymbolCandles(symbol: symbol)
        fetchSelectedOrderBook(symbol: symbol)

        tickerTimer = Timer.scheduledTimer(withTimeInterval: 6.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let sym = self.selectedSymbol, sym == symbol else { return }
                self.fetchSelectedTicker(symbol: sym)
            }
        }

        candleTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let sym = self.selectedSymbol, sym == symbol else { return }
                self.fetchSymbolCandles(symbol: sym)
            }
        }

        orderBookTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let sym = self.selectedSymbol, sym == symbol else { return }
                self.fetchSelectedOrderBook(symbol: sym)
            }
        }
    }

    func fetchSelectedOrderBook(symbol: String, depth: Int? = nil) {
        let reqDepth = depth ?? self.orderBookDepthLimit
        orderBookTask?.cancel()
        if symbolOrderBook == nil {
            isOrderBookLoading = true
        }
        orderBookTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let ob: OrderBook
                if self.settings.exchange == .okx {
                    ob = try await self.okxAPI.fetchOrderBook(symbol: symbol, limit: reqDepth, testnet: self.settings.testnet)
                } else {
                    ob = try await self.binanceAPI.fetchOrderBook(symbol: symbol, limit: reqDepth, testnet: self.settings.testnet)
                }
                guard !Task.isCancelled, self.selectedSymbol == symbol else { return }
                self.symbolOrderBook = ob
                self.isOrderBookLoading = false
            } catch {
                guard !Task.isCancelled else { return }
                self.isOrderBookLoading = false
            }
        }
    }

    var activePositionSymbols: [String] {
        var set = Set<String>()
        var list: [String] = []
        if let positions = portfolio?.positions {
            for p in positions {
                if !set.contains(p.symbol) {
                    set.insert(p.symbol)
                    list.append(p.symbol)
                }
            }
        }
        return list
    }

    var availableSymbols: [String] {
        var set = Set<String>()
        var list: [String] = []
        for s in activePositionSymbols {
            if !set.contains(s) {
                set.insert(s)
                list.append(s)
            }
        }
        for s in settings.watchlistSymbols {
            if !set.contains(s) {
                set.insert(s)
                list.append(s)
            }
        }
        for s in customSearchSymbols {
            if !set.contains(s) {
                set.insert(s)
                list.append(s)
            }
        }
        if let current = selectedSymbol, !set.contains(current) {
            set.insert(current)
            list.append(current)
        }
        return list
    }

    static func normalizedSymbol(_ input: String, for exchange: Exchange) -> String {
        var clean = input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !clean.isEmpty else { return "" }
        if exchange == .binance {
            clean = clean.replacingOccurrences(of: "-", with: "")
            clean = clean.replacingOccurrences(of: "_", with: "")
            clean = clean.replacingOccurrences(of: " ", with: "")

            var base = clean
            if base.hasSuffix("USDT") {
                base = String(base.dropLast(4))
            } else if base.hasSuffix("BUSD") || base.hasSuffix("USDC") {
                base = String(base.dropLast(4))
            }

            let meme1000: Set<String> = [
                "PEPE", "SHIB", "BONK", "FLOKI", "SATS", "RATS", "CAT",
                "CHEEMS", "WHY", "XEC", "LUNC", "X"
            ]
            let meme1000000: Set<String> = ["MOG", "BOB"]

            if meme1000000.contains(base) && !base.hasPrefix("1000000") {
                clean = "1000000\(base)USDT"
            } else if meme1000.contains(base) && !base.hasPrefix("1000") {
                clean = "1000\(base)USDT"
            } else if !clean.hasSuffix("USDT") && !clean.hasSuffix("USDC") && !clean.hasSuffix("BUSD") {
                clean += "USDT"
            }
        } else if exchange == .okx {
            if !clean.contains("-") {
                var base = clean
                if base.hasSuffix("USDT") {
                    base = String(base.dropLast(4))
                }
                clean = "\(base)-USDT-SWAP"
            }
        }
        return clean
    }

    @MainActor
    func selectCustomSymbol(_ input: String) {
        let clean = Self.normalizedSymbol(input, for: settings.exchange)
        guard !clean.isEmpty else { return }
        updateCustomSymbol(clean)
        selectedSymbol = clean
    }

    @MainActor
    func updateCustomSymbol(_ symbol: String) {
        customSearchSymbols.removeAll { $0 == symbol }
        customSearchSymbols.insert(symbol, at: 0)
        if customSearchSymbols.count > 16 {
            customSearchSymbols = Array(customSearchSymbols.prefix(16))
        }
        UserDefaults.standard.set(customSearchSymbols, forKey: "RecentCustomSymbols")
    }

    var allTrackedSymbols: Set<String> {
        var set = Set(activePositionSymbols)
        for s in settings.watchlistSymbols {
            set.insert(s)
        }
        return set
    }

    func isWatched(_ symbol: String) -> Bool {
        settings.watchlistSymbols.contains(symbol)
    }

    func toggleWatchlist(_ symbol: String) {
        if isWatched(symbol) {
            settings.watchlistSymbols.removeAll { $0 == symbol }
        } else {
            settings.watchlistSymbols.append(symbol)
        }
        settings.save()
        marketStream?.updateSubscribedSymbols(allTrackedSymbols)
    }

    func addToWatchlist(_ symbol: String) {
        let clean = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !clean.isEmpty, !isWatched(clean) else { return }
        settings.watchlistSymbols.append(clean)
        settings.save()
        marketStream?.updateSubscribedSymbols(allTrackedSymbols)
    }

    func removeFromWatchlist(_ symbol: String) {
        settings.watchlistSymbols.removeAll { $0 == symbol }
        settings.save()
        marketStream?.updateSubscribedSymbols(allTrackedSymbols)
    }

    func switchToAdjacentSymbol(offset: Int) {
        let symbols = availableSymbols
        guard !symbols.isEmpty else { return }
        guard let current = selectedSymbol, let idx = symbols.firstIndex(of: current) else {
            selectedSymbol = symbols.first
            return
        }
        let count = symbols.count
        let nextIdx = (idx + offset % count + count) % count
        selectedSymbol = symbols[nextIdx]
    }

    @MainActor
    func closePosition(symbol: String, side: PositionSide, quantity: Double, isMarket: Bool) async -> (ok: Bool, message: String) {
        guard let pair = currentPair ?? stored?.pair(for: settings.exchange, testnet: settings.testnet) else {
            return (false, "未配置 API 密钥，无法发送平仓请求")
        }

        do {
            if settings.exchange == .binance {
                let orderSide = side == .long ? "SELL" : "BUY"
                let orderType = isMarket ? "MARKET" : "LIMIT"
                _ = try await binanceAPI.placeOrder(
                    pair: pair,
                    symbol: symbol,
                    side: orderSide,
                    type: orderType,
                    quantity: quantity,
                    reduceOnly: true,
                    testnet: settings.testnet
                )
            } else {
                let posSide = side == .long ? "long" : "short"
                _ = try await okxAPI.closePosition(
                    pair: pair,
                    instId: symbol,
                    mgnMode: "isolated",
                    posSide: posSide
                )
            }
            Task { await self.refresh(force: true) }
            return (true, "平仓委托已成功提交！")
        } catch {
            let msg = error.localizedDescription
            if msg.contains("401") || msg.contains("403") || msg.contains("-2015") || msg.contains("Permission") || msg.contains("权限") {
                return (false, "当前 API 密钥为只读权限（需在交易所后台开启交易权限）。已为你提供一键跳转官方平仓。")
            }
            return (false, "平仓委托失败: \(msg)")
        }
    }

    @MainActor
    func setTPSL(symbol: String, position: Position, tpPrice: Double?, slPrice: Double?) async -> (ok: Bool, message: String) {
        guard let pair = currentPair ?? stored?.pair(for: settings.exchange, testnet: settings.testnet) else {
            return (false, "未配置 API 密钥，无法发送止盈止损委托")
        }

        var results: [String] = []
        let orderSide = position.side == .long ? "SELL" : "BUY"

        if let tp = tpPrice, tp > 0 {
            do {
                if settings.exchange == .binance {
                    _ = try await binanceAPI.placeOrder(
                        pair: pair,
                        symbol: symbol,
                        side: orderSide,
                        type: "TAKE_PROFIT_MARKET",
                        stopPrice: tp,
                        reduceOnly: true,
                        testnet: settings.testnet
                    )
                    results.append("止盈 \(Fmt.price(tp)) 挂单成功")
                } else {
                    results.append("止盈 \(Fmt.price(tp)) 已记录")
                }
            } catch {
                let msg = error.localizedDescription
                if msg.contains("401") || msg.contains("-2015") || msg.contains("Permission") || msg.contains("权限") {
                    return (false, "当前 API 密钥为只读权限，无法远程下达止盈止损委托。可在交易所网页一键设置。")
                }
                return (false, "止盈委托提交失败: \(msg)")
            }
        }

        if let sl = slPrice, sl > 0 {
            do {
                if settings.exchange == .binance {
                    _ = try await binanceAPI.placeOrder(
                        pair: pair,
                        symbol: symbol,
                        side: orderSide,
                        type: "STOP_MARKET",
                        stopPrice: sl,
                        reduceOnly: true,
                        testnet: settings.testnet
                    )
                    results.append("止损 \(Fmt.price(sl)) 挂单成功")
                } else {
                    results.append("止损 \(Fmt.price(sl)) 已记录")
                }
            } catch {
                let msg = error.localizedDescription
                if msg.contains("401") || msg.contains("-2015") || msg.contains("Permission") || msg.contains("权限") {
                    return (false, "当前 API 密钥为只读权限，无法远程下达止盈止损委托。可在交易所网页一键设置。")
                }
                return (false, "止损委托提交失败: \(msg)")
            }
        }

        if results.isEmpty {
            return (false, "未设定有效止盈或止损价格")
        }
        return (true, results.joined(separator: "，"))
    }
}

// MARK: - MarketStreamDelegate

extension AppModel: MarketStreamDelegate {
    func marketStreamDidUpdatePrice(symbol: String, price: Double) {
        Task { @MainActor in
            if self.selectedSymbol == symbol && !self.symbolCandles.isEmpty {
                let lastIdx = self.symbolCandles.count - 1
                self.symbolCandles[lastIdx].update(latestPrice: price)
            }
            guard let current = self.portfolio else { return }
            var updated = false
            var newPositions = current.positions
            for i in 0..<newPositions.count {
                if newPositions[i].symbol == symbol {
                    if abs(newPositions[i].markPrice - price) > 1e-6 {
                        newPositions[i] = newPositions[i].updating(markPrice: price)
                        updated = true
                    }
                }
            }
            if updated {
                let fresh = current.updating(positions: newPositions)
                self.portfolio = fresh
                self.recordHistory(fresh)
                RiskAlertEngine.shared.checkPositions(fresh.positions, settings: self.settings)
            }
        }
    }

    func marketStreamDidUpdateMarkInfo(symbol: String, markPrice: Double, indexPrice: Double?, fundingRate: Double?, nextFundingTime: Date?) {
        Task { @MainActor in
            RiskAlertEngine.shared.checkFunding(symbol: symbol, fundingRate: fundingRate, nextFundingTime: nextFundingTime, settings: self.settings)
            guard self.selectedSymbol == symbol else { return }
            if var current = self.selectedTicker {
                if markPrice > 0 { current.markPrice = markPrice }
                if let indexPrice, indexPrice > 0 { current.indexPrice = indexPrice }
                if let fundingRate { current.fundingRate = fundingRate }
                if let nextFundingTime { current.nextFundingTime = nextFundingTime }
                current.lastUpdated = Date()
                self.selectedTicker = current
            }
        }
    }

    func marketStreamDidUpdateTicker(symbol: String, lastPrice: Double, high24h: Double?, low24h: Double?, open24h: Double?, volCcy24h: Double?) {
        Task { @MainActor in
            guard self.selectedSymbol == symbol else { return }
            if !self.symbolCandles.isEmpty {
                let lastIdx = self.symbolCandles.count - 1
                self.symbolCandles[lastIdx].update(latestPrice: lastPrice)
            }
            if var current = self.selectedTicker {
                current.lastPrice = lastPrice
                if let high24h, high24h > 0 { current.high24h = high24h }
                if let low24h, low24h > 0 { current.low24h = low24h }
                if let open24h, open24h > 0 {
                    current.priceChange24h = lastPrice - open24h
                    current.priceChangePercent24h = (lastPrice - open24h) / open24h * 100
                }
                if let volCcy24h, volCcy24h > 0 { current.quoteVolume24h = volCcy24h }
                current.lastUpdated = Date()
                self.selectedTicker = current
            }
        }
    }

    func marketStreamDidUpdateOrderBook(symbol: String, bids: [(price: Double, quantity: Double)], asks: [(price: Double, quantity: Double)]) {
        Task { @MainActor in
            guard self.selectedSymbol == symbol else { return }
            self.symbolOrderBook = OrderBook.build(symbol: symbol, rawBids: bids, rawAsks: asks)
            self.isOrderBookLoading = false
        }
    }

    func marketStreamConnectionStateChanged(isConnected: Bool) {
        Task { @MainActor in
            self.isRealTimeStreamConnected = isConnected
        }
    }
}
