import Foundation

/// 合约模拟：现货价作标记价，不算资金费。
/// 公式严格按规格：仓位价值=保证金×杠杆，数量=仓位价值÷开仓价，
/// 手续费=成交价值×0.05% 开平各一次，逐仓/全仓强平见 TradingEngine。
extension AppStore {

    // MARK: - 划转

    func transfer(toContract: Bool, amount: Double) -> String? {
        guard var account = current else { return "未登录" }
        if amount <= 0 { return "金额要大于 0" }
        if toContract {
            if amount > account.cash { return "现货可用余额不足" }
            account.cash -= amount
            account.contractCash += amount
        } else {
            if amount > account.contractCash { return "合约可用余额不足" }
            account.contractCash -= amount
            account.cash += amount
        }
        accounts[account.username] = account
        save()
        return nil
    }

    // MARK: - 开仓

    /// 市价开仓（markPrice 为现价）或限价挂单（limitPrice 非 nil）。
    func openContract(symbol: String, isLong: Bool, leverage: Double,
                      marginMode: MarginMode, margin: Double,
                      markPrice: Double, limitPrice: Double?,
                      takeProfit: Double?, stopLoss: Double?,
                      takeProfitAmount: Double? = nil, takeProfitPercent: Double? = nil,
                      stopLossAmount: Double? = nil, stopLossPercent: Double? = nil,
                      autoAddTriggerPrice: Double? = nil, autoAddMargin: Double? = nil,
                      autoAddPercent: Double? = nil,
                      takeProfitCloseFraction: Double? = nil,
                      stopLossCloseFraction: Double? = nil) -> String? {
        guard var account = current else { return "未登录" }
        let lev = min(max(leverage, 1), 100)
        if margin <= 0 { return "保证金要大于 0" }
        let fee = TradingEngine.contractFee(margin: margin, leverage: lev)
        if margin + fee > account.contractCash {
            return "合约余额不足（需保证金+手续费 \(Fmt.money(margin + fee))，先划转）"
        }
        account.contractCash -= margin + fee
        if let limitPrice {
            if limitPrice <= 0 { return "限价要大于 0" }
            var order = ContractOrder(symbol: symbol, isLong: isLong, leverage: lev,
                                      marginMode: marginMode, margin: margin,
                                      limitPrice: limitPrice, frozen: margin + fee,
                                      takeProfit: takeProfit, stopLoss: stopLoss)
            order.takeProfitAmount = takeProfitAmount
            order.takeProfitPercent = takeProfitPercent
            order.stopLossAmount = stopLossAmount
            order.stopLossPercent = stopLossPercent
            order.autoAddTriggerPrice = autoAddTriggerPrice
            order.autoAddMargin = autoAddMargin
            order.autoAddPercent = autoAddPercent
            order.takeProfitCloseFraction = takeProfitCloseFraction
            order.stopLossCloseFraction = stopLossCloseFraction
            if let trigger = autoAddTriggerPrice {
                order.autoAddAbove = trigger >= limitPrice
            }
            account.contractOrders.insert(order, at: 0)
        } else {
            if markPrice <= 0 { return "等行情连接" }
            let qty = TradingEngine.contractQuantity(margin: margin, leverage: lev,
                                                     entryPrice: markPrice)
            var position = ContractPosition(symbol: symbol, isLong: isLong, leverage: lev,
                                            marginMode: marginMode, margin: margin,
                                            quantity: qty, entryPrice: markPrice,
                                            takeProfit: takeProfit, stopLoss: stopLoss)
            position.takeProfitAmount = takeProfitAmount
            position.takeProfitPercent = takeProfitPercent
            position.stopLossAmount = stopLossAmount
            position.stopLossPercent = stopLossPercent
            position.autoAddTriggerPrice = autoAddTriggerPrice
            position.autoAddMargin = autoAddMargin
            position.autoAddPercent = autoAddPercent
            position.takeProfitCloseFraction = takeProfitCloseFraction
            position.stopLossCloseFraction = stopLossCloseFraction
            if let trigger = autoAddTriggerPrice {
                position.autoAddAbove = trigger >= markPrice
            }
            account.contractPositions.insert(position, at: 0)
            account.contractTrades.insert(
                TradeRecord(symbol: symbol, side: isLong ? .buy : .sell,
                            kind: "合约\(isLong ? "开多" : "开空") \(Int(lev))x",
                            price: markPrice, quantity: qty, fee: fee,
                            total: margin + fee), at: 0)
        }
        accounts[account.username] = account
        save()
        return nil
    }

