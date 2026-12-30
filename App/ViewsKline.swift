import SwiftUI
import WebKit

// MARK: - KLineChart（开源 klinecharts v9.8.12，Apache-2.0）
// JS 与 HTML 模板打包进 App 本地加载，运行时不走 CDN；其他页面保持原生。

/// WebView 提前初始化并复用，避免每次打开 K 线白屏等待。
@MainActor
enum KlineWebViewPool {
    private static var pool: [String: WKWebView] = [:]

    static func prewarm() {
        _ = webView(id: "full")
        _ = webView(id: "mini")
    }

    static func webView(id: String) -> WKWebView {
        if let existing = pool[id] { return existing }
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        pool[id] = webView
        if let url = Bundle.main.url(forResource: "kline", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return webView
    }
}

struct KlineWebView: UIViewRepresentable {
    var poolID: String
    /// 内嵌小图：隐藏指标数值文字只留线，避免小图里文字重叠盖蜡烛。
    var compact: Bool = false
    var symbol: String
    var interval: String
    var candles: [Candle]
    var redUp: Bool
    var dark: Bool
    var mainIndicator: String
    var subIndicators: [String]
    var positionLines: [(price: Double, label: String, color: String)]
    var tradeMarkers: [(time: Date, price: Double, label: String, color: String)] = []
    var onNeedMore: () async -> ([Candle], Bool)
    var onCrosshair: ((String) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let webView = KlineWebViewPool.webView(id: poolID)
        context.coordinator.poolID = poolID
        context.coordinator.attach(webView: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onNeedMore = onNeedMore
        context.coordinator.onCrosshair = onCrosshair
        context.coordinator.apply(compact: compact,
                                  symbol: symbol, interval: interval, candles: candles,
                                  redUp: redUp, dark: dark,
                                  mainIndicator: mainIndicator,
                                  subIndicators: subIndicators,
                                  positionLines: positionLines,
                                  tradeMarkers: tradeMarkers)
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var onNeedMore: (() async -> ([Candle], Bool))? = nil
        var onCrosshair: ((String) -> Void)? = nil
        var poolID = ""
        private weak var webView: WKWebView? = nil
        private var drawObserver: NSObjectProtocol? = nil
        private var pageReady = false
        private var loadingMore = false
        private var lastKey = ""
        private var lastCandleCount = 0
        private var lastCandleTime: Date? = nil
        private var lastFirstTime: Date? = nil
        private var lastClose: Double = 0
        private var lastMain = "\u{1}"
        private var lastSubs: [String] = ["\u{1}"]
        private var lastLinesKey = "\u{1}"
        private var lastMarkersKey = "\u{1}"
        private var lastStyleKey = ""
        private var lastCrosshairText: String? = nil
        private var pending: (() -> Void)? = nil
        private var currentSymbol = ""
        private var restoredKey = ""

        func attach(webView: WKWebView) {
            guard self.webView !== webView else { return }
            self.webView = webView
            webView.navigationDelegate = self
            let controller = webView.configuration.userContentController
            controller.removeScriptMessageHandler(forName: "tidex")
            controller.add(self, name: "tidex")
            if drawObserver == nil {
                drawObserver = NotificationCenter.default.addObserver(
                    forName: KlineDrawCommand.notification, object: nil, queue: .main
                ) { [weak self] note in
                    guard let name = note.userInfo?["name"] as? String else { return }
                    Task { @MainActor in
                        guard let self, self.poolID == "full" else { return }
                        if name == "clear" { self.clearDrawings() }
                        else { self.draw(name) }
                    }
                }
            }
            // 页面可能已预热加载完，探一下桥在不在
            webView.evaluateJavaScript("typeof window.tidex !== 'undefined'") { [weak self] result, _ in
                Task { @MainActor in
                    guard let self else { return }
                    if (result as? Bool) == true {
                        self.pageReady = true
                        self.pending?()
                        self.pending = nil
                    }
                }
            }
        }

        nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                self.pageReady = true
                self.pending?()
                self.pending = nil
            }
        }

