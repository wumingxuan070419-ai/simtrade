import SwiftUI

struct DetailView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @State private var showSymbolPicker = false
    @State private var detailTab = 0 // 0 行情 1 简介
    @State private var isContract = false

    private var ticker: Ticker? { market.tickers[market.detailSymbol] }
    private var redUp: Bool { appStore.current?.redUp ?? true }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    priceHeader
                    Picker("", selection: $isContract) {
                        Text("现货").tag(false)
                        Text("合约").tag(true)
                    }
                    .pickerStyle(.segmented)
                    HStack(spacing: 10) {
                        Button {
                            detailTab = 1
                            Haptics.tap()
                        } label: {
                            Label("简介", systemImage: "info.circle.fill")
                                .font(.subheadline.bold())
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.plain)
                        .background(Color.cyan.opacity(detailTab == 1 ? 0.35 : 0.18),
                                    in: Capsule())
                        .foregroundStyle(.cyan)
                        Picker("", selection: $detailTab) {
                            Text("行情").tag(0)
                            Text("简介").tag(1)
                        }
                        .pickerStyle(.segmented)
                    }
                    if detailTab == 1 {
                        CoinIntroView(symbol: market.detailSymbol)
                    } else {
                        intervalPicker
                        CandleChartView(candles: market.candles, redUp: redUp)
                            .frame(height: 330)
                            .padding(10)
                            .glassCard(cornerRadius: 18)
                        if isContract { ContractPanelView() } else { TradePanelView() }
                        depthAndTrades
                    }
                }
                .padding(16)
            }
            .navigationTitle("\(ticker?.base ?? "")/USDT \(isContract ? "合约" : "现货")")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSymbolPicker = true
                    } label: {
                        Label("换币", systemImage: "chevron.down.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { SimBadge() }
            }
            .sheet(isPresented: $showSymbolPicker) {
                SymbolPickerView { symbol in
                    market.setDetailSymbol(symbol)
                    showSymbolPicker = false
                }
            }
        }
    }

    private var priceHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 12) {
                CoinIconView(symbol: market.detailSymbol, size: 40)
                if let ticker {
                    PriceText(value: ticker.price,
                              flashDirection: market.flash[ticker.symbol] ?? 0,
                              redUp: redUp,
                              font: .system(size: 32, weight: .bold).monospacedDigit())
                    Text(Fmt.pct(ticker.changePercent))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(Theme.changeColor(ticker.changePercent, redUp: redUp))
                } else {
                    Text("--").font(.system(size: 32, weight: .bold))
                    Text("等行情连接").foregroundStyle(.orange)
                }
                Spacer()
                Button {
                    appStore.toggleFavorite(market.detailSymbol)
                } label: {
                    Image(systemName: (appStore.current?.favorites.contains(market.detailSymbol) ?? false)
                          ? "star.fill" : "star")
                        .foregroundStyle(.yellow)
                        .font(.title3)
                }
            }
            if let ticker {
                HStack(spacing: 16) {
                    stat("24h高", Fmt.price(ticker.high))
                    stat("24h低", Fmt.price(ticker.low))
                    stat("24h量", Fmt.compact(ticker.quoteVolume))
                }
            }
            Text(market.status + (market.lastUpdate.map { " · \($0.formatted(date: .omitted, time: .standard))" } ?? ""))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.monospacedDigit())
        }
    }

    private var intervalPicker: some View {
        Picker("周期", selection: Binding(
            get: { market.candleInterval },
            set: { market.setInterval($0) }
        )) {
            ForEach(["1m", "15m", "1h", "4h", "1d"], id: \.self) { interval in
                Text(interval).tag(interval)
            }
        }
        .pickerStyle(.segmented)
    }

    private var depthAndTrades: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("盘口").font(.headline)
                if market.asks.isEmpty && market.bids.isEmpty {
                    Text("等盘口连接…").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(market.asks.prefix(8).reversed())) { level in
                    depthRow(level: level, isAsk: true)
                }
                Divider()
                ForEach(Array(market.bids.prefix(8))) { level in
                    depthRow(level: level, isAsk: false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                Text("最新成交").font(.headline)
                if market.aggTrades.isEmpty {
                    Text("等成交推送…").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(market.aggTrades.prefix(16))) { trade in
                    HStack {
                        Text(Fmt.price(trade.price))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(trade.isBuyerMaker
                                             ? Theme.down(redUp: redUp)
                                             : Theme.up(redUp: redUp))
                        Spacer()
                        Text(Fmt.qty(trade.qty))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(Fmt.time(trade.time))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .glassCard(cornerRadius: 18)
    }

    private func depthRow(level: BookLevel, isAsk: Bool) -> some View {
        let maxQty = max((market.asks + market.bids).map { $0.qty }.max() ?? 1, 0.00000001)
        return ZStack(alignment: .trailing) {
            GeometryReader { geo in
                HStack {
                    Spacer()
                    Rectangle()
                        .fill((isAsk ? Theme.down(redUp: redUp) : Theme.up(redUp: redUp)).opacity(0.15))
                        .frame(width: geo.size.width * CGFloat(min(level.qty / maxQty, 1)))
                }
            }
            HStack {
                Text(Fmt.price(level.price))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isAsk ? Theme.down(redUp: redUp) : Theme.up(redUp: redUp))
                Spacer()
                Text(Fmt.qty(level.qty))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: 18)
    }
}

struct SymbolPickerView: View {
    @EnvironmentObject var market: MarketStore
    @State private var search = ""
    var onPick: (String) -> Void

    private var pickerSymbols: [String] {
        let all = market.tradingSymbols.isEmpty
            ? Array(market.tickers.keys)
            : market.tradingSymbols
        let filtered = search.isEmpty ? all
            : all.filter { $0.localizedCaseInsensitiveContains(search) }
        return filtered.sorted {
            (market.tickers[$0]?.quoteVolume ?? 0) > (market.tickers[$1]?.quoteVolume ?? 0)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(pickerSymbols, id: \.self) { symbol in
                    Button {
                        onPick(symbol)
                    } label: {
                        HStack(spacing: 10) {
                            CoinIconView(symbol: symbol, size: 28)
                            Text(symbol).foregroundStyle(.primary)
                            Spacer()
                            if let ticker = market.tickers[symbol] {
                                Text(Fmt.price(ticker.price))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("选择交易对")
            .searchable(text: $search, prompt: "搜索")
        }
    }
}

// MARK: - K 线图：缩放 + 十字光标 + MA + 成交量

struct CandleChartView: View {
    var candles: [Candle]
    var redUp: Bool
    @State private var visibleCount: Double = 90
    @State private var crosshairIndex: Int? = nil
    @State private var lastScale: Double = 1

    private var visible: [Candle] {
        Array(candles.suffix(max(10, min(Int(visibleCount), candles.count))))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let index = crosshairIndex, visible.indices.contains(index) {
                let c = visible[index]
                Text("\(Fmt.day(c.time))  开 \(Fmt.price(c.open))  高 \(Fmt.price(c.high))  低 \(Fmt.price(c.low))  收 \(Fmt.price(c.close))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                Text("双指缩放 · 长按拖动看十字光标 · 黄线 MA7 紫线 MA25")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                Canvas { context, size in
                    draw(context: context, size: size)
                }
                .gesture(
                    // 长按 0.35 秒才出十字光标；普通上下滑动交给页面滚动
                    LongPressGesture(minimumDuration: 0.35)
                        .sequenced(before: DragGesture(minimumDistance: 0))
                        .onChanged { value in
                            guard case .second(true, let drag?) = value, !visible.isEmpty else { return }
                            let ratio = drag.location.x / max(geo.size.width, 1)
                            let index = Int(ratio * CGFloat(visible.count))
                            crosshairIndex = min(max(index, 0), visible.count - 1)
                        }
                        .onEnded { _ in crosshairIndex = nil }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { scale in
                            let delta = scale / lastScale
                            lastScale = scale
                            visibleCount = min(max(visibleCount / delta, 20), 500)
                        }
                        .onEnded { _ in lastScale = 1 }
                )
            }
        }
    }

    private func movingAverage(_ period: Int) -> [Double?] {
        candles.indices.map { i in
            guard i >= period - 1 else { return nil }
            let slice = candles[(i - period + 1)...i]
            return slice.reduce(0) { $0 + $1.close } / Double(period)
        }
    }

    private func draw(context: GraphicsContext, size: CGSize) {
        let data = visible
        guard data.count > 1 else {
            context.draw(Text("K线加载中…").font(.caption).foregroundColor(.secondary),
                         at: CGPoint(x: size.width / 2, y: size.height / 2))
            return
        }
        let priceHeight = size.height * 0.80
        let volumeTop = size.height * 0.84
        let volumeHeight = size.height * 0.16
        let minPrice = data.map { $0.low }.min() ?? 0
        let maxPrice = data.map { $0.high }.max() ?? 1
        let range = max(maxPrice - minPrice, 0.00000001)
        let maxVolume = max(data.map { $0.volume }.max() ?? 1, 0.00000001)
        let step = size.width / CGFloat(data.count)
        let bodyWidth = max(step * 0.65, 1)

        func y(_ price: Double) -> CGFloat {
            priceHeight - CGFloat((price - minPrice) / range) * priceHeight
        }
        // 网格
        for i in 0...4 {
            let gy = priceHeight * CGFloat(i) / 4
            var line = Path()
            line.move(to: CGPoint(x: 0, y: gy))
            line.addLine(to: CGPoint(x: size.width, y: gy))
            context.stroke(line, with: .color(.primary.opacity(0.08)), lineWidth: 0.5)
            let price = maxPrice - range * Double(i) / 4
            context.draw(Text(Fmt.price(price)).font(.caption2).foregroundColor(.secondary),
                         at: CGPoint(x: size.width - 34, y: gy + 7))
        }
        // 蜡烛 + 成交量
        for (i, candle) in data.enumerated() {
            let x = step * CGFloat(i) + step / 2
            let isUp = candle.close >= candle.open
            let color = isUp ? Theme.up(redUp: redUp) : Theme.down(redUp: redUp)
            var wick = Path()
            wick.move(to: CGPoint(x: x, y: y(candle.high)))
            wick.addLine(to: CGPoint(x: x, y: y(candle.low)))
            context.stroke(wick, with: .color(color), lineWidth: 1)
            let top = y(max(candle.open, candle.close))
            let bottom = y(min(candle.open, candle.close))
            let rect = CGRect(x: x - bodyWidth / 2, y: top,
                              width: bodyWidth, height: max(bottom - top, 1))
            context.fill(Path(rect), with: .color(color))
            let vh = CGFloat(candle.volume / maxVolume) * volumeHeight
            let vRect = CGRect(x: x - bodyWidth / 2, y: volumeTop + volumeHeight - vh,
                               width: bodyWidth, height: vh)
            context.fill(Path(vRect), with: .color(color.opacity(0.45)))
        }
        // MA7 / MA25
        let offset = candles.count - data.count
        for (period, color) in [(7, Color.yellow), (25, Color.purple)] {
            let ma = movingAverage(period)
            var path = Path()
            var started = false
            for i in data.indices {
                guard let value = ma[offset + i] else { continue }
                let point = CGPoint(x: step * CGFloat(i) + step / 2, y: y(value))
                if started { path.addLine(to: point) }
                else { path.move(to: point); started = true }
            }
            context.stroke(path, with: .color(color.opacity(0.9)), lineWidth: 1.2)
        }
        // 十字光标
        if let index = crosshairIndex, data.indices.contains(index) {
            let x = step * CGFloat(index) + step / 2
            var line = Path()
            line.move(to: CGPoint(x: x, y: 0))
            line.addLine(to: CGPoint(x: x, y: size.height))
            context.stroke(line, with: .color(.primary.opacity(0.5)),
                           style: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
        }
    }
}

// MARK: - 现货下单面板

struct TradePanelView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @State private var side: OrderSide = .buy
    @State private var type: OrderType = .market
    @State private var priceText = ""
    @State private var amountText = ""
    @State private var percent: Double = 0
    @State private var message: String? = nil
    @State private var isError = false

    private var symbol: String { market.detailSymbol }
    private var ticker: Ticker? { market.tickers[symbol] }
    private var account: UserAccount? { appStore.current }
    private var availableCash: Double { account?.cash ?? 0 }
    private var availableQty: Double { account?.holdings[symbol]?.available ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                CoinIconView(symbol: symbol, size: 26)
                Text("现货交易").font(.headline)
                SimBadge()
                Spacer()
                Text("手续费 \(String(format: "%.2f", (account?.feeRate ?? 0.001) * 100))%")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker("方向", selection: $side) {
                Text("买入").tag(OrderSide.buy)
                Text("卖出").tag(OrderSide.sell)
            }
            .pickerStyle(.segmented)
            .onChange(of: side) { _, _ in percent = 0; amountText = "" }

            Picker("类型", selection: $type) {
                Text("市价").tag(OrderType.market)
                Text("限价").tag(OrderType.limit)
                Text("止盈").tag(OrderType.takeProfit)
                Text("止损").tag(OrderType.stopLoss)
            }
            .pickerStyle(.segmented)

            if type != .market {
                HStack {
                    Text(type == .limit ? "限价" : "触发价")
                        .foregroundStyle(.secondary)
                    TextField("价格 USDT", text: $priceText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.headline.monospacedDigit())
                    Button("现价") {
                        if let price = ticker?.price { priceText = Fmt.price(price) }
                    }
                    .font(.caption.bold())
                }
                .padding(12)
                .background(Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 12))
            }

            HStack {
                Text(side == .buy ? "金额 USDT" : "数量 \(ticker?.base ?? "")")
                    .foregroundStyle(.secondary)
                TextField("0", text: $amountText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(.headline.monospacedDigit())
                    .onChange(of: amountText) { _, _ in }
            }
            .padding(12)
            .background(Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 12))

            VStack(spacing: 4) {
                Slider(value: $percent, in: 0...100, step: 1) { editing in
                    if !editing { applyPercent() }
                }
                .onChange(of: percent) { _, _ in applyPercent() }
                GlassGroup {
                    HStack {
                        ForEach([25.0, 50.0, 75.0, 100.0], id: \.self) { value in
                            Button("\(Int(value))%") {
                                percent = value
                                applyPercent()
                            }
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .glassCard(cornerRadius: 10)
                        }
                    }
                }
            }

            HStack {
                Text(side == .buy
                     ? "可用 \(Fmt.money(availableCash)) USDT"
                     : "可用 \(Fmt.qty(availableQty)) \(ticker?.base ?? "")")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let holding = account?.holdings[symbol], holding.quantity > 0 {
                    Text("持仓 \(Fmt.qty(holding.quantity)) · 均价 \(Fmt.price(holding.avgCost))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            if let message {
                Text(message)
                    .font(.footnote.bold())
                    .foregroundStyle(isError ? .red : .green)
            }

            Button {
                place()
            } label: {
                Text(buttonTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
            }
            .buttonStyle(.plain)
            .background(side == .buy ? Theme.up(redUp: account?.redUp ?? true)
                                     : Theme.down(redUp: account?.redUp ?? true),
                        in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(.white)
        }
        .padding(16)
        .glassCard(cornerRadius: 20)
        .onAppear { fillPriceIfNeeded() }
        .onChange(of: symbol) { _, _ in
            amountText = ""
            percent = 0
            priceText = ""
            fillPriceIfNeeded()
        }
    }

    private var buttonTitle: String {
        let base = ticker?.base ?? ""
        switch (type, side) {
        case (.market, .buy): return "市价买入 \(base)（模拟）"
        case (.market, .sell): return "市价卖出 \(base)（模拟）"
        case (.limit, .buy): return "挂限价买单（模拟）"
        case (.limit, .sell): return "挂限价卖单（模拟）"
        case (.takeProfit, _): return "挂止盈单（模拟）"
        case (.stopLoss, _): return "挂止损单（模拟）"
        }
    }

    private func fillPriceIfNeeded() {
        if priceText.isEmpty, let price = ticker?.price, price > 0 {
            priceText = Fmt.price(price)
        }
    }

    private func applyPercent() {
        if side == .buy {
            amountText = String(format: "%.2f", availableCash * percent / 100)
        } else {
            amountText = String(format: "%.6f", availableQty * percent / 100)
        }
    }

    private func place() {
        message = nil
        let amount = Double(amountText) ?? 0
        let error: String?
        if type == .market {
            if side == .buy {
                error = appStore.marketBuy(symbol: symbol, amountUSDT: amount, asks: market.asks)
            } else {
                error = appStore.marketSell(symbol: symbol, quantity: amount, bids: market.bids)
            }
        } else {
            let price = Double(priceText) ?? 0
            error = appStore.placeConditional(
                symbol: symbol, side: side, type: type, price: price,
                amountUSDT: side == .buy ? amount : 0,
                quantity: side == .sell ? amount : 0)
        }
        if let error {
            message = error
            isError = true
            Haptics.error()
        } else {
            message = type == .market ? "模拟成交成功" : "挂单成功，价格触及自动成交"
            isError = false
            Haptics.success()
            amountText = ""
            percent = 0
        }
    }
}


// MARK: - 币种简介（CoinGecko）

struct CoinIntroView: View {
    @EnvironmentObject var coinInfo: CoinInfoStore
    var symbol: String

    private var base: String { CoinInfoStore.base(of: symbol) }
    private var info: CoinInfo? { coinInfo.infos[base] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                CoinIconView(symbol: symbol, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(info?.name ?? base).font(.title3.bold())
                    Text(symbol).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                SimBadge()
            }
            if let info {
                Text(info.description.isEmpty ? "暂无" : info.description)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                infoRow("市值", info.marketCap.map { "$" + Fmt.compact($0) } ?? "暂无")
                infoRow("流通量", info.circulatingSupply.map { Fmt.compact($0) } ?? "暂无")
                infoRow("发行总量", info.totalSupply.map { Fmt.compact($0) } ?? "暂无")
                if let homepage = info.homepage, let url = URL(string: homepage) {
                    HStack {
                        Text("官网").foregroundStyle(.secondary)
                        Spacer()
                        Link(homepage, destination: url)
                            .font(.subheadline)
                            .lineLimit(1)
                    }
                } else {
                    infoRow("官网", "暂无")
                }
            } else if coinInfo.loadingInfo.contains(base) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在从 CoinGecko 取简介（限流排队中）…")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                Text("暂无").foregroundStyle(.secondary)
            }
            Text("数据来自 CoinGecko")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 18)
        .onAppear { coinInfo.requestInfo(symbol: symbol) }
        .onChange(of: symbol) { _, newSymbol in
            coinInfo.requestInfo(symbol: newSymbol)
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline.monospacedDigit())
        }
    }
}
