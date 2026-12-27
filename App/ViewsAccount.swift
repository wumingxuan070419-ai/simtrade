import SwiftUI

// MARK: - 订单

struct OrdersView: View {
    @EnvironmentObject var appStore: AppStore
    @State private var segment = 0
    @State private var isContract = false
    @State private var search = ""
    @State private var typeFilter = "全部"
    @State private var timeFilter = "全部"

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
        CoinAlias.matches(symbol: symbol, query: search,
                          custom: account?.customNames ?? [:])
    }
    private func typeOK(_ text: String) -> Bool {
        typeFilter == "全部" || text.contains(typeFilter)
    }
    private var openOrders: [SpotOrder] {
        (account?.orders ?? []).filter {
            $0.status == .open && symbolOK($0.symbol) && timeOK($0.createdAt)
                && typeOK(typeName($0) + ($0.side == .buy ? "买入" : "卖出"))
        }
    }
    private var historyOrders: [SpotOrder] {
        (account?.orders ?? []).filter {
            $0.status != .open && symbolOK($0.symbol) && timeOK($0.createdAt)
                && typeOK(typeName($0) + ($0.side == .buy ? "买入" : "卖出"))
        }
    }
    private func filteredTrades(_ trades: [TradeRecord]) -> [TradeRecord] {
        trades.filter {
            symbolOK($0.symbol) && timeOK($0.time)
                && typeOK($0.kind + ($0.side == .buy ? "买入多" : "卖出空"))
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("", selection: $isContract) {
                    Text("现货").tag(false)
                    Text("合约").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                SearchField(text: $search)
                    .padding(.horizontal, 16)
                HStack(spacing: 10) {
                    Menu {
                        ForEach(["全部", "买入", "卖出", "多", "空", "市价", "限价", "止盈", "止损", "强平"], id: \.self) { item in
                            Button(item) { typeFilter = item }
                        }
                    } label: {
                        Label("类型：\(typeFilter)", systemImage: "line.3.horizontal.decrease.circle")
                            .font(UI.smallBold)
                    }
                    Menu {
                        ForEach(["全部", "今天", "7天", "30天"], id: \.self) { item in
                            Button(item) { timeFilter = item }
                        }
                    } label: {
                        Label("时间：\(timeFilter)", systemImage: "calendar")
                            .font(UI.smallBold)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                Picker("", selection: $segment) {
                    Text("当前委托").tag(0)
                    Text(isContract ? "历史仓位" : "历史委托").tag(1)
                    Text("成交记录").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                ScrollView {
                    LazyVStack(spacing: 10) {
                        if isContract {
                            contractContent
                        } else if segment == 0 {
                            if openOrders.isEmpty { emptyText("没有挂单") }
                            ForEach(openOrders) { order in
                                orderRow(order, cancellable: true)
                            }
                        } else if segment == 1 {
                            if historyOrders.isEmpty { emptyText("没有历史委托") }
                            ForEach(historyOrders) { order in
                                orderRow(order, cancellable: false)
                            }
                        } else {
                            if filteredTrades(account?.trades ?? []).isEmpty { emptyText("还没有成交") }
                            ForEach(filteredTrades(account?.trades ?? [])) { trade in
                                tradeRow(trade)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 120)
                }
            }
            .navigationTitle("订单")
        }
    }

    private var openContractOrders: [ContractOrder] {
        (account?.contractOrders ?? []).filter {
            $0.status == .open && symbolOK($0.symbol) && timeOK($0.createdAt)
                && typeOK("限价" + ($0.isLong ? "多" : "空"))
        }
    }
    private var historyContractOrders: [ContractOrder] {
        (account?.contractOrders ?? []).filter {
            $0.status != .open && symbolOK($0.symbol) && timeOK($0.createdAt)
                && typeOK("限价" + ($0.isLong ? "多" : "空"))
        }
    }
    private var filteredClosed: [ClosedPosition] {
        (account?.closedPositions ?? []).filter {
            symbolOK($0.symbol) && timeOK($0.closedAt)
                && typeOK($0.reason + ($0.isLong ? "多" : "空"))
        }
    }

    @ViewBuilder
    private var contractContent: some View {
        if segment == 0 {
            if openContractOrders.isEmpty { emptyText("没有合约挂单") }
            ForEach(openContractOrders) { order in ContractOrderRow(order: order) }
            ForEach(historyContractOrders) { order in ContractOrderRow(order: order) }
        } else if segment == 1 {
            if filteredClosed.isEmpty { emptyText("没有历史仓位") }
            ForEach(filteredClosed) { closed in
                closedRow(closed)
            }
        } else {
            if filteredTrades(account?.contractTrades ?? []).isEmpty { emptyText("还没有合约成交") }
            ForEach(filteredTrades(account?.contractTrades ?? [])) { trade in
                tradeRow(trade)
            }
        }
    }

    private func closedRow(_ closed: ClosedPosition) -> some View {
        HStack(spacing: 10) {
            CoinIconView(symbol: closed.symbol, size: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(closed.symbol).font(UI.bodyBold)
                    Text(closed.isLong ? "多" : "空").font(.caption.bold())
                    Text("\(Int(closed.leverage))x · \(closed.reason)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("开 \(Fmt.price(closed.entryPrice)) → 平 \(Fmt.price(closed.closePrice)) · 量 \(Fmt.qty(closed.quantity)) · 手续费 \(Fmt.money(closed.fee))")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Text(Fmt.day(closed.closedAt)).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(closed.pnl >= 0 ? "+" : "")\(Fmt.money(closed.pnl))")
                .font(UI.num)
                .foregroundStyle(Theme.changeColor(closed.pnl,
                                                   redUp: account?.redUp ?? true))
        }
        .padding(11)
        .solidCard(cornerRadius: 12)
    }

    private func emptyText(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).padding(.top, 50)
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
            CoinIconView(symbol: order.symbol, size: 30)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(order.symbol).font(UI.bodyBold)
                    Text(order.side == .buy ? "买入" : "卖出")
                        .font(.caption.bold())
                        .foregroundStyle(order.side == .buy ? .green : .red)
                    Text(typeName(order))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if order.status == .filled {
                        Text("已成交").font(.caption).foregroundStyle(.green)
                    } else if order.status == .cancelled {
                        Text("已撤单").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("价格 \(Fmt.price(order.avgPrice ?? order.price)) · 数量 \(Fmt.qty(order.quantity))")
                    .font(UI.numSmall)
                    .foregroundStyle(.secondary)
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
                .buttonStyle(.bordered)
                .tint(.red)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 12)
    }

    private func tradeRow(_ trade: TradeRecord) -> some View {
        HStack(alignment: .top, spacing: 10) {
            CoinIconView(symbol: trade.symbol, size: 30)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(trade.symbol).font(UI.bodyBold)
                    Text(trade.side == .buy ? "买入" : "卖出")
                        .font(.caption.bold())
                        .foregroundStyle(trade.side == .buy ? .green : .red)
                    Text(trade.kind).font(.caption).foregroundStyle(.secondary)
                }
                Text("价 \(Fmt.price(trade.price)) · 量 \(Fmt.qty(trade.quantity)) · 手续费 \(Fmt.money(trade.fee)) · 已实现盈亏 \(trade.realizedPnL.map { ($0 >= 0 ? "+" : "") + Fmt.money($0) } ?? "--")")
                    .font(UI.numSmall)
                    .foregroundStyle(.secondary)
                Text(Fmt.day(trade.time)).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(trade.side == .buy ? "-" : "+")\(Fmt.money(trade.total))")
                .font(UI.num)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 12)
    }
}

// MARK: - 资产

struct AssetsView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @State private var equityRange: EquityRange = .week

    private var account: UserAccount? { appStore.current }
    private var equity: Double { account?.equity(prices: market.prices) ?? 0 }
    private var totalPnL: Double { equity - 10_000 }
    private var holdingsList: [Holding] {
        Array((account?.holdings ?? [:]).values)
            .filter { $0.quantity > 0.00000001 }
            .sorted { $0.symbol < $1.symbol }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    summaryCard
                    contractCard
                    equityChart
                    Text("持仓").font(UI.bodyBold)
                    if holdingsList.isEmpty {
                        Text("还没有持仓，去交易页买一点")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(holdingsList, id: \.symbol) { holding in
                        holdingRow(holding)
                    }
                    Text("没有充值、提现、转账。所有资金都是虚拟的，数据只存在这台手机里。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.top, 4)
                .padding(.bottom, 120)
            }
            .background(Color(.systemBackground).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("资产").font(.system(size: 20, weight: .bold))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                }
            }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("总资产（USDT）").font(UI.body).foregroundStyle(.secondary)
            }
            Text(Fmt.money(equity))
                .font(.system(size: 28, weight: .bold).monospacedDigit())
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.25), value: equity)
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("总盈亏").font(.caption).foregroundStyle(.secondary)
                    Text("\(totalPnL >= 0 ? "+" : "")\(Fmt.money(totalPnL))（\(Fmt.pct(totalPnL / 100))）")
                        .font(UI.num)
                        .foregroundStyle(Theme.changeColor(totalPnL, redUp: account?.redUp ?? true))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("可用 USDT").font(.caption).foregroundStyle(.secondary)
                    Text(Fmt.money(account?.cash ?? 0)).font(UI.num)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("冻结").font(.caption).foregroundStyle(.secondary)
                    Text(Fmt.money(account?.frozenUSDT ?? 0)).font(UI.num)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 14)
    }

    private var contractCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("合约账户").font(UI.bodyBold)
                Spacer()
                Text("持仓 \(account?.contractPositions.count ?? 0) 个")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("合约权益").font(.caption).foregroundStyle(.secondary)
                    Text(Fmt.money(account?.contractEquity(prices: market.prices) ?? 0))
                        .font(UI.num)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("可用").font(.caption).foregroundStyle(.secondary)
                    Text(Fmt.money(account?.contractCash ?? 0))
                        .font(UI.num)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("委托冻结").font(.caption).foregroundStyle(.secondary)
                    Text(Fmt.money(account?.contractFrozen ?? 0))
                        .font(UI.num)
                }
            }
            Text("现货与合约之间在交易页合约面板里划转。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 14)
    }

    private var equityChart: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("盈亏曲线").font(UI.bodyBold)
                Spacer()
                Text("\(totalPnL >= 0 ? "+" : "")\(Fmt.money(totalPnL))")
                    .font(UI.num)
                    .foregroundStyle(Theme.changeColor(totalPnL,
                                                       redUp: account?.redUp ?? true))
            }
            EquityRangePicker(range: $equityRange)
            EquityChartView(
                points: equityPoints(in: account?.equityHistory ?? [],
                                     range: equityRange)
                    .map { EquityPoint(time: $0.time, equity: $0.equity - 10_000.0) },
                redUp: account?.redUp ?? true,
                height: 140, signedAxis: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 14)
    }

    private func holdingRow(_ holding: Holding) -> some View {
        let price = market.prices[holding.symbol] ?? holding.avgCost
        let value = holding.quantity * price
        let pnl = (price - holding.avgCost) * holding.quantity
        let pnlPct = holding.avgCost > 0 ? (price / holding.avgCost - 1) * 100 : 0
        return HStack(spacing: 10) {
            CoinIconView(symbol: holding.symbol, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(holding.symbol).font(UI.bodyBold)
                Text("数量 \(Fmt.qty(holding.quantity)) · 均价 \(Fmt.price(holding.avgCost))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if holding.frozenQuantity > 0 {
                    Text("冻结 \(Fmt.qty(holding.frozenQuantity))")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(Fmt.money(value)).font(UI.num)
                Text("\(pnl >= 0 ? "+" : "")\(Fmt.money(pnl))（\(Fmt.pct(pnlPct))）")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.changeColor(pnl, redUp: account?.redUp ?? true))
            }
        }
        .padding(11)
        .solidCard(cornerRadius: 12)
    }
}