        nonisolated func userContentController(_ userContentController: WKUserContentController,
                                               didReceive message: WKScriptMessage) {
            let body = message.body as? [String: Any]
            let type = body?["type"] as? String
            let crosshairText = body?["text"] as? String
            let drawingName = body?["name"] as? String
            // 先转成 Sendable 的 [[String: Double]] 再进 MainActor 任务
            let drawingPoints: [[String: Double]]? =
                (body?["points"] as? [[String: Any]])?.map {
                    ["timestamp": ($0["timestamp"] as? NSNumber)?.doubleValue ?? 0,
                     "value": ($0["value"] as? NSNumber)?.doubleValue ?? 0]
                }
            Task { @MainActor in
                if type == "crosshair" {
                    // 同一根K线内滑动文字不变就不回调，避免整页重绘卡顿
                    let text = crosshairText ?? ""
                    if text != self.lastCrosshairText {
                        self.lastCrosshairText = text
                        self.onCrosshair?(text)
                    }
                } else if type == "ready" {
                    self.pageReady = true
                    self.pending?()
                    self.pending = nil
                } else if type == "needMore" {
                    self.loadMore()
                } else if type == "drawing", let drawingName, let drawingPoints {
                    self.saveDrawing(name: drawingName, points: drawingPoints)
                } else if type == "drawingsCleared" {
                    self.clearSavedDrawings()
                }
            }
        }

        private func loadMore() {
            guard !loadingMore, let onNeedMore else { return }
            loadingMore = true
            let countBefore = lastCandleCount
            Task { @MainActor in
                let (older, more) = await onNeedMore()
                loadingMore = false
                let json = Self.candlesJSON(older)
                run("window.tidex.moreData(\(json), \(more ? "true" : "false"))")
                lastCandleCount = max(lastCandleCount, countBefore + older.count)
            }
        }

        func apply(compact: Bool, symbol: String, interval: String, candles: [Candle],
                   redUp: Bool, dark: Bool, mainIndicator: String,
                   subIndicators: [String],
                   positionLines: [(price: Double, label: String, color: String)],
                   tradeMarkers: [(time: Date, price: Double, label: String, color: String)] = []) {
            let work = { [weak self] in
                guard let self else { return }
                let styleKey = "\(redUp)-\(dark)-\(compact)"
                if styleKey != self.lastStyleKey {
                    self.lastStyleKey = styleKey
                    self.run("window.tidex.init(\(redUp), \(dark), \(compact))")
                }
                let key = "\(symbol)|\(interval)"
                if symbol != self.currentSymbol {
                    self.currentSymbol = symbol
                    self.restoredKey = ""
                }
                if self.poolID == "full", self.restoredKey != key {
                    self.restoredKey = key
                    self.restoreDrawings(symbol: symbol)
                }
                let last = candles.last
                let intervalSeconds: Double = [
                    "1m": 60, "5m": 300, "15m": 900, "30m": 1800,
                    "1h": 3600, "4h": 14400, "1d": 86400, "1w": 604800
                ][interval] ?? 900
                let firstJumped = candles.first?.time != self.lastFirstTime
                    && self.lastFirstTime != nil && !self.loadingMore
                let lastJumped: Bool = {
                    guard let last, let prev = self.lastCandleTime else { return false }
                    return last.time.timeIntervalSince(prev) > intervalSeconds * 1.5
                        && candles.count == self.lastCandleCount
                }()
                if self.loadingMore, key == self.lastKey,
                   candles.count > self.lastCandleCount {
                    // 更早数据刚合并进来，JS 侧随后 applyMoreData，
                    // 这里只同步计数，别整表重设丢掉滚动位置
                    self.lastCandleCount = candles.count
                } else if key != self.lastKey || candles.count < self.lastCandleCount
                    || (candles.count > self.lastCandleCount + 1)
                    || firstJumped || lastJumped {
                    // 缓存旧序列被最新数据整组替换时也走这里整表重设
                    self.lastKey = key
                    self.lastCandleCount = candles.count
                    self.lastCandleTime = last?.time
                    self.lastFirstTime = candles.first?.time
                    self.lastClose = last?.close ?? 0
                    self.run("window.tidex.setPrecision(\(Self.precision(for: last?.close ?? 0)))")
                    self.run("window.tidex.setData(\(Self.candlesJSON(candles)))")
                } else if let last,
                          last.time != self.lastCandleTime || last.close != self.lastClose
                            || candles.count != self.lastCandleCount {
                    // 实时只更新最后一根（新一根也走 updateData 追加）
                    self.lastCandleCount = candles.count
                    self.lastCandleTime = last.time
                    self.lastFirstTime = candles.first?.time
                    self.lastClose = last.close
                    self.run("window.tidex.update(\(Self.candleJSON(last)))")
                }
                if mainIndicator != self.lastMain {
                    self.lastMain = mainIndicator
                    self.run("window.tidex.setMainIndicator('\(mainIndicator)')")
                }
                if subIndicators != self.lastSubs {
                    self.lastSubs = subIndicators
                    let list = subIndicators.map { "'\($0)'" }.joined(separator: ",")
                    self.run("window.tidex.setSubIndicators([\(list)])")
                }
                let linesKey = positionLines
                    .map { "\($0.label):\($0.price):\($0.color)" }
                    .joined(separator: "|")
                if linesKey != self.lastLinesKey {
                    self.lastLinesKey = linesKey
                    let items = positionLines.map {
                        "{\"price\":\($0.price),\"label\":\"\($0.label)\",\"color\":\"\($0.color)\"}"
                    }.joined(separator: ",")
                    self.run("window.tidex.setPositionLines([\(items)])")
                }
                let aggregatedMarkers = KlineOverlays.aggregatedMarkers(
                    tradeMarkers, intervalSeconds: intervalSeconds)
                let markersKey = aggregatedMarkers
                    .map { "\($0.label):\(Int($0.time.timeIntervalSince1970)):\($0.price)" }
                    .joined(separator: "|")
                if markersKey != self.lastMarkersKey {
                    self.lastMarkersKey = markersKey
                    let items = aggregatedMarkers.map {
                        "{\"timestamp\":\(Int($0.time.timeIntervalSince1970 * 1000)),\"price\":\($0.price),\"label\":\"\($0.label)\",\"color\":\"\($0.color)\"}"
                    }.joined(separator: ",")
                    self.run("window.tidex.setTradeMarkers([\(items)])")
                }
            }
            if pageReady {
                work()
            } else {
                pending = work
            }
        }

