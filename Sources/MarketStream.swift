import Foundation
import CFNetwork

protocol MarketStreamDelegate: AnyObject {
    func marketStreamDidUpdatePrice(symbol: String, price: Double)
    func marketStreamConnectionStateChanged(isConnected: Bool)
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
                    self.sendOKXSubscription(Array(toRemove), subscribe: false)
                }
                if !toAdd.isEmpty {
                    self.sendOKXSubscription(Array(toAdd), subscribe: true)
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
                sendOKXSubscription(Array(subscribedSymbols), subscribe: true)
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
        for item in list {
            guard let symbol = item["s"] as? String,
                  needed.contains(symbol),
                  let priceStr = item["p"] as? String,
                  let price = Double(priceStr), price > 0 else {
                continue
            }
            notifyPriceUpdate(symbol: symbol, price: price)
        }
    }

    // MARK: - OKX Parsing & Subscription

    private func handleOKXMessage(_ text: String) {
        // OKX Pong response
        if text == "pong" { return }

        guard let data = text.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        guard let arg = dict["arg"] as? [String: Any],
              let channel = arg["channel"] as? String, channel == "mark-price",
              let dataList = dict["data"] as? [[String: Any]] else {
            return
        }

        for item in dataList {
            guard let instId = item["instId"] as? String,
                  let markPxStr = item["markPx"] as? String,
                  let price = Double(markPxStr), price > 0 else {
                continue
            }
            notifyPriceUpdate(symbol: instId, price: price)
        }
    }

    private func sendOKXSubscription(_ symbols: [String], subscribe: Bool) {
        guard !symbols.isEmpty, let task else { return }
        let args = symbols.map { ["channel": "mark-price", "instId": $0] }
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
}
