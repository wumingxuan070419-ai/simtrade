import SwiftUI

// MARK: - 合约交易页（左盘口 40% / 右下单 60%，下方持仓/委托/历史）

struct ContractTradeView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    var onPickSymbol: () -> Void
    var onShowKline: () -> Void
    @State private var bottomTab = 0
    @State private var pickedPrice: Double? = nil
    @State private var showTransfer = false
    @State private var showCloseAllConfirm = false

    private var symbol: String { market.detailSymbol }
    private var ticker: Ticker? { market.tickers[symbol] }
    private var account: UserAccount? { appStore.current }
    private var redUp: Bool { account?.redUp ?? true }
    private var positions: [ContractPosition] { account?.contractPositions ?? [] }
    private var openOrders: [ContractOrder] {
        (account?.contractOrders ?? []).filter { $0.status.isOpen }
    }
    private var historyOrders: [ContractOrder] {
        (account?.contractOrders ?? []).filter { !$0.status.isOpen }
    }
    private var conditionalOrders: [ConditionalOrder] {
        (account?.conditionalOrders ?? []).filter { $0.status.isOpen }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            topBar
            HStack(alignment: .top, spacing: 10) {
                OrderBookColumn { price in pickedPrice = price }
                    .frame(maxWidth: .infinity)
                ContractOrderPanel(pickedPrice: $pickedPrice,
                                   showTransfer: $showTransfer)
                    .frame(maxWidth: .infinity)
            }
            bottomTabs
        }
        .sheet(isPresented: $showTransfer) { TransferView() }
        .confirmationDialog("确认一键平掉全部持仓？",
                            isPresented: $showCloseAllConfirm, titleVisibility: .visible) {
            Button("确认平仓", role: .destructive) {
                appStore.closeAllPositions(
                    prices: FuturesStore.shared.mergedPrices(spot: market.prices))
                Haptics.tap()
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            // 合约可用只在下单区显示一次，这里不再重复金额
            Text("合约交易").font(UI.bodyBold)
            Spacer()
            Button { showTransfer = true } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 11.0, weight: .bold))
                    Text("划转").font(UI.smallBold).noWrap()
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Theme.cyan.opacity(0.16), in: Capsule())
                .foregroundStyle(.cyan)
            }
            .buttonStyle(PressableButtonStyle())
        }
    }

    private var bottomTabs: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                tabButton("持仓 (\(positions.count))", 0)
                tabButton("当前委托 (\(openOrders.count + conditionalOrders.count))", 1)
                tabButton("历史", 2)
                Spacer()
                if bottomTab == 0 && !positions.isEmpty {
                    Button("一键平仓") {
                        if account?.confirmClose == true { showCloseAllConfirm = true }
                        else {
                            appStore.closeAllPositions(
                                prices: FuturesStore.shared.mergedPrices(spot: market.prices))
                            Haptics.tap()
                        }
                    }
                    .font(UI.smallBold).foregroundStyle(.red)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .contentShape(Rectangle()).noWrap()
                }
            }
            Divider()
            if bottomTab == 0 {
                if positions.isEmpty {
                    Text("暂无持仓").font(UI.small).foregroundStyle(.secondary)
                        .padding(.vertical, 14)
                }
                ForEach(positions) { PositionCardView(position: $0) }
            } else if bottomTab == 1 {
                if openOrders.isEmpty && conditionalOrders.isEmpty {
                    Text("暂无当前委托").font(UI.small).foregroundStyle(.secondary)
                        .padding(.vertical, 14)
                }
                ForEach(conditionalOrders) { order in
                    ConditionalOrderRow(order: order)
                }
                ForEach(openOrders) { ContractOrderRow(order: $0) }
            } else {
                if (account?.closedPositions ?? []).isEmpty && historyOrders.isEmpty {
                    Text("暂无历史").font(UI.small).foregroundStyle(.secondary)
                        .padding(.vertical, 14)
                }
                ForEach(account?.closedPositions ?? []) { closed in
                    ClosedRowView(closed: closed)
                }
                ForEach(historyOrders) { ContractOrderRow(order: $0) }
            }
        }
    }

    private func tabButton(_ title: String, _ tag: Int) -> some View {
        Button { bottomTab = tag } label: {
            VStack(spacing: 3) {
                Text(L10n.t(title))
                    .font(.system(size: 12.0, weight: bottomTab == tag ? .bold : .regular))
                    .foregroundStyle(bottomTab == tag ? .primary : .secondary)
                    .noWrap()
                Rectangle()
                    .fill(bottomTab == tag ? Color.cyan : Color.clear)
                    .frame(height: 2)
            }
        }
        .buttonStyle(PressableButtonStyle())
    }
}

struct ClosedRowView: View {
    @EnvironmentObject var appStore: AppStore
    var closed: ClosedPosition
    @State private var showShare = false
    private var summary: ClosedDisplaySummary {
        TradingEngine.closedDisplaySummary(
            closed,
            allClosed: appStore.current?.closedPositions ?? [],
            openPositions: appStore.current?.contractPositions ?? [],
            contractTrades: appStore.current?.contractTrades ?? [])
    }
    var body: some View {
        HStack(spacing: 8) {
            CoinIconView(symbol: closed.symbol, size: 26)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(closed.symbol).font(UI.bodyBold).noWrap()
                    Text(closed.isLong ? "多" : "空").font(UI.smallBold)
                        .foregroundStyle(closed.isLong ? .red : .green)
                    Text("\(Int(closed.leverage))x · \(closed.reason)")
                        .font(UI.small).foregroundStyle(.secondary).noWrap()
                }
                Text("开 \(Fmt.price(closed.entryPrice)) → 平 \(Fmt.price(summary.closePrice)) · 量 \(Fmt.qty(summary.quantity))")
                    .font(UI.numSmall).foregroundStyle(.secondary).noWrap()
                Text(Fmt.day(closed.closedAt)).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(summary.pnl >= 0 ? "+" : "")\(Fmt.money(summary.pnl))")
                    .font(UI.num)
                    .foregroundStyle(Theme.changeColor(summary.pnl, redUp: appStore.current?.redUp ?? true))
                    .noWrap()
                if summary.isFinal {
                    Text("总共赚").font(.caption2.bold())
                        .foregroundStyle(Theme.cyan).noWrap()
                }
                Button { showShare = true } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "square.and.arrow.up")
                        Text("分享").font(UI.smallBold)
                    }
                    .foregroundStyle(.cyan)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Theme.cyan.opacity(0.14), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
        .padding(10)
        .solidCard()
        .sheet(isPresented: $showShare) {
            SharePosterSheet(data: SharePosterData(
                symbol: closed.symbol, isLong: closed.isLong,
                leverage: closed.leverage, marginMode: closed.marginMode,
                roePercent: TradingEngine.shareROEPercent(
                    pnl: summary.pnl, margin: summary.margin),
                pnl: summary.pnl, entryPrice: closed.entryPrice,
                exitPrice: summary.closePrice, exitLabel: "平仓价",
                quantity: summary.quantity, margin: summary.margin,
                isClosed: true, date: closed.closedAt,
                username: appStore.current?.nickname
                    ?? appStore.current?.username ?? "TIDEX",
                avatarBase64: appStore.current?.avatarBase64,
                isFinalTotal: summary.isFinal))
        }
    }
}

