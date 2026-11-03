import Foundation
import CFNetwork

protocol MarketStreamDelegate: AnyObject {
    func marketStreamDidUpdatePrice(symbol: String, price: Double)
    func marketStreamDidUpdateMarkInfo(symbol: String, markPrice: Double, indexPrice: Double?, fundingRate: Double?, nextFundingTime: Date?)
    func marketStreamDidUpdateTicker(symbol: String, lastPrice: Double, high24h: Double?, low24h: Double?, open24h: Double?, volCcy24h: Double?)
    func marketStreamDidUpdateOrderBook(symbol: String, bids: [(price: Double, quantity: Double)], asks: [(price: Double, quantity: Double)])
    func marketStreamConnectionStateChanged(isConnected: Bool)
}

extension MarketStreamDelegate {
    func marketStreamDidUpdateMarkInfo(symbol: String, markPrice: Double, indexPrice: Double?, fundingRate: Double?, nextFundingTime: Date?) {}
    func marketStreamDidUpdateTicker(symbol: String, lastPrice: Double, high24h: Double?, low24h: Double?, open24h: Double?, volCcy24h: Double?) {}
    func marketStreamDidUpdateOrderBook(symbol: String, bids: [(price: Double, quantity: Double)], asks: [(price: Double, quantity: Double)]) {}
}

/// Native WebSocket client for real-time market mark price streams (Binance & OKX).
final class MarketStream: @unchecked Sendable {
    weak var delegate: MarketStreamDelegate?

    private var settings: AppSettings
    private var exchange: Exchange
    private var testnet: Bool

    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var pingTimer: Timer?
    private var reconnectTimer: Timer?

    private var subscribedSymbols: Set<String> = []
    private var focusedSymbol: String? = nil
    private(set) var isConnected: Bool = false
    private var isPaused: Bool = false
    private var isExplicitlyStopped: Bool = false
    private var retryAttempt: Int = 0

    private let queue = DispatchQueue(label: "com.binancefloat.marketstream", qos: .utility)

    init(settings: AppSettings) {
        self.settings = settings
        self.exchange = settings.exchange
        self.testnet = settings.testnet
    }

    deinit {
        stop()
    }

    // MARK: - Public Lifecycle

    func start() {
        queue.async {
            self.isExplicitlyStopped = false
            self.isPaused = false
            self.connect()
        }
    }

    func stop() {
        queue.async {
            self.isExplicitlyStopped = true
            self.disconnect()
        }
    }

    func pause() {
        queue.async {
            self.isPaused = true
            self.disconnect()
        }
    }

    func resume() {
        queue.async {
            guard self.isPaused else { return }
            self.isPaused = false
            self.connect()
        }
    }

    func configure(exchange: Exchange, testnet: Bool, settings: AppSettings) {
        queue.async {
            let changed = self.exchange != exchange || self.testnet != testnet
            self.exchange = exchange
            self.testnet = testnet
            self.settings = settings
            if changed {
                self.reconnect()
            }
        }
    }

    func updateSubscribedSymbols(_ symbols: Set<String>) {
        queue.async {
            let old = self.subscribedSymbols
            self.subscribedSymbols = symbols
            if self.exchange == .okx && self.isConnected {
                let toAdd = symbols.subtracting(old)
                let toRemove = old.subtracting(symbols)
                if !toRemove.isEmpty {
                    self.sendOKXSubscription(Array(toRemove), channel: "mark-price", subscribe: false)
                }
                if !toAdd.isEmpty {
                    self.sendOKXSubscription(Array(toAdd), channel: "mark-price", subscribe: true)
                }
            }
        }
    }

    func setFocusedSymbol(_ symbol: String?) {
        queue.async {
            let old = self.focusedSymbol
            self.focusedSymbol = symbol
            if self.exchange == .okx && self.isConnected {
                if let old, old != symbol {
                    self.sendOKXSubscription([old], channel: "tickers", subscribe: false)
                    self.sendOKXSubscription([old], channel: "funding-rate", subscribe: false)
                    self.sendOKXSubscription([old], channel: "books5", subscribe: false)
                }
                if let symbol {
                    self.sendOKXSubscription([symbol], channel: "tickers", subscribe: true)
                    self.sendOKXSubscription([symbol], channel: "funding-rate", subscribe: true)
                    self.sendOKXSubscription([symbol], channel: "books5", subscribe: true)
                }
            }
        }
    }

    // MARK: - Connection

