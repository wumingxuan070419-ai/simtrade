import SwiftUI

// MARK: - 交易页（设计稿 04：币种+永续标、大价格、24h高低量、K线、盘口/下单）

struct DetailView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @AppStorage("tidexTradeContract") private var tradeContract = false
    @State private var showSymbolPicker = false
    @State private var detailTab = 0 // 0 行情 1 简介
    @State private var showKline = false

    private var ticker: Ticker? { market.tickers[market.detailSymbol] }
    private var redUp: Bool { appStore.current?.redUp ?? true }
    private var isContract: Bool { tradeContract }

    var positionLines: [(price: Double, label: String, color: String)] {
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
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    topBar
                    modeTabs
                    if detailTab == 1 {
                        backRow
                        CoinIntroView(symbol: market.detailSymbol)
                    } else {
                        priceHeader
                        intervalPicker
                        klineCard
                        if isContract {
                            ContractTradeView(
                                onPickSymbol: { showSymbolPicker = true },
                                onShowKline: { showKline = true })
                        } else {
                            TradePanelView()
                            depthAndTrades
                        }
                        introButton
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 28)
            }
            .appBackground()
            .navigationBarHidden(true)
            .sheet(isPresented: $showSymbolPicker) {
                SymbolPickerView { symbol in
                    market.setDetailSymbol(symbol)
                    showSymbolPicker = false
                }
            }
            .fullScreenCover(isPresented: $showKline) {
                KlineFullView()
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button { showSymbolPicker = true } label: {
                HStack(spacing: 7) {
                    CoinIconView(symbol: market.detailSymbol, size: 28)
                    Text("\(ticker?.base ?? market.detailSymbol)/USDT")
                        .font(.system(size: 18, weight: .bold)).noWrap()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text(isContract ? "永续" : "现货")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.gold)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Theme.gold.opacity(0.16), in: Capsule())
                .noWrap()
            Spacer()
            Button {
                appStore.toggleFavorite(market.detailSymbol)
                Haptics.tap()
            } label: {
                Image(systemName: (appStore.current?.favorites
                    .contains(market.detailSymbol) ?? false)
                      ? "star.fill" : "star")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.yellow)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            Button { showKline = true } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
        }
    }

    private var modeTabs: some View {
        UnderlineTabs(titles: ["现货", "合约"],
                      selected: Binding(
                        get: { isContract ? 1 : 0 },
                        set: { tradeContract = $0 == 1 }))
    }

    private var priceHeader: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let ticker {
                    PriceText(value: ticker.price,
                              flashDirection: market.flash[ticker.symbol] ?? 0,
                              redUp: redUp,
                              font: .system(size: 30, weight: .bold)
                                  .monospacedDigit())
                    HStack(spacing: 8) {
                        Text(Fmt.pct(ticker.changePercent))
                            .font(.system(size: 14, weight: .bold)
                                .monospacedDigit())
                            .foregroundStyle(Theme.changeColor(
                                ticker.changePercent, redUp: redUp))
                        Text(market.status)
                            .font(.caption2).foregroundStyle(.secondary).noWrap()
                    }
                } else {
                    Text("--").font(.system(size: 30, weight: .bold))
                    Text("等行情连接").font(UI.small).foregroundStyle(.orange)
                }
            }
            Spacer()
            if let ticker {
                VStack(alignment: .trailing, spacing: 5) {
                    statRow("24h最高", Fmt.price(ticker.high))
                    statRow("24h最低", Fmt.price(ticker.low))
                    statRow("24h成交量", Fmt.compact(ticker.quoteVolume))
                }
            }
        }
    }

    private func statRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.caption2).foregroundStyle(.secondary).noWrap()
            Text(value).font(UI.numSmall).noWrap()
                .frame(minWidth: 72, alignment: .trailing)
        }
    }

    private var intervalPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach([("1m", "1分"), ("5m", "5分"), ("15m", "15分"),
                         ("30m", "30分"), ("1h", "1时"), ("4h", "4时"),
                         ("1d", "1日"), ("1w", "1周")], id: \.0) { pair in
                    Button {
                        market.setInterval(pair.0)
                        Haptics.tap()
                    } label: {
                        Text(pair.1)
                            .font(.system(size: 12,
                                          weight: market.candleInterval == pair.0
                                              ? .bold : .regular))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(market.candleInterval == pair.0
                                        ? Theme.cyan.opacity(0.20)
                                        : Color.clear,
                                        in: Capsule())
                            .foregroundStyle(market.candleInterval == pair.0
                                             ? Theme.cyan : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var klineCard: some View {
        KlineWebView(poolID: "detail",
                     symbol: market.detailSymbol,
                     interval: market.candleInterval,
                     candles: market.candles,
                     redUp: redUp,
                     dark: (appStore.current?.appearance ?? "dark") != "light",
                     mainIndicator: "MA",
                     subIndicators: ["VOL"],
                     positionLines: positionLines,
                     onNeedMore: { await market.loadMoreCandlesForChart() })
            .frame(height: isContract ? 190 : 260)
            .padding(4)
            .solidCard(cornerRadius: 16)
    }

    private var introButton: some View {
        Button {
            detailTab = 1
            Haptics.tap()
        } label: {
            Label("币种简介", systemImage: "info.circle.fill")
                .font(UI.smallBold)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Color.cyan.opacity(0.16), in: Capsule())
                .foregroundStyle(.cyan)
        }
        .buttonStyle(.plain)
    }

    private var backRow: some View {
        Button {
            detailTab = 0
        } label: {
            Label("返回行情", systemImage: "chevron.left")
                .font(UI.smallBold).foregroundStyle(.cyan)
        }
        .buttonStyle(.plain)
    }

    private var depthAndTrades: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("盘口").font(UI.bodyBold)
                HStack {
                    Text("价格").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text("数量").font(.caption2).foregroundStyle(.secondary)
                }
                if market.asks.isEmpty && market.bids.isEmpty {
                    Text("等盘口连接…").font(UI.small).foregroundStyle(.secondary)
                }
                ForEach(Array(market.asks.prefix(8).reversed())) { level in
                    depthRow(level: level, isAsk: true)
                }
                HStack(spacing: 5) {
                    PriceText(value: ticker?.price ?? 0,
                              flashDirection: market.flash[market.detailSymbol] ?? 0,
                              redUp: redUp, font: UI.num)
                    Image(systemName: (ticker?.changePercent ?? 0) >= 0
                          ? "arrow.up" : "arrow.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.changeColor(
                            ticker?.changePercent ?? 0, redUp: redUp))
                }
                .padding(.vertical, 3)
                ForEach(Array(market.bids.prefix(8))) { level in
                    depthRow(level: level, isAsk: false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text("最新成交").font(UI.bodyBold)
                HStack {
                    Text("价格").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text("数量 / 时间").font(.caption2).foregroundStyle(.secondary)
                }
                if market.aggTrades.isEmpty {
                    Text("等成交推送…").font(UI.small).foregroundStyle(.secondary)
                }
                ForEach(Array(market.aggTrades.prefix(16))) { trade in
                    HStack(spacing: 4) {
                        Text(Fmt.price(trade.price))
                            .font(UI.numSmall)
                            .foregroundStyle(trade.isBuyerMaker
                                             ? Theme.down(redUp: redUp)
                                             : Theme.up(redUp: redUp))
                            .noWrap()
                        Spacer()
                        Text(Fmt.qty(trade.qty)).font(UI.numSmall)
                            .foregroundStyle(.secondary).noWrap()
                        Text(Fmt.time(trade.time))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary).noWrap()
                    }
                    .frame(height: 19)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .solidCard(cornerRadius: 16)
    }

    private func depthRow(level: BookLevel, isAsk: Bool) -> some View {
        let maxQty: Double = max((market.asks + market.bids).map { $0.qty }.max() ?? 1.0,
                                 0.00000001)
        let color: Color = isAsk ? Theme.down(redUp: redUp) : Theme.up(redUp: redUp)
        let ratio: Double = min(level.qty / maxQty, 1.0)
        return ZStack(alignment: .trailing) {
            GeometryReader { geo in
                HStack {
                    Spacer()
                    Rectangle().fill(color.opacity(0.14))
                        .frame(width: geo.size.width * CGFloat(ratio))
                }
            }
            HStack(spacing: 4) {
                Text(Fmt.price(level.price)).font(UI.numSmall)
                    .foregroundStyle(color).noWrap()
                Spacer()
                Text(Fmt.qty(level.qty)).font(UI.numSmall)
                    .foregroundStyle(.secondary).noWrap()
            }
        }
        .frame(height: 19)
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
    @State private var showConfirm = false

    private var symbol: String { market.detailSymbol }
    private var ticker: Ticker? { market.tickers[symbol] }
    private var account: UserAccount? { appStore.current }
    private var availableCash: Double { account?.cash ?? 0 }
    private var availableQty: Double { account?.holdings[symbol]?.available ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                CoinIconView(symbol: symbol, size: 24)
                Text("现货交易").font(UI.bodyBold)
                Spacer()
                Text("手续费 \(String(format: "%.2f", (account?.feeRate ?? 0.001) * 100))%")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                sideButton("买入", selected: side == .buy,
                           color: Theme.up(redUp: account?.redUp ?? true)) {
                    side = .buy; percent = 0; amountText = ""
                }
                sideButton("卖出", selected: side == .sell,
                           color: Theme.down(redUp: account?.redUp ?? true)) {
                    side = .sell; percent = 0; amountText = ""
                }
            }
            HStack(spacing: 6) {
                typeButton("市价", .market)
                typeButton("限价", .limit)
                typeButton("止盈", .takeProfit)
                typeButton("止损", .stopLoss)
                Spacer()
            }

            if type != .market {
                HStack {
                    Text(type == .limit ? "限价" : "触发价")
                        .foregroundStyle(.secondary)
                    TextField("价格 USDT", text: $priceText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(UI.num)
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
                    .font(UI.num)
                    .onChange(of: amountText) { _, _ in }
            }
            .padding(12)
            .background(Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 12))

            PercentSlider(value: $percent)
                .onChange(of: percent) { _, _ in applyPercent() }
            PercentQuickButtons(value: $percent) { applyPercent() }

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
                if account?.confirmOrder == true { showConfirm = true }
                else { place() }
            } label: {
                Text(buttonTitle)
                    .font(UI.bodyBold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
            }
            .buttonStyle(.plain)
            .background(side == .buy ? Theme.up(redUp: account?.redUp ?? true)
                                     : Theme.down(redUp: account?.redUp ?? true),
                        in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(.white)
        }
        .padding(14)
        .solidCard(cornerRadius: 16)
        .confirmationDialog("确认下单？\(buttonTitle) \(amountText)",
                            isPresented: $showConfirm, titleVisibility: .visible) {
            Button("确认下单") { place() }
            Button("取消", role: .cancel) {}
        }
        .onAppear { fillPriceIfNeeded() }
        .onChange(of: symbol) { _, _ in
            amountText = ""
            percent = 0
            priceText = ""
            fillPriceIfNeeded()
        }
    }

    private func sideButton(_ title: String, selected: Bool, color: Color,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .bold)).noWrap()
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(selected ? color : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 11))
                .foregroundStyle(selected ? .white : .secondary)
        }
        .buttonStyle(.plain)
    }

    private func typeButton(_ title: String, _ value: OrderType) -> some View {
        Button {
            type = value
            Haptics.tap()
        } label: {
            Text(title)
                .font(.system(size: 13,
                              weight: type == value ? .bold : .regular))
                .noWrap()
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(type == value ? Theme.cyan.opacity(0.20)
                                          : Color.primary.opacity(0.05),
                            in: Capsule())
                .foregroundStyle(type == value ? Theme.cyan : .secondary)
        }
        .buttonStyle(.plain)
    }

    private var buttonTitle: String {
        let base = ticker?.base ?? ""
        switch (type, side) {
        case (.market, .buy): return "市价买入 \(base)"
        case (.market, .sell): return "市价卖出 \(base)"
        case (.limit, .buy): return "挂限价买单"
        case (.limit, .sell): return "挂限价卖单"
        case (.takeProfit, _): return "挂止盈单"
        case (.stopLoss, _): return "挂止损单"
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
            message = type == .market ? "成交成功" : "挂单成功，价格触及自动成交"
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
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    var symbol: String
    @State private var customNameText = ""
    @State private var alertPriceText = ""
    @State private var alertAbove = true
    @State private var localMessage: String? = nil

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
                            .font(UI.body)
                            .lineLimit(1)
                    }
                } else {
                    infoRow("官网", "暂无")
                }
            } else if coinInfo.loadingInfo.contains(base) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在从 CoinGecko 取简介（限流排队中）…")
                        .font(UI.body).foregroundStyle(.secondary)
                }
            } else {
                Text("暂无").foregroundStyle(.secondary)
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("自定义中文名").font(UI.bodyBold)
                HStack(spacing: 8) {
                    TextField("如 大饼（留空清除）", text: $customNameText)
                        .font(UI.body)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 9))
                    Button("保存") {
                        appStore.setCustomName(symbol: symbol, name: customNameText)
                        localMessage = "自定义中文名已保存，搜索能搜到"
                    }
                    .font(UI.smallBold).foregroundStyle(.cyan)
                }
                Text("当前显示名：\(CoinAlias.displayName(symbol, custom: appStore.current?.customNames ?? [:]))\(CoinAlias.isStock(symbol) ? " · 股票代币" : "")")
                    .font(UI.small).foregroundStyle(.secondary)
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("价格提醒").font(UI.bodyBold)
                HStack(spacing: 8) {
                    Picker("", selection: $alertAbove) {
                        Text("涨到").tag(true)
                        Text("跌到").tag(false)
                    }
                    .pickerStyle(.segmented).frame(width: 120)
                    TextField("目标价", text: $alertPriceText)
                        .keyboardType(.decimalPad).font(UI.num)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 9))
                    Button("添加") {
                        if let target = Double(alertPriceText), target > 0 {
                            appStore.addPriceAlert(symbol: symbol, target: target,
                                                   above: alertAbove)
                            alertPriceText = ""
                            localMessage = "价格提醒已添加"
                        } else {
                            localMessage = "先填目标价"
                        }
                    }
                    .font(UI.smallBold).foregroundStyle(.cyan)
                }
                ForEach((appStore.current?.priceAlerts ?? []).filter { $0.symbol == symbol }) { alert in
                    HStack(spacing: 8) {
                        Text("\(alert.above ? "涨到" : "跌到") \(Fmt.price(alert.targetPrice))\(alert.triggeredAt != nil ? "（已触发）" : "")")
                            .font(UI.numSmall)
                        Spacer()
                        Button("删除") { appStore.removePriceAlert(alert.id) }
                            .font(UI.small).foregroundStyle(.red)
                    }
                }
                Text("本地通知提醒。App 在后台时行情连接会断，可能收不到，回到 App 会补查。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let localMessage {
                Text(localMessage).font(UI.smallBold).foregroundStyle(.cyan)
            }
            Text("数据来自 CoinGecko")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 14)
        .onAppear {
            coinInfo.requestInfo(symbol: symbol)
            customNameText = appStore.current?.customNames[symbol] ?? ""
        }
        .onChange(of: symbol) { _, newSymbol in
            coinInfo.requestInfo(symbol: newSymbol)
            customNameText = appStore.current?.customNames[newSymbol] ?? ""
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(UI.numSmall)
        }
    }
}
