import Foundation
import CryptoKit
import CFNetwork

struct OKXAPIError: LocalizedError {
    let code: String
    let status: Int
    let apiMessage: String

    var errorDescription: String? { friendly }

    var friendly: String {
        switch code {
        case "50102":
            return "本机时间与 OKX 服务器不同步，请检查系统时钟或稍后重试。"
        case "50111", "50113":
            return "OKX 签名验证失败，请检查 Secret 密钥与 Passphrase 是否匹配。"
        case "50101":
            return "API Key 不存在或已失效。"
        case "50105":
            return "API Key 权限不足：请开启读取权限。"
        case "50103":
            return "请求 IP 不在 OKX 白名单内，请在 OKX 后台检查绑定的 IP。"
        case "50100":
            return "请求过于频繁，已触发 OKX 限频。"
        case "50001":
            return "OKX 交易所服务暂时不可用，请稍后重试。"
        default:
            if status == 403 {
                return "OKX 拒绝访问（403），请检查网络代理环境。"
            }
            if !apiMessage.isEmpty {
                return "\(apiMessage)（\(code)）"
            }
            return "OKX 请求失败（HTTP \(status)）。"
        }
    }

    static func from(data: Data, status: Int) -> OKXAPIError {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let code = (obj["code"] as? String) ?? String((obj["code"] as? Int) ?? status)
            let msg = (obj["msg"] as? String) ?? ""
            return OKXAPIError(code: code, status: status, apiMessage: msg)
        }
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return OKXAPIError(code: String(status), status: status, apiMessage: String(text.prefix(140)))
    }

    static func friendlyNetwork(_ error: Error) -> String {
        if let e = error as? OKXAPIError { return e.friendly }
        if let u = error as? URLError {
            switch u.code {
            case .timedOut:
                return "连接 OKX 超时，请检查网络或代理设置。"
            case .cannotFindHost, .dnsLookupFailed:
                return "无法解析 OKX 域名（DNS 失败），请开启代理或更换网络。"
            case .cannotConnectToHost, .networkConnectionLost:
                return "无法连接 OKX，请检查网络或代理设置。"
            case .notConnectedToInternet:
                return "网络似乎未连接。"
            default:
                return "网络连接失败，请检查网络或代理设置。"
            }
        }
        return "无法连接 OKX，请检查网络或代理设置。"
    }
}

/// Read-only OKX V5 client supporting swap positions and account balances.
final class OKXAPI {
    private let session: URLSession
    private let settings: AppSettings

    private var timeOffsetMS: Int64 = 0
    private var hasSyncedTime = false
    private var lastSyncAt: Date?

    static let baseURL = URL(string: "https://www.okx.com")!

    init(settings: AppSettings) {
        self.settings = settings
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 25
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
        ]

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

    // MARK: - Public API

    func fetchPortfolio(pair: KeyPair, testnet: Bool) async throws -> Portfolio {
        let started = Date()
        if !hasSyncedTime || lastSyncAt.map({ Date().timeIntervalSince($0) > 600 }) ?? true {
            try? await syncTime()
        }
        do {
            return try await fetchOnce(pair: pair, testnet: testnet, started: started)
        } catch let error as OKXAPIError where error.code == "50102" {
            try await syncTime()
            return try await fetchOnce(pair: pair, testnet: testnet, started: started)
        }
    }