        // MARK: v2.0 画线保存（按币种存 UserDefaults，换周期还在）
        private func drawingsKey(_ symbol: String) -> String {
            "tidex.kline.drawings.\(symbol)"
        }
        private func saveDrawing(name: String, points: [[String: Double]]) {
            guard !currentSymbol.isEmpty, !points.isEmpty else { return }
            let key = drawingsKey(currentSymbol)
            var items = UserDefaults.standard.array(forKey: key)
                as? [[String: Any]] ?? []
            items.append(["name": name, "points": points])
            UserDefaults.standard.set(Array(items.suffix(30)), forKey: key)
        }
        private func clearSavedDrawings() {
            guard !currentSymbol.isEmpty else { return }
            UserDefaults.standard.removeObject(forKey: drawingsKey(currentSymbol))
        }
        private func restoreDrawings(symbol: String) {
            let items = UserDefaults.standard.array(forKey: drawingsKey(symbol))
                as? [[String: Any]] ?? []
            guard let data = try? JSONSerialization.data(withJSONObject: items),
                  let json = String(data: data, encoding: .utf8) else { return }
            // 延迟一帧等 setData 生效，坐标按时间戳对齐与周期无关
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                self?.run("window.tidex.restoreDrawings(\(json))")
            }
        }

        func draw(_ name: String) {
            run("window.tidex.draw('\(name)')")
        }

        func clearDrawings() {
            run("window.tidex.clearDrawings()")
        }

        private func run(_ script: String) {
            webView?.evaluateJavaScript(script, completionHandler: nil)
        }

        private static func precision(for price: Double) -> Int {
            if price >= 1000 { return 2 }
            if price >= 10 { return 3 }
            if price >= 1 { return 4 }
            if price >= 0.01 { return 5 }
            return 8
        }