    func cancelContractOrder(_ id: UUID) {
        guard var account = current,
              let i = account.contractOrders.firstIndex(where: { $0.id == id }),
              account.contractOrders[i].status == .open else { return }
        account.contractCash += account.contractOrders[i].frozen
        account.contractOrders[i].frozen = 0
        account.contractOrders[i].status = .cancelled
        accounts[account.username] = account
        save()
    }

    // MARK: - 平仓 / 追加保证金 / 止盈止损

    /// 部分或全部平仓。fraction 0~1。返回错误信息，nil 为成功。
    @discardableResult
    func closePosition(id: UUID, fraction: Double, markPrice: Double,
                       reason: String = "手动平仓") -> String? {
        guard var account = current else { return "未登录" }
        guard markPrice > 0 else { return "等行情连接" }
        guard account.contractPositions.contains(where: { $0.id == id }) else { return "仓位不存在" }
        closePositionInAccount(&account, id: id, fraction: fraction,
                               price: markPrice, reason: reason, at: Date())
        accounts[account.username] = account
        save()
        return nil
    }

    func closeAllPositions(prices: [String: Double]) {
        guard var account = current else { return }
        let ids = account.contractPositions.map { $0.id }
        for id in ids {
            guard let position = account.contractPositions.first(where: { $0.id == id }),
                  let price = prices[position.symbol], price > 0 else { continue }
            closePositionInAccount(&account, id: id, fraction: 1,
                                   price: price, reason: "一键平仓", at: Date())
        }
        accounts[account.username] = account
        save()
    }

    func addMargin(id: UUID, amount: Double) -> String? {
        guard var account = current else { return "未登录" }
        if amount <= 0 { return "金额要大于 0" }
        if amount > account.contractCash { return "合约可用余额不足" }
        guard let i = account.contractPositions.firstIndex(where: { $0.id == id }) else {
            return "仓位不存在"
        }
        account.contractCash -= amount
        account.contractPositions[i].margin += amount
        accounts[account.username] = account
        save()
        return nil
    }

    func setTakeProfitStopLoss(id: UUID, takeProfit: Double?, stopLoss: Double?,
                               takeProfitAmount: Double? = nil, takeProfitPercent: Double? = nil,
                               stopLossAmount: Double? = nil, stopLossPercent: Double? = nil,
                               autoAddTriggerPrice: Double? = nil, autoAddMargin: Double? = nil,
                               autoAddPercent: Double? = nil, markPrice: Double = 0,
                               takeProfitCloseFraction: Double? = nil,
                               stopLossCloseFraction: Double? = nil) {
        guard var account = current,
              let i = account.contractPositions.firstIndex(where: { $0.id == id }) else { return }
        account.contractPositions[i].takeProfit = takeProfit
        account.contractPositions[i].stopLoss = stopLoss
        account.contractPositions[i].takeProfitAmount = takeProfitAmount
        account.contractPositions[i].takeProfitPercent = takeProfitPercent
        account.contractPositions[i].stopLossAmount = stopLossAmount
        account.contractPositions[i].stopLossPercent = stopLossPercent
        account.contractPositions[i].autoAddTriggerPrice = autoAddTriggerPrice
        account.contractPositions[i].autoAddMargin = autoAddMargin
        account.contractPositions[i].autoAddPercent = autoAddPercent
        account.contractPositions[i].takeProfitCloseFraction = takeProfitCloseFraction
        account.contractPositions[i].stopLossCloseFraction = stopLossCloseFraction
        if let trigger = autoAddTriggerPrice, markPrice > 0 {
            account.contractPositions[i].autoAddAbove = trigger >= markPrice
        } else if autoAddTriggerPrice == nil {
            account.contractPositions[i].autoAddAbove = nil
        }
        accounts[account.username] = account
        save()
    }

    func cancelAutoAdd(id: UUID) {
        guard var account = current,
              let i = account.contractPositions.firstIndex(where: { $0.id == id }) else { return }
        account.contractPositions[i].autoAddTriggerPrice = nil
        account.contractPositions[i].autoAddMargin = nil
        account.contractPositions[i].autoAddPercent = nil
        account.contractPositions[i].autoAddAbove = nil
        accounts[account.username] = account
        save()
    }

