import Foundation

/// 真实行情：只用币安公开接口，不用 API Key，不用假数据。
/// 全市场 miniTicker + 详情 depth20 / aggTrade 走 WebSocket，
/// 历史 K 线走 data-api.binance.vision。断线自动重连。
@MainActor
final class MarketStore: ObservableObject {
    static let symbols: [String] = [
        "BTCUSDT", "ETHUSDT", "SOLUSDT", "BNBUSDT", "XRPUSDT", "DOGEUSDT",
        "ADAUSDT", "AVAXUSDT", "LINKUSDT", "DOTUSDT", "LTCUSDT", "NEARUSDT",
        "UNIUSDT", "ATOMUSDT", "ETCUSDT", "XLMUSDT", "FILUSDT", "ARBUSDT",
        "OPUSDT", "INJUSDT", "SUIUSDT", "APTUSDT", "PEPEUSDT", "WIFUSDT",
        "TRXUSDT", "BCHUSDT", "AAVEUSDT", "MKRUSDT", "GRTUSDT", "SANDUSDT",
        "MANAUSDT", "AXSUSDT", "THETAUSDT", "FTMUSDT", "ALGOUSDT", "VETUSDT"
    ]

    @Published private(set) var tickers: [String: Ticker] = [:]
    /// 币安全部 TRADING 状态的 USDT 现货交易对（exchangeInfo 拉取）。
    /// 拉取完成前为空，此时 miniTicker 先接受全部 USDT 对。
    @Published private(set) var tradingSymbols: [String] = []
    private var tradingSet: Set<String> = []
    @Published private(set) var status: String = "未连接"
    @Published private(set) var isConnected: Bool = false
    @Published private(set) var lastUpdate: Date? = nil
    @Published var detailSymbol: String = "BTCUSDT"
    @Published private(set) var bids: [BookLevel] = []
    @Published private(set) var asks: [BookLevel] = []
    @Published private(set) var aggTrades: [AggTrade] = []
    @Published private(set) var candles: [Candle] = []
    @Published private(set) var candleInterval: String = "15m"
    @Published private(set) var sparklines: [String: [Double]] = [:]
    /// 价格闪色方向：1 涨 / -1 跌
    @Published private(set) var flash: [String: Int] = [:]

    var prices: [String: Double] {
        tickers.mapValues { $0.price }
    }

    /// 持仓币种 aggTrade 回调（强平判断），离开交易页也持续订阅。
    var onAggTrade: ((String, Double) -> Void)? = nil
    private var positionSymbols: Set<String> = []
    private var positionTask: URLSessionWebSocketTask? = nil
    private var positionGeneration = 0

