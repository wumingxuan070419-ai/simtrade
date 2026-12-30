import Foundation

/// 合约模拟：有永续合约时用合约标记价+资金费，没有/连不上退回现货价不计资金费。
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
                      stopLossCloseFraction: Double? = nil,
                      book: [BookLevel] = [], filter: SymbolFilter? = nil,
                      note: String? = nil) -> String? {
        guard var account = current else { return "未登录" }
        let lev = min(max(leverage, 1), 100)
        if margin <= 0 { return "保证金要大于 0" }
        if let limitPrice, limitPrice <= 0 { return "限价要大于 0" }
        if limitPrice == nil, markPrice <= 0 { return "等行情连接" }
        let isMaker: Bool = limitPrice != nil
        let rate: Double = isMaker ? account.contractMakerRate
                                   : account.contractTakerRate
        let refPrice: Double = limitPrice ?? markPrice
        // 数量自动按步进向下取整，保证金按取整后数量反算，不误拦能下的单。
        var effectiveMargin: Double = margin
        var flooredQty: Double? = nil
        if refPrice > 0 {
            let estQty: Double = TradingEngine.contractQuantity(
                margin: margin, leverage: lev, entryPrice: refPrice)
            let qty: Double = TradingEngine.floorToStep(
                estQty, step: filter?.stepSize ?? 0)
            flooredQty = qty
            if qty > 0 {
                effectiveMargin = qty * refPrice / lev
            }
            if let error = TradingEngine.validateOrder(
                price: limitPrice, quantity: estQty,
                notional: effectiveMargin * lev, filter: filter) {
                return error
            }
        }
        var fee = effectiveMargin * lev * rate
        if effectiveMargin + fee > account.contractCash {
            return "合约余额不足（需保证金+手续费 \(Fmt.money(effectiveMargin + fee))，先划转）"
        }
        account.contractCash -= effectiveMargin + fee
        if let limitPrice {
            var order = ContractOrder(symbol: symbol, isLong: isLong, leverage: lev,
                                      marginMode: marginMode, margin: effectiveMargin,
                                      limitPrice: limitPrice, frozen: effectiveMargin + fee,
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
            order.note = note
            order.quantity = flooredQty
            account.contractOrders.insert(order, at: 0)
        } else {
            // 市价按盘口深度逐档成交；深度不够的剩余量按标记价，
            // 开仓量永远等于请求量，不被盘口深度截断。
            var entryPrice: Double = markPrice
            var qty: Double = flooredQty ?? TradingEngine.contractQuantity(
                margin: margin, leverage: lev, entryPrice: markPrice)
            var usedMargin: Double = effectiveMargin
            var slippage: Double? = nil
            var partialNote: String? = nil
            if !book.isEmpty {
                if let fill = TradingEngine.depthBlendedFill(
                    quantity: qty, levels: book, isBuy: isLong,
                    markPrice: markPrice, feeRate: rate) {
                    entryPrice = fill.avgPrice
                    qty = fill.quantity
                    usedMargin = fill.gross / lev
                    slippage = fill.slippagePercent
                    let actualFee: Double = fill.fee
                    account.contractCash += (effectiveMargin + fee) - (usedMargin + actualFee)
                    fee = actualFee
                    if fill.isPartial {
                        partialNote = "盘口深度不够，剩余量按标记价成交：开仓量 \(Fmt.qty(qty))，均价 \(Fmt.price(entryPrice))，滑点 \(String(format: "%.3f", fill.slippagePercent))%"
                    } else {
                        partialNote = "成交均价 \(Fmt.price(entryPrice))，滑点 \(String(format: "%.3f", fill.slippagePercent))%"
                    }
                }
            } else {
                partialNote = "无盘口数据，按标记价 \(Fmt.price(markPrice)) 成交"
            }
            var position = ContractPosition(symbol: symbol, isLong: isLong, leverage: lev,
                                            marginMode: marginMode, margin: usedMargin,
                                            quantity: qty, entryPrice: entryPrice,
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
            position.note = note
            position.initialMargin = usedMargin
            position.lifecycleOpenFees = fee
            position.trailingExtreme = entryPrice
            if let trigger = autoAddTriggerPrice {
                position.autoAddAbove = trigger >= entryPrice
            }
            TradingEngine.insertPosition(position, into: &account.contractPositions)
            account.contractTrades.insert(
                TradeRecord(symbol: symbol, side: isLong ? .buy : .sell,
                            kind: "合约\(isLong ? "开多" : "开空") \(Int(lev))x",
                            price: entryPrice, quantity: qty, fee: fee,
                            total: usedMargin + fee,
                            slippagePercent: slippage, isMaker: false), at: 0)
            fillNote = partialNote
            Notifier.tradeEvent(account: account, title: "合约开仓成交",
                                body: "\(symbol) \(isLong ? "开多" : "开空") @ \(Fmt.price(entryPrice)) 量 \(Fmt.qty(qty)) 手续费 \(Fmt.money(fee)) USDT",
                                at: Date())
        }
        accounts[account.username] = account
        save()
        return nil
    }

    func cancelContractOrder(_ id: UUID) {
        guard var account = current,
              let i = account.contractOrders.firstIndex(where: { $0.id == id }),
              account.contractOrders[i].status.isOpen else { return }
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
                       reason: String = "手动平仓",
                       book: [BookLevel] = [], note: String? = nil) -> String? {
        guard var account = current else { return "未登录" }
        guard markPrice > 0 else { return "等行情连接" }
        guard let position = account.contractPositions.first(where: { $0.id == id })
        else { return "仓位不存在" }
        // 单个平仓和一键平仓一样：按请求比例精确平（50% 就平一半、
        // 100% 全平），盘口只用来定价。旧逻辑深度不够只平盘口量，
        // 数量/保证金几乎不变，错币盘口价还把权益算爆。
        var price: Double = markPrice
        var slippage: Double? = nil
        let exactFraction: Double = min(max(fraction, 0), 1)
        if !book.isEmpty {
            let targetQty: Double = position.quantity * exactFraction
            if let fill = TradingEngine.depthBlendedFill(
                quantity: targetQty, levels: book, isBuy: !position.isLong,
                markPrice: markPrice, feeRate: account.contractTakerRate) {
                price = fill.avgPrice
                slippage = fill.slippagePercent
                fillNote = fill.isPartial
                    ? "盘口深度不够，剩余量按标记价平：平了 \(Fmt.qty(targetQty))（\(Int(exactFraction * 100))%），均价 \(Fmt.price(price))"
                    : "平仓均价 \(Fmt.price(price))，滑点 \(String(format: "%.3f", fill.slippagePercent))%"
            }
        } else {
            fillNote = "无盘口数据，按标记价 \(Fmt.price(markPrice)) 平仓"
        }
        closePositionInAccount(&account, id: id, fraction: exactFraction,
                               price: price, reason: reason, at: Date(),
                               slippagePercent: slippage, note: note)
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
        account.contractPositions[i].initialMargin =
            account.contractPositions[i].displayMargin + amount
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
                               stopLossCloseFraction: Double? = nil,
                               takeProfitTranches: [TakeProfitTranche]? = nil) {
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
        account.contractPositions[i].takeProfitTranches =
            (takeProfitTranches?.isEmpty ?? true) ? nil : takeProfitTranches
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
        // 永远用账户里的最新仓位重算，避免追加保证金后卡片/K线拿旧快照。
        let livePosition: ContractPosition = current?.contractPositions
            .first(where: { $0.id == position.id }) ?? position
        if livePosition.marginMode == .isolated {
            return TradingEngine.isolatedLiquidationPrice(
                isLong: livePosition.isLong, entryPrice: livePosition.entryPrice,
                quantity: livePosition.quantity, margin: livePosition.margin)
        }
        guard let account = current else { return 0 }
        let mark: Double = prices[livePosition.symbol] ?? livePosition.entryPrice
        let pnl: Double = TradingEngine.contractPnL(
            isLong: livePosition.isLong, entryPrice: livePosition.entryPrice,
            markPrice: mark, quantity: livePosition.quantity)
        let equityBase: Double = account.crossEquity(prices: prices) - pnl
        var otherValue: Double = 0
        for other in account.contractPositions
        where other.marginMode == .cross && other.id != livePosition.id {
            let otherPrice: Double = prices[other.symbol] ?? other.entryPrice
            otherValue += other.quantity * otherPrice
        }
        return TradingEngine.crossLiquidationPrice(
            isLong: livePosition.isLong, entryPrice: livePosition.entryPrice,
            quantity: livePosition.quantity, equityBase: equityBase,
            otherCrossPositionValue: otherValue)
    }

    /// 开仓区预估强平价：逐仓只看杠杆；全仓按全仓权益兜底，
    /// 保证金/杠杆越大仓位越大、强平价越靠近开仓价。
    /// 同币同向已有全仓仓位时按合并后仓位（加权均价）预估。
    func estimatedOpenLiquidationPrice(symbol: String, isLong: Bool,
                                       leverage: Double, marginMode: MarginMode,
                                       margin: Double, entryPrice: Double,
                                       prices: [String: Double]) -> Double {
        guard margin > 0, entryPrice > 0 else { return 0 }
        let lev = min(max(leverage, 1), 100)
        if marginMode == .isolated {
            return TradingEngine.estimatedOpenLiquidationPrice(
                isLong: isLong, entryPrice: entryPrice, margin: margin,
                leverage: lev, marginMode: .isolated,
                equityBase: margin, otherCrossValue: 0)
        }
        guard let account = current else { return 0 }
        let rate: Double = account.contractTakerRate
        let fee: Double = margin * lev * rate
        let newQty: Double = TradingEngine.contractQuantity(
            margin: margin, leverage: lev, entryPrice: entryPrice)
        let existing = account.contractPositions.first(where: {
            $0.marginMode == .cross && $0.symbol == symbol && $0.isLong == isLong
        })
        var otherValue: Double = 0
        for other in account.contractPositions
        where other.marginMode == .cross && other.id != existing?.id {
            otherValue += other.quantity * (prices[other.symbol] ?? other.entryPrice)
        }
        let mark: Double = prices[symbol] ?? entryPrice
        if let existing {
            let totalQty: Double = existing.quantity + newQty
            let weightedEntry: Double = totalQty > 0
                ? (existing.entryPrice * existing.quantity
                    + entryPrice * newQty) / totalQty : entryPrice
            let existingPnL: Double = TradingEngine.contractPnL(
                isLong: isLong, entryPrice: existing.entryPrice,
                markPrice: mark, quantity: existing.quantity)
            let newPnL: Double = TradingEngine.contractPnL(
                isLong: isLong, entryPrice: entryPrice,
                markPrice: mark, quantity: newQty)
            let equityBase: Double = account.crossEquity(prices: prices)
                - fee - existingPnL - newPnL
            return TradingEngine.crossLiquidationPrice(
                isLong: isLong, entryPrice: weightedEntry, quantity: totalQty,
                equityBase: equityBase, otherCrossPositionValue: otherValue)
        }
        let newPnL: Double = TradingEngine.contractPnL(
            isLong: isLong, entryPrice: entryPrice,
            markPrice: mark, quantity: newQty)
        let equityBase: Double = account.crossEquity(prices: prices) - fee - newPnL
        return TradingEngine.estimatedOpenLiquidationPrice(
            isLong: isLong, entryPrice: entryPrice, margin: margin,
            leverage: lev, marginMode: .cross,
            equityBase: equityBase, otherCrossValue: otherValue)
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
        let fee: Double = addMargin * position.leverage * account.contractTakerRate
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
        if position.lifecycleOpenFees != nil {
            position.lifecycleOpenFees =
                (position.lifecycleOpenFees ?? 0) + fee
        }
        position.initialMargin = position.displayMargin + addMargin
        position.margin += addMargin
        account.contractPositions[i] = position
        account.contractTrades.insert(
            TradeRecord(symbol: position.symbol,
                        side: position.isLong ? .buy : .sell,
                        kind: "合约自动加仓 \(Int(position.leverage))x",
                        price: price, quantity: addQty, fee: fee,
                        total: addMargin + fee, time: time, isMaker: false), at: 0)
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
                                price: Double, reason: String, at time: Date,
                                slippagePercent: Double? = nil,
                                note: String? = nil) {
        guard let i = account.contractPositions.firstIndex(where: { $0.id == id }) else { return }
        var position = account.contractPositions[i]
        let f = min(max(fraction, 0), 1)
        if f <= 0 { return }
        let closeQty = position.quantity * f
        let closeMargin = position.margin * f
        let pnl = TradingEngine.contractPnL(isLong: position.isLong,
                                            entryPrice: position.entryPrice,
                                            markPrice: price, quantity: closeQty)
        let fee = closeQty * price * account.contractTakerRate
        // 逐仓结算最低 0（亏完保证金为止）；全仓结算可为负，
        // 由合约可用/其他全仓仓位抵扣，逐笔钳 0 会凭空造钱。
        let settlement: Double = position.marginMode == .cross
            ? closeMargin + pnl - fee
            : max(0, closeMargin + pnl - fee)
        account.contractCash += settlement
        // v2.6.4 最终全平汇总这仓总共赚：分批记录只记本次，
        // 最终那条带全仓总盈亏（扣开/平手续费、含资金费）。
        // 老仓没有生命周期累计（lifecycleOpenFees=nil）时不写 total，
        // 显示层按同仓历史记录回算，避免漏掉旧分批。
        let isFinalClose = f >= 0.999999
        let fundingAllocated: Double = (position.fundingNet ?? 0) * f
        var totalPnL: Double? = nil
        var totalMargin: Double? = nil
        var totalQuantity: Double? = nil
        var totalClosePrice: Double? = nil
        if isFinalClose, let openFees = position.lifecycleOpenFees {
            totalPnL = (position.lifecycleClosedPnL ?? 0) + pnl
                - (position.lifecycleClosedFees ?? 0) - fee - openFees
                + (position.lifecycleClosedFunding ?? 0) + fundingAllocated
            totalMargin = (position.lifecycleClosedMargin ?? 0) + closeMargin
            totalQuantity = (position.lifecycleClosedQuantity ?? 0) + closeQty
            let closeValue: Double = (position.lifecycleCloseValue ?? 0)
                + closeQty * price
            totalClosePrice = (totalQuantity ?? 0) > 0
                ? closeValue / (totalQuantity ?? 1) : price
        }
        var closedRecord = ClosedPosition(
            symbol: position.symbol, isLong: position.isLong,
            leverage: position.leverage, marginMode: position.marginMode,
            margin: closeMargin, quantity: closeQty,
            entryPrice: position.entryPrice, closePrice: price,
            pnl: pnl, fee: fee, reason: reason, closedAt: time,
            openedAt: position.createdAt,
            fundingNet: position.fundingNet.map { $0 * f },
            note: note, openNote: position.note)
        closedRecord.positionID = position.id
        closedRecord.isFinalClose = isFinalClose
        closedRecord.totalPnL = totalPnL
        closedRecord.totalMargin = totalMargin
        closedRecord.totalQuantity = totalQuantity
        closedRecord.totalClosePrice = totalClosePrice
        account.closedPositions.insert(closedRecord, at: 0)
        account.contractTrades.insert(
            TradeRecord(symbol: position.symbol, side: position.isLong ? .sell : .buy,
                        kind: "合约平仓·\(reason)", price: price, quantity: closeQty,
                        fee: fee, total: settlement, time: time,
                        realizedPnL: pnl - fee,
                        slippagePercent: slippagePercent, isMaker: false), at: 0)
        if Date().timeIntervalSince(time) < 180,
           reason.contains("强平") || reason.contains("止盈")
            || reason.contains("止损") || reason.contains("追踪") {
            toast = "\(position.symbol) \(reason) @ \(Fmt.price(price))，盈亏 \(Fmt.money(pnl - fee)) USDT"
        }
        Notifier.tradeEvent(account: account,
                            title: reason.contains("强平") ? "强平提醒" : "平仓成交",
                            body: "\(position.symbol) \(reason) @ \(Fmt.price(price))，盈亏 \(Fmt.money(pnl - fee)) USDT",
                            at: time)
        if f >= 0.999999 {
            account.contractPositions.remove(at: i)
        } else {
            position.quantity -= closeQty
            position.margin -= closeMargin
            // 已平部分的资金费已记进历史，剩余仓位只留未平比例，避免重复计
            if let funding = position.fundingNet {
                position.fundingNet = funding * (1 - f)
            }
            if let initial = position.initialMargin {
                position.initialMargin = initial * (1 - f)
            }
            // 已平部分累计进生命周期，最终全平时算总共赚
            if position.lifecycleOpenFees != nil {
                position.lifecycleClosedPnL =
                    (position.lifecycleClosedPnL ?? 0) + pnl
                position.lifecycleClosedFees =
                    (position.lifecycleClosedFees ?? 0) + fee
                position.lifecycleClosedFunding =
                    (position.lifecycleClosedFunding ?? 0) + fundingAllocated
                position.lifecycleClosedMargin =
                    (position.lifecycleClosedMargin ?? 0) + closeMargin
                position.lifecycleClosedQuantity =
                    (position.lifecycleClosedQuantity ?? 0) + closeQty
                position.lifecycleCloseValue =
                    (position.lifecycleCloseValue ?? 0) + closeQty * price
            }
            account.contractPositions[i] = position
        }
    }

    // MARK: - 限价成交 / 止盈止损 / 强平检查

    /// 每笔 aggTrade（持仓币种）触发：检查该币的限价、止盈止损、逐仓强平，
    /// 以及全仓强平。prices 为全部最新价（算全仓权益用）。
    func handleAggTrade(symbol: String, price: Double, prices: [String: Double],
                        markPrices: [String: Double] = [:]) {
        guard price > 0, var account = current else { return }
        var allPrices = prices
        allPrices[symbol] = price
        if checkContractTriggers(&account, prices: allPrices,
                                 markPrices: markPrices, at: Date()) {
            accounts[account.username] = account
            save()
        }
    }

    /// 返回是否有变化。onTick（1 秒）和 aggTrade 共用。
    @discardableResult
    func checkContractTriggers(_ account: inout UserAccount,
                               prices: [String: Double],
                               markPrices: [String: Double] = [:],
                               at time: Date) -> Bool {
        // 标记价优先（浮盈/强平/止盈止损），没有合约标记价退回现货价
        func mark(_ symbol: String) -> Double? {
            if let value = markPrices[symbol], value > 0 { return value }
            if let value = prices[symbol], value > 0 { return value }
            return nil
        }
        var changed = false
        // 限价开仓单触价成交（按限价成交）
        for i in account.contractOrders.indices where account.contractOrders[i].status.isOpen {
            let order = account.contractOrders[i]
            guard let price = prices[order.symbol], price > 0 else { continue }
            let hit = order.isLong ? price <= order.limitPrice : price >= order.limitPrice
            if hit {
                let qty = order.quantity ?? TradingEngine.contractQuantity(
                    margin: order.margin, leverage: order.leverage,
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
                position.note = order.note
                position.initialMargin = order.margin
                position.lifecycleOpenFees = order.margin * order.leverage
                    * account.contractMakerRate
                position.trailingExtreme = order.limitPrice
                TradingEngine.insertPosition(position, into: &account.contractPositions)
                let fee = order.margin * order.leverage * account.contractMakerRate
                // 冻结时按挂单费预扣，差额退回（老冻结含旧费率时也对齐）
                account.contractCash += order.frozen - (order.margin + fee)
                account.contractTrades.insert(
                    TradeRecord(symbol: order.symbol, side: order.isLong ? .buy : .sell,
                                kind: "合约限价\(order.isLong ? "开多" : "开空") \(Int(order.leverage))x",
                                price: order.limitPrice, quantity: qty, fee: fee,
                                total: order.margin + fee, time: time,
                                isMaker: true), at: 0)
                account.contractOrders[i].status = .filled
                account.contractOrders[i].filledQuantity = account.contractOrders[i].quantity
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
                  let price = mark(position.symbol), price > 0 else { continue }
            // 追踪止损极值跟踪（标记价）
            if position.trailingPercent != nil || position.trailingAmount != nil {
                let extreme: Double = TradingEngine.updatedExtreme(
                    isLong: position.isLong, extreme: position.trailingExtreme,
                    price: price)
                if extreme != position.trailingExtreme,
                   let j = account.contractPositions.firstIndex(where: { $0.id == id }) {
                    account.contractPositions[j].trailingExtreme = extreme
                    changed = true
                }
            }
            // 分批止盈：跳空穿过几档就连平几档，各档数量独立。
            let hitTranches = (position.takeProfitTranches ?? [])
                .filter { position.isLong ? price >= $0.price : price <= $0.price }
                .sorted { position.isLong ? $0.price < $1.price
                                          : $0.price > $1.price }
            if !hitTranches.isEmpty {
                for tranche in hitTranches {
                    guard let current = account.contractPositions
                        .first(where: { $0.id == id }) else { break }
                    let fraction = TradingEngine.trancheCloseFraction(
                        closeQuantity: tranche.closeQuantity,
                        currentQuantity: current.quantity)
                    guard fraction > 0 else { continue }
                    closePositionInAccount(
                        &account, id: id, fraction: fraction, price: price,
                        reason: "止盈分批", at: time)
                    changed = true
                    if fraction < 0.999999,
                       let j = account.contractPositions
                        .firstIndex(where: { $0.id == id }) {
                        var rest = account.contractPositions[j]
                            .takeProfitTranches ?? []
                        rest.removeAll { $0.id == tranche.id }
                        account.contractPositions[j].takeProfitTranches =
                            rest.isEmpty ? nil : rest
                    }
                }
                continue
            }
            var reason: String? = nil
            var closePrice = price
            let tpHit: Bool = takeProfitPrices(position).contains {
                position.isLong ? price >= $0 : price <= $0
            }
            let slHit: Bool = stopLossPrices(position).contains {
                position.isLong ? price <= $0 : price >= $0
            }
            let trailingHit: Bool = TradingEngine.trailingHit(
                isLong: position.isLong, price: price,
                extreme: TradingEngine.updatedExtreme(
                    isLong: position.isLong, extreme: position.trailingExtreme,
                    price: price),
                percent: position.trailingPercent,
                amount: position.trailingAmount, quantity: position.quantity)
            if tpHit {
                reason = "止盈"
            } else if slHit {
                reason = "止损"
            } else if trailingHit {
                reason = "追踪止损"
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
                    ? TradingEngine.normalizedCloseFraction(position.takeProfitCloseFraction)
                    : (reason == "止损" ? TradingEngine.normalizedCloseFraction(position.stopLossCloseFraction) : 1.0)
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
                    } else if reason == "止损" || reason == "追踪止损" {
                        account.contractPositions[j].stopLoss = nil
                        account.contractPositions[j].stopLossAmount = nil
                        account.contractPositions[j].stopLossPercent = nil
                        account.contractPositions[j].stopLossCloseFraction = nil
                        account.contractPositions[j].trailingPercent = nil
                        account.contractPositions[j].trailingAmount = nil
                    }
                }
                changed = true
            }
        }
        // 全仓强平：账户权益 ≤ 所有全仓仓位价值(按现价)×0.4%
        let crossPositions = account.contractPositions.filter { $0.marginMode == .cross }
        if !crossPositions.isEmpty {
            let values = crossPositions.map {
                $0.quantity * (mark($0.symbol) ?? $0.entryPrice)
            }
            var equityPrices = prices
            for (symbol, value) in markPrices where value > 0 {
                equityPrices[symbol] = value
            }
            let equity = account.crossEquity(prices: equityPrices)
            if TradingEngine.crossShouldLiquidate(totalEquity: equity,
                                                  crossPositionValues: values) {
                for position in crossPositions {
                    let price = mark(position.symbol) ?? position.entryPrice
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
        if catchUpConditionalOffline(&account, candlesBySymbol: candlesBySymbol) {
            changed = true
        }
        // 限价单
        for i in account.contractOrders.indices where account.contractOrders[i].status.isOpen {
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
                // 分批止盈离线补算：这根 K 线穿过几档连平几档，
                // 按各档触发价成交，剩下的档位留着等后面的 K 线。
                let hitTranches = (current.takeProfitTranches ?? [])
                    .filter { current.isLong ? favorable >= $0.price
                                             : favorable <= $0.price }
                    .sorted { current.isLong ? $0.price < $1.price
                                             : $0.price > $1.price }
                if reason == nil, !hitTranches.isEmpty {
                    for tranche in hitTranches {
                        guard let now = account.contractPositions
                            .first(where: { $0.id == id }) else { break }
                        let fraction = TradingEngine.trancheCloseFraction(
                            closeQuantity: tranche.closeQuantity,
                            currentQuantity: now.quantity)
                        guard fraction > 0 else { continue }
                        closePositionInAccount(
                            &account, id: id, fraction: fraction,
                            price: tranche.price,
                            reason: "止盈分批（离线补算）", at: candle.time)
                        changed = true
                        if fraction < 0.999999,
                           let j = account.contractPositions
                            .firstIndex(where: { $0.id == id }) {
                            var rest = account.contractPositions[j]
                                .takeProfitTranches ?? []
                            rest.removeAll { $0.id == tranche.id }
                            account.contractPositions[j].takeProfitTranches =
                                rest.isEmpty ? nil : rest
                        }
                    }
                    continue
                }
                if reason == nil {
                    for tp in takeProfitPrices(current)
                    where current.isLong ? favorable >= tp : favorable <= tp {
                        reason = "止盈（离线补算）"
                        closePrice = tp
                        break
                    }
                }
                // 追踪止损离线补算：先用此前极值对最不利价判断，再更新极值
                if reason == nil,
                   current.trailingPercent != nil || current.trailingAmount != nil {
                    let extremeBefore: Double = current.trailingExtreme
                        ?? current.entryPrice
                    if TradingEngine.trailingHit(
                        isLong: current.isLong, price: adverse,
                        extreme: extremeBefore,
                        percent: current.trailingPercent,
                        amount: current.trailingAmount,
                        quantity: current.quantity) {
                        reason = "追踪止损（离线补算）"
                        closePrice = TradingEngine.trailingTriggerPrice(
                            isLong: current.isLong, extreme: extremeBefore,
                            percent: current.trailingPercent,
                            amount: current.trailingAmount,
                            quantity: current.quantity) ?? adverse
                    } else if let j = account.contractPositions
                        .firstIndex(where: { $0.id == id }) {
                        let newExtreme: Double = TradingEngine.updatedExtreme(
                            isLong: current.isLong, extreme: extremeBefore,
                            price: favorable)
                        if newExtreme != extremeBefore {
                            account.contractPositions[j].trailingExtreme = newExtreme
                            changed = true
                        }
                    }
                }
                if let reason {
                    let isTP: Bool = reason.hasPrefix("止盈")
                    let isSL: Bool = reason.hasPrefix("止损")
                    let fraction: Double = isTP
                        ? TradingEngine.normalizedCloseFraction(current.takeProfitCloseFraction)
                        : (isSL ? TradingEngine.normalizedCloseFraction(current.stopLossCloseFraction) : 1.0)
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
                        } else if isSL || reason.hasPrefix("追踪") {
                            account.contractPositions[j].stopLoss = nil
                            account.contractPositions[j].stopLossAmount = nil
                            account.contractPositions[j].stopLossPercent = nil
                            account.contractPositions[j].stopLossCloseFraction = nil
                            account.contractPositions[j].trailingPercent = nil
                            account.contractPositions[j].trailingAmount = nil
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