    /// Fetches mark-price candles for a given contract.
    func markPriceKlines(symbol: String, interval: String = "1H", limit: Int = 24) async throws -> [Double] {
        var instId = symbol
        if !instId.contains("-") {
            // 兼容 BTCUSDT 格式转换为 BTC-USDT-SWAP
            if instId.hasSuffix("USDT") {
                let base = String(instId.dropLast(4))
                instId = "\(base)-USDT-SWAP"
            }
        }
        // OKX 的 bar: 1m, 5m, 15m, 1H, 4H, 1D
        var bar = interval
        if bar.hasSuffix("m") { bar = bar.lowercased() }
        else if bar.hasSuffix("h") { bar = bar.uppercased() }
        else if bar.hasSuffix("d") { bar = bar.uppercased() }

        var comps = URLComponents(url: Self.baseURL.appendingPathComponent("/api/v5/market/mark-price-candles"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [
            URLQueryItem(name: "instId", value: instId),
            URLQueryItem(name: "bar", value: bar),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        guard let url = comps?.url else { return [] }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        let data = try await perform(req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = obj["data"] as? [[Any]] else {
            return []
        }
        // OKX 返回按时间倒序 [最新 ... 最早]，每行 [ts, o, h, l, c, ...]
        let closes: [Double] = rows.compactMap { row in
            guard row.count > 4 else { return nil }
            if let val = row[4] as? String { return Double(val) }
            if let val = row[4] as? NSNumber { return val.doubleValue }
            return nil
        }.reversed()
        return Array(closes)
    }

    /// Fetches full OHLCV candlestick bars for a given OKX contract.
    func fetchCandles(symbol: String, interval: CandleInterval, limit: Int = 100, testnet: Bool) async throws -> [CandleBar] {
        var instId = symbol
        if !instId.contains("-") {
            if instId.hasSuffix("USDT") {
                let base = String(instId.dropLast(4))
                instId = "\(base)-USDT-SWAP"
            }
        }
        var comps = URLComponents(url: Self.baseURL.appendingPathComponent("/api/v5/market/candles"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [
            URLQueryItem(name: "instId", value: instId),
            URLQueryItem(name: "bar", value: interval.okxBar),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        guard let url = comps?.url else { return [] }

        let data = try await perform(URLRequest(url: url))
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = obj["data"] as? [[Any]] else {
            return []
        }
        // OKX returns newest first, so reverse to chronological order
        let bars: [CandleBar] = rows.compactMap { row in
            guard row.count > 5 else { return nil }
            let tsMS = Double((row[0] as? String) ?? "") ?? (row[0] as? NSNumber)?.doubleValue ?? 0
            guard tsMS > 0 else { return nil }
            let open = Double((row[1] as? String) ?? "") ?? (row[1] as? NSNumber)?.doubleValue ?? 0
            let high = Double((row[2] as? String) ?? "") ?? (row[2] as? NSNumber)?.doubleValue ?? 0
            let low = Double((row[3] as? String) ?? "") ?? (row[3] as? NSNumber)?.doubleValue ?? 0
            let close = Double((row[4] as? String) ?? "") ?? (row[4] as? NSNumber)?.doubleValue ?? 0
            let vol = Double((row[7] as? String) ?? "") ?? Double((row[6] as? String) ?? "") ?? Double((row[5] as? String) ?? "") ?? 0
            guard open > 0, high > 0, low > 0, close > 0 else { return nil }
            return CandleBar(timestamp: Date(timeIntervalSince1970: tsMS / 1000.0),
                             open: open,
                             high: high,
                             low: low,
                             close: close,
                             volume: vol)
        }.reversed()
        return Array(bars)
    }

    /// Fetches micro orderbook (Top 5 Bids and Asks) for a given OKX contract.
    func fetchOrderBook(symbol: String, limit: Int = 5, testnet: Bool = false) async throws -> OrderBook {
        var instId = symbol
        if !instId.contains("-") {
            if instId.hasSuffix("USDT") {
                let base = String(instId.dropLast(4))
                instId = "\(base)-USDT-SWAP"
            }
        }
        var comps = URLComponents(url: Self.baseURL.appendingPathComponent("/api/v5/market/books"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [
            URLQueryItem(name: "instId", value: instId),
            URLQueryItem(name: "sz", value: String(limit))
        ]
        guard let url = comps?.url else { throw OKXAPIError(code: "0", status: 0, apiMessage: "URL 错误") }
        let req = URLRequest(url: url)
        let data = try await perform(req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["data"] as? [[String: Any]],
              let first = list.first,
              let rawBids = first["bids"] as? [[Any]],
              let rawAsks = first["asks"] as? [[Any]] else {
            throw OKXAPIError(code: "0", status: 200, apiMessage: "盘口数据格式异常")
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

    /// Fetches 24hr ticker and funding rate for a given OKX contract.
    func fetchTicker(symbol: String, testnet: Bool) async throws -> MarketTicker {
        var instId = symbol
        if !instId.contains("-") {
            if instId.hasSuffix("USDT") {
                let base = String(instId.dropLast(4))
                instId = "\(base)-USDT-SWAP"
            }
        }
        var tickerComps = URLComponents(url: Self.baseURL.appendingPathComponent("/api/v5/market/ticker"), resolvingAgainstBaseURL: false)
        tickerComps?.queryItems = [URLQueryItem(name: "instId", value: instId)]
        guard let tickerURL = tickerComps?.url else { throw OKXAPIError(code: "0", status: 0, apiMessage: "URL 错误") }

        var fundingComps = URLComponents(url: Self.baseURL.appendingPathComponent("/api/v5/public/funding-rate"), resolvingAgainstBaseURL: false)
        fundingComps?.queryItems = [URLQueryItem(name: "instId", value: instId)]
        guard let fundingURL = fundingComps?.url else { throw OKXAPIError(code: "0", status: 0, apiMessage: "URL 错误") }

        var markComps = URLComponents(url: Self.baseURL.appendingPathComponent("/api/v5/public/mark-price"), resolvingAgainstBaseURL: false)
        markComps?.queryItems = [URLQueryItem(name: "instType", value: "SWAP"), URLQueryItem(name: "instId", value: instId)]
        guard let markURL = markComps?.url else { throw OKXAPIError(code: "0", status: 0, apiMessage: "URL 错误") }

        let tickerReq = URLRequest(url: tickerURL)
        let fundingReq = URLRequest(url: fundingURL)
        let markReq = URLRequest(url: markURL)

        async let tData = perform(tickerReq)
        async let fData = perform(fundingReq)
        async let mData = perform(markReq)

        let (tickerBytes, fundingBytes, markBytes) = try await (tData, fData, mData)

        let tObj = (try? JSONSerialization.jsonObject(with: tickerBytes) as? [String: Any])?["data"] as? [[String: Any]]
        let fObj = (try? JSONSerialization.jsonObject(with: fundingBytes) as? [String: Any])?["data"] as? [[String: Any]]
        let mObj = (try? JSONSerialization.jsonObject(with: markBytes) as? [String: Any])?["data"] as? [[String: Any]]

        let tItem = tObj?.first ?? [:]
        let fItem = fObj?.first ?? [:]
        let mItem = mObj?.first ?? [:]

        let lastPrice = Double((tItem["last"] as? String) ?? "") ?? 0
        let open24h = Double((tItem["open24h"] as? String) ?? "") ?? 0
        let high24h = Double((tItem["high24h"] as? String) ?? "") ?? 0
        let low24h = Double((tItem["low24h"] as? String) ?? "") ?? 0
        let volume24h = Double((tItem["vol24h"] as? String) ?? "") ?? 0
        let quoteVolume24h = Double((tItem["volCcy24h"] as? String) ?? "") ?? 0
        let markPrice = Double((mItem["markPx"] as? String) ?? "") ?? (Double((tItem["last"] as? String) ?? "") ?? 0)
        let indexPrice = Double((mItem["idxPx"] as? String) ?? "") ?? markPrice

        let priceChange = open24h > 0 ? (lastPrice - open24h) : 0
        let priceChangePct = open24h > 0 ? (lastPrice - open24h) / open24h * 100 : 0

        let fundingRate = Double((fItem["fundingRate"] as? String) ?? "")
        let nextFundingTime: Date? = {
            if let msStr = fItem["nextFundingTime"] as? String ?? fItem["fundingTime"] as? String,
               let ms = Double(msStr), ms > 0 {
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
        let api = OKXAPI(settings: settings)
        do {
            try await api.syncTime()
            let _ = try await api.signedGET("/api/v5/account/balance", pair: pair, params: [:], testnet: testnet)
            return ProbeResult(ok: true, message: nil)
        } catch {
            return ProbeResult(ok: false, message: OKXAPIError.friendlyNetwork(error))
        }
    }

    func syncTime() async throws {
        let t0 = Date().timeIntervalSince1970 * 1000
        guard let url = URL(string: "https://www.okx.com/api/v5/public/time") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        let data = try await perform(req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["data"] as? [[String: Any]],
              let first = list.first,
              let tsStr = first["ts"] as? String,
              let server = Int64(tsStr) else {
            return
        }
        let t1 = Date().timeIntervalSince1970 * 1000
        timeOffsetMS = server - Int64((t0 + t1) / 2)
        hasSyncedTime = true
        lastSyncAt = Date()
    }

    // MARK: - Internal

    private func fetchOnce(pair: KeyPair, testnet: Bool, started: Date) async throws -> Portfolio {
        async let balanceRaw = signedGET("/api/v5/account/balance", pair: pair, params: [:], testnet: testnet)
        async let positionsRaw = signedGET("/api/v5/account/positions", pair: pair, params: ["instType": "SWAP"], testnet: testnet)

        let (balanceData, positionsData) = try await (balanceRaw, positionsRaw)
        let latency = Int(Date().timeIntervalSince(started) * 1000)

        let account = try parseBalance(balanceData)
        let positions = try parsePositions(positionsData)

        return Portfolio(account: account, positions: positions, updatedAt: Date(), latencyMS: latency)
    }

    private func parseBalance(_ data: Data) throws -> AccountSnapshot {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OKXAPIError(code: "0", status: 200, apiMessage: "解析余额失败")
        }
        if let code = obj["code"] as? String, code != "0" {
            let msg = obj["msg"] as? String ?? ""
            throw OKXAPIError(code: code, status: 200, apiMessage: msg)
        }
        guard let list = obj["data"] as? [[String: Any]], let root = list.first else {
            throw OKXAPIError(code: "0", status: 200, apiMessage: "账户数据为空")
        }

        let totalEq = Double((root["totalEq"] as? String) ?? "0") ?? 0
        let imr = Double((root["imr"] as? String) ?? "0") ?? 0
        let mmr = Double((root["mmr"] as? String) ?? "0") ?? 0
        let details = (root["details"] as? [[String: Any]]) ?? []

        // 查找 USDT 资产明细
        let usdtDetail = details.first { ($0["ccy"] as? String) == "USDT" }

        let equity: Double
        let wallet: Double
        let upnl: Double
        let avail: Double

        if let usdt = usdtDetail {
            let eq = Double((usdt["eq"] as? String) ?? "0") ?? 0
            let cash = Double((usdt["cashBal"] as? String) ?? "0") ?? 0
            let upl = Double((usdt["upl"] as? String) ?? "0") ?? 0
            let av = Double((usdt["availBal"] as? String) ?? "0") ?? 0

            equity = eq > 0 ? eq : totalEq
            wallet = cash > 0 ? cash : max(0, totalEq - upl)
            upnl = upl
            avail = av
        } else {
            equity = totalEq
            wallet = totalEq
            upnl = 0
            avail = totalEq
        }

        return AccountSnapshot(
            equity: equity,
            walletBalance: wallet,
            unrealizedPnL: upnl,
            availableBalance: avail,
            maintenanceMargin: mmr,
            positionMargin: imr,
            initialMargin: imr,
            multiAssetMode: true
        )
    }

    private func parsePositions(_ data: Data) throws -> [Position] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OKXAPIError(code: "0", status: 200, apiMessage: "解析持仓失败")
        }
        if let code = obj["code"] as? String, code != "0" {
            let msg = obj["msg"] as? String ?? ""
            throw OKXAPIError(code: code, status: 200, apiMessage: msg)
        }
        let list = (obj["data"] as? [[String: Any]]) ?? []
        var result: [Position] = []

        for p in list {
            guard let instId = p["instId"] as? String else { continue }
            let posStr = (p["pos"] as? String) ?? "0"
            guard let posVal = Double(posStr), abs(posVal) > 0.00000001 else { continue }

            let posSide = (p["posSide"] as? String) ?? "net"
            let side: PositionSide
            if posSide == "long" {
                side = .long
            } else if posSide == "short" {
                side = .short
            } else {
                side = posVal >= 0 ? .long : .short
            }

            let entryPrice = Double((p["avgPx"] as? String) ?? "0") ?? 0
            let markPrice = Double((p["markPx"] as? String) ?? "0") ?? 0
            let upl = Double((p["upl"] as? String) ?? "0") ?? 0
            let liqPx = Double((p["liqPx"] as? String) ?? "0") ?? 0
            let lever = Int((p["lever"] as? String) ?? "1") ?? 1
            let mgnMode = (p["mgnMode"] as? String) ?? "cross"
            let adl = Int((p["adl"] as? String) ?? "")

            result.append(Position(
                symbol: instId,
                side: side,
                quantity: abs(posVal),
                entryPrice: entryPrice,
                markPrice: markPrice,
                unrealizedPnL: upl,
                liquidationPrice: liqPx,
                leverage: lever,
                isolated: mgnMode == "isolated",
                adlQuantile: adl
            ))
        }
        return result
    }

    // MARK: - Networking

    private func isoTimestamp() -> String {
        let now = Date().addingTimeInterval(Double(timeOffsetMS) / 1000.0)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: now)
    }

    private func signedGET(_ path: String, pair: KeyPair, params: [String: String], testnet: Bool) async throws -> Data {
        var queryPath = path
        if !params.isEmpty {
            let items = params.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
            queryPath += "?" + items
        }

        let timestamp = isoTimestamp()

        let method = "GET"
        let body = ""
        let signMessage = timestamp + method + queryPath + body

        let secretKey = SymmetricKey(data: Data(pair.secret.utf8))
        let signatureData = HMAC<SHA256>.authenticationCode(for: Data(signMessage.utf8), using: secretKey)
        let signature = Data(signatureData).base64EncodedString()

        let url = Self.baseURL.appendingPathComponent(path)
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw OKXAPIError(code: "0", status: 0, apiMessage: "无法构造请求 URL")
        }
        if !params.isEmpty {
            components.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let finalURL = components.url else {
            throw OKXAPIError(code: "0", status: 0, apiMessage: "无法构造请求 URL")
        }

        var request = URLRequest(url: finalURL)
        request.httpMethod = method
        request.setValue(pair.key, forHTTPHeaderField: "OK-ACCESS-KEY")
        request.setValue(signature, forHTTPHeaderField: "OK-ACCESS-SIGN")
        request.setValue(timestamp, forHTTPHeaderField: "OK-ACCESS-TIMESTAMP")
        if let pass = pair.passphrase, !pass.isEmpty {
            request.setValue(pass, forHTTPHeaderField: "OK-ACCESS-PASSPHRASE")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        if testnet {
            request.setValue("1", forHTTPHeaderField: "x-simulated-trading")
        }

        return try await perform(request)
    }

    func closePosition(pair: KeyPair, instId: String, mgnMode: String, posSide: String) async throws -> Data {
        let body: [String: Any] = [
            "instId": instId,
            "mgnMode": mgnMode,
            "posSide": posSide
        ]
        return try await signedPOST("/api/v5/trade/close-position", pair: pair, bodyDict: body)
    }

    private func signedPOST(_ path: String, pair: KeyPair, bodyDict: [String: Any]) async throws -> Data {
        let timestamp = isoTimestamp()
        let bodyData = try JSONSerialization.data(withJSONObject: bodyDict, options: [])
        let bodyString = String(data: bodyData, encoding: .utf8) ?? ""
        let signMessage = timestamp + "POST" + path + bodyString

        let secretKey = SymmetricKey(data: Data(pair.secret.utf8))
        let signatureData = HMAC<SHA256>.authenticationCode(for: Data(signMessage.utf8), using: secretKey)
        let signature = Data(signatureData).base64EncodedString()

        let url = Self.baseURL.appendingPathComponent(path)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(pair.key, forHTTPHeaderField: "OK-ACCESS-KEY")
        request.setValue(signature, forHTTPHeaderField: "OK-ACCESS-SIGN")
        request.setValue(timestamp, forHTTPHeaderField: "OK-ACCESS-TIMESTAMP")
        if let pass = pair.passphrase, !pass.isEmpty {
            request.setValue(pass, forHTTPHeaderField: "OK-ACCESS-PASSPHRASE")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if settings.testnet {
            request.setValue("1", forHTTPHeaderField: "x-simulated-trading")
        }
        request.httpBody = bodyData
        return try await perform(request)
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw error
        }
        guard let http = response as? HTTPURLResponse else {
            throw OKXAPIError(code: "0", status: 0, apiMessage: "无效的 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            throw OKXAPIError.from(data: data, status: http.statusCode)
        }
        return data
    }
}
