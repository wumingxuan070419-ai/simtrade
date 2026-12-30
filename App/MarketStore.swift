import Foundation

/// 真实行情：只用币安公开接口，不用 API Key，不用假数据。
/// 全市场 miniTicker + 详情 depth20 / aggTrade 走 WebSocket，历史 K 线走 REST。
/// 线路（WS/REST）由 EndpointManager 测速自动选最快、3 秒超时切换，
/// 全部连不上时 status 明确提示，不用假数据顶替。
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
    /// 全部 USDT 永续的行情（fstream miniTicker）：重叠币这里是永续价，
    /// tickers 合并表里重叠币用现货价、永续独有币用永续价。
    @Published private(set) var perpTickers: [String: Ticker] = [:]
    /// 现货全部 + 永续全部的并集（搜得到、能交易，一个不漏）。
    @Published private(set) var tradingSymbols: [String] = []
    @Published private(set) var spotSymbols: Set<String> = []
    @Published private(set) var perpSymbols: Set<String> = []
    /// 点持仓头像/名字跳交易页的信号（MainTabView 监听切到交易 tab）。
    @Published private(set) var jumpToTradeToken: Int = 0

    /// 永续独有币（如 BTW：币安只有永续、没有现货）。
    /// 行情/K线/盘口/成交全部走合约接口（fstream/fapi）真实数据。
    func isPerpOnly(_ symbol: String) -> Bool {
        Self.isPerpOnly(symbol, spot: spotSymbols, perp: perpSymbols)
    }
    nonisolated static func isPerpOnly(_ symbol: String,
                                       spot: Set<String>,
                                       perp: Set<String>) -> Bool {
        perp.contains(symbol) && !spot.contains(symbol)
    }
    var perpOnlySymbols: Set<String> { perpSymbols.subtracting(spotSymbols) }

    func jumpToTrade(symbol: String) {
        setDetailSymbol(symbol)
        jumpToTradeToken += 1
    }
    /// 现货 exchangeInfo 过滤器（精度/最小下单额校验用），拉不到为空不阻断。
    @Published private(set) var spotFilters: [String: SymbolFilter] = [:]
    @Published private(set) var filtersLoaded: Bool = false
    private var tradingSet: Set<String> = []
    @Published private(set) var status: String = "未连接"
    @Published private(set) var isConnected: Bool = false
    private(set) var lastUpdate: Date? = nil // 界面不用，不发布，避免每秒多一次全页重绘
    @Published var detailSymbol: String = "BTCUSDT"
    @Published private(set) var bids: [BookLevel] = []
    @Published private(set) var asks: [BookLevel] = []
    @Published private(set) var aggTrades: [AggTrade] = []
    @Published private(set) var candles: [Candle] = []
    @Published private(set) var candleInterval: String = "15m"
    @Published private(set) var sparklines: [String: [Double]] = [:]
    /// 价格闪色方向：1 涨 / -1 跌
    @Published private(set) var flash: [String: Int] = [:]

    /// 价格字典缓存：随 tickers 批量更新一次，界面各处直接取，
    /// 不再每次 body 都对五百多个币 mapValues 重建。
    private(set) var prices: [String: Double] = [:]

    /// 持仓币种 aggTrade 回调（强平判断），离开交易页也持续订阅。
    var onAggTrade: ((String, Double) -> Void)? = nil
    private var positionSymbols: Set<String> = []
    private var positionTask: URLSessionWebSocketTask? = nil
    private var perpPositionTask: URLSessionWebSocketTask? = nil
    private var positionGeneration = 0
    private var perpPositionGeneration = 0

    private var marketTask: URLSessionWebSocketTask? = nil
    private var perpMarketTask: URLSessionWebSocketTask? = nil
    private var detailTask: URLSessionWebSocketTask? = nil
    private var marketGeneration = 0
    private var perpMarketGeneration = 0
    private var detailGeneration = 0
    private var perpSyncStarted = false
    private var spotSeeded = false
    private var perpSeeded = false
    private var pendingAgg: [AggTrade] = []
    private var lastCandlePublish = Date.distantPast
    private var pendingCandlePrice: Double? = nil
    private var flushTimer: Timer? = nil
    private var started = false
    /// candles 当前对应哪个 symbol|interval，避免切币/切周期时显示上一组。
    private var candlesKey: String = ""
    private var loadingMoreCandles = false
    /// K 线本地缓存（key = symbol|interval，值 = [timeMs,open,high,low,close,volume] 行）。
    private var candleCache: [String: [[Double]]] = [:]
    private var candleCacheLoaded = false

    func start() {
        guard !started else { return }
        started = true
        loadCachedFilters()
        loadCachedSymbolSets()
        // 线路切换（测速选线/手动选线）后三条 WS 一起重连到新线路。
        EndpointManager.shared.onEndpointChanged = { [weak self] in
            guard let self, self.started else { return }
            self.connectMarket()
            self.connectDetail()
            self.connectPositions()
        }
        EndpointManager.shared.startMeasuring()
        connectMarket()
        connectPerpMarket()
        connectDetail()
        startFlushTimer()
        syncPerpSymbols()
        seedAllTickers()
        Task { await loadTradingSymbols() }
        Task { await loadCandles() }
    }

    /// 回到前台立即重连，并重新测速（网络可能已从 Wi-Fi 切到蜂窝等）。
    func reconnectNow() {
        if !filtersLoaded { Task { await loadTradingSymbols() } }
        EndpointManager.shared.remeasure()
        connectMarket()
        connectPerpMarket()
        connectDetail()
        connectPositions()
        syncPerpSymbols()
        seedAllTickers()
        Task { await loadCandles() }
    }

    func setDetailSymbol(_ symbol: String) {
        ensureFilter(symbol)
        guard symbol != detailSymbol else { return }
        detailSymbol = symbol
        bids = []
        asks = []
        aggTrades = []
        pendingAgg = []
        pendingCandlePrice = nil
        lastCandlePublish = .distantPast
        applyCachedCandlesIfNeeded()
        connectDetail()
        Task { await loadCandles() }
    }

    func setInterval(_ interval: String) {
        candleInterval = interval
        pendingCandlePrice = nil
        lastCandlePublish = .distantPast
        applyCachedCandlesIfNeeded()
        Task { await loadCandles() }
    }

    /// 切币/切周期时先把本地缓存塞进 candles 立即显示，后台再拉最新替换。
    /// 没有缓存就清空（不拿上一组冒充，也不用假数据）。
    private func applyCachedCandlesIfNeeded() {
        let key = "\(detailSymbol)|\(candleInterval)"
        guard key != candlesKey else { return }
        candlesKey = key
        candles = cachedCandles(symbol: detailSymbol, interval: candleInterval)
    }

    // MARK: - WebSocket 全市场 miniTicker（1 秒一推）

    private func connectMarket(attempt: Int = 0) {
        marketGeneration += 1
        let generation = marketGeneration
        marketTask?.cancel(with: .goingAway, reason: nil)
        let endpointName = EndpointManager.shared.wsName
        guard let url = URL(string: EndpointManager.shared.wsBase + "/ws/!miniTicker@arr") else { return }
        let task = URLSession.shared.webSocketTask(with: url)
        marketTask = task
        task.resume()
        status = "连接行情中…"
        receiveMarket(task: task, generation: generation, attempt: attempt,
                      endpointName: endpointName)
    }

    private func receiveMarket(task: URLSessionWebSocketTask, generation: Int,
                               attempt: Int, endpointName: String) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, generation == self.marketGeneration else { return }
                switch result {
                case .success(let message):
                    if !self.isConnected { self.isConnected = true }
                    if self.status != "实时行情已连接" { self.status = "实时行情已连接" }
                    if endpointName == EndpointManager.shared.wsName {
                        EndpointManager.shared.markWSSuccess()
                    }
                    if case .string(let text) = message {
                        self.handleMiniTickerArray(text)
                    } else if case .data(let data) = message,
                              let text = String(data: data, encoding: .utf8) {
                        self.handleMiniTickerArray(text)
                    }
                    self.receiveMarket(task: task, generation: generation, attempt: 0,
                                       endpointName: endpointName)
                case .failure:
                    self.isConnected = false
                    // 全市场这条负责驱动线路轮换：失败先换下一条线路立即重连，
                    // 不退避等待。详情/持仓两条失败只重连自己，避免三条同时
                    // 失败把线路连跳三格。
                    if endpointName != EndpointManager.shared.wsName {
                        // 线路已被测速/手动切换，直接用新线路重连。
                        self.connectMarket()
                        return
                    }
                    if EndpointManager.shared.markWSFailure() {
                        self.connectMarket()
                        self.connectDetail()
                        self.connectPositions()
                        self.status = "线路不通，切换线路重连…"
                        return
                    }
                    // 手动线路失败，或自动模式全轮一遍都失败：明确提示，退避后继续重试。
                    let delay = min(pow(2.0, Double(attempt)), 15)
                    if EndpointManager.shared.allDown {
                        self.status = "全部线路连不上，请检查网络"
                    } else {
                        self.status = "行情断开，\(Int(delay)) 秒后重连…"
                    }
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    guard generation == self.marketGeneration else { return }
                    self.connectMarket(attempt: attempt + 1)
                }
            }
        }
    }

    private func handleMiniTickerArray(_ text: String) {
        guard let data = text.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
        // v2.2.1 丝滑：整批先写本地副本，最后只赋值一次。
        // 旧版逐币写 tickers[symbol]，五百多个币每秒触发五百多次
        // @Published，全页跟着重绘，就是卡卡的锁帧感。
        var next = tickers
        var nextPrices = prices
        var newFlash: [String: Int] = [:]
        var detailPrice: Double? = nil
        for item in array {
            guard let symbol = item["s"] as? String, symbol.hasSuffix("USDT") else { continue }
            if !spotSymbols.isEmpty && !spotSymbols.contains(symbol) { continue }
            let price = Double(item["c"] as? String ?? "") ?? 0
            guard price > 0 else { continue }
            if let old = next[symbol]?.price, old > 0, old != price {
                newFlash[symbol] = price > old ? 1 : -1
            }
            next[symbol] = Ticker(
                symbol: symbol,
                price: price,
                open: Double(item["o"] as? String ?? "") ?? 0,
                high: Double(item["h"] as? String ?? "") ?? 0,
                low: Double(item["l"] as? String ?? "") ?? 0,
                volume: Double(item["v"] as? String ?? "") ?? 0,
                quoteVolume: Double(item["q"] as? String ?? "") ?? 0
            )
            nextPrices[symbol] = price
            if symbol == detailSymbol { detailPrice = price }
        }
        if next != tickers { tickers = next }
        prices = nextPrices
        if flash != newFlash { flash = newFlash }
        lastUpdate = Date()
        if let detailPrice { updateLastCandle(price: detailPrice) }
    }


    /// 全覆盖种子行情：!miniTicker@arr 只推有变化的币，低成交币
    /// （如 IOTX）可能很久不推、列表里搜不到。启动时用 24hr REST
    /// 把现货全部 + 永续全部先填满，WS 实时价随后覆盖更新。
    private func seedAllTickers() {
        if !spotSeeded {
            Task { @MainActor [weak self] in
                guard let self, !self.spotSeeded,
                      let data = await EndpointManager.shared.restData(
                        "/api/v3/ticker/24hr", timeout: 20),
                      let rows = try? JSONSerialization.jsonObject(with: data)
                        as? [[String: Any]] else { return }
                var next = self.tickers
                var nextPrices = self.prices
                for row in rows {
                    guard let symbol = row["symbol"] as? String,
                          symbol.hasSuffix("USDT"),
                          self.spotSymbols.isEmpty
                            || self.spotSymbols.contains(symbol),
                          next[symbol] == nil,
                          let ticker = Self.seedTicker(symbol: symbol, row: row)
                    else { continue }
                    next[symbol] = ticker
                    if ticker.price > 0 { nextPrices[symbol] = ticker.price }
                }
                self.spotSeeded = true
                if next != self.tickers { self.tickers = next }
                self.prices = nextPrices
            }
        }
        if !perpSeeded {
            Task { @MainActor [weak self] in
                guard let self, !self.perpSeeded else { return }
                // 永续名单还没到就等它到了再种（避免混入交割合约）。
                for _ in 0..<30 where self.perpSymbols.isEmpty {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
                guard !self.perpSymbols.isEmpty else { return }
                let config = URLSessionConfiguration.ephemeral
                config.timeoutIntervalForRequest = 15
                config.timeoutIntervalForResource = 15
                config.waitsForConnectivity = false
                config.requestCachePolicy = .reloadIgnoringLocalCacheData
                let session = URLSession(configuration: config)
                guard let url = URL(string:
                        "https://fapi.binance.com/fapi/v1/ticker/24hr"),
                      let (data, response) = try? await session.data(from: url),
                      let http = response as? HTTPURLResponse,
                      http.statusCode == 200,
                      let rows = try? JSONSerialization.jsonObject(with: data)
                        as? [[String: Any]] else { return }
                var nextPerp = self.perpTickers
                var next = self.tickers
                var nextPrices = self.prices
                for row in rows {
                    guard let symbol = row["symbol"] as? String,
                          self.perpSymbols.contains(symbol),
                          let ticker = Self.seedTicker(symbol: symbol, row: row)
                    else { continue }
                    if nextPerp[symbol] == nil { nextPerp[symbol] = ticker }
                    if self.isPerpOnly(symbol), next[symbol] == nil {
                        next[symbol] = ticker
                        if ticker.price > 0 { nextPrices[symbol] = ticker.price }
                    }
                }
                self.perpSeeded = true
                if nextPerp != self.perpTickers { self.perpTickers = nextPerp }
                if next != self.tickers { self.tickers = next }
                self.prices = nextPrices
            }
        }
    }

    private nonisolated static func seedTicker(symbol: String,
                                               row: [String: Any]) -> Ticker? {
        let price = Double(row["lastPrice"] as? String ?? "") ?? 0
        return Ticker(
            symbol: symbol,
            price: price,
            open: Double(row["openPrice"] as? String ?? "") ?? 0,
            high: Double(row["highPrice"] as? String ?? "") ?? 0,
            low: Double(row["lowPrice"] as? String ?? "") ?? 0,
            volume: Double(row["volume"] as? String ?? "") ?? 0,
            quoteVolume: Double(row["quoteVolume"] as? String ?? "") ?? 0)
    }

    // MARK: - 永续全部（fapi exchangeInfo 名单 + fstream 全市场 miniTicker）

    /// 永续名单从 FuturesStore 同步（它每 3 秒重试拉 fapi exchangeInfo，
    /// 拉到后这里合并；之后每 30 分钟查一次新上合约）。
    private func syncPerpSymbols() {
        guard !perpSyncStarted else { return }
        perpSyncStarted = true
        Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let symbols = FuturesStore.shared.futuresSymbols
                if !symbols.isEmpty && symbols != self.perpSymbols {
                    self.applyPerpSymbols(symbols)
                }
                let delay: UInt64 = symbols.isEmpty ? 2_000_000_000
                    : 1_800_000_000_000
                try? await Task.sleep(nanoseconds: delay)
            }
        }
    }

    private func applyPerpSymbols(_ symbols: Set<String>) {
        perpSymbols = symbols
        // 永续独有币的精度过滤器用合约的（现货 exchangeInfo 里没有它）。
        var merged = spotFilters
        for symbol in perpOnlySymbols {
            if let filter = FuturesStore.shared.futuresFilters[symbol] {
                merged[symbol] = filter
            }
        }
        if merged != spotFilters {
            spotFilters = merged
            filtersLoaded = true
        }
        updateTradingSymbols()
        saveCachedSymbolSets()
        // 头像/名字/简介别漏：缺的排队去 CoinGecko 补（缓存永久保存）。
        CoinInfoStore.shared.ensureCoverage(symbols: Array(symbols))
        // 详情币是永续独有、之前按现货路由连的，改走合约接口重连。
        if isPerpOnly(detailSymbol) {
            connectDetail()
            Task { await loadCandles() }
        }
        // 持仓里有永续独有币的，aggTrade 改走 fstream。
        connectPositions()
        // 之前按现货拉失败的迷你走势，允许按合约接口重试。
        for symbol in perpOnlySymbols where sparklines[symbol] == nil {
            sparklineRequested.remove(symbol)
        }
    }

    private func updateTradingSymbols() {
        tradingSet = spotSymbols.union(perpSymbols)
        tradingSymbols = tradingSet.sorted()
        // 两边名单都齐了才修剪合并表，避免一边没拉到时误删另一边行情。
        if !spotSymbols.isEmpty && !perpSymbols.isEmpty {
            let pruned = tickers.filter { tradingSet.contains($0.key) }
            if pruned.count != tickers.count {
                tickers = pruned
                prices = pruned.mapValues { $0.price }
            }
        }
    }

    private func symbolSetsCacheURL() -> URL? {
        guard let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let dir = base.appendingPathComponent("SimTrade", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("symbol-sets.json")
    }

    private func loadCachedSymbolSets() {
        guard spotSymbols.isEmpty, perpSymbols.isEmpty,
              let url = symbolSetsCacheURL(),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data)
                as? [String: [String]] else { return }
        spotSymbols = Set(root["spot"] ?? [])
        perpSymbols = Set(root["perp"] ?? [])
        updateTradingSymbols()
    }

    private func saveCachedSymbolSets() {
        guard let url = symbolSetsCacheURL(),
              let data = try? JSONSerialization.data(withJSONObject: [
                "spot": Array(spotSymbols), "perp": Array(perpSymbols)
              ]) else { return }
        try? data.write(to: url, options: .atomic)
        var fileURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? fileURL.setResourceValues(values)
    }

    private func connectPerpMarket(attempt: Int = 0) {
        perpMarketGeneration += 1
        let generation = perpMarketGeneration
        perpMarketTask?.cancel(with: .goingAway, reason: nil)
        guard let url = URL(string: "wss://fstream.binance.com/ws/!miniTicker@arr")
        else { return }
        let task = URLSession.shared.webSocketTask(with: url)
        perpMarketTask = task
        task.resume()
        receivePerpMarket(task: task, generation: generation, attempt: attempt)
    }

    private func receivePerpMarket(task: URLSessionWebSocketTask,
                                   generation: Int, attempt: Int) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, generation == self.perpMarketGeneration else { return }
                switch result {
                case .success(let message):
                    if case .string(let text) = message {
                        self.handlePerpMiniTickerArray(text)
                    } else if case .data(let data) = message,
                              let text = String(data: data, encoding: .utf8) {
                        self.handlePerpMiniTickerArray(text)
                    }
                    self.receivePerpMarket(task: task, generation: generation,
                                           attempt: 0)
                case .failure:
                    let delay = min(pow(2.0, Double(attempt)), 15)
                    try? await Task.sleep(
                        nanoseconds: UInt64(delay * 1_000_000_000))
                    guard generation == self.perpMarketGeneration else { return }
                    self.connectPerpMarket(attempt: attempt + 1)
                }
            }
        }
    }

    private func handlePerpMiniTickerArray(_ text: String) {
        // 名单没拉到前先不收，避免把已下线/交割合约混进来；名单到后
        // 下一秒推送就补齐。字段与现货 miniTicker 相同（s/c/o/h/l/v/q）。
        guard !perpSymbols.isEmpty,
              let data = text.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data)
                as? [[String: Any]] else { return }
        var nextPerp = perpTickers
        var next = tickers
        var nextPrices = prices
        var newFlash = flash
        var detailPrice: Double? = nil
        for item in array {
            guard let symbol = item["s"] as? String,
                  perpSymbols.contains(symbol) else { continue }
            let price = Double(item["c"] as? String ?? "") ?? 0
            guard price > 0 else { continue }
            let ticker = Ticker(
                symbol: symbol,
                price: price,
                open: Double(item["o"] as? String ?? "") ?? 0,
                high: Double(item["h"] as? String ?? "") ?? 0,
                low: Double(item["l"] as? String ?? "") ?? 0,
                volume: Double(item["v"] as? String ?? "") ?? 0,
                quoteVolume: Double(item["q"] as? String ?? "") ?? 0)
            nextPerp[symbol] = ticker
            // 合并表只收永续独有币；重叠币用现货行情（现货名单还没
            // 拉到时先用永续价顶上，拉到后现货推送自然覆盖）。
            if spotSymbols.isEmpty || !spotSymbols.contains(symbol) {
                if let old = next[symbol]?.price, old > 0, old != price {
                    newFlash[symbol] = price > old ? 1 : -1
                }
                next[symbol] = ticker
                nextPrices[symbol] = price
                if symbol == detailSymbol { detailPrice = price }
            }
        }
        if nextPerp != perpTickers { perpTickers = nextPerp }
        if next != tickers { tickers = next }
        prices = nextPrices
        if flash != newFlash { flash = newFlash }
        if let detailPrice { updateLastCandle(price: detailPrice) }
    }

    // MARK: - WebSocket 详情 depth20 + aggTrade

    private func connectDetail(attempt: Int = 0) {
        detailGeneration += 1
        let generation = detailGeneration
        detailTask?.cancel(with: .goingAway, reason: nil)
        let perp = isPerpOnly(detailSymbol)
        let endpointName = perp ? "fstream" : EndpointManager.shared.wsName
        let s = detailSymbol.lowercased()
        // 永续独有币盘口/成交走 fstream（depth20 最高 100ms 一推）。
        let streams = perp
            ? "\(s)@depth20@100ms/\(s)@aggTrade"
            : "\(s)@depth20@1000ms/\(s)@aggTrade"
        let base = perp ? "wss://fstream.binance.com"
            : EndpointManager.shared.wsBase
        guard let url = URL(string: base + "/stream?streams=\(streams)") else { return }
        let task = URLSession.shared.webSocketTask(with: url)
        detailTask = task
        task.resume()
        receiveDetail(task: task, generation: generation, attempt: attempt,
                      endpointName: endpointName)
    }

    private func receiveDetail(task: URLSessionWebSocketTask, generation: Int,
                               attempt: Int, endpointName: String) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, generation == self.detailGeneration else { return }
                switch result {
                case .success(let message):
                    if endpointName != "fstream",
                       endpointName == EndpointManager.shared.wsName {
                        EndpointManager.shared.markWSSuccess()
                    }
                    var text: String? = nil
                    if case .string(let t) = message { text = t }
                    if case .data(let d) = message { text = String(data: d, encoding: .utf8) }
                    if let text { self.handleDetail(text) }
                    self.receiveDetail(task: task, generation: generation, attempt: 0,
                                       endpointName: endpointName)
                case .failure:
                    // 线路轮换由全市场那条驱动；这里线路已变就立即用新线路重连，
                    // 没变就退避重连自己。fstream 不参与现货线路轮换。
                    if endpointName != "fstream",
                       endpointName != EndpointManager.shared.wsName {
                        self.connectDetail()
                        return
                    }
                    let delay = min(pow(2.0, Double(attempt)), 15)
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    guard generation == self.detailGeneration else { return }
                    self.connectDetail(attempt: attempt + 1)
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
            // 现货字段 bids/asks，永续字段 b/a。
            let newBids = parseLevels(payload["bids"] ?? payload["b"])
            let newAsks = parseLevels(payload["asks"] ?? payload["a"])
            if newBids != bids { bids = newBids }
            if newAsks != asks { asks = newAsks }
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
                guard let self else { return }
                if let price = self.pendingCandlePrice {
                    self.pendingCandlePrice = nil
                    self.lastCandlePublish = .distantPast
                    self.updateLastCandle(price: price)
                }
                guard !self.pendingAgg.isEmpty else { return }
                self.aggTrades = Array((self.pendingAgg.reversed() + self.aggTrades).prefix(30))
                self.pendingAgg = []
            }
        }
    }

    // MARK: - K 线（历史走 REST，最后一根随最新价跳动）

    private func updateLastCandle(price: Double) {
        guard price > 0, let last = candles.last else { return }
        // aggTrade 一秒可来几十笔，逐笔写 candles 会让 K 线和详情页
        // 跟着高频重绘。节流到最多 4 次/秒，最后一笔由 flush 补上，
        // 价格不丢、界面仍是 1 秒级刷新口径内。
        let now = Date()
        if now.timeIntervalSince(lastCandlePublish) < 0.25 {
            pendingCandlePrice = price
            return
        }
        lastCandlePublish = now
        pendingCandlePrice = nil
        // 跨周期滚动：当前时间已超过最后一根的周期，追加新一根
        // （对齐到当前周期起点，离线多周期也不逐根补假K线）。
        let duration = Self.intervalSeconds(candleInterval)
        if duration > 0, now.timeIntervalSince(last.time) >= duration {
            let steps = Int(now.timeIntervalSince(last.time) / duration)
            let newTime = last.time.addingTimeInterval(Double(steps) * duration)
            candles.append(Candle(time: newTime, open: price, high: price,
                                  low: price, close: price, volume: 0))
            return
        }
        var updated = last
        updated.close = price
        updated.high = max(updated.high, price)
        updated.low = min(updated.low, price)
        candles[candles.count - 1] = updated
    }

    private static func intervalSeconds(_ interval: String) -> Double {
        switch interval {
        case "1m": return 60
        case "5m": return 300
        case "15m": return 900
        case "30m": return 1800
        case "1h": return 3600
        case "4h": return 14400
        case "1d": return 86400
        case "1w": return 604800
        default: return 0
        }
    }

    /// 先显示本地缓存，再后台拉最新 1000 根替换并写缓存。
    /// 1000 根配合最小蜡烛宽度：1日看近3年、4时看5个多月、
    /// 1时看41天、15分看10天；再往前左滑/缩小自动续拉。
    /// 拉不到（全部线路连不上）就保留缓存，状态提示由 EndpointManager.allDown 反映。
    func loadCandles() async {
        applyCachedCandlesIfNeeded()
        let symbol = detailSymbol
        let interval = candleInterval
        let fetched = await Self.fetchKlines(symbol: symbol, interval: interval,
                                             limit: 1000, startTime: nil,
                                             perpOnly: isPerpOnly(symbol))
        if symbol == detailSymbol, interval == candleInterval, !fetched.isEmpty {
            candles = fetched
            candlesKey = "\(symbol)|\(interval)"
            saveCandleCache(symbol: symbol, interval: interval, candles: fetched)
            if let price = tickers[symbol]?.price, price > 0 {
                updateLastCandle(price: price)
            }
        }
    }

    /// 左滑/缩小到头时拉更早 1000 根合并到前面，返回新增根数。防重入。
    /// 总量封顶 15000 根（15分约5个月），防指标计算和内存失控。
    func loadMoreCandles() async -> Int {
        await loadMoreCandlesInternal().count
    }

    /// 图表用：返回新增的更早K线数组和是否还有更多（新增>0 时 more=true）。
    /// 新增数组与实际合并进 candles 的完全一致，图表可直接 applyMoreData。
    func loadMoreCandlesForChart() async -> ([Candle], Bool) {
        let added = await loadMoreCandlesInternal()
        return (added, !added.isEmpty)
    }

    private func loadMoreCandlesInternal() async -> [Candle] {
        guard !loadingMoreCandles, candles.count < 15_000,
              let earliest = candles.first else { return [] }
        loadingMoreCandles = true
        defer { loadingMoreCandles = false }
        let symbol = detailSymbol
        let interval = candleInterval
        let endTime = earliest.time.addingTimeInterval(-0.001)
        let fetched = await Self.fetchKlines(symbol: symbol, interval: interval,
                                             limit: 1000, startTime: nil, endTime: endTime,
                                             perpOnly: isPerpOnly(symbol))
        // symbol/interval 变了、或 candles 已被整组替换，就丢弃结果。
        guard symbol == detailSymbol, interval == candleInterval,
              candles.first?.time == earliest.time else { return [] }
        var seen = Set(candles.map { $0.time })
        var added: [Candle] = []
        for candle in fetched where candle.time < earliest.time {
            if seen.insert(candle.time).inserted {
                added.append(candle)
            }
        }
        added.sort { $0.time < $1.time }
        guard !added.isEmpty else { return [] }
        candles = added + candles
        saveCandleCache(symbol: symbol, interval: interval,
                        candles: Array(candles.suffix(1000)))
        return added
    }

    // MARK: - K 线本地缓存（沙盒 Application Support/SimTrade/kline-cache.json）

    private func candleCacheFileURL() -> URL? {
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let directory = support.appendingPathComponent("SimTrade", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
        var directoryURL = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directoryURL.setResourceValues(values)
        return directory.appendingPathComponent("kline-cache.json")
    }

    private func loadCandleCacheIfNeeded() {
        guard !candleCacheLoaded else { return }
        candleCacheLoaded = true
        guard let url = candleCacheFileURL(),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        var parsed: [String: [[Double]]] = [:]
        for (key, rawRows) in root {
            guard let rows = rawRows as? [Any] else { continue }
            var cleanRows: [[Double]] = []
            for rawRow in rows {
                guard let row = rawRow as? [Any], row.count >= 6 else { continue }
                var numbers: [Double] = []
                var valid = true
                for index in 0..<6 {
                    if let number = row[index] as? NSNumber {
                        numbers.append(number.doubleValue)
                    } else {
                        valid = false
                        break
                    }
                }
                if valid { cleanRows.append(numbers) }
            }
            if !cleanRows.isEmpty { parsed[key] = cleanRows }
        }
        candleCache = parsed
    }

    private func cachedCandles(symbol: String, interval: String) -> [Candle] {
        loadCandleCacheIfNeeded()
        guard let rows = candleCache["\(symbol)|\(interval)"] else { return [] }
        return rows.compactMap { row in
            guard row.count >= 6, row[0] > 0, row[4] > 0 else { return nil }
            return Candle(time: Date(timeIntervalSince1970: row[0] / 1000),
                          open: row[1], high: row[2], low: row[3],
                          close: row[4], volume: row[5])
        }.sorted { $0.time < $1.time }
    }

    /// 缓存只存最后 1000 根；key 总数封顶，避免浏览很多币种后文件无限涨。
    private func saveCandleCache(symbol: String, interval: String, candles: [Candle]) {
        loadCandleCacheIfNeeded()
        let key = "\(symbol)|\(interval)"
        candleCache[key] = candles.suffix(1000).map { candle in
            [candle.time.timeIntervalSince1970 * 1000,
             candle.open, candle.high, candle.low, candle.close, candle.volume]
        }
        while candleCache.count > 24 {
            guard let evict = candleCache.keys.first(where: { $0 != key }) else { break }
            candleCache.removeValue(forKey: evict)
        }
        guard let url = candleCacheFileURL(),
              let data = try? JSONSerialization.data(withJSONObject: candleCache)
        else { return }
        try? data.write(to: url, options: .atomic)
        var fileURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? fileURL.setResourceValues(values)
    }

    private var sparklineRequested: Set<String> = []

    /// 迷你走势图懒加载：只给真正显示出来的行拉，别一次拉几百个。
    func ensureSparkline(_ symbol: String) {
        guard sparklines[symbol] == nil, !sparklineRequested.contains(symbol) else { return }
        sparklineRequested.insert(symbol)
        Task {
            let fetched = await Self.fetchKlines(symbol: symbol, interval: "1h", limit: 24, startTime: nil,
                                                 perpOnly: isPerpOnly(symbol))
            if !fetched.isEmpty {
                sparklines[symbol] = fetched.map { $0.close }
            }
        }
    }

    // MARK: - exchangeInfo 精度过滤器（v2.0 修未加载）
    // 根因：全量 exchangeInfo 几 MB，旧版用 3 秒超时拉，大陆网络经常拉不完，
    // 且失败后不再重试、没缓存，所以界面一直显示校验未加载。
    // 修法：20 秒长超时 + 线路轮换（data-api.binance.vision 排第一）+
    // 成功后缓存到沙盒（下次启动先用缓存）+ 失败退避重试 + 单币兜底拉取。

    private var loadingSymbols = false

    private func filtersCacheURL() -> URL? {
        guard let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let dir = base.appendingPathComponent("SimTrade", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("spot-filters.json")
    }

    private func loadCachedFilters() {
        guard spotFilters.isEmpty, let url = filtersCacheURL(),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(
                [String: SymbolFilter].self, from: data),
              !decoded.isEmpty else { return }
        spotFilters = decoded
        filtersLoaded = true
    }

    private func saveCachedFilters() {
        guard let url = filtersCacheURL(),
              let data = try? JSONEncoder().encode(spotFilters) else { return }
        try? data.write(to: url, options: .atomic)
        var fileURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? fileURL.setResourceValues(values)
    }

    /// 单币兜底：全量没拉到时，下单币种单独拉 exchangeInfo?symbol=（响应小得多）。
    func ensureFilter(_ symbol: String) {
        guard spotFilters[symbol] == nil else { return }
        if isPerpOnly(symbol) {
            // 永续独有币用合约过滤器；还没拉到就等 FuturesStore 拉到再填。
            Task {
                for _ in 0..<15 {
                    if let filter = FuturesStore.shared.futuresFilters[symbol] {
                        spotFilters[symbol] = filter
                        filtersLoaded = true
                        return
                    }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
            }
            return
        }
        Task {
            guard let data = await EndpointManager.shared.restData(
                "/api/v3/exchangeInfo?symbol=\(symbol)", timeout: 10),
                  let root = try? JSONSerialization.jsonObject(with: data)
                    as? [String: Any],
                  let rows = root["symbols"] as? [[String: Any]],
                  let row = rows.first else { return }
            spotFilters[symbol] = FuturesStore.parseFilter(row["filters"])
            filtersLoaded = true
            saveCachedFilters()
        }
    }

    /// 拉全部 TRADING 状态的 USDT 现货交易对（含杠杆代币，保留不滤，
    /// 它们在币安现货确实可交易；用户要的「全部」优先）。
    func loadTradingSymbols(attempt: Int = 0) async {
        if loadingSymbols && attempt == 0 { return }
        loadingSymbols = true
        defer { loadingSymbols = false }
        guard let data = await EndpointManager.shared.restData(
            "/api/v3/exchangeInfo", timeout: 20) else {
            // 失败退避重试（5/15/30 秒），回前台 reconnectNow 也会再拉
            if attempt < 3 {
                let delay: Double = [5, 15, 30][attempt]
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                await loadTradingSymbols(attempt: attempt + 1)
            }
            return
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["symbols"] as? [[String: Any]] else { return }
        var result: [String] = []
        var filters: [String: SymbolFilter] = [:]
        for row in rows {
            guard let symbol = row["symbol"] as? String,
                  row["status"] as? String == "TRADING",
                  row["quoteAsset"] as? String == "USDT" else { continue }
            if let spot = row["isSpotTradingAllowed"] as? Bool, !spot { continue }
            result.append(symbol)
            filters[symbol] = FuturesStore.parseFilter(row["filters"])
        }
        if !filters.isEmpty {
            // 合并而不是覆盖：别把永续独有币的合约过滤器冲掉。
            spotFilters.merge(filters) { _, new in new }
            filtersLoaded = true
            saveCachedFilters()
        }
        if !result.isEmpty {
            let wasPerpOnly = isPerpOnly(detailSymbol)
            spotSymbols = Set(result)
            updateTradingSymbols()
            saveCachedSymbolSets()
            CoinInfoStore.shared.ensureCoverage(symbols: result)
            // 详情币刚确认有现货、之前按永续路由连的，改回现货接口。
            if wasPerpOnly && !isPerpOnly(detailSymbol) {
                connectDetail()
                Task { await loadCandles() }
            }
            connectPositions()
        }
    }

    static func fetchKlines(symbol: String, interval: String, limit: Int,
                            startTime: Date?, endTime: Date? = nil,
                            perpOnly: Bool = false) async -> [Candle] {
        var components = URLComponents()
        // 永续独有币 K 线走 fapi（字段格式与现货一致）。
        components.path = perpOnly ? "/fapi/v1/klines" : "/api/v3/klines"
        var query = [
            URLQueryItem(name: "symbol", value: symbol),
            URLQueryItem(name: "interval", value: interval),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let startTime {
            query.append(URLQueryItem(
                name: "startTime",
                value: String(Int64(startTime.timeIntervalSince1970 * 1000))))
        }
        if let endTime {
            query.append(URLQueryItem(
                name: "endTime",
                value: String(Int64(endTime.timeIntervalSince1970 * 1000))))
        }
        components.queryItems = query
        guard let pathAndQuery = components.string else { return [] }
        let data: Data?
        if perpOnly {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 10
            config.timeoutIntervalForResource = 10
            config.waitsForConnectivity = false
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            let session = URLSession(configuration: config)
            if let url = URL(string: "https://fapi.binance.com" + pathAndQuery),
               let (raw, response) = try? await session.data(from: url),
               let http = response as? HTTPURLResponse, http.statusCode == 200 {
                data = raw
            } else {
                data = nil
            }
        } else {
            data = await EndpointManager.shared.restData(pathAndQuery)
        }
        guard let data else { return [] }
        do {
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

    /// 现货币走现货 WS、永续独有币走 fstream，两条分开订阅。
    private func connectPositions(attempt: Int = 0) {
        connectPositionStream(perp: false, attempt: attempt)
        connectPositionStream(perp: true, attempt: attempt)
    }

    private func connectPositionStream(perp: Bool, attempt: Int) {
        if perp {
            perpPositionGeneration += 1
            perpPositionTask?.cancel(with: .goingAway, reason: nil)
            perpPositionTask = nil
        } else {
            positionGeneration += 1
            positionTask?.cancel(with: .goingAway, reason: nil)
            positionTask = nil
        }
        let generation = perp ? perpPositionGeneration : positionGeneration
        let symbols = positionSymbols.filter { isPerpOnly($0) == perp }
        guard !symbols.isEmpty else { return }
        let endpointName = perp ? "fstream" : EndpointManager.shared.wsName
        let streams = symbols.sorted()
            .map { "\($0.lowercased())@aggTrade" }
            .joined(separator: "/")
        let base = perp ? "wss://fstream.binance.com"
            : EndpointManager.shared.wsBase
        guard let url = URL(string: base + "/stream?streams=\(streams)") else { return }
        let task = URLSession.shared.webSocketTask(with: url)
        if perp { perpPositionTask = task } else { positionTask = task }
        task.resume()
        receivePositions(task: task, generation: generation, attempt: attempt,
                         endpointName: endpointName, perp: perp)
    }

    private func receivePositions(task: URLSessionWebSocketTask, generation: Int,
                                  attempt: Int, endpointName: String,
                                  perp: Bool) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                let current = perp ? self.perpPositionGeneration
                    : self.positionGeneration
                guard generation == current else { return }
                switch result {
                case .success(let message):
                    if !perp, endpointName == EndpointManager.shared.wsName {
                        EndpointManager.shared.markWSSuccess()
                    }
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
                    self.receivePositions(task: task, generation: generation, attempt: 0,
                                          endpointName: endpointName, perp: perp)
                case .failure:
                    if !perp, endpointName != EndpointManager.shared.wsName {
                        self.connectPositionStream(perp: false, attempt: 0)
                        return
                    }
                    let delay = min(pow(2.0, Double(attempt)), 15)
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    let currentAfter = perp ? self.perpPositionGeneration
                        : self.positionGeneration
                    guard generation == currentAfter else { return }
                    self.connectPositionStream(perp: perp, attempt: attempt + 1)
                }
            }
        }
    }
}