    /// 全仓预估强平价（其他仓位价格不变时反推），逐仓直接用逐仓公式。
    func estimatedLiquidationPrice(position: ContractPosition,
                                   prices: [String: Double]) -> Double {
        if position.marginMode == .isolated {
            return TradingEngine.isolatedLiquidationPrice(
                isLong: position.isLong, entryPrice: position.entryPrice,
                quantity: position.quantity, margin: position.margin)
        }
        guard let account = current else { return 0 }
        let mark: Double = prices[position.symbol] ?? position.entryPrice
        let pnl: Double = TradingEngine.contractPnL(
            isLong: position.isLong, entryPrice: position.entryPrice,
            markPrice: mark, quantity: position.quantity)
        let equityBase: Double = account.contractEquity(prices: prices) - pnl
        var otherValue: Double = 0
        for other in account.contractPositions
        where other.marginMode == .cross && other.id != position.id {
            let otherPrice: Double = prices[other.symbol] ?? other.entryPrice
            otherValue += other.quantity * otherPrice
        }
        return TradingEngine.crossLiquidationPrice(
            isLong: position.isLong, entryPrice: position.entryPrice,
            quantity: position.quantity, equityBase: equityBase,
            otherCrossPositionValue: otherValue)
    }

    /// 执行自动加仓：同方向按触发价加，保证金从合约可用扣，收开仓手续费，
    /// 数量/保证金合并、开仓价按数量加权。余额不足则取消该自动加仓。
    @discardableResult
    func executeAutoAdd(_ account: inout UserAccount, id: UUID,
                        price: Double, at time: Date) -> Bool {
        guard let i = account.contractPositions.firstIndex(where: { $0.id == id }) else {
            return false
        }
        var position = account.contractPositions[i]
        var addMargin: Double = position.autoAddMargin ?? 0
        if addMargin <= 0, let percent = position.autoAddPercent, percent > 0 {
            addMargin = account.contractCash * min(percent, 100.0) / 100.0
        }
        position.autoAddTriggerPrice = nil
        position.autoAddMargin = nil
        position.autoAddPercent = nil
        position.autoAddAbove = nil
        guard addMargin > 0, price > 0 else {
            account.contractPositions[i] = position
            return true
        }
        let fee: Double = TradingEngine.contractFee(margin: addMargin,
                                                    leverage: position.leverage)
        guard addMargin + fee <= account.contractCash else {
            account.contractPositions[i] = position
            toast = "自动加仓失败：合约可用不足，已取消"
            return true
        }
        account.contractCash -= addMargin + fee
        let addQty: Double = TradingEngine.contractQuantity(
            margin: addMargin, leverage: position.leverage, entryPrice: price)
        let totalQty: Double = position.quantity + addQty
        let weightedEntry: Double =
            (position.entryPrice * position.quantity + price * addQty) / totalQty
        position.entryPrice = weightedEntry
        position.quantity = totalQty
        position.margin += addMargin
        account.contractPositions[i] = position
        account.contractTrades.insert(
            TradeRecord(symbol: position.symbol,
                        side: position.isLong ? .buy : .sell,
                        kind: "合约自动加仓 \(Int(position.leverage))x",
                        price: price, quantity: addQty, fee: fee,
                        total: addMargin + fee, time: time), at: 0)
        return true
    }

    /// 该仓位全部止盈触发价（价格/金额/收益率任一达到即止盈）。
    func takeProfitPrices(_ position: ContractPosition) -> [Double] {
        var result: [Double] = []
        if let tp = position.takeProfit, tp > 0 { result.append(tp) }
        if let amount = position.takeProfitAmount, amount > 0 {
            result.append(TradingEngine.pnlTriggerPrice(
                isLong: position.isLong, isTakeProfit: true,
                entryPrice: position.entryPrice, quantity: position.quantity,
                amount: amount))
        }
        if let percent = position.takeProfitPercent, percent > 0 {
            result.append(TradingEngine.roeTriggerPrice(
                isLong: position.isLong, isTakeProfit: true,
                entryPrice: position.entryPrice, quantity: position.quantity,
                margin: position.margin, percent: percent))
        }
        return result.filter { $0 > 0 }
    }