struct ConditionalOrderRow: View {
    @EnvironmentObject var appStore: AppStore
    var order: ConditionalOrder
    var body: some View {
        HStack(spacing: 8) {
            CoinIconView(symbol: order.symbol, size: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(order.symbol) 条件\(order.isClose ? "平仓" : (order.isLong ? "开多" : "开空"))")
                    .font(UI.bodyBold).noWrap()
                Text("\(order.triggerAbove ? "涨到" : "跌到") \(Fmt.price(order.triggerPrice)) 触发 · \(order.limitPrice.map { "限价 " + Fmt.price($0) } ?? "市价")\(order.triggered ? " · 已触发等限价" : "")")
                    .font(UI.numSmall).foregroundStyle(.secondary)
                if !order.isClose {
                    Text("保证金 \(Fmt.money(order.margin)) · \(Int(order.leverage))x")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text(Fmt.day(order.createdAt)).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Button("撤单") {
                appStore.cancelConditionalOrder(order.id)
                Haptics.tap()
            }
            .font(UI.smallBold).foregroundStyle(.red)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.red.opacity(0.12), in: Capsule())
        }
        .padding(10)
        .solidCard()
    }
}

// MARK: - 盘口列（点价格填入限价）

struct OrderBookColumn: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    var onPick: (Double) -> Void
    private var redUp: Bool { appStore.current?.redUp ?? true }
    private var maxQty: Double {
        max((market.asks + market.bids).map { $0.qty }.max() ?? 1.0, 0.00000001)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("价格").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Text("数量").font(.caption2).foregroundStyle(.secondary)
            }
            if market.asks.isEmpty && market.bids.isEmpty {
                Text("等盘口…").font(UI.small).foregroundStyle(.secondary)
                    .padding(.vertical, 20)
            }
            ForEach(Array(market.asks.prefix(6).reversed())) { level in
                row(level: level, isAsk: true)
            }
            HStack(spacing: 5) {
                PriceText(value: market.tickers[market.detailSymbol]?.price ?? 0,
                          flashDirection: market.flash[market.detailSymbol] ?? 0,
                          redUp: redUp, font: UI.num)
                Text(Fmt.pct(market.tickers[market.detailSymbol]?.changePercent ?? 0))
                    .font(UI.numSmall)
                    .foregroundStyle(Theme.changeColor(
                        market.tickers[market.detailSymbol]?.changePercent ?? 0, redUp: redUp))
                    .noWrap()
            }
            .padding(.vertical, 3)
            ForEach(Array(market.bids.prefix(6))) { level in
                row(level: level, isAsk: false)
            }
            Text("点价格填限价").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func row(level: BookLevel, isAsk: Bool) -> some View {
        let color: Color = isAsk ? Theme.down(redUp: redUp) : Theme.up(redUp: redUp)
        let ratio: Double = min(level.qty / maxQty, 1.0)
        return Button { onPick(level.price); Haptics.tap() } label: {
            ZStack(alignment: .trailing) {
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
            .frame(height: 19)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
    }
}

// MARK: - 下单区

struct ContractOrderPanel: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @Binding var pickedPrice: Double?
    @Binding var showTransfer: Bool
    // K线页底部开多/开空按钮写这个，回来直接是对应方向
    @AppStorage("tidexContractLong") private var isLong = true
    @State private var isLimit = false
    @State private var leverage: Double = 10
    @State private var marginMode: MarginMode = .isolated
    @State private var marginText = ""
    @State private var marginPercent: Double = 0
    @State private var syncingMargin = false
    @State private var limitText = ""
    @State private var showTPSL = false
    @State private var tpText = ""
    @State private var slText = ""
    @State private var tpPercent: Double = 0
    @State private var slPercent: Double = 0
    // 止盈/止损平仓数量各自独立（止盈可 25%、止损 100% 全部离场）
    @State private var tpClosePercent: Double = 100
    @State private var slClosePercent: Double = 100
    @State private var message: String? = nil
    @State private var isError = false
    @State private var showLeverage = false
    @State private var showConfirm = false
    @State private var appliedDefaults = false
    @State private var showConditional = false
    @State private var triggerText = ""
    @State private var showCalculator = false
    @ObservedObject private var futures = FuturesStore.shared

    private var symbol: String { market.detailSymbol }
    private var ticker: Ticker? { market.tickers[symbol] }
    private var account: UserAccount? { appStore.current }
    private var redUp: Bool { account?.redUp ?? true }
    private var contractAvailable: Double { account?.contractCash ?? 0 }
    private var margin: Double { Double(marginText) ?? 0 }
    private var refPrice: Double {
        if isLimit, let limit: Double = Double(limitText), limit > 0 { return limit }
        return ticker?.price ?? 0
    }
    private var openQty: Double {
        TradingEngine.contractQuantity(margin: margin, leverage: leverage, entryPrice: refPrice)
    }
    private var estLiq: Double {
        appStore.estimatedOpenLiquidationPrice(
            symbol: symbol, isLong: isLong, leverage: leverage,
            marginMode: marginMode, margin: margin, entryPrice: refPrice,
            prices: futures.mergedPrices(spot: market.prices))
    }
    private var fee: Double {
        margin * leverage * (isLimit ? (account?.contractMakerRate ?? 0.0002)
                                     : (account?.contractTakerRate ?? 0.0005))
    }
    private var markInfo: FuturesStore.MarkInfo? { futures.markInfo(for: symbol) }
    private var markPrice: Double { markInfo?.markPrice ?? ticker?.price ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                smallButton(marginMode == .isolated ? "逐仓" : "全仓") {
                    marginMode = marginMode == .isolated ? .cross : .isolated
                }
                smallButton("\(Int(leverage))x") { showLeverage = true }
                Spacer()
            }
            HStack {
                Text("合约可用").font(UI.small).foregroundStyle(.secondary).noWrap()
                Spacer()
                Text("\(Fmt.money(contractAvailable)) USDT")
                    .font(UI.num).noWrap()
            }
            HStack(spacing: 8) {
                sideButton("开多", selected: isLong,
                           color: Theme.cyan) { isLong = true }
                sideButton("开空", selected: !isLong,
                           color: Color(red: 0.45, green: 0.08, blue: 0.10)) { isLong = false }
            }
            HStack(spacing: 6) {
                typeButton("市价", selected: !isLimit) { isLimit = false }
                typeButton("限价", selected: isLimit) { isLimit = true }
                Spacer()
            }
            if isLimit {
                fieldRow(title: "限价", text: $limitText, placeholder: "价格")
            }
            fieldRow(title: "保证金", text: $marginText, placeholder: "USDT")
                .onChange(of: marginText) { _, v in syncPercent(fromMarginText: v) }
            PercentSlider(value: $marginPercent, disabled: contractAvailable <= 0)
                .onChange(of: marginPercent) { _, _ in applyMarginPercent() }
            PercentQuickButtons(value: $marginPercent,
                                disabled: contractAvailable <= 0) {
                applyMarginPercent()
            }
            infoLine("可开", "\(Fmt.money(margin * leverage)) USDT")
            infoLine("强平价(预估)", margin > 0 ? Fmt.price(estLiq) : "--")
            Text(marginMode == .cross
                 ? "全仓强平看全仓权益和仓位大小：保证金/杠杆越大，强平价越靠近开仓价"
                 : "逐仓强平只看杠杆：保证金变大数量同比例变大，强平价不变")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            infoLine("标记价", Fmt.price(markPrice))
            if let markInfo {
                infoLine("资金费率",
                         "\(String(format: "%.4f", markInfo.fundingRate * 100))% · \(Fmt.time(markInfo.nextFundingTime)) 结算")
            }
            Text(futures.sourceNote(for: symbol))
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !market.filtersLoaded {
                Text("精度/最小下单额校验未加载，暂用默认校验")
                    .font(.caption2).foregroundStyle(.orange)
            }
            Button {
                showCalculator = true
                Haptics.tap()
            } label: {
                Text("仓位计算器").font(UI.smallBold).foregroundStyle(.cyan)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            Button {
                showTPSL.toggle()
                if showTPSL {
                    // 平仓数量默认 100% 全部平，不沿用上次的 1%/25%
                    tpClosePercent = 100
                    slClosePercent = 100
                }
                Haptics.tap()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: showTPSL ? "checkmark.square.fill" : "square")
                        .foregroundStyle(showTPSL ? .cyan : .secondary)
                    Text("止盈/止损").font(UI.body).foregroundStyle(.primary).noWrap()
                    Spacer()
                }
            }
            .buttonStyle(PressableButtonStyle())
            if showTPSL {
                fieldRow(title: "止盈价", text: $tpText, placeholder: "可选")
                tpslPercentRow(isTP: true)
                tpslCloseQtyRow(isTP: true)
                tpslEstimateRow(isTP: true)
                fieldRow(title: "止损价", text: $slText, placeholder: "可选")
                tpslPercentRow(isTP: false)
                tpslCloseQtyRow(isTP: false)
                tpslEstimateRow(isTP: false)
            }
            Button {
                showConditional.toggle()
                Haptics.tap()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: showConditional ? "checkmark.square.fill" : "square")
                        .foregroundStyle(showConditional ? .cyan : .secondary)
                    Text("条件单").font(UI.body).foregroundStyle(.primary).noWrap()
                    Spacer()
                }
            }
            .buttonStyle(PressableButtonStyle())
            if showConditional {
                fieldRow(title: "触发价", text: $triggerText, placeholder: "到价触发")
                Text("价格到触发价后按上面市价/限价\(isLong ? "开多" : "开空")")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if let message {
                Text(L10n.t(message)).font(UI.smallBold)
                    .foregroundStyle(isError ? .red : .green)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                if contractAvailable <= 0 { showTransfer = true; Haptics.tap() }
                else if account?.confirmOrder == true { showConfirm = true }
                else { open() }
            } label: {
                Text(contractAvailable <= 0
                     ? "划转资金"
                     : (showConditional ? "挂条件单" : "\(isLimit ? "限价" : "市价")\(isLong ? "开多" : "开空") \(ticker?.base ?? "")"))
                    .font(.system(size: 14.0, weight: .bold)).noWrap()
                    .foregroundStyle(isLong || contractAvailable <= 0 ? Color.black : Color.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(contractAvailable <= 0 || isLong
                                ? Theme.cyan
                                : Color(red: 0.45, green: 0.08, blue: 0.10),
                                in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(PressableButtonStyle())
            Text("挂单 \(String(format: "%.3f", (account?.contractMakerRate ?? 0.0002) * 100))% / 吃单 \(String(format: "%.3f", (account?.contractTakerRate ?? 0.0005) * 100))% · 市价按盘口深度成交")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: pickedPrice) { _, price in
            if let price {
                isLimit = true
                limitText = Fmt.price(price)
            }
        }
        .sheet(isPresented: $showLeverage) {
            LeverageSheet(leverage: $leverage)
        }
        .confirmationDialog("确认下单？", isPresented: $showConfirm,
                            titleVisibility: .visible) {
            Button("确认下单") { open() }
            Button("取消", role: .cancel) {}
        } message: {
            Text(L10n.t(confirmDetail))
        }
        .sheet(isPresented: $showCalculator) {
            PositionCalculatorView(isLong: isLong, entryPrice: refPrice,
                                   available: contractAvailable) { size, stop in
                marginText = String(format: "%.2f", size.margin)
                leverage = size.suggestedLeverage
                if stop > 0 {
                    showTPSL = true
                    slText = Fmt.price(stop)
                }
            }
        }
        .onAppear {
            if !appliedDefaults {
                appliedDefaults = true
                leverage = account?.defaultLeverage ?? 10
                marginMode = (account?.defaultMarginMode == "cross") ? .cross : .isolated
            }
        }
    }

    /// v2.0 开仓区止盈/止损百分比滑块：拖动按收益率换算触发价填入，
    /// 快捷按钮 10/25/50/100%（止损 5/10/25/50%），与价格框双向同步。
    private func tpslPercentRow(isTP: Bool) -> some View {
        let percent: Binding<Double> = isTP ? $tpPercent : $slPercent
        let maxPercent: Double = isTP ? 500 : 100
        let quick: [Double] = isTP ? [10, 25, 50, 100] : [5, 10, 25, 50]
        let accent: Color = isTP ? Theme.up(redUp: redUp) : Theme.down(redUp: redUp)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(isTP ? "止盈收益率" : "止损亏损率")
                    .font(.caption2).foregroundStyle(.secondary).noWrap()
                Spacer()
                Text("\(String(format: "%.0f", percent.wrappedValue))%")
                    .font(UI.numSmall).foregroundStyle(accent).noWrap()
            }
            Slider(value: percent, in: 0...maxPercent, step: 1)
                .tint(accent)
                .onChange(of: percent.wrappedValue) { _, v in
                    tpslPercentChanged(isTP: isTP, percent: v)
                }
            HStack(spacing: 4) {
                ForEach(quick, id: \.self) { value in
                    PercentQuickButton(value: value,
                                       selected: percent.wrappedValue == value,
                                       accent: accent) {
                        percent.wrappedValue = value
                    }
                }
            }
        }
    }

    private func tpslPercentChanged(isTP: Bool, percent: Double) {
        Haptics.sliderTick()
        guard percent > 0, refPrice > 0 else { return }
        let price: Double = TradingEngine.openTPSLPrice(
            isLong: isLong, isTakeProfit: isTP, refPrice: refPrice,
            leverage: leverage, percent: percent)
        guard price > 0 else { return }
        if isTP { tpText = Fmt.price(price) } else { slText = Fmt.price(price) }
    }

    /// 开仓区止盈/止损平仓数量：两侧滑块互不影响。
    private func tpslCloseQtyRow(isTP: Bool) -> some View {
        let percent: Binding<Double> = isTP ? $tpClosePercent : $slClosePercent
        let accent: Color = isTP ? Theme.up(redUp: redUp) : Theme.down(redUp: redUp)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(isTP ? "止盈平仓数量" : "止损平仓数量")
                    .font(.caption2).foregroundStyle(.secondary).noWrap()
                Spacer()
                Text("\(Int(percent.wrappedValue))%")
                    .font(UI.numSmall).foregroundStyle(accent).noWrap()
            }
            Slider(value: percent, in: 1...100, step: 1)
                .tint(accent)
                .onChange(of: percent.wrappedValue) { _, _ in Haptics.sliderTick() }
            HStack(spacing: 4) {
                ForEach([25.0, 50.0, 75.0, 100.0], id: \.self) { value in
                    PercentQuickButton(value: value,
                                       selected: percent.wrappedValue == value,
                                       accent: accent) {
                        percent.wrappedValue = value
                    }
                }
            }
        }
    }

    /// 开仓区触发预计赚亏：输入止盈/止损价后实时显示 U 和收益率%
    /// （按该侧平仓比例、扣平仓手续费；保证金没填时只显示百分比）。
    @ViewBuilder
    private func tpslEstimateRow(isTP: Bool) -> some View {
        let text: String = isTP ? tpText : slText
        let accent: Color = isTP ? Theme.up(redUp: redUp) : Theme.down(redUp: redUp)
        if let trigger: Double = Double(text), trigger > 0, refPrice > 0 {
            let closePercent: Double = isTP ? tpClosePercent : slClosePercent
            let estimate = TradingEngine.tpslEstimate(
                isLong: isLong, entryPrice: refPrice, triggerPrice: trigger,
                quantity: openQty, margin: margin,
                closeFraction: closePercent / 100.0,
                takerRate: account?.contractTakerRate ?? 0.0005)
            let net: Double = estimate.net
            let roe: Double = margin > 0 ? estimate.closedROEPercent
                : (isLong == isTP ? 1.0 : -1.0)
                    * abs(trigger - refPrice) / refPrice * leverage * 100.0
            Text(margin > 0
                 ? "触发预计\(net >= 0 ? "赚" : "亏") \(net >= 0 ? "+" : "-")\(Fmt.money(abs(net))) USDT（平 \(Int(closePercent))%，这部分收益率 \(estimate.closedROEPercent >= 0 ? "+" : "-")\(String(format: "%.2f", abs(estimate.closedROEPercent)))%，占全部保证金 \(estimate.totalROEPercent >= 0 ? "+" : "-")\(String(format: "%.2f", abs(estimate.totalROEPercent)))%，已扣平仓手续费）"
                 : "触发预计收益率 \(roe >= 0 ? "+" : "-")\(String(format: "%.2f", abs(roe)))%（填保证金显示赚亏 U）")
                .font(.caption2.bold()).foregroundStyle(accent)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var confirmDetail: String {
        let price: Double = refPrice
        return "\(showConditional ? "条件单 " : "")\(isLimit ? "限价" : "市价")\(isLong ? "开多" : "开空") \(ticker?.base ?? "") \(Int(leverage))x\n价格 \(Fmt.price(price)) USDT\n数量 \(Fmt.qty(openQty)) \(ticker?.base ?? "")\n保证金 \(Fmt.money(margin)) USDT\n手续费约 \(Fmt.money(fee)) USDT（\(isLimit ? "挂单" : "吃单")）\n预估强平价 \(margin > 0 ? Fmt.price(estLiq) : "--")"
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(L10n.t(title)).font(UI.smallBold).noWrap()
                Image(systemName: "chevron.down").font(.caption2.bold())
            }
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(Color.primary.opacity(0.07),
                        in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(.primary)
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func sideButton(_ title: String, selected: Bool, color: Color,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.t(title))
                .font(.system(size: 14.0, weight: .bold)).noWrap()
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(selected ? color : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 11))
                .foregroundStyle(selected ? (color == Theme.cyan ? Color.black : Color.white) : .secondary)
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func typeButton(_ title: String, selected: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.t(title))
                .font(.system(size: 12.0, weight: selected ? .bold : .regular))
                .noWrap()
                .padding(.horizontal, 13).padding(.vertical, 6)
                .background(selected ? Theme.cyan.opacity(0.20)
                                     : Color.primary.opacity(0.05),
                            in: Capsule())
                .foregroundStyle(selected ? Theme.cyan : .secondary)
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func fieldRow(title: String, text: Binding<String>,
                          placeholder: String) -> some View {
        HStack(spacing: 6) {
            Text(L10n.t(title)).font(UI.small).foregroundStyle(.secondary).noWrap()
            TextField(L10n.t(placeholder), text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(UI.num)
        }
        .padding(.horizontal, 9).padding(.vertical, 9)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 9))
    }

    private func infoLine(_ title: String, _ value: String) -> some View {
        HStack {
            Text(L10n.t(title)).font(UI.small).foregroundStyle(.secondary).noWrap()
            Spacer()
            Text(value).font(UI.numSmall).noWrap()
        }
    }

    private func open() {
        message = nil
        if showConditional {
            guard let trigger: Double = Double(triggerText), trigger > 0 else {
                message = "先填触发价"; isError = true; Haptics.error()
                return
            }
            let current: Double = markPrice
            let order = ConditionalOrder(
                symbol: symbol, isClose: false, isLong: isLong,
                leverage: leverage, marginMode: marginMode, margin: margin,
                triggerPrice: trigger,
                triggerAbove: current > 0 ? trigger >= current : isLong,
                limitPrice: isLimit ? Double(limitText) : nil)
            if let error = appStore.addConditionalOrder(order) {
                message = error; isError = true; Haptics.error()
            } else {
                message = "条件单已挂，\(order.triggerAbove ? "涨到" : "跌到") \(Fmt.price(trigger)) 触发"
                isError = false; Haptics.success()
                marginText = ""; marginPercent = 0; triggerText = ""
            }
            return
        }
        let error = appStore.openContract(
            symbol: symbol, isLong: isLong, leverage: leverage,
            marginMode: marginMode, margin: margin,
            markPrice: markPrice,
            limitPrice: isLimit ? (Double(limitText) ?? 0) : nil,
            takeProfit: showTPSL ? Double(tpText) : nil,
            stopLoss: showTPSL ? Double(slText) : nil,
            takeProfitPercent: showTPSL && tpPercent > 0 ? tpPercent : nil,
            stopLossPercent: showTPSL && slPercent > 0 ? slPercent : nil,
            takeProfitCloseFraction: showTPSL
                && (Double(tpText) != nil || tpPercent > 0)
                ? tpClosePercent / 100.0 : nil,
            stopLossCloseFraction: showTPSL
                && (Double(slText) != nil || slPercent > 0)
                ? slClosePercent / 100.0 : nil,
            book: isLong ? market.asks : market.bids,
            filter: market.spotFilters[symbol])
        if let error {
            message = error; isError = true; Haptics.error()
        } else {
            message = isLimit ? "限价委托已挂" : (appStore.fillNote ?? "开仓成功")
            isError = false; Haptics.success()
            marginText = ""; marginPercent = 0
        }
    }

    private func applyMarginPercent() {
        if syncingMargin { syncingMargin = false; return }
        let available: Double = contractAvailable
        guard available > 0 else { return }
        let amount: Double = available * marginPercent / 100.0
        let formatted: String = String(format: "%.2f", amount)
        if marginText != formatted {
            syncingMargin = true
            marginText = formatted
        }
    }

    private func syncPercent(fromMarginText text: String) {
        if syncingMargin { syncingMargin = false; return }
        let available: Double = contractAvailable
        guard available > 0, let amount: Double = Double(text) else {
            if text.isEmpty { syncingMargin = true; marginPercent = 0 }
            return
        }
        let percent: Double = min(100.0, max(0.0, amount / available * 100.0))
        if abs(percent - marginPercent) > 0.5 {
            syncingMargin = true
            marginPercent = percent.rounded()
        }
    }
}

