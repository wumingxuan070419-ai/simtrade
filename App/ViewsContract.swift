import SwiftUI

// MARK: - 合约面板（模拟，现货价作标记价，不算资金费）

struct ContractPanelView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @State private var isLong = true
    @State private var isLimit = false
    @State private var leverage: Double = 10
    @State private var marginMode: MarginMode = .isolated
    @State private var marginText = ""
    @State private var marginPercent: Double = 0
    @State private var syncingMargin = false
    @State private var limitText = ""
    @State private var tpText = ""
    @State private var slText = ""
    @State private var tpAmountText = ""
    @State private var tpPercentText = ""
    @State private var slAmountText = ""
    @State private var slPercentText = ""
    @State private var autoAddPriceText = ""
    @State private var autoAddMarginText = ""
    @State private var autoAddPercentText = ""
    @State private var message: String? = nil
    @State private var isError = false
    @State private var showTransfer = false

    private var symbol: String { market.detailSymbol }
    private var ticker: Ticker? { market.tickers[symbol] }
    private var account: UserAccount? { appStore.current }
    private var positions: [ContractPosition] { account?.contractPositions ?? [] }
    private var contractAvailable: Double { account?.contractCash ?? 0 }
    private var openOrders: [ContractOrder] {
        (account?.contractOrders ?? []).filter { $0.status == .open }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            panel
            if !positions.isEmpty {
                HStack {
                    Text("持仓（\(positions.count)）").font(.headline)
                    Spacer()
                    Button("一键平仓", role: .destructive) {
                        appStore.closeAllPositions(prices: market.prices)
                        Haptics.tap()
                    }
                    .font(.subheadline.bold())
                }
                ForEach(positions) { position in
                    PositionCardView(position: position)
                }
            }
            if !openOrders.isEmpty {
                Text("合约当前委托").font(.headline)
                ForEach(openOrders) { order in
                    ContractOrderRow(order: order)
                }
            }
        }
        .sheet(isPresented: $showTransfer) {
            TransferView()
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                CoinIconView(symbol: symbol, size: 26)
                Text("合约交易").font(.headline)
                Spacer()
                Button("划转") { showTransfer = true }
                    .font(.subheadline.bold())
            }
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("合约可用").font(.caption).foregroundStyle(.secondary)
                    Text("\(Fmt.money(account?.contractCash ?? 0)) USDT")
                        .font(.headline.monospacedDigit())
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("合约权益").font(.caption).foregroundStyle(.secondary)
                    Text("\(Fmt.money(account?.contractEquity(prices: market.prices) ?? 0)) USDT")
                        .font(.headline.monospacedDigit())
                }
                Spacer()
                Text("标记价 \(Fmt.price(ticker?.price ?? 0))")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }

            Picker("方向", selection: $isLong) {
                Text("开多").tag(true)
                Text("开空").tag(false)
            }
            .pickerStyle(.segmented)

            Picker("类型", selection: $isLimit) {
                Text("市价").tag(false)
                Text("限价").tag(true)
            }
            .pickerStyle(.segmented)

            Picker("保证金模式", selection: $marginMode) {
                Text("逐仓").tag(MarginMode.isolated)
                Text("全仓").tag(MarginMode.cross)
            }
            .pickerStyle(.segmented)

            VStack(spacing: 2) {
                HStack {
                    Text("杠杆").foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(leverage))x").font(.headline.monospacedDigit())
                }
                Slider(value: $leverage, in: 1...100, step: 1)
                HStack {
                    ForEach([1.0, 5, 10, 20, 50, 75, 100], id: \.self) { value in
                        Button("\(Int(value))x") { leverage = value }
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(leverage == value
                                        ? Color.cyan.opacity(0.25)
                                        : Color.primary.opacity(0.05),
                                        in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

            if isLimit {
                inputRow(title: "限价", text: $limitText, placeholder: "价格 USDT")
            }
            HStack {
                Text("保证金 USDT").foregroundStyle(.secondary).font(.subheadline)
                TextField("0", text: $marginText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(.headline.monospacedDigit())
                    .onChange(of: marginText) { _, newValue in
                        syncPercent(fromMarginText: newValue)
                    }
            }
            .padding(12)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))

            VStack(spacing: 4) {
                HStack {
                    Text("按可用百分比").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(marginPercent))%").font(.caption.bold().monospacedDigit())
                }
                Slider(value: $marginPercent, in: 0...100, step: 1)
                    .disabled(contractAvailable <= 0)
                    .onChange(of: marginPercent) { _, _ in applyMarginPercent() }
                HStack {
                    ForEach([25.0, 50.0, 75.0, 100.0], id: \.self) { value in
                        Button("\(Int(value))%") {
                            marginPercent = value
                            applyMarginPercent()
                        }
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(marginPercent == value
                                    ? Color.cyan.opacity(0.25)
                                    : Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .disabled(contractAvailable <= 0)
                    }
                }
                if contractAvailable <= 0 {
                    Text("合约可用为 0，先点右上角「划转」从现货划进来")
                        .font(.caption).foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("止盈止损（可选，任一达到自动平仓）")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    inputRow(title: "止盈价", text: $tpText, placeholder: "可选")
                    inputRow(title: "止损价", text: $slText, placeholder: "可选")
                }
                HStack(spacing: 10) {
                    inputRow(title: "利润 USDT", text: $tpAmountText, placeholder: "可选")
                    inputRow(title: "亏损 USDT", text: $slAmountText, placeholder: "可选")
                }
                HStack(spacing: 10) {
                    inputRow(title: "收益率 %", text: $tpPercentText, placeholder: "可选")
                    inputRow(title: "亏损率 %", text: $slPercentText, placeholder: "可选")
                }
                Text("自动加仓（可选，价格到点同方向加仓一次）")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    inputRow(title: "触发价", text: $autoAddPriceText, placeholder: "可选")
                    inputRow(title: "加仓保证金", text: $autoAddMarginText, placeholder: "USDT")
                }
                HStack(spacing: 10) {
                    inputRow(title: "或可用 %", text: $autoAddPercentText, placeholder: "可选")
                    Spacer()
                }
            }

            if let margin = Double(marginText), margin > 0 {
                Text("仓位价值 \(Fmt.money(margin * leverage)) USDT · 开仓手续费 \(Fmt.money(TradingEngine.contractFee(margin: margin, leverage: leverage)))（0.05%）")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if let message {
                Text(message).font(.footnote.bold())
                    .foregroundStyle(isError ? .red : .green)
            }

            Button {
                open()
            } label: {
                Text("\(isLimit ? "限价" : "市价")\(isLong ? "开多" : "开空") \(ticker?.base ?? "") \(Int(leverage))x")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
            }
            .buttonStyle(.plain)
            .background(isLong ? Theme.up(redUp: account?.redUp ?? true)
                               : Theme.down(redUp: account?.redUp ?? true),
                        in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(.white)

            Text("标记价用币安现货价，不算资金费。合约手续费为成交价值的 0.05%，开平各收一次。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .glassCard(cornerRadius: 20)
    }

    private func inputRow(title: String, text: Binding<String>, placeholder: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary).font(.subheadline)
            TextField(placeholder, text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.headline.monospacedDigit())
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }

    private func open() {
        message = nil
        let margin = Double(marginText) ?? 0
        let error = appStore.openContract(
            symbol: symbol, isLong: isLong, leverage: leverage,
            marginMode: marginMode, margin: margin,
            markPrice: ticker?.price ?? 0,
            limitPrice: isLimit ? (Double(limitText) ?? 0) : nil,
            takeProfit: Double(tpText), stopLoss: Double(slText),
            takeProfitAmount: Double(tpAmountText),
            takeProfitPercent: Double(tpPercentText),
            stopLossAmount: Double(slAmountText),
            stopLossPercent: Double(slPercentText),
            autoAddTriggerPrice: Double(autoAddPriceText),
            autoAddMargin: Double(autoAddMarginText),
            autoAddPercent: Double(autoAddPercentText))
        if let error {
            message = error
            isError = true
            Haptics.error()
        } else {
            message = isLimit ? "限价委托已挂，触价自动开仓" : "开仓成功"
            isError = false
            Haptics.success()
            marginText = ""
            marginPercent = 0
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
            if text.isEmpty {
                syncingMargin = true
                marginPercent = 0
            }
            return
        }
        let percent: Double = min(100.0, max(0.0, amount / available * 100.0))
        if abs(percent - marginPercent) > 0.5 {
            syncingMargin = true
            marginPercent = percent.rounded()
        }
    }
}

// MARK: - 持仓卡片

struct PositionCardView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    var position: ContractPosition
    @State private var showAddMargin = false
    @State private var addMarginText = ""
    @State private var addMarginPercent: Double = 0
    @State private var showTPSL = false
    @State private var tpText = ""
    @State private var slText = ""
    @State private var tpAmountText = ""
    @State private var tpPercentText = ""
    @State private var slAmountText = ""
    @State private var slPercentText = ""
    @State private var autoAddPriceText = ""
    @State private var autoAddMarginText = ""
    @State private var autoAddPercentText = ""

    private var mark: Double { market.prices[position.symbol] ?? position.entryPrice }
    private var pnl: Double {
        TradingEngine.contractPnL(isLong: position.isLong, entryPrice: position.entryPrice,
                                  markPrice: mark, quantity: position.quantity)
    }
    private var roe: Double { TradingEngine.contractROE(pnl: pnl, margin: position.margin) }
    private var liqPrice: Double {
        appStore.estimatedLiquidationPrice(position: position, prices: market.prices)
    }
    private var crossCount: Int {
        (appStore.current?.contractPositions ?? []).filter { $0.marginMode == .cross }.count
    }
    private var redUp: Bool { appStore.current?.redUp ?? true }
    private var autoAddSummary: String {
        if let margin = position.autoAddMargin, margin > 0 {
            return "保证金 \(Fmt.money(margin)) USDT"
        }
        if let percent = position.autoAddPercent, percent > 0 {
            return "按合约可用 \(Fmt.money(percent))%"
        }
        return ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                CoinIconView(symbol: position.symbol, size: 28)
                Text(position.symbol).font(.headline)
                Text(position.isLong ? "多" : "空")
                    .font(.caption.bold())
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background((position.isLong ? Theme.up(redUp: redUp)
                                                 : Theme.down(redUp: redUp)).opacity(0.18),
                                in: Capsule())
                    .foregroundStyle(position.isLong ? Theme.up(redUp: redUp)
                                                     : Theme.down(redUp: redUp))
                Text("\(Int(position.leverage))x · \(position.marginMode == .isolated ? "逐仓" : "全仓")")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(pnl >= 0 ? "+" : "")\(Fmt.money(pnl))")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(Theme.changeColor(pnl, redUp: redUp))
                    Text(Fmt.pct(roe * 100))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.changeColor(pnl, redUp: redUp))
                }
            }
            HStack(spacing: 8) {
                cell("数量", Fmt.qty(position.quantity))
                cell("开仓价", Fmt.price(position.entryPrice))
                cell("标记价", Fmt.price(mark))
            }
            HStack(spacing: 8) {
                cell(position.marginMode == .cross ? "强平价(预估)" : "强平价", Fmt.price(liqPrice))
                cell("保证金", Fmt.money(position.margin))
                cell("止盈/止损",
                     "\(position.takeProfit.map { Fmt.price($0) } ?? "-") / \(position.stopLoss.map { Fmt.price($0) } ?? "-")")
            }
            if position.marginMode == .cross {
                Text(crossCount > 1
                     ? "全仓预估强平价按账户权益反推，多仓位时随其他仓位盈亏变动"
                     : "全仓预估强平价按账户权益和维持保证金反推")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if let trigger = position.autoAddTriggerPrice {
                HStack(spacing: 8) {
                    Text("自动加仓：\(Fmt.price(trigger)) 触发 · \(autoAddSummary)")
                        .font(.caption).foregroundStyle(.cyan)
                    Spacer()
                    Button("取消") {
                        appStore.cancelAutoAdd(id: position.id)
                        Haptics.tap()
                    }
                    .font(.caption.bold()).foregroundStyle(.red)
                }
            }
            HStack(spacing: 8) {
                ForEach([0.25, 0.5, 1.0], id: \.self) { fraction in
                    Button(fraction >= 1 ? "全部平仓" : "平\(Int(fraction * 100))%") {
                        _ = appStore.closePosition(id: position.id, fraction: fraction,
                                                   markPrice: mark)
                        Haptics.tap()
                    }
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 10))
                }
                Button("追加保证金") { showAddMargin = true }
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 10))
                Button("止盈止损") {
                    tpText = position.takeProfit.map { Fmt.price($0) } ?? ""
                    slText = position.stopLoss.map { Fmt.price($0) } ?? ""
                    tpAmountText = position.takeProfitAmount.map { Fmt.money($0) } ?? ""
                    tpPercentText = position.takeProfitPercent.map { Fmt.money($0) } ?? ""
                    slAmountText = position.stopLossAmount.map { Fmt.money($0) } ?? ""
                    slPercentText = position.stopLossPercent.map { Fmt.money($0) } ?? ""
                    autoAddPriceText = position.autoAddTriggerPrice.map { Fmt.price($0) } ?? ""
                    autoAddMarginText = position.autoAddMargin.map { Fmt.money($0) } ?? ""
                    autoAddPercentText = position.autoAddPercent.map { Fmt.money($0) } ?? ""
                    showTPSL = true
                }
                .font(.caption.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 16)
        .sheet(isPresented: $showAddMargin) {
            NavigationStack {
                Form {
                    TextField("金额 USDT", text: $addMarginText)
                        .keyboardType(.decimalPad)
                    Section("按合约可用百分比") {
                        HStack {
                            Text("合约可用").foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Fmt.money(appStore.current?.contractCash ?? 0)) USDT")
                                .monospacedDigit()
                        }
                        Slider(value: $addMarginPercent, in: 0...100, step: 1)
                            .disabled((appStore.current?.contractCash ?? 0) <= 0)
                            .onChange(of: addMarginPercent) { _, _ in
                                let available: Double = appStore.current?.contractCash ?? 0
                                if available > 0 {
                                    let amount: Double = available * addMarginPercent / 100.0
                                    addMarginText = String(format: "%.2f", amount)
                                }
                            }
                        HStack {
                            ForEach([25.0, 50.0, 75.0, 100.0], id: \.self) { value in
                                Button("\(Int(value))%") {
                                    addMarginPercent = value
                                    let available: Double = appStore.current?.contractCash ?? 0
                                    if available > 0 {
                                        let amount: Double = available * value / 100.0
                                        addMarginText = String(format: "%.2f", amount)
                                    }
                                }
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .disabled((appStore.current?.contractCash ?? 0) <= 0)
                            }
                        }
                        Text("当前 \(Int(addMarginPercent))%")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("确定追加") {
                        if let amount = Double(addMarginText) {
                            _ = appStore.addMargin(id: position.id, amount: amount)
                        }
                        addMarginText = ""
                        addMarginPercent = 0
                        showAddMargin = false
                    }
                }
                .navigationTitle("追加保证金")
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showTPSL) {
            NavigationStack {
                Form {
                    Section("按价格") {
                        TextField("止盈价（空着取消）", text: $tpText)
                            .keyboardType(.decimalPad)
                        TextField("止损价（空着取消）", text: $slText)
                            .keyboardType(.decimalPad)
                    }
                    Section("按金额（任一达到自动平仓）") {
                        TextField("利润达到 USDT 止盈", text: $tpAmountText)
                            .keyboardType(.decimalPad)
                        TextField("亏损达到 USDT 止损", text: $slAmountText)
                            .keyboardType(.decimalPad)
                    }
                    Section("按收益率") {
                        TextField("收益率达到 % 止盈", text: $tpPercentText)
                            .keyboardType(.decimalPad)
                        TextField("亏损率达到 % 止损", text: $slPercentText)
                            .keyboardType(.decimalPad)
                    }
                    Section("自动加仓（价格到点同方向加仓一次）") {
                        TextField("触发价（空着取消）", text: $autoAddPriceText)
                            .keyboardType(.decimalPad)
                        TextField("加仓保证金 USDT", text: $autoAddMarginText)
                            .keyboardType(.decimalPad)
                        TextField("或按合约可用百分比 %", text: $autoAddPercentText)
                            .keyboardType(.decimalPad)
                        if position.autoAddTriggerPrice != nil {
                            Button("取消自动加仓", role: .destructive) {
                                autoAddPriceText = ""
                                autoAddMarginText = ""
                                autoAddPercentText = ""
                                appStore.cancelAutoAdd(id: position.id)
                            }
                        }
                    }
                    Button("确定") {
                        appStore.setTakeProfitStopLoss(
                            id: position.id,
                            takeProfit: Double(tpText),
                            stopLoss: Double(slText),
                            takeProfitAmount: Double(tpAmountText),
                            takeProfitPercent: Double(tpPercentText),
                            stopLossAmount: Double(slAmountText),
                            stopLossPercent: Double(slPercentText),
                            autoAddTriggerPrice: Double(autoAddPriceText),
                            autoAddMargin: Double(autoAddMarginText),
                            autoAddPercent: Double(autoAddPercentText),
                            markPrice: mark)
                        showTPSL = false
                    }
                }
                .navigationTitle("止盈止损")
            }
            .presentationDetents([.large])
        }
    }

    private func cell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption.monospacedDigit()).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ContractOrderRow: View {
    @EnvironmentObject var appStore: AppStore
    var order: ContractOrder

    var body: some View {
        HStack(spacing: 10) {
            CoinIconView(symbol: order.symbol, size: 28)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(order.symbol).font(.headline)
                    Text(order.isLong ? "限价开多" : "限价开空")
                        .font(.caption.bold())
                        .foregroundStyle(order.isLong ? .green : .red)
                    Text("\(Int(order.leverage))x · \(order.marginMode == .isolated ? "逐仓" : "全仓")")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("限价 \(Fmt.price(order.limitPrice)) · 保证金 \(Fmt.money(order.margin)) · 冻结 \(Fmt.money(order.frozen))")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Text(Fmt.day(order.createdAt)).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if order.status == .open {
                Button("撤单") {
                    appStore.cancelContractOrder(order.id)
                    Haptics.tap()
                }
                .buttonStyle(.bordered)
                .tint(.red)
            } else {
                Text(order.status == .filled ? "已成交" : "已撤单")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 16)
    }
}

// MARK: - 现货/合约划转

struct TransferView: View {
    @EnvironmentObject var appStore: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var toContract = true
    @State private var amountText = ""
    @State private var message: String? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("方向", selection: $toContract) {
                        Text("现货 → 合约").tag(true)
                        Text("合约 → 现货").tag(false)
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Text("金额 USDT")
                        Spacer()
                        TextField("0", text: $amountText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 140)
                    }
                    HStack {
                        Text("现货可用").foregroundStyle(.secondary)
                        Spacer()
                        Text(Fmt.money(appStore.current?.cash ?? 0)).monospacedDigit()
                    }
                    HStack {
                        Text("合约可用").foregroundStyle(.secondary)
                        Spacer()
                        Text(Fmt.money(appStore.current?.contractCash ?? 0)).monospacedDigit()
                    }
                    if let message {
                        Text(message).font(.footnote.bold()).foregroundStyle(.red)
                    }
                    Button("确认划转") {
                        let error = appStore.transfer(toContract: toContract,
                                                      amount: Double(amountText) ?? 0)
                        if let error {
                            message = error
                            Haptics.error()
                        } else {
                            Haptics.success()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("划转")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