    func stopLossPrices(_ position: ContractPosition) -> [Double] {
        var result: [Double] = []
        if let sl = position.stopLoss, sl > 0 { result.append(sl) }
        if let amount = position.stopLossAmount, amount > 0 {
            result.append(TradingEngine.pnlTriggerPrice(
                isLong: position.isLong, isTakeProfit: false,
                entryPrice: position.entryPrice, quantity: position.quantity,
                amount: amount))
        }
        if let percent = position.stopLossPercent, percent > 0 {
            result.append(TradingEngine.roeTriggerPrice(
                isLong: position.isLong, isTakeProfit: false,
                entryPrice: position.entryPrice, quantity: position.quantity,
                margin: position.margin, percent: percent))
        }
        return result.filter { $0 > 0 }
    }

    /// 内部平仓：扣平仓手续费，结算保证金+盈亏-手续费（最低 0，不出现负数）。
    func closePositionInAccount(_ account: inout UserAccount, id: UUID, fraction: Double,
                                price: Double, reason: String, at time: Date) {
        guard let i = account.contractPositions.firstIndex(where: { $0.id == id }) else { return }
        var position = account.contractPositions[i]
        let f = min(max(fraction, 0), 1)
        if f <= 0 { return }
        let closeQty = position.quantity * f
        let closeMargin = position.margin * f
        let pnl = TradingEngine.contractPnL(isLong: position.isLong,
                                            entryPrice: position.entryPrice,
                                            markPrice: price, quantity: closeQty)
        let fee = TradingEngine.contractFee(tradeValue: closeQty * price)
        account.contractCash += max(0, closeMargin + pnl - fee)
        account.closedPositions.insert(
            ClosedPosition(symbol: position.symbol, isLong: position.isLong,
                           leverage: position.leverage, marginMode: position.marginMode,
                           margin: closeMargin, quantity: closeQty,
                           entryPrice: position.entryPrice, closePrice: price,
                           pnl: pnl, fee: fee, reason: reason, closedAt: time), at: 0)
        account.contractTrades.insert(
            TradeRecord(symbol: position.symbol, side: position.isLong ? .sell : .buy,
                        kind: "合约平仓·\(reason)", price: price, quantity: closeQty,
                        fee: fee, total: max(0, closeMargin + pnl - fee), time: time,
                        realizedPnL: pnl - fee), at: 0)
        Notifier.tradeEvent(account: account,
                            title: reason.contains("强平") ? "强平提醒" : "平仓成交",
                            body: "\(position.symbol) \(reason) @ \(Fmt.price(price))，盈亏 \(Fmt.money(pnl - fee)) USDT",
                            at: time)
        if f >= 0.999999 {
            account.contractPositions.remove(at: i)
        } else {
            position.quantity -= closeQty
            position.margin -= closeMargin
            account.contractPositions[i] = position
        }
    }

    // MARK: - 限价成交 / 止盈止损 / 强平检查

    /// 每笔 aggTrade（持仓币种）触发：检查该币的限价、止盈止损、逐仓强平，
    /// 以及全仓强平。prices 为全部最新价（算全仓权益用）。
    func handleAggTrade(symbol: String, price: Double, prices: [String: Double]) {
        guard price > 0, var account = current else { return }
        var allPrices = prices
        allPrices[symbol] = price
        if checkContractTriggers(&account, prices: allPrices, at: Date()) {
            accounts[account.username] = account
            save()
        }
    }