struct LeverageSheet: View {
    @Binding var leverage: Double
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("调整杠杆").font(.system(size: 14.0, weight: .bold))
                Spacer()
                Text("\(Int(leverage))x")
                    .font(.system(size: 19.0, weight: .bold).monospacedDigit())
                    .foregroundStyle(.cyan)
            }
            Slider(value: $leverage, in: 1...100, step: 1)
                .onChange(of: leverage) { _, _ in Haptics.sliderTick() }
            HStack(spacing: 5) {
                ForEach([1.0, 5, 10, 20, 50, 75, 100], id: \.self) { value in
                    Button("\(Int(value))x") { leverage = value }
                        .font(UI.smallBold).noWrap()
                        .frame(maxWidth: .infinity).padding(.vertical, 7)
                        .background(leverage == value ? Color.cyan.opacity(0.28)
                                    : Color.primary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(.primary)
                }
            }
            Text("杠杆越高，强平价离现价越近。")
                .font(UI.small).foregroundStyle(.secondary)
            Button { dismiss() } label: {
                Text("确定").font(UI.bodyBold)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(Color.cyan, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(PressableButtonStyle())
            Spacer()
        }
        .padding(18)
        .presentationBackground(Color.black)
        .presentationDetents([.fraction(0.42)])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 保证金百分比输入（加仓 / 追加保证金共用）

/// 保证金输入框 + 百分比滑块 + 快捷按钮，与下单区一致：
/// 滑块/快捷按合约可用百分比填金额，手动输入金额滑块同步。
struct MarginPercentField: View {
    var title: String
    var placeholder: String
    @Binding var text: String
    var available: Double
    @State private var percent: Double = 0
    @State private var syncing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(L10n.t(title)).font(UI.small).foregroundStyle(.secondary).noWrap()
                TextField(L10n.t(placeholder), text: $text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(UI.num)
            }
            .padding(.horizontal, 10).padding(.vertical, 10)
            .background(Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 9))
            .onChange(of: text) { _, v in syncPercent(fromText: v) }
            PercentSlider(value: $percent, disabled: available <= 0)
                .onChange(of: percent) { _, _ in applyPercent() }
            PercentQuickButtons(value: $percent, disabled: available <= 0) {
                applyPercent()
            }
        }
    }

    private func applyPercent() {
        if syncing { syncing = false; return }
        guard available > 0 else { return }
        let amount: Double = available * percent / 100.0
        let formatted: String = String(format: "%.2f", amount)
        if text != formatted {
            syncing = true
            text = formatted
        }
    }

    private func syncPercent(fromText value: String) {
        if syncing { syncing = false; return }
        guard available > 0, let amount: Double = Double(value) else {
            if value.isEmpty, percent != 0 {
                syncing = true
                percent = 0
            }
            return
        }
        let pct: Double = min(100.0, max(0.0, amount / available * 100.0))
        if abs(pct - percent) > 0.5 {
            syncing = true
            percent = pct.rounded()
        }
    }
}

// MARK: - 持仓卡片

