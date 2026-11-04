import Foundation
import CryptoKit
import CFNetwork

struct BinanceAPIError: LocalizedError {
    let code: Int
    let status: Int
    let apiMessage: String

    var errorDescription: String? { friendly }

    var friendly: String {
        switch code {
        case -2015:
            return "密钥无权访问：请检查 API 权限、IP 白名单，或改用另一组密钥。"
        case -2014:
            return "API 密钥格式不正确。"
        case -1021:
            return "本机时间与币安服务器不同步，已自动校准，请稍后重试。"
        case -1022:
            return "签名校验失败，请重新导入密钥。"
        case -1003:
            return "请求过于频繁，已触发币安限频。"
        case -2018:
            return "账户可用余额不足。"
        case 429, 418:
            return "请求过于频繁，已触发币安限频，将自动降低频率。"
        case 451:
            return "当前网络所在地区被币安限制，请配置代理。"
        case 403:
            return "币安拒绝访问（403），请检查代理或网络环境。"
        default:
            if code <= 0 { return apiMessage.isEmpty ? "网络连接失败，请检查网络或代理设置。" : apiMessage }
            if status >= 500 { return "币安服务器暂时不可用（HTTP \(status)）。" }
            if !apiMessage.isEmpty { return apiMessage + "（\(code)）" }
            return "请求失败（HTTP \(status)）。"
        }
    }

    static func from(data: Data, status: Int) -> BinanceAPIError {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let code = (obj["code"] as? Int) ?? (obj["code"] as? NSNumber)?.intValue ?? status
            let msg = (obj["msg"] as? String) ?? ""
            return BinanceAPIError(code: code, status: status, apiMessage: msg)
        }
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return BinanceAPIError(code: status, status: status, apiMessage: String(text.prefix(140)))
    }

    static func friendlyNetwork(_ error: Error) -> String {
        if let e = error as? BinanceAPIError { return e.friendly }
        if let u = error as? URLError {
            switch u.code {
            case .timedOut:
                return "连接币安超时，请检查网络或代理设置。"
            case .cannotFindHost, .dnsLookupFailed:
                return "无法解析币安域名（DNS 失败），请检查 DNS 或开启代理。"
            case .cannotConnectToHost, .networkConnectionLost:
                return "无法连接币安，请检查网络或代理设置。"
            case .notConnectedToInternet:
                return "网络似乎未连接。"
            case .secureConnectionFailed, .serverCertificateUntrusted:
                return "TLS 连接失败，请检查代理证书设置。"
            case .cancelled:
                return "请求已取消。"
            default:
                return "网络连接失败，请检查网络或代理设置。"
            }
        }
        return "无法连接币安，请检查网络或代理设置。"
    }

}

struct ProbeResult {
    let ok: Bool
    let message: String?
}

/// Read-only Binance USDⓈ-M futures client.
/// This type intentionally exposes only account/position GET endpoints;
/// there is no order, transfer or withdrawal code path in this app.
final class BinanceAPI {
    private let session: URLSession
    private let settings: AppSettings

    private var timeOffsetMS: Int64 = 0
    private var hasSyncedTime = false
    private var lastSyncAt: Date?