    /// 返回是否有变化。onTick（1 秒）和 aggTrade 共用。
    @discardableResult
    func checkContractTriggers(_ account: inout UserAccount,
                               prices: [String: Double], at time: Date) -> Bool {
        var changed = false
        // 限价开仓单触价成交（按限价成交）
        for i in account.contractOrders.indices where account.contractOrders[i].status == .open {
            let order = account.contractOrders[i]
            guard let price = prices[order.symbol], price > 0 else { continue }
            let hit = order.isLong ? price <= order.limitPrice : price >= order.limitPrice
            if hit {
                let qty = TradingEngine.contractQuantity(margin: order.margin,
                                                         leverage: order.leverage,
                                                         entryPrice: order.limitPrice)
                var position = ContractPosition(symbol: order.symbol, isLong: order.isLong,
                                                leverage: order.leverage,
                                                marginMode: order.marginMode,
                                                margin: order.margin, quantity: qty,
                                                entryPrice: order.limitPrice,
                                                takeProfit: order.takeProfit,
                                                stopLoss: order.stopLoss)
                position.takeProfitAmount = order.takeProfitAmount
                position.takeProfitPercent = order.takeProfitPercent
                position.stopLossAmount = order.stopLossAmount
                position.stopLossPercent = order.stopLossPercent
                position.autoAddTriggerPrice = order.autoAddTriggerPrice
                position.autoAddMargin = order.autoAddMargin
                position.autoAddPercent = order.autoAddPercent
                position.autoAddAbove = order.autoAddAbove
                position.takeProfitCloseFraction = order.takeProfitCloseFraction
                position.stopLossCloseFraction = order.stopLossCloseFraction
                account.contractPositions.insert(position, at: 0)
                let fee = TradingEngine.contractFee(margin: order.margin, leverage: order.leverage)
                account.contractTrades.insert(
                    TradeRecord(symbol: order.symbol, side: order.isLong ? .buy : .sell,
                                kind: "合约限价\(order.isLong ? "开多" : "开空") \(Int(order.leverage))x",
                                price: order.limitPrice, quantity: qty, fee: fee,
                                total: order.frozen, time: time), at: 0)
                account.contractOrders[i].status = .filled
                account.contractOrders[i].filledAt = time
                account.contractOrders[i].frozen = 0
                changed = true
            }
        }
        // 自动加仓（价格到触发价同方向加仓，一次性）
        for id in account.contractPositions.map({ $0.id }) {
            guard let position = account.contractPositions.first(where: { $0.id == id }),
                  let trigger = position.autoAddTriggerPrice, trigger > 0,
                  let price = prices[position.symbol], price > 0 else { continue }
            let above: Bool = position.autoAddAbove ?? (trigger >= position.entryPrice)
            let hit: Bool = above ? price >= trigger : price <= trigger
            if hit, executeAutoAdd(&account, id: id, price: price, at: time) {
                changed = true
            }
        }
        // 止盈止损（触发价/利润金额/收益率任一达到）+ 逐仓强平
        let positionIDs = account.contractPositions.map { $0.id }
        for id in positionIDs {
            guard let position = account.contractPositions.first(where: { $0.id == id }),
                  let price = prices[position.symbol], price > 0 else { continue }
            var reason: String? = nil
            var closePrice = price
            let tpHit: Bool = takeProfitPrices(position).contains {
                position.isLong ? price >= $0 : price <= $0
            }
            let slHit: Bool = stopLossPrices(position).contains {
                position.isLong ? price <= $0 : price >= $0
            }
            if tpHit {
                reason = "止盈"
            } else if slHit {
                reason = "止损"
            } else if position.marginMode == .isolated {
                let liq = TradingEngine.isolatedLiquidationPrice(
                    isLong: position.isLong, entryPrice: position.entryPrice,
                    quantity: position.quantity, margin: position.margin)
                if (position.isLong ? price <= liq : price >= liq) {
                    reason = "强平"
                    closePrice = liq > 0 ? liq : price
                }
            }
            if let reason {
                let fraction: Double = reason == "止盈"
                    ? (position.takeProfitCloseFraction ?? 1.0)
                    : (reason == "止损" ? (position.stopLossCloseFraction ?? 1.0) : 1.0)
                closePositionInAccount(&account, id: id, fraction: fraction,
                                       price: closePrice, reason: reason, at: time)
                // 部分平仓后清掉已触发的那侧，避免下一秒重复触发
                if fraction < 0.999999,
                   let j = account.contractPositions.firstIndex(where: { $0.id == id }) {
                    if reason == "止盈" {
                        account.contractPositions[j].takeProfit = nil
                        account.contractPositions[j].takeProfitAmount = nil
                        account.contractPositions[j].takeProfitPercent = nil
                        account.contractPositions[j].takeProfitCloseFraction = nil
                    } else if reason == "止损" {
                        account.contractPositions[j].stopLoss = nil
                        account.contractPositions[j].stopLossAmount = nil
                        account.contractPositions[j].stopLossPercent = nil
                        account.contractPositions[j].stopLossCloseFraction = nil
                    }
                }
                changed = true
            }
        }
        // 全仓强平：账户权益 ≤ 所有全仓仓位价值(按现价)×0.4%
        let crossPositions = account.contractPositions.filter { $0.marginMode == .cross }
        if !crossPositions.isEmpty {
            let values = crossPositions.map {
                $0.quantity * (prices[$0.symbol] ?? $0.entryPrice)
            }
            let equity = account.contractEquity(prices: prices)
            if TradingEngine.crossShouldLiquidate(totalEquity: equity,
                                                  crossPositionValues: values) {
                for position in crossPositions {
                    let price = prices[position.symbol] ?? position.entryPrice
                    closePositionInAccount(&account, id: position.id, fraction: 1,
                                           price: price, reason: "全仓强平", at: time)
                }
                changed = true
            }
        }
        return changed
    }

