import SwiftUI

// MARK: - 订单

struct OrdersView: View {
    @EnvironmentObject var appStore: AppStore
    @State private var segment = 0
    @State private var isContract = false

    private var account: UserAccount? { appStore.current }
    private var openOrders: [SpotOrder] {
        (account?.orders ?? []).filter { $0.status == .open }
    }
    private var historyOrders: [SpotOrder] {
        (account?.orders ?? []).filter { $0.status != .open }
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
                            if (account?.trades ?? []).isEmpty { emptyText("还没有成交") }
                            ForEach(account?.trades ?? []) { trade in
                                tradeRow(trade)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 96)
                }
            }
            .navigationTitle("订单")
        }
    }

    private var openContractOrders: [ContractOrder] {
        (account?.contractOrders ?? []).filter { $0.status == .open }
    }
    private var historyContractOrders: [ContractOrder] {
        (account?.contractOrders ?? []).filter { $0.status != .open }
    }

    @ViewBuilder
    private var contractContent: some View {
        if segment == 0 {
            if openContractOrders.isEmpty { emptyText("没有合约挂单") }
            ForEach(openContractOrders) { order in ContractOrderRow(order: order) }
            ForEach(historyContractOrders) { order in ContractOrderRow(order: order) }
        } else if segment == 1 {
            if (account?.closedPositions ?? []).isEmpty { emptyText("没有历史仓位") }
            ForEach(account?.closedPositions ?? []) { closed in
                closedRow(closed)
            }
        } else {
            if (account?.contractTrades ?? []).isEmpty { emptyText("还没有合约成交") }
            ForEach(account?.contractTrades ?? []) { trade in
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
                Text("价 \(Fmt.price(trade.price)) · 量 \(Fmt.qty(trade.quantity)) · 手续费 \(Fmt.money(trade.fee))")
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
    @State private var showSettings = false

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
                .padding(.top, 8)
                .padding(.bottom, 96)
            }
            .navigationTitle("资产")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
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
            Text("盈亏曲线").font(UI.bodyBold)
            let points = account?.equityHistory ?? []
            if points.count > 1 {
                Sparkline(values: points.map { $0.equity },
                          color: Theme.changeColor(totalPnL, redUp: account?.redUp ?? true))
                    .frame(height: 90)
            } else {
                Text("交易一段时间后这里会画出资产变化")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(height: 40)
            }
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

// MARK: - 设置

struct SettingsView: View {
    @EnvironmentObject var appStore: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var feeText = ""
    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var message: String? = nil
    @State private var confirmReset = false

    private var account: UserAccount? { appStore.current }

    var body: some View {
        NavigationStack {
            Form {
                Section("外观") {
                    Picker("主题", selection: Binding(
                        get: { account?.appearance ?? "dark" },
                        set: { appStore.updateSettings(appearance: $0) }
                    )) {
                        Text("深色").tag("dark")
                        Text("浅色").tag("light")
                        Text("跟随系统").tag("system")
                    }
                    Toggle("红涨绿跌", isOn: Binding(
                        get: { account?.redUp ?? true },
                        set: { appStore.updateSettings(redUp: $0) }
                    ))
                }
                Section("交易") {
                    HStack {
                        Text("现货手续费率 %")
                        Spacer()
                        TextField("0.10", text: $feeText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                        Button("保存") {
                            if let value = Double(feeText) {
                                appStore.updateSettings(feeRate: value / 100)
                                message = "手续费率已保存"
                            } else {
                                message = "手续费率填数字，比如 0.10"
                            }
                        }
                    }
                    Text("默认 0.10%。合约手续费固定为仓位价值的 0.05%（第二批）。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("账号（虚拟）") {
                    LabeledContent("用户名", value: account?.username ?? "")
                    SecureField("", text: $oldPassword, prompt: Text("旧密码")).textContentType(.oneTimeCode)
                    SecureField("", text: $newPassword, prompt: Text("新密码（至少 6 位）")).textContentType(.oneTimeCode)
                    Button("修改密码") {
                        message = appStore.changePassword(old: oldPassword, new: newPassword)
                            ?? "密码已修改"
                        oldPassword = ""
                        newPassword = ""
                    }
                    Button("重置账户（恢复 10,000 USDT）", role: .destructive) {
                        confirmReset = true
                    }
                    Button("退出登录", role: .destructive) {
                        // 先关弹窗再退出，避免弹窗盖住登录页点按没反应
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            appStore.logout()
                        }
                    }
                }
                Section("数据") {
                    Text("账号和交易数据只存在这台手机的 App 沙盒里，密码哈希保存，不联网上传，不用 iCloud，系统备份已关闭。卸载 App 后全部消失。")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("行情来自币安公开接口，没有充值、提现、转账。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let message {
                    Section {
                        Text(message).font(.footnote.bold())
                    }
                }
            }
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                feeText = String(format: "%.2f", (account?.feeRate ?? 0.001) * 100)
            }
            .confirmationDialog("确定重置？持仓、订单、记录全清，恢复 10,000 USDT",
                                isPresented: $confirmReset, titleVisibility: .visible) {
                Button("确定重置", role: .destructive) {
                    appStore.resetAccount()
                    message = "账户已重置"
                }
                Button("取消", role: .cancel) {}
            }
        }
    }
}