struct PositionCardView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @AppStorage("tidexTradeContract") private var tradeContract = false
    var position: ContractPosition
    @State private var showTPSL = false
    @State private var showClose = false
    @State private var showMore = false
    @State private var showReverseConfirm = false
    @State private var showAdd = false
    @State private var showShare = false
    @State private var addMarginText = ""
    @State private var cardMessage: String? = nil
    @State private var showDetails = false // 次要数字默认收起，点展开看
    @ObservedObject private var futures = FuturesStore.shared

    /// 永远读账户最新仓位，追加保证金后保证金/强平价立即刷新，不拿旧快照。
    private var live: ContractPosition {
        appStore.current?.contractPositions.first(where: { $0.id == position.id })
            ?? position
    }
    private var markInfo: FuturesStore.MarkInfo? {
        futures.markInfo(for: live.symbol)
    }
    private var mark: Double {
        markInfo?.markPrice ?? market.prices[live.symbol] ?? live.entryPrice
    }
    private var pnl: Double {
        TradingEngine.contractPnL(isLong: live.isLong, entryPrice: live.entryPrice,
                                  markPrice: mark, quantity: live.quantity)
    }
    private var roe: Double { TradingEngine.contractROE(pnl: pnl, margin: live.displayMargin) }
    private var liqPrice: Double {
        appStore.estimatedLiquidationPrice(
            position: live,
            prices: futures.mergedPrices(spot: market.prices))
    }
    private var redUp: Bool { appStore.current?.redUp ?? true }
    /// 止盈摘要：分批和单档最终止盈都设了就都显示。
    private var tpSlSummary: String {
        var parts: [String] = []
        if let tranches = live.takeProfitTranches, !tranches.isEmpty {
            parts.append("分批\(tranches.count)档")
        }
        if let tp = live.takeProfit { parts.append(Fmt.price(tp)) }
        return parts.isEmpty ? "-" : parts.joined(separator: "+")
    }
    /// v2.0 风险率/保证金率：逐仓保证金余额=保证金+浮盈，全仓=合约权益。
    private var riskInfo: (maintenance: Double, risk: Double, marginRate: Double) {
        let balance: Double
        if live.marginMode == .cross, let account = appStore.current {
            balance = account.crossEquity(
                prices: futures.mergedPrices(spot: market.prices))
        } else {
            balance = live.margin + pnl
        }
        return TradingEngine.positionRisk(quantity: live.quantity,
                                          markPrice: mark,
                                          marginBalance: balance)
    }
    private var sideColor: Color {
        live.isLong ? Theme.up(redUp: redUp) : Theme.down(redUp: redUp)
    }
    /// 这个币总共赚多少（已实现+浮动+资金费净额-手续费），醒目一行。
    private var symbolProfit: UserAccount.SymbolProfit {
        appStore.current?.symbolProfit(symbol: live.symbol, markPrice: mark)
            ?? UserAccount.SymbolProfit()
    }
    private var symbolProfitRow: some View {
        let profit = symbolProfit
        let color = Theme.changeColor(profit.total, redUp: redUp)
        func signed(_ v: Double) -> String {
            (v >= 0 ? "+" : "-") + Fmt.money(abs(v))
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text("\(CoinInfoStore.base(of: live.symbol)) 总共赚")
                    .font(UI.bodyBold).noWrap()
                Spacer()
                Text("\(signed(profit.total)) USDT")
                    .font(.system(size: 15.0, weight: .bold).monospacedDigit())
                    .foregroundStyle(color).noWrap()
            }
            Text("已实现 \(signed(profit.realized)) · 浮动 \(signed(profit.floating)) · 资金费 \(signed(profit.fundingNet)) · 手续费 -\(Fmt.money(profit.fees))")
                .font(.caption2).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .stroke(color.opacity(0.35), lineWidth: 0.8))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                // 点持仓币头像/名字，跳到该币合约交易页。
                Button {
                    tradeContract = true
                    market.jumpToTrade(symbol: live.symbol)
                    Haptics.tap()
                } label: {
                    HStack(spacing: 8) {
                        CoinIconView(symbol: live.symbol, size: 34)
                        Text("\(CoinInfoStore.base(of: live.symbol))/USDT").font(UI.bodyBold).noWrap()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
                Text("永续").font(.system(size: 10.0, weight: .bold))
                    .foregroundStyle(Theme.gold)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Theme.gold.opacity(0.16), in: Capsule())
                    .noWrap()
                Text(live.isLong ? "多" : "空")
                    .font(UI.smallBold)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(sideColor.opacity(0.18), in: Capsule())
                    .foregroundStyle(sideColor)
                Text("\(Fmt.leverage(live.leverage)) · \(live.marginMode == .isolated ? "逐仓" : "全仓")")
                    .font(UI.small).foregroundStyle(.secondary).noWrap()
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(pnl >= 0 ? "+" : "")\(Fmt.money(pnl))")
                        .font(.system(size: 14.0, weight: .bold).monospacedDigit())
                        .foregroundStyle(Theme.changeColor(pnl, redUp: redUp)).noWrap()
                    Text(Fmt.pct(roe * 100))
                        .font(.system(size: 12.0, weight: .bold).monospacedDigit())
                        .foregroundStyle(Theme.changeColor(pnl, redUp: redUp)).noWrap()
                }
            }
            symbolProfitRow
            HStack(spacing: 8) {
                cell("数量", Fmt.qty(live.quantity))
                cell("开仓价", Fmt.price(live.entryPrice))
                cell("标记价", Fmt.price(mark))
            }
            HStack(spacing: 8) {
                cell(live.marginMode == .cross ? "强平价(预估)" : "强平价",
                     Fmt.price(liqPrice))
                cell("开仓保证金", Fmt.money(live.displayMargin))
                cell("止盈/止损",
                     "\(tpSlSummary) / \(live.stopLoss.map { Fmt.price($0) } ?? "-")")
            }
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showDetails.toggle() }
                Haptics.tap()
            } label: {
                HStack(spacing: 4) {
                    Text(showDetails ? "收起详情" : "展开详情（资金费/风险率/全仓权益）")
                        .font(UI.smallBold).foregroundStyle(.cyan).noWrap()
                    Image(systemName: showDetails ? "chevron.up" : "chevron.down")
                        .font(.caption2.bold()).foregroundStyle(.cyan)
                    Spacer()
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            if showDetails {
                HStack(spacing: 8) {
                    cell("资金费率", markInfo.map {
                        "\(String(format: "%.4f", $0.fundingRate * 100))%"
                    } ?? "--")
                    cell("累计资金费", live.fundingNet.map {
                        "\($0 >= 0 ? "+" : "")\(Fmt.money($0))"
                    } ?? "--")
                    cell("追踪止损", trailingText)
                }
                HStack(spacing: 8) {
                    cell("风险率", String(format: "%.2f%%", riskInfo.risk * 100))
                    cell("保证金率", String(format: "%.2f%%", riskInfo.marginRate * 100))
                    cell("维持保证金", Fmt.money(riskInfo.maintenance))
                }
                if live.marginMode == .cross, let account = appStore.current {
                    HStack(spacing: 8) {
                        cell("全仓权益", Fmt.money(account.crossEquity(
                            prices: futures.mergedPrices(spot: market.prices))))
                        cell("合约可用", Fmt.money(account.contractCash))
                        cell("浮动盈亏", Fmt.money(pnl))
                    }
                }
                Text(futures.sourceNote(for: live.symbol))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if riskInfo.risk >= 0.8 {
                Text("风险率已达 \(String(format: "%.0f", riskInfo.risk * 100))%，接近强平（100% 强平），注意追加保证金或减仓")
                    .font(UI.smallBold).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note = live.note, !note.isEmpty {
                Text("笔记：\(note)").font(UI.small).foregroundStyle(.secondary)
            }
            if let cardMessage {
                Text(L10n.t(cardMessage)).font(UI.smallBold).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let trigger = live.autoAddTriggerPrice {
                HStack(spacing: 8) {
                    Text("自动加仓 \(Fmt.price(trigger)) 触发")
                        .font(UI.small).foregroundStyle(.cyan).noWrap()
                    Spacer()
                    Button("取消") {
                        appStore.cancelAutoAdd(id: live.id)
                        Haptics.tap()
                    }
                    .font(UI.smallBold).foregroundStyle(.red)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
            }
            HStack(spacing: 8) {
                cardButton("止盈止损") { showTPSL = true }
                cardButton("平仓") { showClose = true }
                cardButton("加仓") { showAdd = true }
                cardButton("反手") { showReverseConfirm = true }
                cardButton("分享") { showShare = true }
                cardButton("更多") { showMore = true }
            }
        }
        .padding(16)
        .solidCard(cornerRadius: 18)
        .sheet(isPresented: $showShare) {
            SharePosterSheet(data: SharePosterData(
                symbol: live.symbol, isLong: live.isLong,
                leverage: live.leverage, marginMode: live.marginMode,
                roePercent: TradingEngine.shareROEPercent(
                    pnl: pnl, margin: live.displayMargin),
                pnl: pnl, entryPrice: live.entryPrice, exitPrice: mark,
                exitLabel: "标记价", quantity: live.quantity,
                margin: live.displayMargin, isClosed: false, date: Date(),
                username: appStore.current?.nickname
                    ?? appStore.current?.username ?? "TIDEX",
                avatarBase64: appStore.current?.avatarBase64))
        }
        .fullScreenCover(isPresented: $showTPSL) { TPSLSheet(position: live) }
        .sheet(isPresented: $showClose) { CloseSheet(position: live) }
        .sheet(isPresented: $showMore) { PositionMoreSheet(position: live) }
        .confirmationDialog("一键反手？全平后反向开同保证金同杠杆",
                            isPresented: $showReverseConfirm,
                            titleVisibility: .visible) {
            Button("确认反手", role: .destructive) {
                cardMessage = appStore.reversePosition(id: live.id,
                                                      markPrice: mark)
                Haptics.tap()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("\(live.symbol) 现价 \(Fmt.price(mark))，两边收吃单手续费")
        }
        .sheet(isPresented: $showAdd) {
            VStack(alignment: .leading, spacing: 14) {
                Text("加仓 \(live.symbol) \(live.isLong ? "多" : "空")")
                    .font(.system(size: 14.0, weight: .bold))
                Text("标记价 \(Fmt.price(mark)) · 合约可用 \(Fmt.money(appStore.current?.contractCash ?? 0)) USDT")
                    .font(UI.small).foregroundStyle(.secondary)
                MarginPercentField(title: "保证金", placeholder: "USDT",
                                   text: $addMarginText,
                                   available: appStore.current?.contractCash ?? 0)
                if let cardMessage {
                    Text(L10n.t(cardMessage)).font(UI.smallBold).foregroundStyle(.red)
                }
                Button {
                    if let amount: Double = Double(addMarginText), amount > 0 {
                        cardMessage = appStore.addToPosition(
                            id: live.id, margin: amount, price: mark)
                        if cardMessage == nil {
                            showAdd = false
                            addMarginText = ""
                            Haptics.success()
                        }
                    } else {
                        cardMessage = "先填加仓保证金"
                    }
                } label: {
                    Text("确认加仓").font(UI.bodyBold).foregroundStyle(.black)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Color.cyan,
                                    in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(PressableButtonStyle())
                Spacer()
            }
            .padding(18)
            .presentationBackground(Color.black)
            .presentationDetents([.fraction(0.55)])
            .presentationDragIndicator(.visible)
        }
    }

    private var trailingText: String {
        if let percent = live.trailingPercent {
            return "回撤 \(String(format: "%.2f", percent))%"
        }
        if let amount = live.trailingAmount {
            return "回撤 \(Fmt.money(amount)) USDT"
        }
        return "--"
    }

    private func cardButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.t(title)).font(UI.smallBold).noWrap()
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(Color.primary.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 9))
                .foregroundStyle(.primary)
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func cell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.t(title)).font(.caption2).foregroundStyle(.secondary).noWrap()
            Text(value)
                .font(.system(size: 12.0, weight: .semibold).monospacedDigit())
                .noWrap()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 平仓弹窗（滑块选比例）

struct CloseSheet: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @Environment(\.dismiss) private var dismiss
    var position: ContractPosition
    @State private var percent: Double = 100
    @State private var message: String? = nil
    @State private var showConfirm = false
    @State private var noteText = ""
    @ObservedObject private var futures = FuturesStore.shared
    private var live: ContractPosition {
        appStore.current?.contractPositions.first(where: { $0.id == position.id })
            ?? position
    }
    private var mark: Double {
        futures.markInfo(for: live.symbol)?.markPrice
            ?? market.prices[live.symbol] ?? live.entryPrice
    }
    private var closeQty: Double { live.quantity * percent / 100.0 }
    private var estPnl: Double {
        let pnl: Double = TradingEngine.contractPnL(
            isLong: live.isLong, entryPrice: live.entryPrice,
            markPrice: mark, quantity: closeQty)
        let fee: Double = closeQty * mark
            * (appStore.current?.contractTakerRate ?? 0.0005)
        return pnl - fee
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("平仓 \(live.symbol) \(live.isLong ? "多" : "空")")
                .font(.system(size: 14.0, weight: .bold))
            HStack {
                Text("标记价 \(Fmt.price(mark))").font(UI.numSmall)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(percent))%").font(UI.num).foregroundStyle(.cyan)
            }
            PercentSlider(value: $percent)
            PercentQuickButtons(value: $percent)
            HStack(spacing: 6) {
                Text("平仓笔记").font(UI.small).foregroundStyle(.secondary)
                TextField("可选，复盘时看", text: $noteText)
                    .multilineTextAlignment(.trailing)
                    .font(UI.small)
            }
            .padding(.horizontal, 10).padding(.vertical, 10)
            .background(Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 9))
            Text("平仓数量 \(Fmt.qty(closeQty)) · 预计盈亏 \(estPnl >= 0 ? "+" : "")\(Fmt.money(estPnl)) USDT（扣平仓手续费）")
                .font(UI.small).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let message {
                Text(L10n.t(message)).font(UI.smallBold).foregroundStyle(.red)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            Button {
                if appStore.current?.confirmClose == true { showConfirm = true }
                else { doClose() }
            } label: {
                Text("确认平仓").font(UI.bodyBold)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(Color.cyan, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(PressableButtonStyle())
            Spacer()
        }
        .padding(18)
        .presentationBackground(Color.black)
        .presentationDetents([.fraction(0.45)])
        .presentationDragIndicator(.visible)
        .confirmationDialog("确认平仓 \(Int(percent))%？",
                            isPresented: $showConfirm, titleVisibility: .visible) {
            Button("确认平仓", role: .destructive) { doClose() }
            Button("取消", role: .cancel) {}
        }
    }

    private func doClose() {
        let error = appStore.closePosition(
            id: live.id, fraction: percent / 100.0, markPrice: mark,
            // 盘口只在详情页正是这个币时才传，别的币的盘口会把平仓价算错位
            book: market.detailSymbol == live.symbol
                ? (live.isLong ? market.bids : market.asks) : [],
            note: noteText.trimmingCharacters(in: .whitespaces).isEmpty
                ? nil : noteText)
        if let error { message = error; Haptics.error() }
        else { Haptics.success(); dismiss() }
    }
}

// MARK: - 更多（追加保证金 / 自动加仓）

struct PositionMoreSheet: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @Environment(\.dismiss) private var dismiss
    var position: ContractPosition
    @State private var addText = ""
    @State private var autoPriceText = ""
    @State private var autoMarginText = ""
    @State private var autoPercentText = ""
    @State private var message: String? = nil
    @State private var trailingPercentText = ""
    @State private var trailingAmountText = ""
    @State private var noteText = ""
    @State private var condTriggerText = ""
    @State private var condLimitText = ""
    @ObservedObject private var futures = FuturesStore.shared
    private var available: Double { appStore.current?.contractCash ?? 0 }
    private var mark: Double {
        futures.markInfo(for: position.symbol)?.markPrice
            ?? market.prices[position.symbol] ?? position.entryPrice
    }
    private var live: ContractPosition {
        appStore.current?.contractPositions.first(where: { $0.id == position.id }) ?? position
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("更多 · \(position.symbol)")
                    .font(.system(size: 14.0, weight: .bold))
                VStack(alignment: .leading, spacing: 8) {
                    Text("追加保证金").font(UI.bodyBold)
                    Text("合约可用 \(Fmt.money(available)) USDT")
                        .font(UI.small).foregroundStyle(.secondary)
                    Text("\(live.marginMode == .cross ? "强平价(预估)" : "强平价") \(Fmt.price(appStore.estimatedLiquidationPrice(position: live, prices: futures.mergedPrices(spot: market.prices)))) · 当前保证金 \(Fmt.money(live.displayMargin)) USDT")
                        .font(UI.small).foregroundStyle(.secondary)
                    MarginPercentField(title: "金额 USDT", placeholder: "",
                                       text: $addText, available: available)
                    Button("确定追加") {
                        if let amount: Double = Double(addText), amount > 0 {
                            if let error = appStore.addMargin(id: position.id, amount: amount) {
                                message = error
                            } else {
                                let updated = appStore.current?.contractPositions
                                    .first(where: { $0.id == position.id }) ?? live
                                let liq: Double = appStore.estimatedLiquidationPrice(
                                    position: updated,
                                    prices: futures.mergedPrices(spot: market.prices))
                                message = "已追加保证金，新强平价 \(Fmt.price(liq))"
                                addText = ""
                            }
                        } else { message = "先填追加金额" }
                    }
                    .font(UI.bodyBold).foregroundStyle(.cyan)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("自动加仓").font(UI.bodyBold)
                    if let trigger = live.autoAddTriggerPrice {
                        HStack {
                            Text("已设：\(Fmt.price(trigger)) 触发")
                                .font(UI.small).foregroundStyle(.cyan)
                            Spacer()
                            Button("取消自动加仓") {
                                appStore.cancelAutoAdd(id: position.id)
                                message = "自动加仓已取消"
                            }
                            .font(UI.smallBold).foregroundStyle(.red)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .contentShape(Rectangle())
                        }
                    }
                    field("触发价", text: $autoPriceText)
                    field("加仓保证金 USDT", text: $autoMarginText)
                    field("或按合约可用 %", text: $autoPercentText)
                    Button("保存自动加仓") {
                        let current = live
                        appStore.setTakeProfitStopLoss(
                            id: position.id,
                            takeProfit: current.takeProfit,
                            stopLoss: current.stopLoss,
                            takeProfitAmount: current.takeProfitAmount,
                            takeProfitPercent: current.takeProfitPercent,
                            stopLossAmount: current.stopLossAmount,
                            stopLossPercent: current.stopLossPercent,
                            autoAddTriggerPrice: Double(autoPriceText),
                            autoAddMargin: Double(autoMarginText),
                            autoAddPercent: Double(autoPercentText),
                            markPrice: mark,
                            takeProfitCloseFraction: current.takeProfitCloseFraction,
                            stopLossCloseFraction: current.stopLossCloseFraction,
                            takeProfitTranches: current.takeProfitTranches)
                        message = Double(autoPriceText) == nil
                            ? "先填触发价" : "自动加仓已保存"
                    }
                    .font(UI.bodyBold).foregroundStyle(.cyan)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("追踪止损").font(UI.bodyBold)
                    Text("从最有利价回撤达到设定就平仓，在线和离线都补算")
                        .font(UI.small).foregroundStyle(.secondary)
                    field("回撤 %（如 2）", text: $trailingPercentText)
                    field("或回撤金额 USDT", text: $trailingAmountText)
                    HStack(spacing: 12) {
                        Button("保存追踪止损") {
                            let percent: Double? = Double(trailingPercentText)
                            let amount: Double? = Double(trailingAmountText)
                            if percent == nil && amount == nil {
                                message = "填回撤 % 或金额"
                            } else {
                                appStore.setTrailingStop(
                                    id: position.id, percent: percent,
                                    amount: amount, markPrice: mark)
                                message = "追踪止损已保存"
                            }
                        }
                        .font(UI.bodyBold).foregroundStyle(.cyan)
                        Button("取消追踪") {
                            appStore.setTrailingStop(
                                id: position.id, percent: nil, amount: nil,
                                markPrice: mark)
                            trailingPercentText = ""
                            trailingAmountText = ""
                            message = "追踪止损已取消"
                        }
                        .font(UI.bodyBold).foregroundStyle(.red)
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("条件平仓").font(UI.bodyBold)
                    field("触发价", text: $condTriggerText)
                    field("限价（可选，空=市价）", text: $condLimitText)
                    Button("挂条件平仓") {
                        guard let trigger: Double = Double(condTriggerText),
                              trigger > 0 else {
                            message = "先填触发价"
                            return
                        }
                        let order = ConditionalOrder(
                            symbol: position.symbol, isClose: true,
                            isLong: position.isLong,
                            leverage: position.leverage,
                            marginMode: position.marginMode,
                            triggerPrice: trigger,
                            triggerAbove: mark > 0 ? trigger >= mark : position.isLong,
                            limitPrice: Double(condLimitText),
                            closeFraction: 1, positionID: position.id)
                        message = appStore.addConditionalOrder(order)
                            ?? "条件平仓已挂"
                    }
                    .font(UI.bodyBold).foregroundStyle(.cyan)
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("开仓笔记").font(UI.bodyBold)
                    TextField("为什么开这单（本地保存）", text: $noteText)
                        .font(UI.small)
                        .padding(.horizontal, 10).padding(.vertical, 10)
                        .background(Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 9))
                    Button("保存笔记") {
                        appStore.setPositionNote(id: position.id, note: noteText)
                        message = "笔记已保存"
                    }
                    .font(UI.bodyBold).foregroundStyle(.cyan)
                }
                if let message {
                    Text(L10n.t(message)).font(UI.smallBold).foregroundStyle(.orange)
                }
                Spacer(minLength: 20)
            }
            .padding(18)
        }
        .presentationBackground(Color.black)
        .presentationDetents([.fraction(0.75)])
        .presentationDragIndicator(.visible)
        .onAppear {
            autoPriceText = live.autoAddTriggerPrice.map { Fmt.price($0) } ?? ""
            autoMarginText = live.autoAddMargin.map { Fmt.money($0) } ?? ""
            autoPercentText = live.autoAddPercent.map { Fmt.money($0) } ?? ""
            trailingPercentText = live.trailingPercent.map {
                String(format: "%.2f", $0)
            } ?? ""
            trailingAmountText = live.trailingAmount.map { Fmt.money($0) } ?? ""
            noteText = live.note ?? ""
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        HStack(spacing: 6) {
            Text(L10n.t(title)).font(UI.small).foregroundStyle(.secondary).noWrap()
            TextField("", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(UI.num)
        }
        .padding(.horizontal, 10).padding(.vertical, 10)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 9))
    }
}

