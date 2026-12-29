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
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 16)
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
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40).contentShape(Rectangle())
            }.buttonStyle(PressableButtonStyle())
            Spacer()
            Text("止盈止损").font(.system(size: 19, weight: .bold))
            Spacer()
            Image(systemName: "questionmark.circle")
                .font(.system(size: 19)).foregroundStyle(.white)
                .frame(width: 40, height: 40)
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                .frame(width: 32, height: 40)
        }
        .padding(.horizontal, 8)
    }

    private var baseCoin: String {
        position.symbol.hasSuffix("USDT")
            ? String(position.symbol.dropLast(4)) : position.symbol
    }
    private var changePercent: Double {
        market.tickers[position.symbol]?.changePercent ?? 0
    }
    private var unrealized: Double {
        TradingEngine.contractPnL(isLong: live.isLong,
            entryPrice: live.entryPrice, markPrice: mark,
            quantity: live.quantity)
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
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(Theme.border, lineWidth: 1))
    }

    private func statCell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 12))
                .foregroundStyle(Theme.secondaryText).noWrap()
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .noWrap()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var positionPill: some View {
        HStack(spacing: 10) {
            Text(live.isLong ? "▲ 多头持仓" : "▼ 空头持仓")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.cyan)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Theme.cyan.opacity(0.16),
                            in: RoundedRectangle(cornerRadius: 7))
            Text("\(Fmt.qty(live.quantity)) \(baseCoin)")
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
            Text("\(Fmt.money(live.quantity * mark)) USDT")
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.secondaryText).noWrap()
            Spacer()
            Text(live.marginMode == .cross ? "全仓" : "逐仓")
                .font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private func estimateValue(isTP: Bool) -> Double? {
        let text: String = isTP ? tpPriceText : slPriceText
        guard let trigger: Double = Double(text), trigger > 0 else { return nil }
        let closePercent: Double = isTP ? tpClosePercent : slClosePercent
        return TradingEngine.tpslEstimate(
            isLong: live.isLong, entryPrice: live.entryPrice,
            triggerPrice: trigger, quantity: live.quantity,
            margin: live.margin, closeFraction: closePercent / 100.0,
            takerRate: appStore.current?.contractTakerRate ?? 0.0005).net
    }

    private var estimateSummary: some View {
        VStack(spacing: 0) {
            HStack {
                Text("预估止盈收益").font(.system(size: 14))
                Spacer()
                Text(estimateValue(isTP: true).map {
                    "\($0 >= 0 ? "+" : "-")\(Fmt.money(abs($0))) USDT" } ?? "--")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.cyan)
            }
            .padding(.horizontal, 14).padding(.vertical, 13)
            Divider().overlay(Theme.border)
            HStack {
                Text("预估止损亏损").font(.system(size: 14))
                Spacer()
                Text(estimateValue(isTP: false).map {
                    "\($0 >= 0 ? "+" : "-")\(Fmt.money(abs($0))) USDT" } ?? "--")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 14).padding(.vertical, 13)
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(Theme.border, lineWidth: 1))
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
                Text("\(baseCoin)/USDT")
                    .font(.system(size: 26, weight: .bold)).noWrap()
                Text("永续").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.cyan)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .stroke(Theme.cyan.opacity(0.7), lineWidth: 1))
                Text(Fmt.leverage(live.leverage))
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.white.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 6))
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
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
        let quick: [Double] = [5, 10, 25, 50]
        let title: String = isTP ? "止盈" : "止损"
        let subtitle: String = isTP
            ? "Take Profit · 达到目标价自动平仓"
            : "Stop Loss · 触发后自动止损离场"
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: isTP
                      ? "arrow.up.to.line.square" : "arrow.down.to.line.square")
                    .font(.system(size: 24)).foregroundStyle(Theme.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 19, weight: .bold))
                    Text(subtitle).font(.system(size: 12))
                        .foregroundStyle(Theme.secondaryText).noWrap()
                }
                Spacer()
                Toggle("", isOn: on).labelsHidden().tint(Theme.cyan)
            }
            if on.wrappedValue {
                HStack {
                    Text("触发价格").font(.system(size: 14))
                    Spacer()
                    Text("市价").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.cyan)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Theme.cyan)
                                .frame(height: 2).offset(y: 5)
                        }
                    Text("/ 限价").font(.system(size: 14))
                        .foregroundStyle(Theme.secondaryText)
                }
                HStack {
                    TextField("0.0", text: priceText)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 19, weight: .semibold, design: .monospaced))
                        .onChange(of: priceText.wrappedValue) { _, v in
                            priceChanged(isTP: isTP, text: v)
                        }
                    Text("USDT").font(.system(size: 14))
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(.horizontal, 14).padding(.vertical, 14)
                .background(Color.white.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .stroke(Theme.border, lineWidth: 1))
                HStack(spacing: 8) {
                    ForEach(quick, id: \.self) { value in
                        Button {
                            percent.wrappedValue = min(value, maxPercent)
                        } label: {
                            Text("\(Int(value))%")
                                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                .foregroundStyle(percent.wrappedValue == value
                                    ? Theme.cyan : Theme.secondaryText)
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                                .background(percent.wrappedValue == value
                                    ? Theme.cyan.opacity(0.14)
                                    : Color.white.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9)
                                    .stroke(percent.wrappedValue == value
                                        ? Theme.cyan : Theme.border, lineWidth: 1))
                        }
                        .buttonStyle(PressableButtonStyle())
                        .disabled(!isTP && value > maxPercent)
                        .opacity(!isTP && value > maxPercent ? 0.4 : 1)
                    }
                    Button { percent.wrappedValue = maxPercent } label: {
                        Text("MAX")
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(Color.white.opacity(0.04),
                                        in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9)
                                .stroke(Theme.border, lineWidth: 1))
                    }.buttonStyle(PressableButtonStyle())
                }
                Slider(value: percent, in: 0...maxPercent, step: 1)
                    .tint(Theme.cyan)
                    .onChange(of: percent.wrappedValue) { _, v in
                        percentChanged(isTP: isTP, percent: v)
                    }
                HStack {
                    Text("0%")
                    Text("\(Int(percent.wrappedValue))%")
                        .foregroundStyle(Theme.cyan)
                    Spacer()
                    Text("50%")
                    Spacer()
                    Text("100%")
                }
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.secondaryText)
                HStack {
                    Text(isTP ? "预期收益率" : "预期亏损率")
                        .font(.system(size: 14))
                    Spacer()
                    Text("\(isTP ? "+" : "-")\(String(format: "%.2f", percent.wrappedValue))%")
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.cyan)
                }
                HStack {
                    Text("委托数量").font(.system(size: 14))
                    Spacer()
                    let closePct: Double = isTP ? tpClosePercent : slClosePercent
                    Text("\(Fmt.qty(live.quantity * closePct / 100.0)) \(baseCoin)")
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                    Text(closePct >= 100 ? "全部平仓" : "平 \(Int(closePct))%")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.white.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 5))
                }
                Text(estimateText(isTP: isTP))
                    .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if !isTP {
                    Text("止损价不能越过强平价，滑块上限 \(String(format: "%.0f", slMaxPercent))%")
                        .font(.caption2).foregroundStyle(Theme.secondaryText)
                }
                closeQtyRow(isTP: isTP)
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .stroke(Theme.border, lineWidth: 1))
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
    /// 开了分批就代替上面单档止盈；K 线上每档一条线。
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
                    .background(LinearGradient(
                        colors: [Theme.cyan, Color(red: 0.0, green: 0.85, blue: 0.75)],
                        startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(RoundedRectangle(cornerRadius: 11))
            }
            .buttonStyle(PressableButtonStyle())
            .padding(.horizontal, UI.pageMargin)
            .padding(.vertical, 10)
        }
        .background(Color.black)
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
        let useTranche: Bool = builtTranches != nil
        let tpPrice: Double? = (!useTranche && tpOn)
            ? Double(tpPriceText) : nil
        let slPrice: Double? = slOn ? Double(slPriceText) : nil
        if !useTranche && tpOn && tpPrice == nil && Double(tpAmountText) == nil && tpPercent <= 0 {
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
            takeProfitAmount: !useTranche && tpOn ? Double(tpAmountText) : nil,
            takeProfitPercent: !useTranche && tpOn && tpPercent > 0 ? tpPercent : nil,
            stopLossAmount: slOn ? Double(slAmountText) : nil,
            stopLossPercent: slOn && slPercent > 0 ? slPercent : nil,
            autoAddTriggerPrice: live.autoAddTriggerPrice,
            autoAddMargin: live.autoAddMargin,
            autoAddPercent: live.autoAddPercent,
            markPrice: mark,
            takeProfitCloseFraction: !useTranche && tpOn ? tpClosePercent / 100.0 : nil,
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