    /// 离线补算合约：用 K 线高低价补限价成交、止盈止损、逐仓强平。
    func catchUpContractOffline(candlesBySymbol: [String: [Candle]]) {
        guard var account = current else { return }
        var changed = false
        // 限价单
        for i in account.contractOrders.indices where account.contractOrders[i].status == .open {
            let order = account.contractOrders[i]
            guard let candles = candlesBySymbol[order.symbol] else { continue }
            for candle in candles where candle.time >= order.createdAt {
                let hit = order.isLong ? candle.low <= order.limitPrice
                                       : candle.high >= order.limitPrice
                if hit {
                    var prices = [order.symbol: order.limitPrice]
                    prices[order.symbol] = order.limitPrice
                    if checkContractTriggers(&account, prices: prices, at: candle.time) {
                        changed = true
                    }
                    break
                }
            }
        }
        // 持仓：逐根 K 线用最不利价检查止损/强平，用最有利价检查止盈，
        // 自动加仓按触发方向用高/低价判断、按触发价成交后继续逐根检查。
        let positionIDs = account.contractPositions.map { $0.id }
        for id in positionIDs {
            guard let first = account.contractPositions.first(where: { $0.id == id }),
                  let candles = candlesBySymbol[first.symbol] else { continue }
            for candle in candles where candle.time >= first.createdAt {
                guard let position = account.contractPositions.first(where: { $0.id == id })
                else { break }
                // 自动加仓
                if let trigger = position.autoAddTriggerPrice, trigger > 0 {
                    let above: Bool = position.autoAddAbove ?? (trigger >= position.entryPrice)
                    let hit: Bool = above ? candle.high >= trigger : candle.low <= trigger
                    if hit, executeAutoAdd(&account, id: id, price: trigger, at: candle.time) {
                        changed = true
                    }
                }
                guard let current = account.contractPositions.first(where: { $0.id == id })
                else { break }
                let adverse = current.isLong ? candle.low : candle.high
                let favorable = current.isLong ? candle.high : candle.low
                var reason: String? = nil
                var closePrice = adverse
                if current.marginMode == .isolated {
                    let liq = TradingEngine.isolatedLiquidationPrice(
                        isLong: current.isLong, entryPrice: current.entryPrice,
                        quantity: current.quantity, margin: current.margin)
                    if (current.isLong ? adverse <= liq : adverse >= liq) {
                        reason = "强平（离线补算）"
                        closePrice = liq > 0 ? liq : adverse
                    }
                }
                if reason == nil {
                    for sl in stopLossPrices(current)
                    where current.isLong ? adverse <= sl : adverse >= sl {
                        reason = "止损（离线补算）"
                        closePrice = sl
                        break
                    }
                }
                if reason == nil {
                    for tp in takeProfitPrices(current)
                    where current.isLong ? favorable >= tp : favorable <= tp {
                        reason = "止盈（离线补算）"
                        closePrice = tp
                        break
                    }
                }
                if let reason {
                    let isTP: Bool = reason.hasPrefix("止盈")
                    let isSL: Bool = reason.hasPrefix("止损")
                    let fraction: Double = isTP
                        ? (current.takeProfitCloseFraction ?? 1.0)
                        : (isSL ? (current.stopLossCloseFraction ?? 1.0) : 1.0)
                    closePositionInAccount(&account, id: id, fraction: fraction,
                                           price: closePrice, reason: reason, at: candle.time)
                    changed = true
                    if fraction < 0.999999,
                       let j = account.contractPositions.firstIndex(where: { $0.id == id }) {
                        if isTP {
                            account.contractPositions[j].takeProfit = nil
                            account.contractPositions[j].takeProfitAmount = nil
                            account.contractPositions[j].takeProfitPercent = nil
                            account.contractPositions[j].takeProfitCloseFraction = nil
                        } else if isSL {
                            account.contractPositions[j].stopLoss = nil
                            account.contractPositions[j].stopLossAmount = nil
                            account.contractPositions[j].stopLossPercent = nil
                            account.contractPositions[j].stopLossCloseFraction = nil
                        }
                        continue
                    }
                    break
                }
            }
        }
        if changed {
            accounts[account.username] = account
            save()
            toast = "已按离线期间行情补算合约"
        }
    }
}