struct ContractOrderRow: View {
    @EnvironmentObject var appStore: AppStore
    var order: ContractOrder
    var body: some View {
        HStack(spacing: 8) {
            CoinIconView(symbol: order.symbol, size: 26)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(order.symbol).font(UI.bodyBold).noWrap()
                    Text(order.isLong ? "限价开多" : "限价开空")
                        .font(UI.smallBold)
                        .foregroundStyle(order.isLong ? .green : .red).noWrap()
                    Text("\(Int(order.leverage))x · \(order.marginMode == .isolated ? "逐仓" : "全仓")")
                        .font(UI.small).foregroundStyle(.secondary).noWrap()
                }
                Text("限价 \(Fmt.price(order.limitPrice)) · 保证金 \(Fmt.money(order.margin)) · 冻结 \(Fmt.money(order.frozen))")
                    .font(UI.numSmall).foregroundStyle(.secondary).noWrap()
                OrderProgressView(status: order.status,
                                  filledQuantity: order.filledQuantity,
                                  totalQuantity: order.quantity ?? 0)
                Text(Fmt.day(order.createdAt)).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if order.status.isOpen {
                Button("撤单") {
                    appStore.cancelContractOrder(order.id)
                    Haptics.tap()
                }
                .font(UI.smallBold).foregroundStyle(.red)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .contentShape(Rectangle())
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.red.opacity(0.12), in: Capsule())
            } else {
                Text(L10n.t(order.status.label))
                    .font(UI.small).foregroundStyle(.secondary).noWrap()
            }
        }
        .padding(10)
        .solidCard()
    }
}

