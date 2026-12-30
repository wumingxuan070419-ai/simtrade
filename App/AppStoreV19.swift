import Foundation

/// v1.9：资金费结算、条件单、追踪止损设置、一键反手、持仓加仓、笔记。
extension AppStore {

    // MARK: - 资金费（真实费率才结算；无合约/连不上不计）

    /// 记录真实费率（离线补算依据），并结算已到 nextFundingTime 的仓位。
    /// infos 为现货交易对 -> 标记信息（FuturesStore 拉取的真实数据）。
    func settleFunding(infos: [String: FuturesStore.MarkInfo], now: Date = Date()) {
        guard var account = current, !infos.isEmpty else { return }
        var changed = false
        // 记录费率日志（只记有持仓的币，避免被无关币种挤掉；封顶 200 条）
        let heldSymbols = Set(account.contractPositions.map { $0.symbol })
        for (symbol, info) in infos where heldSymbols.contains(symbol) {
            let exists = account.fundingRateLog.contains {
                $0.symbol == symbol && $0.nextFundingTime == info.nextFundingTime
            }
            if !exists {
                account.fundingRateLog.append(FundingRateRecord(
                    symbol: symbol, futuresSymbol: info.futuresSymbol,
                    rate: info.fundingRate, markPrice: info.markPrice,
                    nextFundingTime: info.nextFundingTime, recordedAt: now))
                changed = true
            }
        }
        if account.fundingRateLog.count > 200 {
            account.fundingRateLog.removeFirst(account.fundingRateLog.count - 200)
        }
        // 在线结算：已过结算时点、仓位在结算前已开、还没结过这一期
        for info in infos.values where info.nextFundingTime <= now {
            if applyFunding(&account, symbol: spotSymbol(for: info, infos: infos),
                            rate: info.fundingRate, markPrice: info.markPrice,
                            settleTime: info.nextFundingTime) {
                changed = true
            }
        }
        // 离线补算：只用记录过的真实费率，结算时点已过且当时仓位已开
        let logged = account.fundingRateLog
        for record in logged where record.nextFundingTime <= now
            && record.recordedAt <= record.nextFundingTime {
            if applyFunding(&account, symbol: record.symbol, rate: record.rate,
                            markPrice: record.markPrice,
                            settleTime: record.nextFundingTime) {
                changed = true
            }
        }
        if changed {
            accounts[account.username] = account
            save()
        }
    }

    private func spotSymbol(for info: FuturesStore.MarkInfo,
                            infos: [String: FuturesStore.MarkInfo]) -> String {
        infos.first(where: { $0.value == info })?.key ?? info.futuresSymbol
    }

    /// 对某币全部仓位结算一期资金费。返回是否有结算。
    @discardableResult
    func applyFunding(_ account: inout UserAccount, symbol: String,
                      rate: Double, markPrice: Double, settleTime: Date) -> Bool {
        guard markPrice > 0 else { return false }
        var settled = false
        for i in account.contractPositions.indices
        where account.contractPositions[i].symbol == symbol {
            var position = account.contractPositions[i]
            guard position.createdAt < settleTime else { continue }
            if let last = position.lastFundingSettledAt, last >= settleTime {
                continue
            }
            let amount: Double = TradingEngine.fundingAmount(
                isLong: position.isLong, quantity: position.quantity,
                markPrice: markPrice, rate: rate)
            if position.marginMode == .isolated {
                position.margin += amount
            } else {
                account.contractCash += amount
            }
            position.fundingNet = (position.fundingNet ?? 0) + amount
            position.lastFundingSettledAt = settleTime
            account.contractPositions[i] = position
            account.fundingRecords.insert(FundingRecord(
                symbol: symbol, amount: amount, rate: rate,
                markPrice: markPrice, time: settleTime), at: 0)
            settled = true
            if Date().timeIntervalSince(settleTime) < 600 {
                toast = "\(symbol) 资金费 \(amount >= 0 ? "收到" : "付出") \(Fmt.money(abs(amount))) USDT（费率 \(String(format: "%.4f", rate * 100))%）"
                Notifier.tradeEvent(
                    account: account, title: "资金费结算",
                    body: "\(symbol) \(amount >= 0 ? "收到" : "付出") \(Fmt.money(abs(amount))) USDT，费率 \(String(format: "%.4f", rate * 100))%",
                    at: settleTime)
            }
        }
        if account.fundingRecords.count > 500 {
            account.fundingRecords.removeLast(account.fundingRecords.count - 500)
        }
        return settled
    }

    // MARK: - 条件单