    private var marketTask: URLSessionWebSocketTask? = nil
    private var detailTask: URLSessionWebSocketTask? = nil
    private var marketGeneration = 0
    private var detailGeneration = 0
    private var pendingAgg: [AggTrade] = []
    private var flushTimer: Timer? = nil
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        connectMarket()
        connectDetail()
        startFlushTimer()
        Task { await loadTradingSymbols() }
        Task { await loadCandles() }
    }

    /// 回到前台立即重连。
    func reconnectNow() {
        connectMarket()
        connectDetail()
        Task { await loadCandles() }
    }

    func setDetailSymbol(_ symbol: String) {
        guard symbol != detailSymbol else { return }
        detailSymbol = symbol
        bids = []
        asks = []
        aggTrades = []
        pendingAgg = []
        candles = []
        connectDetail()
        Task { await loadCandles() }
    }

    func setInterval(_ interval: String) {
        candleInterval = interval
        Task { await loadCandles() }
    }

    // MARK: - WebSocket 全市场 miniTicker（1 秒一推）

    private func connectMarket() {
        marketGeneration += 1
        let generation = marketGeneration
        marketTask?.cancel(with: .goingAway, reason: nil)
        guard let url = URL(string: "wss://data-stream.binance.vision/ws/!miniTicker@arr") else { return }
        let task = URLSession.shared.webSocketTask(with: url)
        marketTask = task
        task.resume()
        status = "连接行情中…"
        receiveMarket(task: task, generation: generation, attempt: 0)
    }

    private func receiveMarket(task: URLSessionWebSocketTask, generation: Int, attempt: Int) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, generation == self.marketGeneration else { return }
                switch result {
                case .success(let message):
                    self.isConnected = true
                    self.status = "实时行情已连接"
                    if case .string(let text) = message {
                        self.handleMiniTickerArray(text)
                    } else if case .data(let data) = message,
                              let text = String(data: data, encoding: .utf8) {
                        self.handleMiniTickerArray(text)
                    }
                    self.receiveMarket(task: task, generation: generation, attempt: 0)
                case .failure:
                    self.isConnected = false
                    let delay = min(pow(2.0, Double(attempt)), 15)
                    self.status = "行情断开，\(Int(delay)) 秒后重连…"
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    guard generation == self.marketGeneration else { return }
                    self.connectMarket()
                }
            }
        }
    }

    private func handleMiniTickerArray(_ text: String) {
        guard let data = text.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
        var newFlash: [String: Int] = [:]
        for item in array {
            guard let symbol = item["s"] as? String, symbol.hasSuffix("USDT") else { continue }
            if !tradingSet.isEmpty && !tradingSet.contains(symbol) { continue }
            let price = Double(item["c"] as? String ?? "") ?? 0
            guard price > 0 else { continue }
            if let old = tickers[symbol]?.price, old > 0, old != price {
                newFlash[symbol] = price > old ? 1 : -1
            }
            tickers[symbol] = Ticker(
                symbol: symbol,
                price: price,
                open: Double(item["o"] as? String ?? "") ?? 0,
                high: Double(item["h"] as? String ?? "") ?? 0,
                low: Double(item["l"] as? String ?? "") ?? 0,
                volume: Double(item["v"] as? String ?? "") ?? 0,
                quoteVolume: Double(item["q"] as? String ?? "") ?? 0
            )
            if symbol == detailSymbol {
                updateLastCandle(price: price)
            }
        }
        if !newFlash.isEmpty { flash = newFlash }
        lastUpdate = Date()
    }

    // MARK: - WebSocket 详情 depth20 + aggTrade

    private func connectDetail() {
        detailGeneration += 1
        let generation = detailGeneration
        detailTask?.cancel(with: .goingAway, reason: nil)
        let s = detailSymbol.lowercased()
        let streams = "\(s)@depth20@1000ms/\(s)@aggTrade"
        guard let url = URL(string: "wss://data-stream.binance.vision/stream?streams=\(streams)") else { return }
        let task = URLSession.shared.webSocketTask(with: url)
        detailTask = task
        task.resume()
        receiveDetail(task: task, generation: generation, attempt: 0)
    }

    private func receiveDetail(task: URLSessionWebSocketTask, generation: Int, attempt: Int) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, generation == self.detailGeneration else { return }
                switch result {
                case .success(let message):
                    var text: String? = nil
                    if case .string(let t) = message { text = t }
                    if case .data(let d) = message { text = String(data: d, encoding: .utf8) }
                    if let text { self.handleDetail(text) }
                    self.receiveDetail(task: task, generation: generation, attempt: 0)
                case .failure:
                    let delay = min(pow(2.0, Double(attempt)), 15)
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    guard generation == self.detailGeneration else { return }
                    self.connectDetail()
                }
            }
        }
    }

    private func handleDetail(_ text: String) {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let stream = root["stream"] as? String,
              let payload = root["data"] as? [String: Any] else { return }
        if stream.contains("@depth") {
            bids = parseLevels(payload["bids"])
            asks = parseLevels(payload["asks"])
        } else if stream.contains("@aggTrade") {
            let price = Double(payload["p"] as? String ?? "") ?? 0
            let qty = Double(payload["q"] as? String ?? "") ?? 0
            let id = (payload["a"] as? NSNumber)?.int64Value ?? 0
            let timeMs = (payload["T"] as? NSNumber)?.doubleValue ?? 0
            let maker = (payload["m"] as? NSNumber)?.boolValue ?? false
            if price > 0 {
                pendingAgg.append(AggTrade(id: id, price: price, qty: qty,
                                           time: Date(timeIntervalSince1970: timeMs / 1000),
                                           isBuyerMaker: maker))
                updateLastCandle(price: price)
            }
        }
    }

    private func parseLevels(_ raw: Any?) -> [BookLevel] {
        guard let rows = raw as? [[String]] else { return [] }
        return rows.compactMap { row in
            guard row.count >= 2, let p = Double(row[0]), let q = Double(row[1]) else { return nil }
            return BookLevel(price: p, qty: q)
        }
    }

    /// 界面每 1 秒刷新一次成交列表，避免高频重绘卡顿。
    private func startFlushTimer() {
        flushTimer?.invalidate()
        flushTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.pendingAgg.isEmpty else { return }
                self.aggTrades = Array((self.pendingAgg.reversed() + self.aggTrades).prefix(30))
                self.pendingAgg = []
            }
        }
    }

    // MARK: - K 线（历史走 REST，最后一根随最新价跳动）

    private func updateLastCandle(price: Double) {
        guard !candles.isEmpty else { return }
        var last = candles[candles.count - 1]
        last.close = price
        last.high = max(last.high, price)
        last.low = min(last.low, price)
        candles[candles.count - 1] = last
    }

    func loadCandles() async {
        let symbol = detailSymbol
        let interval = candleInterval
        let fetched = await Self.fetchKlines(symbol: symbol, interval: interval, limit: 500, startTime: nil)
        if symbol == detailSymbol, interval == candleInterval, !fetched.isEmpty {
            candles = fetched
            if let price = tickers[symbol]?.price, price > 0 {
                updateLastCandle(price: price)
            }
        }
    }

    private var sparklineRequested: Set<String> = []

    /// 迷你走势图懒加载：只给真正显示出来的行拉，别一次拉几百个。
    func ensureSparkline(_ symbol: String) {
        guard sparklines[symbol] == nil, !sparklineRequested.contains(symbol) else { return }
        sparklineRequested.insert(symbol)
        Task {
            let fetched = await Self.fetchKlines(symbol: symbol, interval: "1h", limit: 24, startTime: nil)
            if !fetched.isEmpty {
                sparklines[symbol] = fetched.map { $0.close }
            }
        }
    }

    /// 拉全部 TRADING 状态的 USDT 现货交易对（含杠杆代币，保留不滤，
    /// 它们在币安现货确实可交易；用户要的「全部」优先）。
    func loadTradingSymbols() async {
        guard let url = URL(string: "https://data-api.binance.vision/api/v3/exchangeInfo") else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rows = root["symbols"] as? [[String: Any]] else { return }
            var result: [String] = []
            for row in rows {
                guard let symbol = row["symbol"] as? String,
                      row["status"] as? String == "TRADING",
                      row["quoteAsset"] as? String == "USDT" else { continue }
                if let spot = row["isSpotTradingAllowed"] as? Bool, !spot { continue }
                result.append(symbol)
            }
            if !result.isEmpty {
                tradingSymbols = result.sorted()
                tradingSet = Set(result)
                // 清掉不在交易列表里的旧 ticker
                tickers = tickers.filter { tradingSet.contains($0.key) }
            }
        } catch {
            // 拉不到就继续用 miniTicker 的全部 USDT 对，不阻塞
        }
    }

    static func fetchKlines(symbol: String, interval: String, limit: Int, startTime: Date?) async -> [Candle] {
        var components = URLComponents(string: "https://data-api.binance.vision/api/v3/klines")!
        var query = [
            URLQueryItem(name: "symbol", value: symbol),
            URLQueryItem(name: "interval", value: interval),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let startTime {
            query.append(URLQueryItem(name: "startTime",
                                      value: String(Int(startTime.timeIntervalSince1970 * 1000))))
        }
        components.queryItems = query
        guard let url = components.url else { return [] }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return [] }
            guard let rows = try JSONSerialization.jsonObject(with: data) as? [[Any]] else { return [] }
            return rows.compactMap { row in
                guard row.count >= 6,
                      let openTime = (row[0] as? NSNumber)?.doubleValue,
                      let open = Double(row[1] as? String ?? ""),
                      let high = Double(row[2] as? String ?? ""),
                      let low = Double(row[3] as? String ?? ""),
                      let close = Double(row[4] as? String ?? ""),
                      let volume = Double(row[5] as? String ?? "") else { return nil }
                return Candle(time: Date(timeIntervalSince1970: openTime / 1000),
                              open: open, high: high, low: low, close: close, volume: volume)
            }
        } catch {
            return []
        }
    }
}