        private static func candleJSON(_ candle: Candle) -> String {
            let ts = Int(candle.time.timeIntervalSince1970 * 1000)
            return "{\"timestamp\":\(ts),\"open\":\(candle.open),\"high\":\(candle.high),\"low\":\(candle.low),\"close\":\(candle.close),\"volume\":\(candle.volume)}"
        }

        private static func candlesJSON(_ candles: [Candle]) -> String {
            "[" + candles.map { candleJSON($0) }.joined(separator: ",") + "]"
        }
    }
}

// MARK: - 画线指令（工具栏按钮经通知发给当前全屏 K 线）

enum KlineDrawCommand {
    static let notification = Notification.Name("tidex.klineDraw")
}


/// K 线叠加层数据：持仓线（开仓/强平/止盈止损带盈亏U）+ 买卖点标记
/// （历史成交 + 当前持仓）。没设止盈止损就不画那两条，只显示买卖点。
enum KlineOverlays {
    static func positionLines(
        account: UserAccount?, symbol: String,
        liquidationPrice: (ContractPosition) -> Double
    ) -> [(price: Double, label: String, color: String)] {
        guard let account else { return [] }
        var lines: [(Double, String, String)] = []
        for position in account.contractPositions where position.symbol == symbol {
            lines.append((position.entryPrice, "开仓", "#22d3ee"))
            let liq = liquidationPrice(position)
            if liq > 0 { lines.append((liq, "强平", "#f59e0b")) }
            // 止盈/止损按价格/金额/收益率任一设置都换算成触发价画线，
            // 标签带触发时预计净盈亏（按平仓比例、扣平仓手续费）。
            // 分批止盈多线：每档一条，标签带档位、比例和预计净盈亏U。
            let tranches = (position.takeProfitTranches ?? [])
                .sorted { position.isLong ? $0.price < $1.price
                                          : $0.price > $1.price }
            for (index, tranche) in tranches.enumerated() {
                let gross = TradingEngine.contractPnL(
                    isLong: position.isLong, entryPrice: position.entryPrice,
                    markPrice: tranche.price,
                    quantity: min(tranche.closeQuantity, position.quantity))
                let fee = tranche.price
                    * min(tranche.closeQuantity, position.quantity)
                    * account.contractTakerRate
                let net = gross - fee
                lines.append((tranche.price,
                              "止盈\(index + 1) \(net >= 0 ? "+" : "-")\(Fmt.money(abs(net)))U \(Int(tranche.closePercent.rounded()))%",
                              "#2ebd85"))
            }
            var seenTP: Set<Int> = []
            for price in triggerPrices(position, takeProfit: true)
            where seenTP.insert(Int((price * 1e8).rounded())).inserted {
                lines.append((price,
                              "止盈 \(pnlText(position, at: price, account: account, takeProfit: true))",
                              "#2ebd85"))
            }
            var seenSL: Set<Int> = []
            for price in triggerPrices(position, takeProfit: false)
            where seenSL.insert(Int((price * 1e8).rounded())).inserted {
                lines.append((price,
                              "止损 \(pnlText(position, at: price, account: account, takeProfit: false))",
                              "#f6465d"))
            }
        }
        return lines
    }

    private static func triggerPrices(_ position: ContractPosition,
                                      takeProfit: Bool) -> [Double] {
        var result: [Double] = []
        let direct = takeProfit ? position.takeProfit : position.stopLoss
        if let direct, direct > 0 { result.append(direct) }
        let amount = takeProfit ? position.takeProfitAmount
            : position.stopLossAmount
        if let amount, amount > 0 {
            result.append(TradingEngine.pnlTriggerPrice(
                isLong: position.isLong, isTakeProfit: takeProfit,
                entryPrice: position.entryPrice, quantity: position.quantity,
                amount: amount))
        }
        let percent = takeProfit ? position.takeProfitPercent
            : position.stopLossPercent
        if let percent, percent > 0 {
            result.append(TradingEngine.roeTriggerPrice(
                isLong: position.isLong, isTakeProfit: takeProfit,
                entryPrice: position.entryPrice, quantity: position.quantity,
                margin: position.margin, percent: percent))
        }
        return result.filter { $0 > 0 }
    }