    init(settings: AppSettings) {
        self.settings = settings
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 25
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
            ]
        }
        self.session = URLSession(configuration: config)
    }

    deinit {
        session.invalidateAndCancel()
    }

    static func baseURL(testnet: Bool) -> URL {
        URL(string: testnet ? "https://testnet.binancefuture.com" : "https://fapi.binance.com")!
    }

    // MARK: - Public API

    func fetchPortfolio(pair: KeyPair, testnet: Bool) async throws -> Portfolio {
        let started = Date()
        if !hasSyncedTime || lastSyncAt.map({ Date().timeIntervalSince($0) > 600 }) ?? true {
            try await syncTime(testnet: testnet)
        }
        do {
            return try await fetchOnce(pair: pair, testnet: testnet, started: started)
        } catch let error as BinanceAPIError where error.code == -1021 {
            try await syncTime(testnet: testnet)
            return try await fetchOnce(pair: pair, testnet: testnet, started: started)
        }
    }

    /// Public mark-price klines, used for the per-position mini charts.
    /// Read-only; no signature, no account data.
    func markPriceKlines(symbol: String, interval: String = "1h", limit: Int = 24) async throws -> [Double] {
        guard var components = URLComponents(
            url: Self.baseURL(testnet: settings.testnet).appendingPathComponent("/fapi/v1/markPriceKlines"),
            resolvingAgainstBaseURL: false
        ) else {
            throw BinanceAPIError(code: 0, status: 0, apiMessage: "无法构造 K 线 URL")
        }
        components.queryItems = [
            URLQueryItem(name: "symbol", value: symbol),
            URLQueryItem(name: "interval", value: interval),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        guard let url = components.url else {
            throw BinanceAPIError(code: 0, status: 0, apiMessage: "无法构造 K 线 URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let data = try await perform(request)
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[Any]] else {
            throw BinanceAPIError(code: 0, status: 200, apiMessage: "K 线数据格式异常")
        }
        return rows.compactMap { row in
            guard row.count > 4 else { return nil }
            if let value = row[4] as? String { return Double(value) }
            if let value = row[4] as? NSNumber { return value.doubleValue }
            return nil
        }
    }

    /// Fetches full OHLCV candlestick bars for a given symbol.
    func fetchCandles(symbol: String, interval: CandleInterval, limit: Int = 300, testnet: Bool) async throws -> [CandleBar] {
        guard var components = URLComponents(
            url: Self.baseURL(testnet: testnet).appendingPathComponent("/fapi/v1/klines"),
            resolvingAgainstBaseURL: false
        ) else {
            throw BinanceAPIError(code: 0, status: 0, apiMessage: "无法构造 K 线 URL")
        }
        components.queryItems = [
            URLQueryItem(name: "symbol", value: symbol),
            URLQueryItem(name: "interval", value: interval.binanceInterval),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        guard let url = components.url else {
            throw BinanceAPIError(code: 0, status: 0, apiMessage: "无法构造 K 线 URL")
        }
        let data = try await perform(URLRequest(url: url))
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[Any]] else {
            return []
        }
        return rows.compactMap { row in
            guard row.count > 5 else { return nil }
            let openTimeMS = (row[0] as? NSNumber)?.doubleValue ?? (row[0] as? Double) ?? Double((row[0] as? String) ?? "") ?? 0
            guard openTimeMS > 0 else { return nil }
            let open = Double((row[1] as? String) ?? "") ?? (row[1] as? NSNumber)?.doubleValue ?? 0
            let high = Double((row[2] as? String) ?? "") ?? (row[2] as? NSNumber)?.doubleValue ?? 0
            let low = Double((row[3] as? String) ?? "") ?? (row[3] as? NSNumber)?.doubleValue ?? 0
            let close = Double((row[4] as? String) ?? "") ?? (row[4] as? NSNumber)?.doubleValue ?? 0
            let vol = Double((row[7] as? String) ?? "") ?? Double((row[5] as? String) ?? "") ?? 0
            guard open > 0, high > 0, low > 0, close > 0 else { return nil }
            return CandleBar(timestamp: Date(timeIntervalSince1970: openTimeMS / 1000.0),
                             open: open,
                             high: high,
                             low: low,
                             close: close,
                             volume: vol)
        }
    }

    /// Fetches micro orderbook (Bids and Asks) for a given symbol.
    func fetchOrderBook(symbol: String, limit: Int = 5, testnet: Bool = false) async throws -> OrderBook {
        var comps = URLComponents(url: Self.baseURL(testnet: testnet).appendingPathComponent("/fapi/v1/depth"), resolvingAgainstBaseURL: false)
        let validLimit = limit <= 5 ? 5 : (limit <= 10 ? 10 : 20)
        comps?.queryItems = [
            URLQueryItem(name: "symbol", value: symbol),
            URLQueryItem(name: "limit", value: String(validLimit))
        ]
        guard let url = comps?.url else {
            throw BinanceAPIError(code: 0, status: 0, apiMessage: "无法构造深度 URL")
        }
        let req = URLRequest(url: url)
        let data = try await perform(req)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawBids = obj["bids"] as? [[Any]],
              let rawAsks = obj["asks"] as? [[Any]] else {
            throw BinanceAPIError(code: 0, status: 200, apiMessage: "深度数据格式异常")
        }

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

        return OrderBook.build(symbol: symbol, rawBids: parsedBids, rawAsks: parsedAsks, depth: limit)
    }

    /// Fetches 24hr ticker and funding rate / index price for a given symbol.
    func fetchTicker(symbol: String, testnet: Bool) async throws -> MarketTicker {
        var tickerComps = URLComponents(url: Self.baseURL(testnet: testnet).appendingPathComponent("/fapi/v1/ticker/24hr"), resolvingAgainstBaseURL: false)
        tickerComps?.queryItems = [URLQueryItem(name: "symbol", value: symbol)]
        guard let tickerURL = tickerComps?.url else { throw BinanceAPIError(code: 0, status: 0, apiMessage: "无法构造 Ticker URL") }

        var premiumComps = URLComponents(url: Self.baseURL(testnet: testnet).appendingPathComponent("/fapi/v1/premiumIndex"), resolvingAgainstBaseURL: false)
        premiumComps?.queryItems = [URLQueryItem(name: "symbol", value: symbol)]
        guard let premiumURL = premiumComps?.url else { throw BinanceAPIError(code: 0, status: 0, apiMessage: "无法构造 PremiumIndex URL") }

        let tickerReq = URLRequest(url: tickerURL)
        let premiumReq = URLRequest(url: premiumURL)

        async let tickerData = perform(tickerReq)
        async let premiumData = perform(premiumReq)

        let (tData, pData) = try await (tickerData, premiumData)
        let tObj = (try? JSONSerialization.jsonObject(with: tData) as? [String: Any]) ?? [:]
        let pObj = (try? JSONSerialization.jsonObject(with: pData) as? [String: Any]) ?? [:]

        let lastPrice = Self.number(tObj["lastPrice"])
        let priceChange = Self.number(tObj["priceChange"])
        let priceChangePct = Self.number(tObj["priceChangePercent"])
        let high24h = Self.number(tObj["highPrice"])
        let low24h = Self.number(tObj["lowPrice"])
        let volume24h = Self.number(tObj["volume"])
        let quoteVolume24h = Self.number(tObj["quoteVolume"])

        let markPrice = Self.number(pObj["markPrice"])
        let indexPrice = Self.number(pObj["indexPrice"])
        let fundingRate = (pObj["lastFundingRate"] as? String).flatMap(Double.init)
        let nextFundingTime: Date? = {
            if let ms = (pObj["nextFundingTime"] as? NSNumber)?.doubleValue ?? (pObj["nextFundingTime"] as? Double), ms > 0 {
                return Date(timeIntervalSince1970: ms / 1000.0)
            }
            return nil
        }()

        return MarketTicker(symbol: symbol,
                            lastPrice: lastPrice > 0 ? lastPrice : markPrice,
                            markPrice: markPrice > 0 ? markPrice : lastPrice,
                            indexPrice: indexPrice,
                            priceChange24h: priceChange,
                            priceChangePercent24h: priceChangePct,
                            high24h: high24h,
                            low24h: low24h,
                            volume24h: volume24h,
                            quoteVolume24h: quoteVolume24h,
                            fundingRate: fundingRate,
                            nextFundingTime: nextFundingTime,
                            lastUpdated: Date())
    }

    static func probe(pair: KeyPair, testnet: Bool, settings: AppSettings) async -> ProbeResult {
        let api = BinanceAPI(settings: settings)
        do {
            try await api.syncTime(testnet: testnet)
            _ = try await api.signedGET("/fapi/v2/account", pair: pair, params: [:], testnet: testnet)
            return ProbeResult(ok: true, message: nil)
        } catch {
            return ProbeResult(ok: false, message: BinanceAPIError.friendlyNetwork(error))
        }
    }

    func syncTime(testnet: Bool) async throws {
        let t0 = Self.nowMS()
        let data = try await publicGET("/fapi/v1/time", testnet: testnet)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let server = (obj["serverTime"] as? NSNumber)?.int64Value else {
            throw BinanceAPIError(code: 0, status: 200, apiMessage: "无法解析服务器时间")
        }
        let t1 = Self.nowMS()
        timeOffsetMS = server - (t0 + t1) / 2
        hasSyncedTime = true
        lastSyncAt = Date()
    }

    // MARK: - Requests

    private func fetchOnce(pair: KeyPair, testnet: Bool, started: Date) async throws -> Portfolio {
        async let accountRaw = signedGET("/fapi/v2/account", pair: pair, params: [:], testnet: testnet)
        async let riskRaw = signedGET("/fapi/v2/positionRisk", pair: pair, params: [:], testnet: testnet)
        let (accountData, riskData) = try await (accountRaw, riskRaw)

        let account = try Self.parseAccount(accountData)
        let positions = try Self.parsePositions(riskData)
        let latency = max(1, Int(Date().timeIntervalSince(started) * 1000))
        return Portfolio(account: account, positions: positions, updatedAt: Date(), latencyMS: latency)
    }

    private func publicGET(_ path: String, testnet: Bool) async throws -> Data {
        var request = URLRequest(url: Self.baseURL(testnet: testnet).appendingPathComponent(path))
        request.httpMethod = "GET"
        return try await perform(request)
    }

    private func signedGET(_ path: String, pair: KeyPair, params: [String: String], testnet: Bool) async throws -> Data {
        let timestamp = Self.nowMS() + timeOffsetMS
        var items: [String] = []
        for (k, v) in params.sorted(by: { $0.key < $1.key }) {
            items.append("\(k)=\(Self.percentEncode(v))")
        }
        items.append("timestamp=\(timestamp)")
        items.append("recvWindow=5000")
        let query = items.joined(separator: "&")
        let signature = Self.hmacSHA256(secret: pair.secret, message: query)

        var components = URLComponents(url: Self.baseURL(testnet: testnet).appendingPathComponent(path),
                                       resolvingAgainstBaseURL: false)
        components?.percentEncodedQuery = query + "&signature=" + signature
        guard let url = components?.url else {
            throw BinanceAPIError(code: 0, status: 0, apiMessage: "无法构造请求 URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(pair.key, forHTTPHeaderField: "X-MBX-APIKEY")
        return try await perform(request)
    }

    func placeOrder(pair: KeyPair,
                    symbol: String,
                    side: String,
                    type: String,
                    quantity: Double? = nil,
                    price: Double? = nil,
                    stopPrice: Double? = nil,
                    reduceOnly: Bool = true,
                    testnet: Bool) async throws -> Data {
        var params: [String: String] = [
            "symbol": symbol,
            "side": side,
            "type": type,
            "reduceOnly": reduceOnly ? "true" : "false"
        ]
        if let q = quantity, q > 0 {
            params["quantity"] = Self.formatAPINumber(q)
        }
        if let p = price, p > 0 {
            params["price"] = Self.formatAPINumber(p)
            params["timeInForce"] = "GTC"
        }
        if let sp = stopPrice, sp > 0 {
            params["stopPrice"] = Self.formatAPINumber(sp)
        }
        return try await signedPOST("/fapi/v1/order", pair: pair, params: params, testnet: testnet)
    }

    private static func formatAPINumber(_ val: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 8
        return f.string(from: NSNumber(value: val)) ?? String(val)
    }

    private func signedPOST(_ path: String, pair: KeyPair, params: [String: String], testnet: Bool) async throws -> Data {
        let timestamp = Self.nowMS() + timeOffsetMS
        var items: [String] = []
        for (k, v) in params.sorted(by: { $0.key < $1.key }) {
            items.append("\(k)=\(Self.percentEncode(v))")
        }
        items.append("timestamp=\(timestamp)")
        items.append("recvWindow=5000")
        let query = items.joined(separator: "&")
        let signature = Self.hmacSHA256(secret: pair.secret, message: query)

        let base = Self.baseURL(testnet: testnet).appendingPathComponent(path)
        var request = URLRequest(url: base)
        request.httpMethod = "POST"
        request.setValue(pair.key, forHTTPHeaderField: "X-MBX-APIKEY")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data((query + "&signature=" + signature).utf8)
        return try await perform(request)
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw BinanceAPIError(code: -1, status: 0, apiMessage: networkMessage(for: error))
        }
        guard let http = response as? HTTPURLResponse else {
            throw BinanceAPIError(code: 0, status: 0, apiMessage: "无效的服务器响应")
        }
        guard http.statusCode == 200 else {
            throw BinanceAPIError.from(data: data, status: http.statusCode)
        }
        return data
    }

    private func networkMessage(for error: Error) -> String {
        let custom = settings.proxyMode == .custom
        let endpoint = "\(settings.proxyHost):\(settings.proxyPort)"
        if let u = error as? URLError {
            switch u.code {
            case .timedOut:
                return custom ? "通过代理 \(endpoint) 连接币安超时，请检查代理是否正常。" : "连接币安超时，请检查网络或系统代理。"
            case .cannotFindHost, .dnsLookupFailed:
                return custom ? "无法通过代理 \(endpoint) 解析币安域名，请检查代理 DNS。" : "无法解析币安域名（DNS 失败），请检查 DNS 或开启代理。"
            case .cannotConnectToHost, .networkConnectionLost:
                return custom ? "无法通过代理 \(endpoint) 连接币安，请检查代理设置。" : "无法连接币安，请检查网络或系统代理。"
            case .notConnectedToInternet:
                return "网络似乎未连接。"
            case .secureConnectionFailed, .serverCertificateUntrusted:
                return "TLS 连接失败，请检查代理证书设置。"
            case .cancelled:
                return "请求已取消。"
            default:
                break
            }
        }
        return custom ? "无法通过代理 \(endpoint) 连接币安，请检查代理是否开启。" : "无法连接币安，请检查网络或系统代理设置。"
    }

    // MARK: - Parsing

    private static func number(_ value: Any?) -> Double {
        if let s = value as? String { return Double(s) ?? 0 }
        if let n = value as? NSNumber { return n.doubleValue }
        if let d = value as? Double { return d }
        return 0
    }

    static func parseAccount(_ data: Data) throws -> AccountSnapshot {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BinanceAPIError(code: 0, status: 200, apiMessage: "账户数据格式异常")
        }
        return AccountSnapshot(
            equity: number(obj["totalMarginBalance"]),
            walletBalance: number(obj["totalWalletBalance"]),
            unrealizedPnL: number(obj["totalUnrealizedProfit"]),
            availableBalance: number(obj["availableBalance"]),
            maintenanceMargin: number(obj["totalMaintMargin"]),
            positionMargin: number(obj["totalPositionInitialMargin"]),
            initialMargin: number(obj["totalInitialMargin"]),
            multiAssetMode: (obj["multiAssetsMargin"] as? Bool) ?? false
        )
    }

    static func parsePositions(_ data: Data) throws -> [Position] {
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw BinanceAPIError(code: 0, status: 200, apiMessage: "持仓数据格式异常")
        }
        var positions: [Position] = []
        for row in rows {
            let amount = number(row["positionAmt"])
            if abs(amount) < 1e-12 { continue }
            let symbol = (row["symbol"] as? String) ?? "?"
            let entry = number(row["entryPrice"])
            let mark = number(row["markPrice"])
            let pnl = number(row["unRealizedProfit"])
            let liq = number(row["liquidationPrice"])
            let lev = Int(number(row["leverage"]))
            let isolated = (row["isolated"] as? Bool) ?? false
            let adl = (row["adlQuantile"] as? NSNumber)?.intValue ?? Int(number(row["adlQuantile"]))
            positions.append(Position(symbol: symbol,
                                      side: amount < 0 ? .short : .long,
                                      quantity: abs(amount),
                                      entryPrice: entry,
                                      markPrice: mark,
                                      unrealizedPnL: pnl,
                                      liquidationPrice: liq,
                                      leverage: lev,
                                      isolated: isolated,
                                      adlQuantile: adl > 0 ? adl : nil))
        }
        positions.sort {
            if abs($0.notional - $1.notional) > 0.01 {
                return $0.notional > $1.notional
            }
            return abs($0.unrealizedPnL) > abs($1.unrealizedPnL)
        }
        return positions
    }

    // MARK: - Helpers

    private static func nowMS() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    private static func percentEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func hmacSHA256(secret: String, message: String) -> String {
        let key = SymmetricKey(data: Data(secret.utf8))
        let code = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key)
        return code.map { String(format: "%02x", $0) }.joined()
    }
}