    func addConditionalOrder(_ order: ConditionalOrder) -> String? {
        guard var account = current else { return "未登录" }
        if order.triggerPrice <= 0 { return "触发价要大于 0" }
        if !order.isClose {
            if order.margin <= 0 { return "保证金要大于 0" }
            let rate: Double = order.limitPrice != nil
                ? account.contractMakerRate : account.contractTakerRate
            let fee: Double = order.margin * order.leverage * rate
            if order.margin + fee > account.contractCash {
                return "合约余额不足（需保证金+手续费 \(Fmt.money(order.margin + fee))，先划转）"
            }
            account.contractCash -= order.margin + fee
        }
        account.conditionalOrders.insert(order, at: 0)
        accounts[account.username] = account
        save()
        return nil
    }

    func cancelConditionalOrder(_ id: UUID) {
        guard var account = current,
              let i = account.conditionalOrders.firstIndex(where: { $0.id == id }),
              account.conditionalOrders[i].status.isOpen else { return }
        let order = account.conditionalOrders[i]
        if !order.isClose {
            let rate: Double = order.limitPrice != nil
                ? account.contractMakerRate : account.contractTakerRate
            account.contractCash += order.margin + order.margin * order.leverage * rate
        }
        account.conditionalOrders[i].status = .cancelled
        accounts[account.username] = account
        save()
    }

    /// 在线检查条件单（标记价优先）。返回是否有变化。
    @discardableResult
    func checkConditionalOrders(_ account: inout UserAccount,
                                prices: [String: Double],
                                markPrices: [String: Double],
                                at time: Date) -> Bool {
        var changed = false
        for id in account.conditionalOrders.filter({ $0.status.isOpen }).map({ $0.id }) {
            guard let order = account.conditionalOrders.first(where: { $0.id == id }),
                  order.status.isOpen else { continue }
            let price: Double = markPrices[order.symbol] ?? prices[order.symbol] ?? 0
            guard price > 0 else { continue }
            if order.triggered {
                // 限价平仓已触发，等限价成交
                if let limit = order.limitPrice,
                   TradingEngine.conditionalHit(
                       triggerPrice: limit, triggerAbove: order.isLong, price: price) {
                    executeConditionalClose(&account, order: order,
                                            price: limit, at: time)
                    changed = true
                }
                continue
            }
            guard TradingEngine.conditionalHit(
                triggerPrice: order.triggerPrice,
                triggerAbove: order.triggerAbove, price: price) else { continue }
            executeConditional(&account, order: order, price: price, at: time)
            changed = true
        }
        return changed
    }

    /// 离线补算条件单：逐根 K 线高低价判断，触发价成交。
    @discardableResult
    func catchUpConditionalOffline(_ account: inout UserAccount,
                                   candlesBySymbol: [String: [Candle]]) -> Bool {
        var changed = false
        for id in account.conditionalOrders.filter({ $0.status.isOpen }).map({ $0.id }) {
            guard let order = account.conditionalOrders.first(where: { $0.id == id }),
                  order.status.isOpen,
                  let candles = candlesBySymbol[order.symbol] else { continue }
            for candle in candles where candle.time >= order.createdAt {
                if order.triggered {
                    if let limit = order.limitPrice,
                       TradingEngine.conditionalHitCandle(
                           triggerPrice: limit, triggerAbove: order.isLong,
                           candle: candle) {
                        executeConditionalClose(&account, order: order,
                                                price: limit, at: candle.time)
                        changed = true
                    }
                    break
                }
                if TradingEngine.conditionalHitCandle(
                    triggerPrice: order.triggerPrice,
                    triggerAbove: order.triggerAbove, candle: candle) {
                    executeConditional(&account, order: order,
                                       price: order.triggerPrice, at: candle.time)
                    changed = true
                    break
                }
            }
        }
        return changed
    }