    private static func pnlText(_ position: ContractPosition, at price: Double,
                                account: UserAccount,
                                takeProfit: Bool) -> String {
        let fraction = TradingEngine.normalizedCloseFraction(
            takeProfit ? position.takeProfitCloseFraction
                : position.stopLossCloseFraction)
        let gross = TradingEngine.contractPnL(
            isLong: position.isLong, entryPrice: position.entryPrice,
            markPrice: price, quantity: position.quantity * fraction)
        let fee = price * position.quantity * fraction
            * account.contractTakerRate
        let net = gross - fee
        return "\(net >= 0 ? "+" : "-")\(Fmt.money(abs(net)))U"
    }

    /// 买卖点：现货成交（买/卖）+ 合约成交（买开/卖开/加仓/平仓），
    /// 历史和当前都在；老数据没有成交记录时用持仓/历史仓位补点。
    /// 最多最近 60 个，避免标记挤满图。
    static func tradeMarkers(
        account: UserAccount?, symbol: String
    ) -> [(time: Date, price: Double, label: String, color: String)] {
        guard let account else { return [] }
        var markers: [(Date, Double, String, String)] = []
        for trade in account.trades where trade.symbol == symbol && trade.price > 0 {
            markers.append((trade.time, trade.price,
                            trade.side == .buy ? "买" : "卖",
                            trade.side == .buy ? "#2ebd85" : "#f6465d"))
        }
        var hasContractTrade = false
        for trade in account.contractTrades
        where trade.symbol == symbol && trade.price > 0 {
            hasContractTrade = true
            let label: String
            let color: String
            if trade.kind.contains("平仓") {
                label = trade.side == .buy ? "买平" : "卖平"
                color = "#f59e0b"
            } else if trade.kind.contains("加仓") {
                label = trade.side == .buy ? "买加" : "卖加"
                color = "#22d3ee"
            } else if trade.kind.contains("开空") {
                label = "卖开"; color = "#f6465d"
            } else {
                label = "买开"; color = "#2ebd85"
            }
            markers.append((trade.time, trade.price, label, color))
        }
        if !hasContractTrade {
            for position in account.contractPositions
            where position.symbol == symbol {
                markers.append((position.createdAt, position.entryPrice,
                                position.isLong ? "买开" : "卖开",
                                position.isLong ? "#2ebd85" : "#f6465d"))
            }
            for closed in account.closedPositions where closed.symbol == symbol {
                if let openedAt = closed.openedAt {
                    markers.append((openedAt, closed.entryPrice,
                                    closed.isLong ? "买开" : "卖开",
                                    closed.isLong ? "#2ebd85" : "#f6465d"))
                }
                markers.append((closed.closedAt, closed.closePrice,
                                closed.isLong ? "卖平" : "买平", "#f59e0b"))
            }
        }
        return Array(markers.sorted { $0.0 < $1.0 }.suffix(60))
    }

    /// 同一根K线内同类买卖点合并成一个标记并带次数（如卖平×3），
    /// 时间对齐到该根K线起点。旧版三笔同一分钟卖平标记完全重叠，
    /// 图上只看得到一个，像是只卖了一次；不对齐时间戳时
    /// klinecharts 还可能把标记画到不存在的数据点上直接消失。
    static func aggregatedMarkers(
        _ markers: [(time: Date, price: Double, label: String, color: String)],
        intervalSeconds: Double
    ) -> [(time: Date, price: Double, label: String, color: String)] {
        guard intervalSeconds > 0 else { return markers }
        var order: [String] = []
        var groups: [String: (time: Date, priceSum: Double, count: Int,
                              label: String, color: String)] = [:]
        for marker in markers.sorted(by: { $0.time < $1.time }) {
            let bucket = floor(marker.time.timeIntervalSince1970
                               / intervalSeconds) * intervalSeconds
            let key = "\(Int(bucket))|\(marker.label)|\(marker.color)"
            if var group = groups[key] {
                group.priceSum += marker.price
                group.count += 1
                groups[key] = group
            } else {
                order.append(key)
                groups[key] = (Date(timeIntervalSince1970: bucket),
                               marker.price, 1, marker.label, marker.color)
            }
        }
        return order.compactMap { key in
            guard let group = groups[key] else { return nil }
            return (group.time, group.priceSum / Double(group.count),
                    group.count > 1 ? "\(group.label)×\(group.count)"
                                    : group.label,
                    group.color)
        }
    }
}