// MARK: - 持仓币种 aggTrade 订阅（强平判断）

extension MarketStore {
    func setPositionSymbols(_ symbols: Set<String>) {
        guard symbols != positionSymbols else { return }
        positionSymbols = symbols
        connectPositions()
    }

    private func connectPositions() {
        positionGeneration += 1
        let generation = positionGeneration
        positionTask?.cancel(with: .goingAway, reason: nil)
        positionTask = nil
        guard !positionSymbols.isEmpty else { return }
        let streams = positionSymbols.sorted()
            .map { "\($0.lowercased())@aggTrade" }
            .joined(separator: "/")
        guard let url = URL(string: "wss://data-stream.binance.vision/stream?streams=\(streams)") else { return }
        let task = URLSession.shared.webSocketTask(with: url)
        positionTask = task
        task.resume()
        receivePositions(task: task, generation: generation, attempt: 0)
    }

    private func receivePositions(task: URLSessionWebSocketTask, generation: Int, attempt: Int) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, generation == self.positionGeneration else { return }
                switch result {
                case .success(let message):
                    var text: String? = nil
                    if case .string(let t) = message { text = t }
                    if case .data(let d) = message { text = String(data: d, encoding: .utf8) }
                    if let text,
                       let data = text.data(using: .utf8),
                       let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let payload = root["data"] as? [String: Any],
                       let symbol = payload["s"] as? String,
                       let price = Double(payload["p"] as? String ?? ""), price > 0 {
                        self.onAggTrade?(symbol, price)
                    }
                    self.receivePositions(task: task, generation: generation, attempt: 0)
                case .failure:
                    let delay = min(pow(2.0, Double(attempt)), 15)
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    guard generation == self.positionGeneration else { return }
                    self.connectPositions()
                }
            }
        }
    }
}