    private func executeConditional(_ account: inout UserAccount,
                                    order: ConditionalOrder,
                                    price: Double, at time: Date) {
        guard let i = account.conditionalOrders.firstIndex(where: { $0.id == order.id })
        else { return }
        if order.isClose {
            if let limit = order.limitPrice {
                // 触发后挂限价平仓，等价格到限价再平
                account.conditionalOrders[i].triggered = true
                toast = "\(order.symbol) 条件单已触发，等限价 \(Fmt.price(limit)) 平仓"
                return
            }
            executeConditionalClose(&account, order: order, price: price, at: time)
            return
        }
        // 开仓：保证金+手续费已冻结。限价单转成合约限价委托（冻结转移），
        // 市价单按触发价/现价直接开仓。
        if let limit = order.limitPrice {
            let fee: Double = order.margin * order.leverage
                * account.contractMakerRate
            var contractOrder = ContractOrder(
                symbol: order.symbol, isLong: order.isLong,
                leverage: order.leverage, marginMode: order.marginMode,
                margin: order.margin, limitPrice: limit,
                frozen: order.margin + fee)
            contractOrder.note = order.note
            account.contractOrders.insert(contractOrder, at: 0)
            // 条件单冻结时若按吃单费扣的，差额退回对齐挂单费
            let frozenRate: Double = account.contractMakerRate
            _ = frozenRate
        } else {
            let fee: Double = order.margin * order.leverage
                * account.contractTakerRate
            let qty: Double = TradingEngine.contractQuantity(
                margin: order.margin, leverage: order.leverage, entryPrice: price)
            var position = ContractPosition(
                symbol: order.symbol, isLong: order.isLong,
                leverage: order.leverage, marginMode: order.marginMode,
                margin: order.margin, quantity: qty, entryPrice: price)
            position.note = order.note
            position.initialMargin = order.margin
            position.lifecycleOpenFees = fee
            position.trailingExtreme = price
            TradingEngine.insertPosition(position, into: &account.contractPositions)
            account.contractTrades.insert(TradeRecord(
                symbol: order.symbol, side: order.isLong ? .buy : .sell,
                kind: "条件单\(order.isLong ? "开多" : "开空") \(Int(order.leverage))x",
                price: price, quantity: qty, fee: fee,
                total: order.margin + fee, time: time, isMaker: false), at: 0)
        }
        account.conditionalOrders[i].status = .filled
        account.conditionalOrders[i].filledAt = time
        if Date().timeIntervalSince(time) < 180 {
            toast = "\(order.symbol) 条件单触发\(order.isLong ? "开多" : "开空") @ \(Fmt.price(price))"
        }
        Notifier.tradeEvent(account: account, title: "条件单触发",
                            body: "\(order.symbol) \(order.isLong ? "开多" : "开空") @ \(Fmt.price(price))",
                            at: time)
    }

    private func executeConditionalClose(_ account: inout UserAccount,
                                         order: ConditionalOrder,
                                         price: Double, at time: Date) {
        guard let i = account.conditionalOrders.firstIndex(where: { $0.id == order.id })
        else { return }
        account.conditionalOrders[i].status = .filled
        account.conditionalOrders[i].filledAt = time
        let targetID: UUID? = order.positionID
            ?? account.contractPositions.first(where: {
                $0.symbol == order.symbol && $0.isLong == order.isLong
            })?.id
        guard let targetID,
              account.contractPositions.contains(where: { $0.id == targetID })
        else {
            if Date().timeIntervalSince(time) < 180 {
                toast = "\(order.symbol) 条件平仓触发，但仓位已不存在"
            }
            return
        }
        closePositionInAccount(&account, id: targetID,
                               fraction: order.closeFraction ?? 1,
                               price: price, reason: "条件单平仓", at: time,
                               note: order.note)
    }

    // MARK: - 追踪止损 / 反手 / 直接加仓 / 笔记

    func setTrailingStop(id: UUID, percent: Double?, amount: Double?,
                         markPrice: Double) {
        updateAccount { account in
            guard let i = account.contractPositions.firstIndex(where: { $0.id == id })
            else { return }
            account.contractPositions[i].trailingPercent = percent
            account.contractPositions[i].trailingAmount = amount
            if percent != nil || amount != nil {
                let current: Double = markPrice > 0
                    ? markPrice : account.contractPositions[i].entryPrice
                account.contractPositions[i].trailingExtreme =
                    TradingEngine.updatedExtreme(
                        isLong: account.contractPositions[i].isLong,
                        extreme: account.contractPositions[i].trailingExtreme,
                        price: current)
            }
        }
    }

    /// 持仓直接加仓：同方向按现价加保证金，合并均价（吃单费）。
    func addToPosition(id: UUID, margin: Double, price: Double) -> String? {
        guard var account = current else { return "未登录" }
        if margin <= 0 { return "保证金要大于 0" }
        if price <= 0 { return "等行情连接" }
        guard let i = account.contractPositions.firstIndex(where: { $0.id == id })
        else { return "仓位不存在" }
        let leverage: Double = account.contractPositions[i].leverage
        let fee: Double = margin * leverage * account.contractTakerRate
        if margin + fee > account.contractCash {
            return "合约余额不足（需 \(Fmt.money(margin + fee))，先划转）"
        }
        account.contractCash -= margin + fee
        var position = account.contractPositions[i]
        let addQty: Double = TradingEngine.contractQuantity(
            margin: margin, leverage: leverage, entryPrice: price)
        let totalQty: Double = position.quantity + addQty
        position.entryPrice = (position.entryPrice * position.quantity
            + price * addQty) / totalQty
        position.quantity = totalQty
        if position.lifecycleOpenFees != nil {
            position.lifecycleOpenFees =
                (position.lifecycleOpenFees ?? 0) + fee
        }
        position.initialMargin = position.displayMargin + margin
        position.margin += margin
        account.contractPositions[i] = position
        account.contractTrades.insert(TradeRecord(
            symbol: position.symbol, side: position.isLong ? .buy : .sell,
            kind: "合约加仓 \(Int(leverage))x", price: price, quantity: addQty,
            fee: fee, total: margin + fee, isMaker: false), at: 0)
        accounts[account.username] = account
        save()
        Notifier.tradeEvent(account: account, title: "加仓成交",
                            body: "\(position.symbol) @ \(Fmt.price(price)) 量 \(Fmt.qty(addQty))",
                            at: Date())
        return nil
    }