// MARK: - 现货/合约划转

struct TransferView: View {
    @EnvironmentObject var appStore: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var toContract = true
    @State private var amountText = ""
    @State private var message: String? = nil
    @State private var succeeded = false
    @FocusState private var amountFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                HStack(spacing: 8) {
                    directionButton("现货 → 合约", selected: toContract) {
                        toContract = true
                    }
                    directionButton("合约 → 现货", selected: !toContract) {
                        toContract = false
                    }
                }
                HStack {
                    Text("金额 USDT").foregroundStyle(.secondary)
                    Spacer()
                    TextField("0", text: $amountText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 16.0, weight: .bold).monospacedDigit())
                        .frame(width: 140)
                        .focused($amountFocused)
                }
                .padding(.horizontal, 14).padding(.vertical, 14)
                .background(Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 12))
                balanceRow("现货可用", appStore.current?.cash ?? 0)
                balanceRow("合约可用", appStore.current?.contractCash ?? 0)
                if let message {
                    HStack(spacing: 6) {
                        Image(systemName: succeeded
                              ? "checkmark.circle.fill"
                              : "exclamationmark.circle.fill")
                        Text(L10n.t(message)).font(.footnote.bold())
                        Spacer()
                    }
                    .foregroundStyle(succeeded ? .green : .red)
                }
                Button { confirm() } label: {
                    Text(succeeded ? "划转成功" : "确认划转")
                        .font(.system(size: 14.0, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(LinearGradient(
                            colors: [Theme.cyan,
                                     Color(red: 0.10, green: 0.45, blue: 0.98)],
                            startPoint: .leading, endPoint: .trailing),
                            in: RoundedRectangle(cornerRadius: 13))
                        .contentShape(RoundedRectangle(cornerRadius: 13))
                }
                .buttonStyle(PressableButtonStyle())
                .disabled(succeeded)
            }
            .padding(16)
            .solidCard(cornerRadius: 18)
            .padding(16)
        }
        // v1.8.0：不用 interactively 收键盘手势，它会吞确认按钮点击
        .scrollDismissesKeyboard(.never)
        .appBackground()
        .presentationDetents([.fraction(0.55)])
    }

    private var header: some View {
        HStack {
            Text("划转").font(.system(size: 15.0, weight: .bold))
            Spacer()
            // 关闭改无下划线图标（原来系统 toolbar 文字带下划线）
            Button { dismiss() } label: {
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

    private func confirm() {
        guard !succeeded else { return }
        amountFocused = false
        let error = appStore.transfer(toContract: toContract,
                                      amount: Double(amountText) ?? 0)
        if let error {
            message = error
            Haptics.error()
        } else {
            // 两边余额已由 appStore 更新并刷新显示，提示后自动关闭
            succeeded = true
            message = "划转成功，现货 \(Fmt.money(appStore.current?.cash ?? 0)) USDT · 合约 \(Fmt.money(appStore.current?.contractCash ?? 0)) USDT"
            Haptics.success()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                dismiss()
            }
        }
    }

    private func directionButton(_ title: String, selected: Bool,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.t(title)).font(UI.bodyBold).noWrap()
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(selected ? Theme.cyan.opacity(0.22)
                                     : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 11))
                .foregroundStyle(selected ? Theme.cyan : .secondary)
                .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func balanceRow(_ title: String, _ value: Double) -> some View {
        HStack {
            Text(L10n.t(title)).foregroundStyle(.secondary)
            Spacer()
            Text("\(Fmt.money(value)) USDT").font(UI.num).noWrap()
                .transaction { $0.animation = nil }
        }
    }
}

// MARK: - 止盈止损弹窗（主流交易所交互：开关卡片 + 触发价/收益率滑块双向联动）

