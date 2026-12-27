import SwiftUI

struct DetailView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @State private var showSymbolPicker = false
    @State private var detailTab = 0 // 0 行情 1 简介
    @State private var isContract = false
    @State private var showKline = false

    private var ticker: Ticker? { market.tickers[market.detailSymbol] }
    private var redUp: Bool { appStore.current?.redUp ?? true }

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
                VStack(alignment: .leading, spacing: 10) {
                    Picker("", selection: $isContract) {
                        Text("现货").tag(false)
                        Text("合约").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if detailTab == 1 {
                        backRow
                        CoinIntroView(symbol: market.detailSymbol)
                    } else if isContract {
                        ContractTradeView(
                            onPickSymbol: { showSymbolPicker = true },
                            onShowKline: { showKline = true })
                        introButton
                    } else {
                        priceHeader
                        intervalPicker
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
                            .frame(height: 280)
                            .padding(4)
                            .solidCard(cornerRadius: 14)
                        TradePanelView()
                        depthAndTrades
                        introButton
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 120)
            }
            .appBackground()
            .navigationTitle(isContract ? "合约" : "\(ticker?.base ?? "")/USDT 现货")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSymbolPicker = true } label: {
                        Label("换币", systemImage: "chevron.down.circle")
                            .font(UI.smallBold)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        appStore.toggleFavorite(market.detailSymbol)
                    } label: {
                        Image(systemName: (appStore.current?.favorites
                            .contains(market.detailSymbol) ?? false)
                              ? "star.fill" : "star")
                            .foregroundStyle(.yellow)
                    }
                }
            }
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

    private var priceHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 10) {
                CoinIconView(symbol: market.detailSymbol, size: 34)
                if let ticker {
                    PriceText(value: ticker.price,
                              flashDirection: market.flash[ticker.symbol] ?? 0,
                              redUp: redUp,
                              font: .system(size: 26, weight: .bold).monospacedDigit())
                    Text(Fmt.pct(ticker.changePercent))
                        .font(UI.num)
                        .foregroundStyle(Theme.changeColor(ticker.changePercent, redUp: redUp))
                } else {
                    Text("--").font(.system(size: 26, weight: .bold))
                    Text("等行情连接").font(UI.small).foregroundStyle(.orange)
                }
                Spacer()
                Button { showKline = true } label: {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .padding(7)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
            }
            if let ticker {
                HStack(spacing: 14) {
                    stat("24h高", Fmt.price(ticker.high))
                    stat("24h低", Fmt.price(ticker.low))
                    stat("24h量", Fmt.compact(ticker.quoteVolume))
                    Spacer()
                    Text(market.status).font(.caption2).foregroundStyle(.secondary).noWrap()
                }
            }
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(UI.numSmall).noWrap()
        }
    }

    private var intervalPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(["1m", "5m", "15m", "30m", "1h", "4h", "1d", "1w"], id: \.self) { interval in
                    Button {
                        market.setInterval(interval)
                        Haptics.tap()
                    } label: {
                        Text(interval)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(market.candleInterval == interval
                                        ? Color.cyan.opacity(0.22)
                                        : Color.primary.opacity(0.06),
                                        in: Capsule())
                            .foregroundStyle(market.candleInterval == interval
                                             ? Color.cyan : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var depthAndTrades: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("盘口").font(UI.bodyBold)
                if market.asks.isEmpty && market.bids.isEmpty {
                    Text("等盘口连接…").font(UI.small).foregroundStyle(.secondary)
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
            VStack(alignment: .leading, spacing: 4) {
                Text("最新成交").font(UI.bodyBold)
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
                        Text(Fmt.time(trade.time)).font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary).noWrap()
                    }
                    .frame(height: 18)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .solidCard(cornerRadius: 14)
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
                    Rectangle().fill(color.opacity(0.13))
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
        .frame(height: 18)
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
        .padding(12)
        .solidCard(cornerRadius: 14)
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
