import SwiftUI
import WebKit

// MARK: - KLineChart（开源 klinecharts v9.8.12，Apache-2.0）
// JS 与 HTML 模板打包进 App 本地加载，运行时不走 CDN；其他页面保持原生。

/// WebView 提前初始化并复用，避免每次打开 K 线白屏等待。
@MainActor
enum KlineWebViewPool {
    private static var pool: [String: WKWebView] = [:]

    static func prewarm() {
        _ = webView(id: "detail")
        _ = webView(id: "full")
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
    var symbol: String
    var interval: String
    var candles: [Candle]
    var redUp: Bool
    var dark: Bool
    var mainIndicator: String
    var subIndicators: [String]
    var positionLines: [(price: Double, label: String, color: String)]
    var onNeedMore: () async -> ([Candle], Bool)

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let webView = KlineWebViewPool.webView(id: poolID)
        context.coordinator.poolID = poolID
        context.coordinator.attach(webView: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onNeedMore = onNeedMore
        context.coordinator.apply(symbol: symbol, interval: interval, candles: candles,
                                  redUp: redUp, dark: dark,
                                  mainIndicator: mainIndicator,
                                  subIndicators: subIndicators,
                                  positionLines: positionLines)
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var onNeedMore: (() async -> ([Candle], Bool))? = nil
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
        private var lastStyleKey = ""
        private var pending: (() -> Void)? = nil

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
            let type = (message.body as? [String: Any])?["type"] as? String
            Task { @MainActor in
                if type == "ready" {
                    self.pageReady = true
                    self.pending?()
                    self.pending = nil
                } else if type == "needMore" {
                    self.loadMore()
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

        func apply(symbol: String, interval: String, candles: [Candle],
                   redUp: Bool, dark: Bool, mainIndicator: String,
                   subIndicators: [String],
                   positionLines: [(price: Double, label: String, color: String)]) {
            let work = { [weak self] in
                guard let self else { return }
                let styleKey = "\(redUp)-\(dark)"
                if styleKey != self.lastStyleKey {
                    self.lastStyleKey = styleKey
                    self.run("window.tidex.init(\(redUp), \(dark))")
                }
                let key = "\(symbol)|\(interval)"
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
            }
            if pageReady {
                work()
            } else {
                pending = work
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

// MARK: - 全屏 K 线页

struct KlineFullView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("tidex.kline.mainIndicator") private var mainIndicator = "MA"
    @AppStorage("tidex.kline.subIndicators") private var subIndicatorsRaw = "VOL"
    @State private var drawCommand = ""

    private var ticker: Ticker? { market.tickers[market.detailSymbol] }
    private var redUp: Bool { appStore.current?.redUp ?? true }
    private var dark: Bool { (appStore.current?.appearance ?? "dark") != "light" }
    private var subIndicators: [String] {
        subIndicatorsRaw.isEmpty ? [] : subIndicatorsRaw.split(separator: ",").map(String.init)
    }
    private var positionLines: [(price: Double, label: String, color: String)] {
        guard let account = appStore.current else { return [] }
        var lines: [(Double, String, String)] = []
        for position in account.contractPositions where position.symbol == market.detailSymbol {
            lines.append((position.entryPrice, "开仓", "#22d3ee"))
            let liq = appStore.estimatedLiquidationPrice(position: position,
                                                         prices: market.prices)
            if liq > 0 { lines.append((liq, "强平", "#f59e0b")) }
            if let tp = position.takeProfit { lines.append((tp, "止盈", "#2ebd85")) }
            if let sl = position.stopLoss { lines.append((sl, "止损", "#f6465d")) }
        }
        return lines
    }

    var body: some View {
        VStack(spacing: 8) {
            header
            periodRow
            KlineWebView(poolID: "full",
                         symbol: market.detailSymbol,
                         interval: market.candleInterval,
                         candles: market.candles,
                         redUp: redUp,
                         dark: dark,
                         mainIndicator: mainIndicator,
                         subIndicators: subIndicators,
                         positionLines: positionLines,
                         onNeedMore: { await market.loadMoreCandlesForChart() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            indicatorRows
            drawRow
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .appBackground()
        .onAppear { OrientationLock.requestLandscape() }
        .onDisappear { OrientationLock.requestPortrait() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            CoinIconView(symbol: market.detailSymbol, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(ticker?.base ?? "")/USDT")
                    .font(.system(size: 16, weight: .bold))
                Text(CoinAlias.displayName(market.detailSymbol,
                                           custom: appStore.current?.customNames ?? [:]))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            PriceText(value: ticker?.price ?? 0,
                      flashDirection: market.flash[market.detailSymbol] ?? 0,
                      redUp: redUp,
                      font: .system(size: 20, weight: .bold).monospacedDigit())
            Text(Fmt.pct(ticker?.changePercent ?? 0))
                .font(UI.num)
                .foregroundStyle(Theme.changeColor(ticker?.changePercent ?? 0, redUp: redUp))
            Spacer()
            if !market.isConnected {
                Text("行情未连接").font(.caption.bold()).foregroundStyle(.orange)
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .padding(8)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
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
                if let ticker {
                    Text("24h高 \(Fmt.price(ticker.high))  低 \(Fmt.price(ticker.low))  量 \(Fmt.compact(ticker.quoteVolume))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.leading, 8)
                }
            }
        }
    }

    private var indicatorRows: some View {
        VStack(spacing: 6) {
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
                ForEach(["VOL", "MACD", "KDJ", "RSI", "WR", "OBV"], id: \.self) { name in
                    chip(name, selected: subIndicators.contains(name)) {
                        toggleSub(name)
                    }
                }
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
            Text("左滑到头加载更早数据")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func chip(_ title: String, selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.tap()
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(selected ? Color.cyan.opacity(0.22)
                                     : Color.primary.opacity(0.06),
                            in: Capsule())
                .foregroundStyle(selected ? Color.cyan : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func toggleSub(_ name: String) {
        var list = subIndicators
        if let index = list.firstIndex(of: name) {
            list.remove(at: index)
        } else {
            list.append(name)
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