    private func connect() {
        guard !isExplicitlyStopped, !isPaused else { return }
        disconnect()

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["User-Agent": "BinanceFloat/1.0 (macOS)"]

        if settings.proxyMode == .custom, !settings.proxyHost.isEmpty {
            let host = settings.proxyHost
            let port = NSNumber(value: settings.proxyPort)
            config.connectionProxyDictionary = [
                kCFNetworkProxiesHTTPEnable: NSNumber(value: true),
                kCFNetworkProxiesHTTPProxy: host,
                kCFNetworkProxiesHTTPPort: port,
                kCFNetworkProxiesHTTPSEnable: NSNumber(value: true),
                kCFNetworkProxiesHTTPSProxy: host,
                kCFNetworkProxiesHTTPSPort: port,
                kCFNetworkProxiesSOCKSEnable: NSNumber(value: true),
                kCFNetworkProxiesSOCKSProxy: host,
                kCFNetworkProxiesSOCKSPort: port,
            ]
        }

        let newSession = URLSession(configuration: config)
        self.session = newSession

        let url = streamURL(exchange: exchange, testnet: testnet)
        let newTask = newSession.webSocketTask(with: url)
        self.task = newTask
        newTask.resume()

        startPingTimer()
        listenLoop(task: newTask)

        if exchange == .okx {
            // OKX requires explicit subscription frame
            if !subscribedSymbols.isEmpty {
                sendOKXSubscription(Array(subscribedSymbols), channel: "mark-price", subscribe: true)
            }
            if let focused = focusedSymbol {
                sendOKXSubscription([focused], channel: "tickers", subscribe: true)
                sendOKXSubscription([focused], channel: "funding-rate", subscribe: true)
                sendOKXSubscription([focused], channel: "books5", subscribe: true)
            }
        }
    }

    private func disconnect() {
        reconnectTimer?.invalidate()
        reconnectTimer = nil
        pingTimer?.invalidate()
        pingTimer = nil

        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil

        setConnected(false)
    }

    private func reconnect() {
        disconnect()
        connect()
    }