struct TPSLSheet: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @Environment(\.dismiss) private var dismiss
    var position: ContractPosition

    @State private var tpOn = false
    @State private var slOn = false
    @State private var tpPriceText = ""
    @State private var slPriceText = ""
    @State private var tpPercent: Double = 0
    @State private var slPercent: Double = 0
    // 止盈/止损平仓数量各自独立，互不影响
    @State private var tpClosePercent: Double = 100
    @State private var slClosePercent: Double = 100
    @State private var tpAmountText = ""
    @State private var slAmountText = ""
    @State private var showAdvanced = false
    @State private var message: String? = nil
    @State private var syncing = false
    @State private var loaded = false
    // 分批止盈草稿：每档触发价 + 平仓比例，各档独立
    struct TrancheDraft: Identifiable {
        var id: UUID = UUID()
        var priceText: String = ""
        var percent: Double = 25
    }
    @State private var trancheOn = false
    @State private var tranches: [TrancheDraft] = []

    private var live: ContractPosition {
        appStore.current?.contractPositions.first(where: { $0.id == position.id }) ?? position
    }
    private var mark: Double {
        FuturesStore.shared.markInfo(for: position.symbol)?.markPrice
            ?? market.prices[position.symbol] ?? position.entryPrice
    }
    private var liq: Double {
        appStore.estimatedLiquidationPrice(
            position: live,
            prices: FuturesStore.shared.mergedPrices(spot: market.prices))
    }
    private var redUp: Bool { appStore.current?.redUp ?? true }

    /// 止损滑块上限：强平价对应的亏损率（不超过 100%）。
    private var slMaxPercent: Double {
        guard liq > 0, live.margin > 0 else { return 100.0 }
        let pnlAtLiq: Double = TradingEngine.contractPnL(
            isLong: live.isLong, entryPrice: live.entryPrice,
            markPrice: liq, quantity: live.quantity)
        let lossRate: Double = -pnlAtLiq / live.margin * 100.0
        return min(100.0, max(1.0, lossRate))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    statsRow
                    positionPill
                    card(isTP: true)
                    trancheSection
                    card(isTP: false)
                    advancedSection
                    Text("ⓘ 触发后将以市价平仓，实际成交价格以市场行情为准")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                    estimateSummary
                    if let message {
                        Text(L10n.t(message)).font(UI.smallBold).foregroundStyle(.red)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .contentShape(Rectangle())
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(16)
            }
            confirmBar
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { loadIfNeeded() }
    }


    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).contentShape(Rectangle())
            }.buttonStyle(PressableButtonStyle())
            Spacer()
            Text("止盈止损").font(.system(size: 19, weight: .bold))
            Spacer()
            Image(systemName: "questionmark.circle").font(.system(size: 19))
                .foregroundStyle(.white).frame(width: 40, height: 40)
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white).frame(width: 32, height: 40)
        }.padding(.horizontal, 8)
    }
    private var baseCoin: String {
        position.symbol.hasSuffix("USDT") ? String(position.symbol.dropLast(4)) : position.symbol
    }
    private var changePercent: Double { market.tickers[position.symbol]?.changePercent ?? 0 }
    private var unrealized: Double {
        TradingEngine.contractPnL(isLong: live.isLong, entryPrice: live.entryPrice,
                                  markPrice: mark, quantity: live.quantity)
    }
    private var statsRow: some View {
        HStack(spacing: 0) {
            statCell("最新价", Fmt.price(mark))
            statCell("标记价格", Fmt.price(mark))
            statCell("持仓均价", Fmt.price(live.entryPrice))
            VStack(alignment: .trailing, spacing: 3) {
                Text("未实现盈亏").font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryText).noWrap()
                Text("\(unrealized >= 0 ? "+" : "-")\(Fmt.money(abs(unrealized))) USDT")
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(unrealized >= 0 ? Theme.cyan : .red).noWrap()
            }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border, lineWidth: 1))
    }
    private func statCell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.secondaryText).noWrap()
            Text(value).font(.system(size: 14, weight: .semibold, design: .monospaced)).noWrap()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var positionPill: some View {
        HStack(spacing: 10) {
            Text(live.isLong ? "▲ 多头持仓" : "▼ 空头持仓")
                .font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.cyan)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Theme.cyan.opacity(0.16), in: RoundedRectangle(cornerRadius: 7))
            Text("\(Fmt.qty(live.quantity)) \(baseCoin)")
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
            Text("\(Fmt.money(live.quantity * mark)) USDT")
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.secondaryText).noWrap()
            Spacer()
            Text(live.marginMode == .cross ? "全仓" : "逐仓")
                .font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.secondaryText)
        }
    }
    private func estimateValue(isTP: Bool) -> Double? {
        let text: String = isTP ? tpPriceText : slPriceText
        guard let trigger: Double = Double(text), trigger > 0 else { return nil }
        let closePercent: Double = isTP ? tpClosePercent : slClosePercent
        return TradingEngine.tpslEstimate(isLong: live.isLong, entryPrice: live.entryPrice,
            triggerPrice: trigger, quantity: live.quantity, margin: live.margin,
            closeFraction: closePercent / 100.0,
            takerRate: appStore.current?.contractTakerRate ?? 0.0005).net
    }
    private var estimateSummary: some View {
        VStack(spacing: 0) {
            HStack {
                Text("预估止盈收益").font(.system(size: 14)); Spacer()
                Text(estimateValue(isTP: true).map { "\($0 >= 0 ? "+" : "-")\(Fmt.money(abs($0))) USDT" } ?? "--")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.cyan)
            }.padding(.horizontal, 14).padding(.vertical, 13)
            Divider()
            HStack {
                Text("预估止损亏损").font(.system(size: 14)); Spacer()
                Text(estimateValue(isTP: false).map { "\($0 >= 0 ? "+" : "-")\(Fmt.money(abs($0))) USDT" } ?? "--")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
            }.padding(.horizontal, 14).padding(.vertical, 13)
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border, lineWidth: 1))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                TidexWordmark(markSize: 30, fontSize: 27)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.price(mark))
                        .font(.system(size: 30, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.cyan).noWrap()
                    Text("\(changePercent >= 0 ? "+" : "")\(String(format: "%.2f", changePercent))% \(changePercent >= 0 ? "▲" : "▼")")
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.cyan)
                    Text("≈ $\(Fmt.price(mark))")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            HStack(spacing: 8) {
                CoinIconView(symbol: position.symbol, size: 30)
                Text("\(baseCoin)/USDT").font(.system(size: 26, weight: .bold)).noWrap()
                Text("永续").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.cyan)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .stroke(Theme.cyan.opacity(0.7), lineWidth: 1))
                Text(Fmt.leverage(live.leverage))
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
            }
        }
    }

    private func headCell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(L10n.t(title)).font(.caption2).foregroundStyle(.secondary).noWrap()
            Text(value).font(UI.numSmall).noWrap()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func card(isTP: Bool) -> some View {
        let on: Binding<Bool> = isTP ? $tpOn : $slOn
        let percent: Binding<Double> = isTP ? $tpPercent : $slPercent
        let priceText: Binding<String> = isTP ? $tpPriceText : $slPriceText
        let maxPercent: Double = isTP ? 500.0 : slMaxPercent
        let quick: [Double] = [5, 10, 25, 50, 100]
        let title: String = isTP ? "止盈" : "止损"
        let accent: Color = isTP ? Theme.up(redUp: redUp) : Theme.down(redUp: redUp)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                Image(systemName: isTP ? "arrow.up.to.line.square" : "arrow.down.to.line.square")
                    .font(.system(size: 24)).foregroundStyle(Theme.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 19, weight: .bold))
                    Text(isTP ? "Take Profit · 达到目标价自动平仓" : "Stop Loss · 触发后自动止损离场")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondaryText).noWrap()
                }
                Spacer()
                Toggle("", isOn: on).labelsHidden().tint(Theme.cyan)
            }
            if on.wrappedValue {
                HStack(spacing: 6) {
                    Text("触发价格").font(.system(size: 14)).noWrap()
                    TextField("0.0", text: priceText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(UI.num)
                        .onChange(of: priceText.wrappedValue) { _, v in
                            priceChanged(isTP: isTP, text: v)
                        }
                }
                .padding(.horizontal, 10).padding(.vertical, 9)
                .background(Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 9))
                HStack {
                    Text(isTP ? "收益率" : "亏损率").font(UI.small)
                        .foregroundStyle(.secondary).noWrap()
                    Spacer()
                    Text("\(String(format: "%.0f", percent.wrappedValue))%")
                        .font(UI.num).foregroundStyle(accent).noWrap()
                }
                Slider(value: percent, in: 0...maxPercent, step: 1)
                    .tint(accent)
                    .onChange(of: percent.wrappedValue) { _, v in
                        percentChanged(isTP: isTP, percent: v)
                    }
                HStack(spacing: 4) {
                    ForEach(quick, id: \.self) { value in
                        PercentQuickButton(
                            value: value,
                            selected: percent.wrappedValue == value,
                            accent: accent) {
                            percent.wrappedValue = min(value, maxPercent)
                        }
                        .disabled(!isTP && value > maxPercent)
                        .opacity(!isTP && value > maxPercent ? 0.4 : 1)
                    }
                }
                Text(estimateText(isTP: isTP))
                    .font(UI.smallBold).foregroundStyle(accent)
                    .fixedSize(horizontal: false, vertical: true)
                if !isTP {
                    Text("止损价不能越过强平价，滑块上限 \(String(format: "%.0f", slMaxPercent))%")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                closeQtyRow(isTP: isTP)
            }
        }
        .padding(12)
        .solidCard()
    }

    private func estimateText(isTP: Bool) -> String {
        let priceText: String = isTP ? tpPriceText : slPriceText
        guard let trigger: Double = Double(priceText), trigger > 0 else {
            return "填触发价或拖滑块，这里显示预计盈亏"
        }
        let closePercent: Double = isTP ? tpClosePercent : slClosePercent
        let estimate = TradingEngine.tpslEstimate(
            isLong: live.isLong, entryPrice: live.entryPrice,
            triggerPrice: trigger, quantity: live.quantity,
            margin: live.margin, closeFraction: closePercent / 100.0,
            takerRate: appStore.current?.contractTakerRate ?? 0.0005)
        let net: Double = estimate.net
        let word: String = net >= 0 ? "盈利" : "亏损"
        return "触发预计\(word) \(net >= 0 ? "+" : "-")\(Fmt.money(abs(net))) USDT（平 \(Int(closePercent))%，这部分收益率 \(estimate.closedROEPercent >= 0 ? "+" : "-")\(String(format: "%.2f", abs(estimate.closedROEPercent)))%，占全部保证金 \(estimate.totalROEPercent >= 0 ? "+" : "-")\(String(format: "%.2f", abs(estimate.totalROEPercent)))%，已扣平仓手续费）"
    }

    /// 单侧平仓数量：止盈、止损各一份，改一边不影响另一边。
    private func closeQtyRow(isTP: Bool) -> some View {
        let percent: Binding<Double> = isTP ? $tpClosePercent : $slClosePercent
        let accent: Color = isTP ? Theme.up(redUp: redUp) : Theme.down(redUp: redUp)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(isTP ? "止盈平仓数量" : "止损平仓数量").font(UI.bodyBold)
                Spacer()
                Text("\(Int(percent.wrappedValue))%").font(UI.num)
                    .foregroundStyle(accent).noWrap()
            }
            Slider(value: percent, in: 1...100, step: 1)
                .tint(accent)
                .onChange(of: percent.wrappedValue) { _, _ in Haptics.sliderTick() }
            HStack(spacing: 4) {
                ForEach([25.0, 50.0, 75.0, 100.0], id: \.self) { value in
                    PercentQuickButton(value: value,
                                       selected: percent.wrappedValue == value,
                                       accent: accent) {
                        percent.wrappedValue = value
                    }
                }
            }
            Text(isTP ? "止盈触发只平这个比例，剩下的仓位和止损还在"
                      : "止损触发只平这个比例，100% 就是全部离场")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 2)
    }

    /// 分批止盈：多档触发价 + 各档平仓比例独立，合计不超过 100%。
    /// 与上面单档止盈共存：分批先平一部分，单档是最终止盈。
    private var trancheSection: some View {
        let accent: Color = Theme.up(redUp: redUp)
        let totalPercent: Double = tranches.reduce(0) { $0 + $1.percent }
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("分批止盈").font(UI.bodyBold)
                Text("多档触发价·比例独立").font(UI.small)
                    .foregroundStyle(.secondary)
                Spacer()
                Toggle("", isOn: $trancheOn).labelsHidden().tint(.cyan)
            }
            if trancheOn {
                ForEach($tranches) { $draft in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text("触发价").font(UI.small)
                                .foregroundStyle(.secondary).noWrap()
                            TextField("价格", text: $draft.priceText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(UI.numSmall)
                            Button {
                                tranches.removeAll { $0.id == draft.id }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.red)
                            }
                        }
                        HStack(spacing: 6) {
                            Text("平仓 \(Int(draft.percent.rounded()))%")
                                .font(UI.small).noWrap()
                            PercentSlider(value: $draft.percent)
                        }
                        if let price: Double = Double(draft.priceText),
                           price > 0 {
                            let estimate = TradingEngine.tpslEstimate(
                                isLong: live.isLong,
                                entryPrice: live.entryPrice,
                                triggerPrice: price,
                                quantity: live.quantity, margin: live.margin,
                                closeFraction: draft.percent / 100.0,
                                takerRate: appStore.current?
                                    .contractTakerRate ?? 0.0005)
                            Text("触发预计 \(estimate.net >= 0 ? "赚" : "亏") \(Fmt.money(abs(estimate.net))) U")
                                .font(UI.smallBold)
                                .foregroundStyle(estimate.net >= 0
                                                 ? accent : .red)
                        }
                    }
                    .padding(8)
                    .background(Color.primary.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: 8))
                }
                HStack {
                    if tranches.count < 5 {
                        Button("加一档") {
                            tranches.append(TrancheDraft())
                        }
                        .font(UI.smallBold).foregroundStyle(.cyan)
                    }
                    Spacer()
                    Text("合计平仓 \(Int(totalPercent.rounded()))%")
                        .font(UI.smallBold)
                        .foregroundStyle(totalPercent > 100 ? .red
                                         : .secondary)
                }
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 14))
        .onChange(of: trancheOn) { _, on in
            if on && tranches.isEmpty {
                tranches = [TrancheDraft(percent: 50),
                            TrancheDraft(percent: 50)]
            }
        }
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                showAdvanced.toggle()
            } label: {
                HStack {
                    Text("高级设置（按金额）").font(UI.bodyBold)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: showAdvanced ? "chevron.up" : "chevron.down")
                        .font(UI.smallBold).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(PressableButtonStyle())
            if showAdvanced {
                HStack(spacing: 6) {
                    Text("利润达到").font(UI.small).foregroundStyle(.secondary).noWrap()
                    TextField("USDT 止盈", text: $tpAmountText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).font(UI.num)
                }
                .padding(.horizontal, 10).padding(.vertical, 9)
                .background(Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 9))
                HStack(spacing: 6) {
                    Text("亏损达到").font(UI.small).foregroundStyle(.secondary).noWrap()
                    TextField("USDT 止损", text: $slAmountText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).font(UI.num)
                }
                .padding(.horizontal, 10).padding(.vertical, 9)
                .background(Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 9))
                Text("金额和上面的价格/收益率任一达到都会触发。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .solidCard()
    }

    private var confirmBar: some View {
        VStack(spacing: 0) {
            Divider()
            Button { confirm() } label: {
                Text("确认设置").font(.system(size: 17.0, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(LinearGradient(colors: [Theme.cyan, Color(red: 0.0, green: 0.85, blue: 0.75)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(RoundedRectangle(cornerRadius: 11))
            }
            .buttonStyle(PressableButtonStyle())
            .padding(.horizontal, UI.pageMargin)
            .padding(.vertical, 10)
        }
        .background(.ultraThinMaterial)
    }

    // MARK: 联动

    private func percentChanged(isTP: Bool, percent: Double) {
        Haptics.sliderTick()
        if syncing { syncing = false; return }
        guard percent > 0 else { return }
        let price: Double = TradingEngine.roeTriggerPrice(
            isLong: live.isLong, isTakeProfit: isTP,
            entryPrice: live.entryPrice, quantity: live.quantity,
            margin: live.margin, percent: percent)
        guard price > 0 else { return }
        syncing = true
        if isTP { tpPriceText = Fmt.price(price) } else { slPriceText = Fmt.price(price) }
    }

    private func priceChanged(isTP: Bool, text: String) {
        if syncing { syncing = false; return }
        guard let price: Double = Double(text), price > 0, live.margin > 0 else { return }
        let pnl: Double = TradingEngine.contractPnL(
            isLong: live.isLong, entryPrice: live.entryPrice,
            markPrice: price, quantity: live.quantity)
        let rate: Double = abs(pnl) / live.margin * 100.0
        let capped: Double = isTP ? min(rate, 500.0) : min(rate, slMaxPercent)
        syncing = true
        if isTP { tpPercent = capped.rounded() } else { slPercent = capped.rounded() }
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        let p = live
        tpOn = p.takeProfit != nil || p.takeProfitAmount != nil || p.takeProfitPercent != nil
        if let saved = p.takeProfitTranches, !saved.isEmpty {
            trancheOn = true
            tranches = saved.map {
                TrancheDraft(priceText: Fmt.price($0.price),
                             percent: min(100.0, max(1.0, $0.closePercent)))
            }
        }
        slOn = p.stopLoss != nil || p.stopLossAmount != nil || p.stopLossPercent != nil
        tpPriceText = p.takeProfit.map { Fmt.price($0) } ?? ""
        slPriceText = p.stopLoss.map { Fmt.price($0) } ?? ""
        tpAmountText = p.takeProfitAmount.map { Fmt.money($0) } ?? ""
        slAmountText = p.stopLossAmount.map { Fmt.money($0) } ?? ""
        if let percent = p.takeProfitPercent {
            tpPercent = min(percent, 500.0)
        } else if let price = p.takeProfit {
            syncing = false
            priceChanged(isTP: true, text: Fmt.price(price))
        }
        if let percent = p.stopLossPercent {
            slPercent = min(percent, slMaxPercent)
        } else if let price = p.stopLoss {
            syncing = false
            priceChanged(isTP: false, text: Fmt.price(price))
        }
        // 老数据没存比例（nil）= 100% 全部平；两侧分别读，互不串
        tpClosePercent = min(100.0, max(1.0,
            (p.takeProfitCloseFraction ?? 1.0) * 100.0))
        slClosePercent = min(100.0, max(1.0,
            (p.stopLossCloseFraction ?? 1.0) * 100.0))
        if tpPriceText.isEmpty && tpPercent > 0 {
            percentChanged(isTP: true, percent: tpPercent)
        }
        if slPriceText.isEmpty && slPercent > 0 {
            percentChanged(isTP: false, percent: slPercent)
        }
    }

    private func confirm() {
        message = nil
        var builtTranches: [TakeProfitTranche]? = nil
        if trancheOn {
            var built: [TakeProfitTranche] = []
            var total: Double = 0
            for draft in tranches {
                guard let price: Double = Double(draft.priceText),
                      price > 0 else {
                    message = "分批止盈每档都要填触发价"
                    Haptics.error(); return
                }
                if mark > 0 {
                    let immediate: Bool = live.isLong ? price <= mark
                                                      : price >= mark
                    if immediate {
                        message = "分批止盈有触发价会立即触发，改到现价\(live.isLong ? "上方" : "下方")"
                        Haptics.error(); return
                    }
                }
                total += draft.percent
                built.append(TakeProfitTranche(
                    price: price,
                    closeQuantity: live.quantity * draft.percent / 100.0,
                    closePercent: draft.percent))
            }
            if built.isEmpty {
                message = "分批止盈至少一档"
                Haptics.error(); return
            }
            if total > 100.5 {
                message = "分批止盈合计 \(Int(total.rounded()))% 超过 100%"
                Haptics.error(); return
            }
            built.sort { live.isLong ? $0.price < $1.price
                                     : $0.price > $1.price }
            builtTranches = built
        }
        // 分批止盈和单档止盈共存：分批先平一部分，
        // 单档是最终止盈，触发时平掉剩余（按平仓比例）。
        let tpPrice: Double? = tpOn ? Double(tpPriceText) : nil
        let slPrice: Double? = slOn ? Double(slPriceText) : nil
        if tpOn && tpPrice == nil && Double(tpAmountText) == nil && tpPercent <= 0 {
            message = "止盈开了开关，要填触发价或拖滑块"
            Haptics.error(); return
        }
        if slOn && slPrice == nil && Double(slAmountText) == nil && slPercent <= 0 {
            message = "止损开了开关，要填触发价或拖滑块"
            Haptics.error(); return
        }
        if let tp = tpPrice, mark > 0 {
            let immediate: Bool = live.isLong ? tp <= mark : tp >= mark
            if immediate {
                message = "止盈价会立即触发，改到现价\(live.isLong ? "上方" : "下方")"
                Haptics.error(); return
            }
        }
        if let sl = slPrice, mark > 0 {
            let immediate: Bool = live.isLong ? sl >= mark : sl <= mark
            if immediate {
                message = "止损价会立即触发，改到现价\(live.isLong ? "下方" : "上方")"
                Haptics.error(); return
            }
            if liq > 0 {
                let beyond: Bool = live.isLong ? sl <= liq : sl >= liq
                if beyond {
                    message = "止损价不能越过强平价 \(Fmt.price(liq))"
                    Haptics.error(); return
                }
            }
        }
        appStore.setTakeProfitStopLoss(
            id: position.id,
            takeProfit: tpPrice,
            stopLoss: slPrice,
            takeProfitAmount: tpOn ? Double(tpAmountText) : nil,
            takeProfitPercent: tpOn && tpPercent > 0 ? tpPercent : nil,
            stopLossAmount: slOn ? Double(slAmountText) : nil,
            stopLossPercent: slOn && slPercent > 0 ? slPercent : nil,
            autoAddTriggerPrice: live.autoAddTriggerPrice,
            autoAddMargin: live.autoAddMargin,
            autoAddPercent: live.autoAddPercent,
            markPrice: mark,
            takeProfitCloseFraction: tpOn ? tpClosePercent / 100.0 : nil,
            stopLossCloseFraction: slOn ? slClosePercent / 100.0 : nil,
            takeProfitTranches: builtTranches)
        Haptics.success()
        dismiss()
    }
}

// MARK: - 仓位计算器（最大亏损 + 止损价 -> 数量/保证金/杠杆建议）

struct PositionCalculatorView: View {
    @EnvironmentObject var appStore: AppStore
    @Environment(\.dismiss) private var dismiss
    var isLong: Bool
    var entryPrice: Double
    var available: Double
    var onApply: (TradingEngine.PositionSize, Double) -> Void
    @State private var maxLossText = ""
    @State private var stopText = ""
    @State private var leverage: Double = 10
    @State private var message: String? = nil

    private var result: TradingEngine.PositionSize? {
        guard let maxLoss: Double = Double(maxLossText),
              let stop: Double = Double(stopText) else { return nil }
        return TradingEngine.positionSize(
            maxLoss: maxLoss, entryPrice: entryPrice, stopPrice: stop,
            leverage: leverage,
            takerRate: appStore.current?.contractTakerRate ?? 0.0005,
            available: available)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("仓位计算器 · \(isLong ? "开多" : "开空")")
                    .font(.system(size: 14.0, weight: .bold))
                Text("开仓价 \(Fmt.price(entryPrice)) · 合约可用 \(Fmt.money(available)) USDT")
                    .font(UI.small).foregroundStyle(.secondary)
                field("最大亏损 USDT", text: $maxLossText)
                field("止损价", text: $stopText)
                HStack {
                    Text("杠杆 \(Int(leverage))x").font(UI.body)
                    Slider(value: $leverage, in: 1...100, step: 1)
                        .tint(Theme.cyan)
                }
                if let result {
                    VStack(alignment: .leading, spacing: 6) {
                        row("数量", Fmt.qty(result.quantity))
                        row("仓位价值", "\(Fmt.money(result.notional)) USDT")
                        row("保证金", "\(Fmt.money(result.margin)) USDT")
                        row("建议杠杆", "\(Int(result.suggestedLeverage))x")
                        row("开平手续费预估", "\(Fmt.money(result.estimatedFee)) USDT")
                        Text("按最大亏损含开平吃单手续费反推；保证金超过可用时建议杠杆自动提高。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .solidCard(cornerRadius: 12)
                } else {
                    Text("填最大亏损和止损价（止损价不能等于开仓价）")
                        .font(UI.small).foregroundStyle(.secondary)
                }
                if let message {
                    Text(L10n.t(message)).font(UI.smallBold).foregroundStyle(.red)
                }
                Button {
                    guard let result else {
                        message = "先填最大亏损和止损价"
                        return
                    }
                    onApply(result, Double(stopText) ?? 0)
                    Haptics.success()
                    dismiss()
                } label: {
                    Text("一键填入下单区").font(UI.bodyBold).foregroundStyle(.black)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Color.cyan,
                                    in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(PressableButtonStyle())
                Spacer(minLength: 20)
            }
            .padding(18)
        }
        .bottomBarClearance()
        .presentationBackground(Color.black)
        .presentationDetents([.fraction(0.65)])
        .presentationDragIndicator(.visible)
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        HStack(spacing: 6) {
            Text(L10n.t(title)).font(UI.small).foregroundStyle(.secondary).noWrap()
            TextField("", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(UI.num)
        }
        .padding(.horizontal, 10).padding(.vertical, 10)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 9))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(L10n.t(title)).font(UI.small).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(UI.numSmall).noWrap()
        }
    }
}