    /// 一键反手：全平原仓，反向开同保证金同杠杆同模式（两边吃单费）。
    func reversePosition(id: UUID, markPrice: Double) -> String? {
        guard var account = current else { return "未登录" }
        if markPrice <= 0 { return "等行情连接" }
        guard let position = account.contractPositions.first(where: { $0.id == id })
        else { return "仓位不存在" }
        let plan = TradingEngine.reversePlan(
            isLong: position.isLong, entryPrice: position.entryPrice,
            markPrice: markPrice, quantity: position.quantity,
            margin: position.margin, leverage: position.leverage,
            takerRate: account.contractTakerRate)
        guard plan.newMargin > 0, plan.newQuantity > 0 else {
            return "原仓已亏完保证金，无法反手"
        }
        let openFee: Double = plan.newMargin * position.leverage
            * account.contractTakerRate
        // 先平仓（结算回合约可用），再用原保证金反向开仓
        closePositionInAccount(&account, id: id, fraction: 1, price: markPrice,
                               reason: "反手平仓", at: Date())
        if plan.newMargin + openFee > account.contractCash {
            accounts[account.username] = account
            save()
            return "已平仓，但合约可用不足以反向开仓（需 \(Fmt.money(plan.newMargin + openFee))）"
        }
        account.contractCash -= plan.newMargin + openFee
        var newPosition = ContractPosition(
            symbol: position.symbol, isLong: !position.isLong,
            leverage: position.leverage, marginMode: position.marginMode,
            margin: plan.newMargin, quantity: plan.newQuantity,
            entryPrice: markPrice)
        newPosition.initialMargin = plan.newMargin
        newPosition.lifecycleOpenFees = openFee
        newPosition.trailingExtreme = markPrice
        newPosition.note = position.note
        TradingEngine.insertPosition(newPosition, into: &account.contractPositions)
        account.contractTrades.insert(TradeRecord(
            symbol: position.symbol, side: position.isLong ? .sell : .buy,
            kind: "反手\(position.isLong ? "开空" : "开多") \(Int(position.leverage))x",
            price: markPrice, quantity: plan.newQuantity, fee: openFee,
            total: plan.newMargin + openFee, isMaker: false), at: 0)
        accounts[account.username] = account
        save()
        toast = "\(position.symbol) 已反手\(position.isLong ? "做空" : "做多") @ \(Fmt.price(markPrice))"
        Notifier.tradeEvent(account: account, title: "反手成交",
                            body: "\(position.symbol) 反手\(position.isLong ? "做空" : "做多") @ \(Fmt.price(markPrice)) 量 \(Fmt.qty(plan.newQuantity))",
                            at: Date())
        return nil
    }

    func setPositionNote(id: UUID, note: String) {
        updateAccount { account in
            guard let i = account.contractPositions.firstIndex(where: { $0.id == id })
            else { return }
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            account.contractPositions[i].note = trimmed.isEmpty ? nil : trimmed
        }
    }

    func setClosedNote(id: UUID, note: String, isOpenNote: Bool) {
        updateAccount { account in
            guard let i = account.closedPositions.firstIndex(where: { $0.id == id })
            else { return }
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            if isOpenNote {
                account.closedPositions[i].openNote = trimmed.isEmpty ? nil : trimmed
            } else {
                account.closedPositions[i].note = trimmed.isEmpty ? nil : trimmed
            }
        }
    }

    func setTradeNote(id: UUID, note: String) {
        updateAccount { account in
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            let value: String? = trimmed.isEmpty ? nil : trimmed
            if let i = account.trades.firstIndex(where: { $0.id == id }) {
                account.trades[i].note = value
            }
            if let i = account.contractTrades.firstIndex(where: { $0.id == id }) {
                account.contractTrades[i].note = value
            }
        }
    }
}
