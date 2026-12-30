import SwiftUI

// MARK: - 订单（设计稿 05：持仓 / 当前委托 / 历史订单下划线标签）

struct OrdersView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @AppStorage("tidexTradeContract") private var tradeContract = false
    @State private var segment = 0 // 0 当前委托 1 历史 2 已成交 3 全部
    @State private var isContract = true
    @State private var search = ""
    @State private var typeFilter = "全部"
    @State private var timeFilter = "全部"
    @State private var selectedClosed: ClosedPosition? = nil
    @State private var selectedTrade: TradeRecord? = nil

    private var account: UserAccount? { appStore.current }
    private func timeOK(_ date: Date) -> Bool {
        switch timeFilter {
        case "今天": return Calendar.current.isDateInToday(date)
        case "7天": return date >= Date().addingTimeInterval(-7 * 24 * 3600)
        case "30天": return date >= Date().addingTimeInterval(-30 * 24 * 3600)
        default: return true
        }
    }
    private func symbolOK(_ symbol: String) -> Bool {
        search.isEmpty || CoinAlias.matches(
            symbol: symbol, query: search,
            custom: account?.customNames ?? [:])
    }
    private func typeOK(_ text: String) -> Bool {
        typeFilter == "全部" || text.contains(typeFilter)
    }
    private var openOrders: [SpotOrder] {
        (account?.orders ?? []).filter { order in
            order.status.isOpen && symbolOK(order.symbol)
                && timeOK(order.createdAt)
                && typeOK(typeName(order) + (order.side == .buy ? "买入" : "卖出"))
        }
    }
    private var historyOrders: [SpotOrder] {
        (account?.orders ?? []).filter { order in
            !order.status.isOpen && symbolOK(order.symbol)
                && timeOK(order.createdAt)
                && typeOK(typeName(order) + (order.side == .buy ? "买入" : "卖出"))
        }
    }
    private func filteredTrades(_ trades: [TradeRecord]) -> [TradeRecord] {
        trades.filter { trade in
            symbolOK(trade.symbol) && timeOK(trade.time)
                && typeOK(trade.kind + (trade.side == .buy ? "买入多" : "卖出空"))
        }
    }
    private var openContractOrders: [ContractOrder] {
        (account?.contractOrders ?? []).filter { order in
            order.status.isOpen && symbolOK(order.symbol)
                && timeOK(order.createdAt)
                && typeOK("限价" + (order.isLong ? "多" : "空"))
        }
    }
    private var historyContractOrders: [ContractOrder] {
        (account?.contractOrders ?? []).filter { order in
            !order.status.isOpen && symbolOK(order.symbol)
                && timeOK(order.createdAt)
                && typeOK("限价" + (order.isLong ? "多" : "空"))
        }
    }
    private var filteredClosed: [ClosedPosition] {
        (account?.closedPositions ?? []).filter { closed in
            symbolOK(closed.symbol) && timeOK(closed.closedAt)
                && typeOK(closed.reason + (closed.isLong ? "多" : "空"))
        }
    }
    private var positions: [ContractPosition] {
        (account?.contractPositions ?? []).filter { symbolOK($0.symbol) }
    }
    private var holdingsList: [Holding] {
        Array((account?.holdings ?? [:]).values)
            .filter { $0.quantity > 0.00000001 && symbolOK($0.symbol) }
            .sorted { $0.symbol < $1.symbol }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                header
                tabRow
                filterRow
                ScrollView {
                    LazyVStack(spacing: 10) {
                        content
                    }
                    .padding(.horizontal, UI.pageMargin)
                    .padding(.bottom, 28)
                }
            }
            .padding(.top, 6)
            .bottomBarClearance()
            .appBackground()
            .navigationBarHidden(true)
            .sheet(item: $selectedClosed) { item in
                ClosedDetailView(closedID: item.id)
            }
            .sheet(item: $selectedTrade) { trade in
                TradeDetailView(trade: trade)
            }
        }
    }

    private var header: some View {
        HStack {
            Spacer(); Text("订单").font(.system(size: 17.0, weight: .bold)); Spacer()
            Spacer()
            NavigationLink {
                ReviewView()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 11.0, weight: .bold))
                    Text("复盘").font(UI.smallBold).noWrap()
                }
                .foregroundStyle(.cyan)
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(Theme.cyan.opacity(0.16), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(PressableButtonStyle())
            Button {
                segment = 1
                Haptics.tap()
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 16.0, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(PressableButtonStyle())
        }
        .padding(.horizontal, UI.pageMargin)
    }

    private var tabRow: some View {
        HStack(spacing: 10) {
            UnderlineTabs(titles: ["当前委托", "历史委托", "已成交", "全部"],
                          selected: Binding(get: { min(max(segment,0),3) }, set: { segment = $0 }))
            HStack(spacing: 14) {
                scopeButton("现货", selected: !isContract) { isContract = false }
                scopeButton("合约", selected: isContract) { isContract = true }
            }
        }
        .padding(.horizontal, UI.pageMargin)
    }

    private func scopeButton(_ title: String, selected: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.t(title))
                .font(.system(size: 12.0, weight: selected ? .bold : .regular))
                .noWrap()
                .foregroundStyle(selected ? Theme.cyan : .secondary)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var filterRow: some View {
        VStack(spacing: 8) {
            SearchField(text: $search)
            HStack(spacing: 18) {
            Menu {
                ForEach(["全部", "买入", "卖出", "多", "空", "市价", "限价",
                         "止盈", "止损", "强平"], id: \.self) { item in
                    Button(L10n.t(item)) { typeFilter = item }
                }
            } label: {
                filterPill("类型：\(typeFilter)")
            }
            Menu {
                ForEach(["全部", "今天", "7天", "30天"], id: \.self) { item in
                    Button(L10n.t(item)) { timeFilter = item }
                }
            } label: {
                filterPill(timeFilter)
            }
            Spacer()
            }
        }
        .padding(.horizontal, UI.pageMargin)
    }

    /// 筛选按钮无外层底色，只留文字+箭头，整块可点。
    private func filterPill(_ title: String) -> some View {
        HStack(spacing: 3) {
            Text(L10n.t(title)).font(UI.smallBold).noWrap()
            Image(systemName: "chevron.down")
                .font(.system(size: 9.0, weight: .bold))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4).padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var content: some View {
        if segment == 0 {
            openContent
            positionsContent
        } else if segment == 1 {
            historyContent
        } else if segment == 2 {
            historyContent
        } else {
            openContent
            historyContent
            positionsContent
        }
    }

    @ViewBuilder
    private var positionsContent: some View {
        if isContract {
            if positions.isEmpty {
                EmptyStateView(systemName: "chart.line.uptrend.xyaxis",
                               title: "暂无合约持仓",
                               subtitle: "去交易页开多或开空，持仓会显示在这里")
            }
            ForEach(positions) { position in
                PositionCardView(position: position)
            }
        } else {
            if holdingsList.isEmpty {
                EmptyStateView(systemName: "wallet.pass",
                               title: "暂无现货持仓",
                               subtitle: "去交易页买一点，持仓会显示在这里")
            }
            ForEach(holdingsList, id: \.symbol) { holding in
                holdingRow(holding)
            }
        }
    }

    @ViewBuilder
    private var openContent: some View {
        if isContract {
            if openContractOrders.isEmpty {
                EmptyStateView(systemName: "doc.text",
                               title: "没有合约挂单",
                               subtitle: "限价开仓委托会显示在这里")
            }
            ForEach(openContractOrders) { order in
                ContractOrderRow(order: order)
            }
        } else {
            if openOrders.isEmpty {
                EmptyStateView(systemName: "doc.text",
                               title: "没有挂单",
                               subtitle: "限价、止盈、止损委托会显示在这里")
            }
            ForEach(openOrders) { order in
                orderRow(order, cancellable: true)
            }
        }
    }

    @ViewBuilder
    private var historyContent: some View {
        if isContract {
            if filteredClosed.isEmpty && historyContractOrders.isEmpty
                && filteredTrades(account?.contractTrades ?? []).isEmpty {
                EmptyStateView(systemName: "clock.arrow.circlepath",
                               title: "暂无历史订单",
                               subtitle: "平仓和成交记录会显示在这里")
            }
            ForEach(filteredClosed) { closed in
                Button { selectedClosed = closed } label: {
                    closedRow(closed)
                }
                .buttonStyle(PressableButtonStyle())
            }
            ForEach(historyContractOrders) { order in
                ContractOrderRow(order: order)
            }
            ForEach(filteredTrades(account?.contractTrades ?? [])) { trade in
                Button { selectedTrade = trade } label: { tradeRow(trade) }
                    .buttonStyle(PressableButtonStyle())
            }
        } else {
            if historyOrders.isEmpty
                && filteredTrades(account?.trades ?? []).isEmpty {
                EmptyStateView(systemName: "clock.arrow.circlepath",
                               title: "暂无历史订单",
                               subtitle: "成交和撤单记录会显示在这里")
            }
            ForEach(historyOrders) { order in
                orderRow(order, cancellable: false)
            }
            ForEach(filteredTrades(account?.trades ?? [])) { trade in
                Button { selectedTrade = trade } label: { tradeRow(trade) }
                    .buttonStyle(PressableButtonStyle())
            }
        }
    }

    private func holdingRow(_ holding: Holding) -> some View {
        let price: Double = market.prices[holding.symbol] ?? holding.avgCost
        let value: Double = holding.quantity * price
        let pnl: Double = (price - holding.avgCost) * holding.quantity
        return HStack(spacing: 10) {
            // 点持仓币头像/名字，跳到该币现货交易页。
            Button {
                tradeContract = false
                market.jumpToTrade(symbol: holding.symbol)
                Haptics.tap()
            } label: {
                HStack(spacing: 10) {
                    CoinIconView(symbol: holding.symbol, size: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(holding.symbol).font(UI.bodyBold).noWrap()
                        Text("数量 \(Fmt.qty(holding.quantity)) · 均价 \(Fmt.price(holding.avgCost))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary).noWrap()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(Fmt.money(value)) USDT").font(UI.num).noWrap()
                Text("\(pnl >= 0 ? "+" : "")\(Fmt.money(pnl))")
                    .font(UI.numSmall)
                    .foregroundStyle(Theme.changeColor(
                        pnl, redUp: account?.redUp ?? true))
            }
        }
        .padding(13)
        .solidCard(cornerRadius: 14)
    }

    private func closedRow(_ closed: ClosedPosition) -> some View {
        let summary = TradingEngine.closedDisplaySummary(
            closed, allClosed: account?.closedPositions ?? [],
            openPositions: account?.contractPositions ?? [],
            contractTrades: account?.contractTrades ?? [])
        return HStack(spacing: 10) {
            CoinIconView(symbol: closed.symbol, size: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(closed.symbol).font(UI.bodyBold).noWrap()
                    Text(closed.isLong ? "多" : "空")
                        .font(.caption.bold())
                        .foregroundStyle(closed.isLong ? .red : .green)
                    Text("\(Int(closed.leverage))x · \(closed.reason)")
                        .font(.caption).foregroundStyle(.secondary).noWrap()
                }
                Text("开 \(Fmt.price(closed.entryPrice)) → 平 \(Fmt.price(summary.closePrice)) · 量 \(Fmt.qty(summary.quantity)) · 手续费 \(Fmt.money(closed.fee))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text(Fmt.day(closed.closedAt))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(summary.pnl >= 0 ? "+" : "")\(Fmt.money(summary.pnl))")
                    .font(UI.num)
                    .foregroundStyle(Theme.changeColor(
                        summary.pnl, redUp: account?.redUp ?? true))
                    .noWrap()
                if summary.isFinal {
                    Text("总共赚").font(.caption2.bold())
                        .foregroundStyle(Theme.cyan).noWrap()
                }
            }
        }
        .padding(13)
        .solidCard(cornerRadius: 14)
    }

    private func typeName(_ order: SpotOrder) -> String {
        switch order.type {
        case .market: return "市价"
        case .limit: return "限价"
        case .takeProfit: return "止盈"
        case .stopLoss: return "止损"
        }
    }

    private func orderRow(_ order: SpotOrder, cancellable: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            CoinIconView(symbol: order.symbol, size: 32)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(order.symbol).font(UI.bodyBold).noWrap()
                    Text(order.side == .buy ? "买入" : "卖出")
                        .font(.caption.bold())
                        .foregroundStyle(order.side == .buy ? .green : .red)
                    Text(typeName(order)).font(.caption)
                        .foregroundStyle(.secondary)
                    Text(L10n.t(order.status.label)).font(.caption.bold())
                        .foregroundStyle(order.status == .filled ? .green
                                         : order.status == .partialFilled ? .orange
                                         : order.status == .open ? Theme.cyan
                                         : .secondary)
                }
                Text("价格 \(Fmt.price(order.avgPrice ?? order.price)) · 数量 \(Fmt.qty(order.quantity))")
                    .font(UI.numSmall).foregroundStyle(.secondary)
                OrderProgressView(status: order.status,
                                  filledQuantity: order.filledQuantity,
                                  totalQuantity: order.quantity)
                if order.frozenUSDT > 0 {
                    Text("冻结 \(Fmt.money(order.frozenUSDT)) USDT")
                        .font(.caption).foregroundStyle(.orange)
                }
                if order.frozenQty > 0 {
                    Text("冻结 \(Fmt.qty(order.frozenQty)) 个币")
                        .font(.caption).foregroundStyle(.orange)
                }
                Text(Fmt.day(order.createdAt))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if cancellable {
                Button("撤单") {
                    appStore.cancelOrder(order.id)
                    Haptics.tap()
                }
                .font(UI.smallBold).foregroundStyle(.red)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Color.red.opacity(0.12), in: Capsule())
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 14)
    }

    private func tradeRow(_ trade: TradeRecord) -> some View {
        HStack(alignment: .top, spacing: 10) {
            CoinIconView(symbol: trade.symbol, size: 32)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(trade.symbol).font(UI.bodyBold).noWrap()
                    Text(trade.side == .buy ? "买入" : "卖出")
                        .font(.caption.bold())
                        .foregroundStyle(trade.side == .buy ? .green : .red)
                    Text(L10n.t(trade.kind)).font(.caption).foregroundStyle(.secondary)
                    Text("已成交").font(.caption).foregroundStyle(.cyan)
                }
                Text("价 \(Fmt.price(trade.price)) · 量 \(Fmt.qty(trade.quantity)) · 手续费 \(Fmt.money(trade.fee))")
                    .font(UI.numSmall).foregroundStyle(.secondary)
                if let realized = trade.realizedPnL {
                    Text("已实现盈亏 \(realized >= 0 ? "+" : "")\(Fmt.money(realized))")
                        .font(UI.numSmall)
                        .foregroundStyle(Theme.changeColor(
                            realized, redUp: account?.redUp ?? true))
                }
                Text(Fmt.day(trade.time))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(trade.side == .buy ? "-" : "+")\(Fmt.money(trade.total))")
                .font(UI.num).noWrap()
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 14)
    }
}