// MARK: - 独立行情页（v1.8.0：交易页点 K线 图标进入）
// K线高度至少占屏幕 60%，底部固定买入/卖出（现货）或开多/开空（合约），
// 点了回交易页对应方向；双指缩放、左右拖动、左滑加载历史、横屏全屏保留。

struct KlineFullView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("tidex.kline.mainIndicator") private var mainIndicator = "MA"
    @AppStorage("tidex.kline.subIndicators") private var subIndicatorsRaw = "VOL"
    @AppStorage("tidexTradeContract") private var tradeContract = false
    @AppStorage("tidexSpotBuy") private var spotBuy = true
    @AppStorage("tidexContractLong") private var contractLong = true
    @State private var crosshairText = ""
    @State private var isFullscreen = false
    // v1.9.1 旋转过渡遮罩：进/出全屏和横屏关闭时先盖不透明背景，
    // 等旋转完成再揭开/dismiss，避免旧横屏页面残影圆角框闪现。
    @State private var transitionCover = false
    @State private var closing = false

    private var ticker: Ticker? { market.tickers[market.detailSymbol] }
    private var redUp: Bool { appStore.current?.redUp ?? true }
    private var dark: Bool { (appStore.current?.appearance ?? "dark") != "light" }
    /// 副图只允许 VOL/MACD/KDJ/RSI，最多两个；旧选择含 WR/OBV 自动过滤迁移。
    private var subIndicators: [String] {
        let allowed = ["VOL", "MACD", "KDJ", "RSI"]
        let list = subIndicatorsRaw.split(separator: ",").map(String.init)
            .filter { allowed.contains($0) }
        return Array(list.prefix(2))
    }
    private var positionLines: [(price: Double, label: String, color: String)] {
        KlineOverlays.positionLines(
            account: appStore.current, symbol: market.detailSymbol
        ) { position in
            appStore.estimatedLiquidationPrice(
                position: position,
                prices: FuturesStore.shared.mergedPrices(spot: market.prices))
        }
    }
    private var tradeMarkers: [(time: Date, price: Double, label: String, color: String)] {
        KlineOverlays.tradeMarkers(account: appStore.current,
                                   symbol: market.detailSymbol)
    }

    var body: some View {
        ZStack {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            VStack(spacing: landscape ? 4 : 8) {
                header(compact: landscape)
                periodRow
                crosshairLine
                KlineWebView(poolID: "full",
                             symbol: market.detailSymbol,
                             interval: market.candleInterval,
                             candles: market.candles,
                             redUp: redUp,
                             dark: dark,
                             mainIndicator: mainIndicator,
                             subIndicators: subIndicators,
                             positionLines: positionLines,
                             tradeMarkers: tradeMarkers,
                             onNeedMore: { await market.loadMoreCandlesForChart() },
                             onCrosshair: { crosshairText = $0 })
                    .frame(height: max(geo.size.height * 0.60,
                                       geo.size.height - (landscape ? 150 : 300)))
                    .frame(maxWidth: .infinity)
                indicatorRows
                if !landscape { drawRow }
                tradeButtons
            }
            .padding(.horizontal, 12)
            .padding(.top, landscape ? 6 : 10)
            .padding(.bottom, landscape ? 6 : 12)
        }
        .appBackground()
        if transitionCover {
            // 与页面背景同色不透明遮罩，盖住整个旋转过渡
            LinearGradient(
                colors: dark
                    ? [Color(red: 0.01, green: 0.03, blue: 0.08),
                       Color(red: 0.01, green: 0.02, blue: 0.05)]
                    : [Color(red: 0.93, green: 0.96, blue: 1.0),
                       Color(red: 0.98, green: 0.99, blue: 1.0)],
                startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .transition(.opacity)
                .zIndex(10)
        }
        }
        .onAppear {
            // 默认竖屏，不随转动自动横屏；点「全屏」才横屏
            OrientationLock.requestPortrait()
            migrateSubIndicators()
        }
        .onDisappear { OrientationLock.requestPortrait() }
    }

    /// 进/出全屏：先盖遮罩再请求旋转，旋转动画结束才揭开，不闪残影框。
    private func toggleFullscreen() {
        guard !closing, !transitionCover else { return }
        transitionCover = true
        isFullscreen.toggle()
        if isFullscreen { OrientationLock.requestLandscape() }
        else { OrientationLock.requestPortrait() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            withAnimation(.easeOut(duration: 0.15)) { transitionCover = false }
        }
    }

    /// 关闭大图：横屏时先盖遮罩强制竖屏，等旋转完成再无动画 dismiss，
    /// 避免 dismiss 动画与旋转同时进行闪出旧页面圆角框。
    private func close() {
        guard !closing else { return }
        closing = true
        if isFullscreen {
            transitionCover = true
            isFullscreen = false
            OrientationLock.requestPortrait()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { dismiss() }
            }
        } else {
            OrientationLock.requestPortrait()
            dismiss()
        }
    }

    /// 旧版副图选择（含 WR/OBV 或超过两个）迁移过滤，只留合法前两个；
    /// 全被过滤掉时回到默认 VOL。默认只开 MA + VOL。
    private func migrateSubIndicators() {
        let migrated = subIndicators
        if migrated.isEmpty {
            if !subIndicatorsRaw.isEmpty { subIndicatorsRaw = "VOL" }
        } else if migrated.joined(separator: ",") != subIndicatorsRaw {
            subIndicatorsRaw = migrated.joined(separator: ",")
        }
        if !["", "MA", "EMA", "BOLL", "SAR"].contains(mainIndicator) {
            mainIndicator = "MA"
        }
    }

    private func header(compact: Bool) -> some View {
        HStack(spacing: 10) {
            CoinIconView(symbol: market.detailSymbol, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(ticker?.base ?? "")/USDT")
                    .font(.system(size: 14.0, weight: .bold)).noWrap()
                let name = CoinAlias.displayName(
                    market.detailSymbol,
                    custom: appStore.current?.customNames ?? [:])
                if name != (ticker?.base ?? "") {
                    Text(name).font(.caption2).foregroundStyle(.secondary).noWrap()
                }
            }
            PriceText(value: ticker?.price ?? 0,
                      flashDirection: market.flash[market.detailSymbol] ?? 0,
                      redUp: redUp,
                      font: .system(size: 17.0, weight: .bold).monospacedDigit())
            Text(Fmt.pct(ticker?.changePercent ?? 0))
                .font(UI.num)
                .foregroundStyle(Theme.changeColor(ticker?.changePercent ?? 0, redUp: redUp))
                .noWrap()
            Spacer()
            if !compact, let ticker {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("24h高 \(Fmt.price(ticker.high))  低 \(Fmt.price(ticker.low))")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary).noWrap()
                    Text("24h量 \(Fmt.compact(ticker.quoteVolume))")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary).noWrap()
                }
            }
            if !market.isConnected {
                Text("行情未连接").font(.caption.bold()).foregroundStyle(.orange).noWrap()
            }
            Button {
                toggleFullscreen()
                Haptics.tap()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: isFullscreen
                          ? "arrow.down.right.and.arrow.up.left"
                          : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11.0, weight: .bold))
                    Text(isFullscreen ? "退出全屏" : "全屏")
                        .font(.system(size: 11.0, weight: .bold)).noWrap()
                }
                .foregroundStyle(.cyan)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Theme.cyan.opacity(0.16), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(PressableButtonStyle())
            Button {
                close()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12.0, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .background(Color.primary.opacity(0.07), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(PressableButtonStyle())
        }
    }

    private var periodRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach([("1m", "1分"), ("5m", "5分"), ("15m", "15分"),
                         ("30m", "30分"), ("1h", "1时"), ("4h", "4时"),
                         ("1d", "1日"), ("1w", "1周")], id: \.0) { pair in
                    chip(pair.1, selected: market.candleInterval == pair.0) {
                        market.setInterval(pair.0)
                    }
                }
            }
        }
    }

    /// 开高低收/时间：平时隐藏（只占一行高度），长按十字时显示，不盖蜡烛。
    private var crosshairLine: some View {
        HStack {
            Text(crosshairText.isEmpty ? "手指按住拖动看点位和时间" : crosshairText)
                .font(.system(size: 11.0).monospacedDigit())
                .foregroundStyle(crosshairText.isEmpty
                                 ? Color.secondary.opacity(0.55) : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer()
        }
        .frame(height: 16)
    }

    private var indicatorRows: some View {
        VStack(spacing: 5) {
            HStack(spacing: 6) {
                Text("主图").font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(["", "MA", "EMA", "BOLL", "SAR"], id: \.self) { name in
                    chip(name.isEmpty ? "无" : name, selected: mainIndicator == name) {
                        mainIndicator = name
                    }
                }
                Spacer()
            }
            HStack(spacing: 6) {
                Text("副图").font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(["VOL", "MACD", "KDJ", "RSI"], id: \.self) { name in
                    chip(name, selected: subIndicators.contains(name)) {
                        toggleSub(name)
                    }
                }
                Text("最多两个").font(.caption2).foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    private var drawRow: some View {
        HStack(spacing: 6) {
            Text("画线").font(.caption.bold()).foregroundStyle(.secondary)
            chip("趋势线", selected: false) { sendDraw("segment") }
            chip("水平线", selected: false) { sendDraw("horizontalStraightLine") }
            chip("斐波那契", selected: false) { sendDraw("fibonacciLine") }
            chip("清除画线", selected: false) { sendDraw("clear") }
            Spacer()
            Text("画线自动保存，换周期还在")
                .font(.caption2).foregroundStyle(.secondary).noWrap()
        }
    }

    /// 底部固定按钮：现货买入/卖出，合约开多/开空；点后回交易页对应方向。
    private var tradeButtons: some View {
        HStack(spacing: 10) {
            tradeButton(title: tradeContract ? "开多" : "买入",
                        color: Theme.cyan) {
                if tradeContract { contractLong = true } else { spotBuy = true }
                close()
            }
            tradeButton(title: tradeContract ? "开空" : "卖出",
                        color: Color(red: 0.45, green: 0.08, blue: 0.10)) {
                if tradeContract { contractLong = false } else { spotBuy = false }
                close()
            }
        }
    }

    private func tradeButton(title: String, color: Color,
                             action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.tap()
        } label: {
            Text(L10n.t(title))
                .font(.system(size: 14.0, weight: .bold))
                .foregroundStyle(color == Theme.cyan ? Color.black : Color.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(color, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func chip(_ title: String, selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.tap()
        } label: {
            Text(L10n.t(title))
                .font(.system(size: 11.0, weight: .semibold))
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(selected ? Color.cyan.opacity(0.22)
                                     : Color.primary.opacity(0.06),
                            in: Capsule())
                .foregroundStyle(selected ? Color.cyan : Color.primary)
                .contentShape(Capsule())
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func toggleSub(_ name: String) {
        var list = subIndicators
        if let index = list.firstIndex(of: name) {
            list.remove(at: index)
        } else {
            list.append(name)
            if list.count > 2 { list.removeFirst() } // 最多两个，顶掉最早的
        }
        subIndicatorsRaw = list.joined(separator: ",")
    }

    private func sendDraw(_ name: String) {
        NotificationCenter.default.post(name: KlineDrawCommand.notification,
                                        object: nil, userInfo: ["name": name])
    }
}

// MARK: - 横屏控制（只全屏 K 线页横屏，其他页面竖屏）

@MainActor
enum OrientationLock {
    static var allowed: UIInterfaceOrientationMask = .portrait

    static func requestLandscape() {
        allowed = .landscape
        request(.landscape)
    }

    static func requestPortrait() {
        allowed = .portrait
        request(.portrait)
    }

    private static func request(_ orientations: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0 is UIWindowScene }) as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientations))
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?)
        -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { OrientationLock.allowed }
    }
}