    private func scheduleReconnect() {
        guard !isExplicitlyStopped, !isPaused else { return }
        disconnect()

        retryAttempt += 1
        let delay = min(30.0, 2.0 * pow(1.5, Double(min(retryAttempt, 6))))
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.reconnectTimer?.invalidate()
            self.reconnectTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                self?.queue.async {
                    self?.connect()
                }
            }
        }
    }

    private func setConnected(_ connected: Bool) {
        guard isConnected != connected else { return }
        isConnected = connected
        if connected { retryAttempt = 0 }
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.marketStreamConnectionStateChanged(isConnected: connected)
        }
    }

    // MARK: - URLs

    private func streamURL(exchange: Exchange, testnet: Bool) -> URL {
        switch exchange {
        case .binance:
            let base = testnet ? "wss://fstream.binancefuture.com" : "wss://fstream.binance.com"
            return URL(string: "\(base)/ws/!markPrice@arr@1s")!
        case .okx:
            let base = testnet ? "wss://wspap.okx.com:443" : "wss://ws.okx.com:443"
            return URL(string: "\(base)/ws/v5/public")!
        }
    }

    // MARK: - Message Loop

    private func listenLoop(task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self, self.task === task else { return }
            switch result {
            case .success(let message):
                self.setConnected(true)
                self.handleMessage(message)
                self.listenLoop(task: task)
            case .failure(let error):
                let ns = error as NSError
                // Do not log normal cancellation
                if ns.domain != NSURLErrorDomain || ns.code != NSURLErrorCancelled {
                    // Schedule reconnect
                    self.scheduleReconnect()
                }
            }
        }
    }

    private func handleMessage(_ message: URLSessionWebSocketTask.Message) {
        let text: String
        switch message {
        case .string(let s):
            text = s
        case .data(let d):
            text = String(data: d, encoding: .utf8) ?? ""
        @unknown default:
            return
        }

        guard !text.isEmpty else { return }

        switch exchange {
        case .binance:
            handleBinanceMessage(text)
        case .okx:
            handleOKXMessage(text)
        }
    }

    // MARK: - Binance Parsing

    private func handleBinanceMessage(_ text: String) {
        guard let data = text.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return
        }

        let needed = subscribedSymbols
        let focused = focusedSymbol
        for item in list {
            guard let symbol = item["s"] as? String,
                  let priceStr = item["p"] as? String,
                  let price = Double(priceStr), price > 0 else {
                continue
            }
            if needed.contains(symbol) {
                notifyPriceUpdate(symbol: symbol, price: price)
            }
            if focused == symbol {
                let indexPrice = (item["i"] as? String).flatMap(Double.init)
                let fundingRate = (item["r"] as? String).flatMap(Double.init)
                let nextFundingTime: Date? = {
                    if let ms = item["T"] as? Double ?? (item["T"] as? Int64).map(Double.init), ms > 0 {
                        return Date(timeIntervalSince1970: ms / 1000.0)
                    }
                    return nil
                }()
                notifyMarkInfo(symbol: symbol, markPrice: price, indexPrice: indexPrice, fundingRate: fundingRate, nextFundingTime: nextFundingTime)
            }
        }
    }

    // MARK: - OKX Parsing & Subscription

    private func handleOKXMessage(_ text: String) {
        // OKX Pong response
        if text == "pong" { return }

        guard let data = text.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arg = dict["arg"] as? [String: Any],
              let channel = arg["channel"] as? String,
              let dataList = dict["data"] as? [[String: Any]] else {
            return
        }

        switch channel {
        case "mark-price":
            for item in dataList {
                guard let instId = item["instId"] as? String,
                      let markPxStr = item["markPx"] as? String,
                      let price = Double(markPxStr), price > 0 else {
                    continue
                }
                notifyPriceUpdate(symbol: instId, price: price)
                if focusedSymbol == instId {
                    let idxPx = (item["idxPx"] as? String).flatMap(Double.init)
                    notifyMarkInfo(symbol: instId, markPrice: price, indexPrice: idxPx, fundingRate: nil, nextFundingTime: nil)
                }
            }
        case "tickers":
            for item in dataList {
                guard let instId = item["instId"] as? String,
                      let lastStr = item["last"] as? String,
                      let lastPrice = Double(lastStr), lastPrice > 0 else { continue }
                let high = (item["high24h"] as? String).flatMap(Double.init)
                let low = (item["low24h"] as? String).flatMap(Double.init)
                let open = (item["open24h"] as? String).flatMap(Double.init)
                let volCcy = (item["volCcy24h"] as? String).flatMap(Double.init)
                notifyTicker(symbol: instId, lastPrice: lastPrice, high24h: high, low24h: low, open24h: open, volCcy24h: volCcy)
            }
        case "funding-rate":
            for item in dataList {
                guard let instId = item["instId"] as? String else { continue }
                let rate = (item["fundingRate"] as? String).flatMap(Double.init)
                let nextTime: Date? = {
                    if let msStr = item["nextFundingTime"] as? String ?? item["fundingTime"] as? String,
                       let ms = Double(msStr), ms > 0 {
                        return Date(timeIntervalSince1970: ms / 1000.0)
                    }
                    return nil
                }()
                if focusedSymbol == instId {
                    notifyMarkInfo(symbol: instId, markPrice: 0, indexPrice: nil, fundingRate: rate, nextFundingTime: nextTime)
                }
            }
        case "books5":
            for item in dataList {
                guard let rawBids = item["bids"] as? [[Any]],
                      let rawAsks = item["asks"] as? [[Any]] else { continue }
                let parsedBids = rawBids.compactMap { row -> (price: Double, quantity: Double)? in
                    guard row.count >= 2 else { return nil }
                    let p = Double((row[0] as? String) ?? "") ?? (row[0] as? NSNumber)?.doubleValue ?? 0
                    let q = Double((row[1] as? String) ?? "") ?? (row[1] as? NSNumber)?.doubleValue ?? 0
                    guard p > 0, q > 0 else { return nil }
                    return (p, q)
                }
                let parsedAsks = rawAsks.compactMap { row -> (price: Double, quantity: Double)? in
                    guard row.count >= 2 else { return nil }
                    let p = Double((row[0] as? String) ?? "") ?? (row[0] as? NSNumber)?.doubleValue ?? 0
                    let q = Double((row[1] as? String) ?? "") ?? (row[1] as? NSNumber)?.doubleValue ?? 0
                    guard p > 0, q > 0 else { return nil }
                    return (p, q)
                }
                if let focused = focusedSymbol {
                    notifyOrderBook(symbol: focused, bids: parsedBids, asks: parsedAsks)
                }
            }
        default:
            break
        }
    }

    private func sendOKXSubscription(_ symbols: [String], channel: String = "mark-price", subscribe: Bool) {
        guard !symbols.isEmpty, let task else { return }
        let args = symbols.map { ["channel": channel, "instId": $0] }
        let payload: [String: Any] = [
            "op": subscribe ? "subscribe" : "unsubscribe",
            "args": args
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let str = String(data: data, encoding: .utf8) else { return }
        task.send(.string(str)) { _ in }
    }

    // MARK: - Ping / Keepalive

    private func startPingTimer() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pingTimer?.invalidate()
            self.pingTimer = Timer.scheduledTimer(withTimeInterval: 20.0, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.queue.async {
                    guard let task = self.task, self.isConnected else { return }
                    if self.exchange == .okx {
                        task.send(.string("ping")) { _ in }
                    } else {
                        task.sendPing { error in
                            if error != nil {
                                self.scheduleReconnect()
                            }
                        }
                    }
                }
            }
        }
    }

    private func notifyPriceUpdate(symbol: String, price: Double) {
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.marketStreamDidUpdatePrice(symbol: symbol, price: price)
        }
    }

    private func notifyMarkInfo(symbol: String, markPrice: Double, indexPrice: Double?, fundingRate: Double?, nextFundingTime: Date?) {
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.marketStreamDidUpdateMarkInfo(symbol: symbol, markPrice: markPrice, indexPrice: indexPrice, fundingRate: fundingRate, nextFundingTime: nextFundingTime)
        }
    }

    private func notifyTicker(symbol: String, lastPrice: Double, high24h: Double?, low24h: Double?, open24h: Double?, volCcy24h: Double?) {
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.marketStreamDidUpdateTicker(symbol: symbol, lastPrice: lastPrice, high24h: high24h, low24h: low24h, open24h: open24h, volCcy24h: volCcy24h)
        }
    }

    private func notifyOrderBook(symbol: String, bids: [(price: Double, quantity: Double)], asks: [(price: Double, quantity: Double)]) {
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.marketStreamDidUpdateOrderBook(symbol: symbol, bids: bids, asks: asks)
        }
    }
}