// MARK: - 资产（设计稿 06：总资产估值、曲线、现货/合约、持仓列表）

struct AssetsView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @State private var equityRange: EquityRange = .week
    @State private var hideAmounts = false
    @State private var scope = 0 // 0 现货 1 合约
    @State private var showTransfer = false

    private var account: UserAccount? { appStore.current }
    private var equity: Double { account?.equity(prices: FuturesStore.shared.mergedPrices(spot: market.prices)) ?? 0 }
    private var totalPnL: Double { equity - 10_000 }
    private var totalPct: Double { totalPnL / 100.0 }
    private var redUp: Bool { account?.redUp ?? true }
    private var holdingsList: [Holding] {
        Array((account?.holdings ?? [:]).values)
            .filter { $0.quantity > 0.00000001 }
            .sorted { $0.symbol < $1.symbol }
    }
    /// v2.0 资产占比：现货 USDT（含冻结）+ 各现货持仓市值 + 合约权益。
    private var allocationSlices: [TradingEngine.AllocationSlice] {
        guard let account else { return [] }
        var items: [(name: String, value: Double)] = [
            ("现货 USDT", account.cash + account.frozenUSDT),
            ("合约账户", account.contractEquity(
                prices: FuturesStore.shared.mergedPrices(spot: market.prices)))
        ]
        for holding in holdingsList {
            let price = market.prices[holding.symbol] ?? holding.avgCost
            items.append((CoinInfoStore.base(of: holding.symbol),
                          holding.quantity * price))
        }
        return TradingEngine.allocation(items)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    summaryCard
                    AllocationPieView(slices: allocationSlices,
                                      hideAmounts: hideAmounts)
                    actionRow
                    UnderlineTabs(titles: ["现货账户", "合约账户"], selected: $scope)
                    if scope == 0 {
                        spotList
                    } else {
                        contractList
                    }
                }
                .padding(.horizontal, UI.pageMargin)
                .padding(.top, 6)
                .padding(.bottom, 28)
            }
            .bottomBarClearance()
            .appBackground()
            .navigationBarHidden(true)
            .sheet(isPresented: $showTransfer) { TransferView() }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Spacer(); Text("资产").font(.system(size: 17.0, weight: .bold)); Spacer()
            Spacer()
            Button { hideAmounts.toggle() } label: {
                Image(systemName: hideAmounts ? "eye.slash" : "eye")
                    .font(.system(size: 16.0, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(PressableButtonStyle())
            NavigationLink {
                SettingsView()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 16.0, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(PressableButtonStyle())
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("总资产估值 (USDT)")
                .font(UI.small).foregroundStyle(.secondary)
            HStack(alignment: .center, spacing: 10) {
                Text(hideAmounts ? "••••••" : Fmt.money(equity))
                    .font(.system(size: 28, weight: .semibold).monospacedDigit())
                    .transaction { $0.animation = nil }
                    .noWrap()
                Spacer()
                ChangeBadge(text: hideAmounts ? "•••%" : Fmt.pct(totalPct), value: totalPnL,
                            redUp: redUp)
            }
            Text("总盈亏 \(hideAmounts ? "••••" : ((totalPnL >= 0 ? "+" : "") + Fmt.money(totalPnL))) USDT")
                .font(UI.numSmall)
                .foregroundStyle(Theme.changeColor(totalPnL, redUp: redUp))
            EquityChartView(
                points: equityPoints(in: account?.equityHistory ?? [],
                                     range: equityRange),
                redUp: redUp, range: equityRange, height: 128,
                hideAmounts: hideAmounts)
            EquityRangePicker(range: $equityRange)
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actionRow: some View {
        HStack(spacing: 12) {
            Button { showTransfer = true } label: {
                HStack(spacing: 7) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 13.0, weight: .bold))
                    Text("划转").font(.system(size: 14.0, weight: .bold))
                }
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(Theme.cyan, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(PressableButtonStyle())
            NavigationLink {
                PnLAnalysisView()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chart.pie.fill")
                        .font(.system(size: 13.0, weight: .bold))
                    Text("盈亏分析").font(.system(size: 13.0, weight: .semibold))
                }
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(Color.white.opacity(0.03),
                            in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13)
                    .stroke(Theme.gold.opacity(0.45), lineWidth: 0.9))
                .foregroundStyle(Theme.gold)
            }
            .buttonStyle(PressableButtonStyle())
        }
    }

    private var spotList: some View {
        VStack(spacing: 0) {
            usdtRow
            if holdingsList.isEmpty {
                Divider().padding(.leading, 58).opacity(0.5)
                EmptyStateView(systemName: "wallet.pass",
                               title: "还没有现货持仓",
                               subtitle: "去交易页买一点，持仓会显示在这里")
            }
            ForEach(Array(holdingsList.enumerated()), id: \.element.symbol) { pair in
                Divider().padding(.leading, 58).opacity(0.5)
                holdingRow(pair.element)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .solidCard(cornerRadius: 12)
    }

    private var usdtRow: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color(red: 0.15, green: 0.65, blue: 0.55))
                    .frame(width: 38, height: 38)
                Text("₮").font(.system(size: 16.0, weight: .bold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("USDT").font(.system(size: 13.0, weight: .semibold))
                Text("可用").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(hideAmounts ? "••••" : Fmt.money(account?.cash ?? 0))
                    .font(UI.num).noWrap()
                Text("冻结 \(hideAmounts ? "••••" : Fmt.money(account?.frozenUSDT ?? 0))")
                    .font(UI.numSmall).foregroundStyle(.secondary).noWrap()
            }
        }
        .padding(.vertical, 11)
    }

    private func holdingRow(_ holding: Holding) -> some View {
        let price: Double = market.prices[holding.symbol] ?? holding.avgCost
        let value: Double = holding.quantity * price
        let pnl: Double = (price - holding.avgCost) * holding.quantity
        let pnlPct: Double = holding.avgCost > 0
            ? (price / holding.avgCost - 1) * 100 : 0
        let base: String = CoinInfoStore.base(of: holding.symbol)
        return HStack(spacing: 12) {
            CoinIconView(symbol: holding.symbol, size: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(base).font(.system(size: 13.0, weight: .semibold)).noWrap()
                Text(holding.frozenQuantity > 0
                     ? "可用 · 冻结 \(hideAmounts ? "••••" : Fmt.qty(holding.frozenQuantity))"
                     : "可用")
                    .font(.caption).foregroundStyle(.secondary).noWrap()
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(hideAmounts ? "••••" : Fmt.qty(holding.quantity)) \(base)")
                    .font(UI.num).noWrap()
                Text("≈ \(hideAmounts ? "••••" : Fmt.money(value)) USDT · \(hideAmounts ? "•••%" : Fmt.pct(pnlPct))")
                    .font(UI.numSmall)
                    .foregroundStyle(Theme.changeColor(pnl, redUp: redUp))
                    .noWrap()
            }
        }
        .padding(.vertical, 11)
    }

    private var contractList: some View {
        VStack(alignment: .leading, spacing: 0) {
            contractRow("合约权益",
                        account?.contractEquity(prices: FuturesStore.shared.mergedPrices(spot: market.prices)) ?? 0)
            Divider().opacity(0.5)
            contractRow("可用", account?.contractCash ?? 0)
            Divider().opacity(0.5)
            contractRow("委托冻结", account?.contractFrozen ?? 0)
            Divider().opacity(0.5)
            HStack {
                Text("当前持仓").font(UI.body)
                Spacer()
                Text("\(account?.contractPositions.count ?? 0) 个")
                    .font(UI.num).foregroundStyle(.secondary)
            }
            .padding(.vertical, 13)
            Text("现货与合约之间点上方划转。")
                .font(.caption).foregroundStyle(.secondary)
                .padding(.bottom, 10)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .solidCard(cornerRadius: 12)
    }

    private func contractRow(_ title: String, _ value: Double) -> some View {
        HStack {
            Text(L10n.t(title)).font(UI.body)
            Spacer()
            Text("\(hideAmounts ? "••••" : Fmt.money(value)) USDT")
                .font(UI.num).noWrap()
        }
        .padding(.vertical, 13)
    }
}
