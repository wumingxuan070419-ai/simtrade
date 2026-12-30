import Foundation

/// 纯计算逻辑，不依赖界面和网络，方便单元测试。
enum TradingEngine {

    // MARK: - 现货市价单按盘口成交

    /// 买入：花 amountUSDT（含手续费），从卖盘 asks 由低到高吃单。
    /// 返回 (得到数量, 成交均价, 实际花费含费, 手续费)，盘口不够返回 nil。
    static func marketBuy(amountUSDT: Double, asks: [BookLevel], feeRate: Double)
        -> (qty: Double, avgPrice: Double, spent: Double, fee: Double)? {
        guard amountUSDT > 0, !asks.isEmpty else { return nil }
        let fee = amountUSDT * feeRate
        var budget = amountUSDT - fee
        var qty = 0.0
        var cost = 0.0
        for level in asks.sorted(by: { $0.price < $1.price }) {
            if budget <= 0 { break }
            let levelCost = level.price * level.qty
            if budget >= levelCost {
                qty += level.qty
                cost += levelCost
                budget -= levelCost
            } else {
                let take = budget / level.price
                qty += take
                cost += budget
                budget = 0
            }
        }
        guard qty > 0, budget < 0.000001 else { return nil } // 盘口深度不够
        return (qty, cost / qty, amountUSDT, fee)
    }

    /// 卖出：卖 quantity 个币，从买盘 bids 由高到低吃单。
    /// 返回 (到账 USDT 已扣费, 成交均价, 手续费)，盘口不够返回 nil。
    static func marketSell(quantity: Double, bids: [BookLevel], feeRate: Double)
        -> (proceeds: Double, avgPrice: Double, fee: Double)? {
        guard quantity > 0, !bids.isEmpty else { return nil }
        var remaining = quantity
        var gross = 0.0
        for level in bids.sorted(by: { $0.price > $1.price }) {
            if remaining <= 0 { break }
            let take = min(remaining, level.qty)
            gross += take * level.price
            remaining -= take
        }
        guard remaining < 0.00000001 else { return nil }
        let fee = gross * feeRate
        return (gross - fee, gross / quantity, fee)
    }

    // MARK: - 合约公式（公式锁死并测好）

    static let contractFeeRate = 0.0005   // 仓位价值的 0.05%，开平各一次
    static let maintenanceRate = 0.004    // 维持保证金率 0.4%

    static func positionValue(margin: Double, leverage: Double) -> Double {
        margin * leverage
    }
    static func contractQuantity(margin: Double, leverage: Double, entryPrice: Double) -> Double {
        guard entryPrice > 0 else { return 0 }
        return positionValue(margin: margin, leverage: leverage) / entryPrice
    }
    static func contractPnL(isLong: Bool, entryPrice: Double, markPrice: Double, quantity: Double) -> Double {
        isLong ? (markPrice - entryPrice) * quantity
               : (entryPrice - markPrice) * quantity
    }
    static func contractROE(pnl: Double, margin: Double) -> Double {
        guard margin > 0 else { return 0 }
        return pnl / margin
    }
    static func contractFee(margin: Double, leverage: Double) -> Double {
        positionValue(margin: margin, leverage: leverage) * contractFeeRate
    }
    /// 手续费 = 成交价值 × 0.05%，开平各收一次。
    static func contractFee(tradeValue: Double) -> Double {
        tradeValue * contractFeeRate
    }
    /// 逐仓强平价，严格按给定公式：
    /// 多单 = (开仓价×数量 − 保证金) ÷ (数量×(1−0.004))
    /// 空单 = (开仓价×数量 + 保证金) ÷ (数量×(1+0.004))
    static func isolatedLiquidationPrice(isLong: Bool, entryPrice: Double,
                                         quantity: Double, margin: Double) -> Double {
        guard quantity > 0 else { return 0 }
        if isLong {
            return max(0, (entryPrice * quantity - margin) / (quantity * (1 - maintenanceRate)))
        } else {
            return (entryPrice * quantity + margin) / (quantity * (1 + maintenanceRate))
        }
    }
    static func maintenanceMargin(positionValue: Double) -> Double {
        positionValue * maintenanceRate
    }
    /// 全仓强平判断：账户总权益 <= 所有全仓仓位维持保证金之和。
    static func crossShouldLiquidate(totalEquity: Double, crossPositionValues: [Double]) -> Bool {
        let required = crossPositionValues.reduce(0) { $0 + maintenanceMargin(positionValue: $1) }
        return totalEquity <= required
    }

    /// 全仓预估强平价：假设只有该仓位价格变动、其他仓位价格不变，
    /// 解 账户权益(P) = 全部全仓维持保证金(P)。
    /// equityBase = 当前合约权益 − 该仓位当前浮动盈亏（即权益中与该仓价格无关的部分）。
    /// 多单：P = (开仓价×数量 + 0.004×其他全仓仓位价值 − equityBase) ÷ (数量×(1−0.004))
    /// 空单：P = (开仓价×数量 − 0.004×其他全仓仓位价值 + equityBase) ÷ (数量×(1+0.004))
    /// 单个全仓仓位且合约可用为 0 时与逐仓公式一致。
    static func crossLiquidationPrice(isLong: Bool, entryPrice: Double, quantity: Double,
                                      equityBase: Double,
                                      otherCrossPositionValue: Double) -> Double {
        guard quantity > 0 else { return 0 }
        let entryValue: Double = entryPrice * quantity
        let otherMaintenance: Double = maintenanceRate * otherCrossPositionValue
        if isLong {
            let numerator: Double = entryValue + otherMaintenance - equityBase
            let denominator: Double = quantity * (1.0 - maintenanceRate)
            return max(0.0, numerator / denominator)
        } else {
            let numerator: Double = entryValue - otherMaintenance + equityBase
            let denominator: Double = quantity * (1.0 + maintenanceRate)
            return max(0.0, numerator / denominator)
        }
    }

    /// 利润/亏损金额对应的触发价。amount 为正数（止盈利润或止损亏损额）。
    /// 多单止盈价 = 开仓价 + 金额÷数量；多单止损价 = 开仓价 − 金额÷数量，空单相反。
    static func pnlTriggerPrice(isLong: Bool, isTakeProfit: Bool, entryPrice: Double,
                                quantity: Double, amount: Double) -> Double {
        guard quantity > 0, amount > 0 else { return 0 }
        let delta: Double = amount / quantity
        let favorable: Bool = isLong == isTakeProfit
        return favorable ? entryPrice + delta : max(0.0, entryPrice - delta)
    }

    /// 收益率% 对应的触发价：金额 = 保证金 × 百分比 ÷ 100。
    static func roeTriggerPrice(isLong: Bool, isTakeProfit: Bool, entryPrice: Double,
                                quantity: Double, margin: Double, percent: Double) -> Double {
        let amount: Double = margin * percent / 100.0
        return pnlTriggerPrice(isLong: isLong, isTakeProfit: isTakeProfit,
                               entryPrice: entryPrice, quantity: quantity, amount: amount)
    }
}

// MARK: - v1.9 纯计算（深度部分成交 / 精度 / 资金费 / 追踪 / 条件 / 反手 / 仓位计算器 / 复盘）

extension TradingEngine {

    struct DepthFill: Equatable {
        var quantity: Double        // 实际成交数量
        var avgPrice: Double
        var gross: Double           // 成交额（不含费）
        var fee: Double
        var spentOrProceeds: Double // 买入=实际花费含费；卖出=到账已扣费
        var slippagePercent: Double // 相对最优档的滑点 %（正数=变差）
        var isPartial: Bool
        var filledFraction: Double  // 0~1，按目标金额/数量
    }

    /// 市价买部分成交：深度不够时只吃完现有卖盘，花费按 gross/(1-费率) 反推，
    /// 没花掉的钱留在账户。深度足够时与 marketBuy 结果一致。
    nonisolated static func marketBuyPartial(amountUSDT: Double, asks: [BookLevel],
                                             feeRate: Double) -> DepthFill? {
        guard amountUSDT > 0, !asks.isEmpty, feeRate >= 0, feeRate < 1 else { return nil }
        let sorted = asks.filter { $0.price > 0 && $0.qty > 0 }
            .sorted(by: { $0.price < $1.price })
        guard let best = sorted.first else { return nil }
        let fee: Double = amountUSDT * feeRate
        var budget: Double = amountUSDT - fee
        var qty: Double = 0
        var cost: Double = 0
        for level in sorted {
            if budget <= 0 { break }
            let levelCost: Double = level.price * level.qty
            if budget >= levelCost {
                qty += level.qty
                cost += levelCost
                budget -= levelCost
            } else {
                qty += budget / level.price
                cost += budget
                budget = 0
            }
        }
        guard qty > 0, cost > 0 else { return nil }
        let partial: Bool = budget > 0.000001
        let spent: Double = partial ? cost / (1.0 - feeRate) : amountUSDT
        let actualFee: Double = spent * feeRate
        let avg: Double = cost / qty
        let slippage: Double = (avg - best.price) / best.price * 100.0
        return DepthFill(quantity: qty, avgPrice: avg, gross: cost, fee: actualFee,
                         spentOrProceeds: spent, slippagePercent: slippage,
                         isPartial: partial,
                         filledFraction: min(1.0, spent / amountUSDT))
    }

    /// 市价卖部分成交：深度不够只卖掉买盘能吃下的部分。
    nonisolated static func marketSellPartial(quantity: Double, bids: [BookLevel],
                                              feeRate: Double) -> DepthFill? {
        guard quantity > 0, !bids.isEmpty, feeRate >= 0, feeRate < 1 else { return nil }
        let sorted = bids.filter { $0.price > 0 && $0.qty > 0 }
            .sorted(by: { $0.price > $1.price })
        guard let best = sorted.first else { return nil }
        var remaining: Double = quantity
        var gross: Double = 0
        var filled: Double = 0
        for level in sorted {
            if remaining <= 0 { break }
            let take: Double = min(remaining, level.qty)
            gross += take * level.price
            filled += take
            remaining -= take
        }
        guard filled > 0, gross > 0 else { return nil }
        let fee: Double = gross * feeRate
        let avg: Double = gross / filled
        let slippage: Double = (best.price - avg) / best.price * 100.0
        return DepthFill(quantity: filled, avgPrice: avg, gross: gross, fee: fee,
                         spentOrProceeds: gross - fee, slippagePercent: slippage,
                         isPartial: remaining > 0.00000001,
                         filledFraction: min(1.0, filled / quantity))
    }

    /// 盘口最优价与标记价差太多 = 不是这个币的盘口（详情页停在别的币），
    /// 这种盘口不能拿来成交，否则平仓价错位、盈亏算爆。
    nonisolated static func bookMatchesMark(levels: [BookLevel], isBuy: Bool,
                                            markPrice: Double) -> Bool {
        guard markPrice > 0 else { return false }
        let valid = levels.filter { $0.price > 0 && $0.qty > 0 }
        guard let best = isBuy ? valid.min(by: { $0.price < $1.price })
                               : valid.max(by: { $0.price < $1.price })
        else { return false }
        return abs(best.price - markPrice) / markPrice <= 0.10
    }

    /// 按数量吃盘口（合约市价开/平）：isBuy=true 吃卖盘，false 吃买盘。
    /// 深度不够部分成交，filledFraction<1。
    nonisolated static func walkBookByQuantity(quantity: Double, levels: [BookLevel],
                                               isBuy: Bool, feeRate: Double) -> DepthFill? {
        guard quantity > 0, !levels.isEmpty else { return nil }
        let sorted = levels.filter { $0.price > 0 && $0.qty > 0 }
            .sorted(by: { isBuy ? $0.price < $1.price : $0.price > $1.price })
        guard let best = sorted.first else { return nil }
        var remaining: Double = quantity
        var gross: Double = 0
        var filled: Double = 0
        for level in sorted {
            if remaining <= 0 { break }
            let take: Double = min(remaining, level.qty)
            gross += take * level.price
            filled += take
            remaining -= take
        }
        guard filled > 0, gross > 0 else { return nil }
        let avg: Double = gross / filled
        let fee: Double = gross * feeRate
        let slippage: Double = isBuy
            ? (avg - best.price) / best.price * 100.0
            : (best.price - avg) / best.price * 100.0
        return DepthFill(quantity: filled, avgPrice: avg, gross: gross, fee: fee,
                         spentOrProceeds: isBuy ? gross + fee : gross - fee,
                         slippagePercent: slippage,
                         isPartial: remaining > 0.00000001,
                         filledFraction: min(1.0, filled / quantity))
    }

    /// 合约市价开/平的精确量成交：盘口能吃多少按盘口均价，
    /// 深度不够的剩余量按标记价成交，总量永远等于请求量。
    /// （旧逻辑深度不够只成交盘口量，平仓 50%/100% 只平掉一点点。）
    /// 盘口均价偏离标记价超 10%（错币/脏盘口）整本不用，按标记价。
    nonisolated static func depthBlendedFill(
        quantity: Double, levels: [BookLevel], isBuy: Bool,
        markPrice: Double, feeRate: Double) -> DepthFill? {
        guard quantity > 0, markPrice > 0 else { return nil }
        guard bookMatchesMark(levels: levels, isBuy: isBuy,
                              markPrice: markPrice),
              let fill = walkBookByQuantity(
                quantity: quantity, levels: levels, isBuy: isBuy,
                feeRate: feeRate),
              abs(fill.avgPrice - markPrice) / markPrice <= 0.10 else {
            let gross: Double = quantity * markPrice
            let fee: Double = gross * feeRate
            return DepthFill(quantity: quantity, avgPrice: markPrice,
                             gross: gross, fee: fee,
                             spentOrProceeds: isBuy ? gross + fee : gross - fee,
                             slippagePercent: 0, isPartial: false,
                             filledFraction: 1)
        }
        let remainder: Double = max(0, quantity - fill.quantity)
        let gross: Double = fill.gross + remainder * markPrice
        let avg: Double = gross / quantity
        let fee: Double = gross * feeRate
        let best: Double = isBuy
            ? (levels.filter { $0.price > 0 }.map { $0.price }.min() ?? markPrice)
            : (levels.filter { $0.price > 0 }.map { $0.price }.max() ?? markPrice)
        let slippage: Double = best > 0
            ? (isBuy ? (avg - best) / best : (best - avg) / best) * 100.0 : 0
        return DepthFill(quantity: quantity, avgPrice: avg, gross: gross,
                         fee: fee,
                         spentOrProceeds: isBuy ? gross + fee : gross - fee,
                         slippagePercent: slippage,
                         isPartial: remainder > 0.00000001,
                         filledFraction: 1)
    }

    /// 挂单/吃单手续费：成交额 × 对应费率。
    nonisolated static func feeFor(tradeValue: Double, isMaker: Bool,
                                   makerRate: Double, takerRate: Double) -> Double {
        tradeValue * (isMaker ? makerRate : takerRate)
    }

    // MARK: 精度 / 最小下单额（exchangeInfo 过滤器）

    nonisolated static func isMultiple(_ value: Double, of step: Double) -> Bool {
        guard step > 0, value > 0 else { return step <= 0 }
        let ratio: Double = value / step
        return abs(ratio - ratio.rounded()) < 0.000001 * max(1.0, ratio)
    }

    nonisolated static func nearestValid(_ value: Double, step: Double) -> Double {
        guard step > 0, value > 0 else { return value }
        return (value / step).rounded() * step
    }

    /// 数量按最小步进向下取整。加极小容差抵消二进制浮点误差，
    /// 例如 0.877292 / 0.00001 不会因 87729.199999... 被少算一档。
    nonisolated static func floorToStep(_ value: Double, step: Double) -> Double {
        guard step > 0, value > 0 else { return max(0, value) }
        let units: Double = (value / step + 0.000000001).rounded(.down)
        return units * step
    }

    /// 步进/数量的正常十进制显示：不用科学计数法，不带长尾小数。
    nonisolated static func formatStepValue(_ value: Double, step: Double) -> String {
        guard value.isFinite else { return "--" }
        var decimals = 0
        if step > 0, step < 1 {
            decimals = min(12, max(0, Int(ceil(-log10(step)))))
        } else if abs(value) < 1, value != 0 {
            decimals = min(12, max(0, Int(ceil(-log10(abs(value)))) + 2))
        }
        var text = String(format: "%.*f", decimals, value)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text.isEmpty ? "0" : text
    }

    /// 校验价格精度、数量精度、最小数量、最小下单额。返回错误文案，nil 通过。
    /// filter 为 nil（没拉到 exchangeInfo）时只做 >0 默认校验，不阻断。
    nonisolated static func validateOrder(price: Double?, quantity: Double?,
                                          notional: Double?,
                                          filter: SymbolFilter?) -> String? {
        if let price, price <= 0 { return "价格要大于 0" }
        if let quantity, quantity <= 0 { return "数量要大于 0" }
        guard let filter else { return nil }
        if let price, filter.tickSize > 0, !isMultiple(price, of: filter.tickSize) {
            let suggestion: Double = nearestValid(price, step: filter.tickSize)
            return "价格精度不对，最小变动 \(formatStepValue(filter.tickSize, step: filter.tickSize))，可改 \(formatStepValue(suggestion, step: filter.tickSize))"
        }
        if let quantity {
            // 数量精度不拦截：下单时自动按步进向下取整（见 floorToStep 调用处）。
            // 这里只按取整后的数量校验最小数量，避免能下的单被误拦。
            let floored: Double = floorToStep(quantity, step: filter.stepSize)
            if filter.minQty > 0, floored < filter.minQty {
                return "数量太小，最少 \(formatStepValue(filter.minQty, step: filter.stepSize))"
            }
        }
        if let notional, filter.minNotional > 0, notional < filter.minNotional {
            return "下单额太小，最少 \(formatStepValue(filter.minNotional, step: 0.01)) USDT"
        }
        return nil
    }

    // MARK: 标记价 / 资金费 / 1000PEPE 换算

    /// 资金费净额：正=收到，负=付出。费率为正时多单付、空单收。
    nonisolated static func fundingAmount(isLong: Bool, quantity: Double,
                                          markPrice: Double, rate: Double) -> Double {
        let value: Double = quantity * markPrice * rate
        return isLong ? -value : value
    }

    /// 现货交易对找对应永续合约：直接同名，或 1000/1000000 倍单位合约。
    /// 返回 (合约名, 除数)：标记价÷除数 = 现货单位价。找不到返回 nil。
    nonisolated static func futuresMapping(spotSymbol: String,
                                           futuresSymbols: Set<String>)
        -> (symbol: String, divisor: Double)? {
        if futuresSymbols.contains(spotSymbol) { return (spotSymbol, 1.0) }
        guard spotSymbol.hasSuffix("USDT") else { return nil }
        let base: String = String(spotSymbol.dropLast(4))
        for prefix in ["1000", "1000000", "10000"] {
            let candidate: String = prefix + base + "USDT"
            if futuresSymbols.contains(candidate) {
                return (candidate, Double(prefix) ?? 1.0)
            }
        }
        return nil
    }

    nonisolated static func spotUnitMark(futuresMark: Double, divisor: Double) -> Double {
        guard divisor > 0 else { return futuresMark }
        return futuresMark / divisor
    }

    // MARK: 追踪止损

    /// 追踪止损触发价：多单 extreme×(1-回撤%) 或 extreme-金额÷数量，取更先触发（更高）者；
    /// 空单相反取更低者。都没设返回 nil。
    nonisolated static func trailingTriggerPrice(isLong: Bool, extreme: Double,
                                                 percent: Double?, amount: Double?,
                                                 quantity: Double) -> Double? {
        guard extreme > 0 else { return nil }
        var candidates: [Double] = []
        if let percent, percent > 0 {
            candidates.append(isLong ? extreme * (1.0 - percent / 100.0)
                                     : extreme * (1.0 + percent / 100.0))
        }
        if let amount, amount > 0, quantity > 0 {
            let delta: Double = amount / quantity
            candidates.append(isLong ? extreme - delta : extreme + delta)
        }
        guard !candidates.isEmpty else { return nil }
        return isLong ? candidates.max() : candidates.min()
    }

    nonisolated static func trailingHit(isLong: Bool, price: Double,
                                        extreme: Double, percent: Double?,
                                        amount: Double?, quantity: Double) -> Bool {
        guard let trigger = trailingTriggerPrice(isLong: isLong, extreme: extreme,
                                                 percent: percent, amount: amount,
                                                 quantity: quantity) else { return false }
        // 极值还没离开触发区（刚设时价格贴着极值）不误触发：
        // 触发价必须已越过极值方向才算（percent/amount>0 时天然成立），
        // 这里只判断价格是否回撤到触发价。
        return isLong ? price <= trigger : price >= trigger
    }

    nonisolated static func updatedExtreme(isLong: Bool, extreme: Double?,
                                           price: Double) -> Double {
        guard price > 0 else { return extreme ?? 0 }
        guard let extreme, extreme > 0 else { return price }
        return isLong ? max(extreme, price) : min(extreme, price)
    }

    // MARK: 条件单

    nonisolated static func conditionalHit(triggerPrice: Double, triggerAbove: Bool,
                                           price: Double) -> Bool {
        guard triggerPrice > 0, price > 0 else { return false }
        return triggerAbove ? price >= triggerPrice : price <= triggerPrice
    }

    nonisolated static func conditionalHitCandle(triggerPrice: Double,
                                                 triggerAbove: Bool,
                                                 candle: Candle) -> Bool {
        guard triggerPrice > 0 else { return false }
        return triggerAbove ? candle.high >= triggerPrice
                            : candle.low <= triggerPrice
    }

    // MARK: 反手 / 仓位计算器

    /// 反手计划：平掉原仓后反向开同保证金同杠杆。
    /// 返回 (平仓盈亏净额, 新仓保证金, 新仓数量, 两边手续费合计)。
    nonisolated static func reversePlan(isLong: Bool, entryPrice: Double,
                                        markPrice: Double, quantity: Double,
                                        margin: Double, leverage: Double,
                                        takerRate: Double)
        -> (closeNet: Double, newMargin: Double, newQuantity: Double, totalFee: Double) {
        let pnl: Double = contractPnL(isLong: isLong, entryPrice: entryPrice,
                                      markPrice: markPrice, quantity: quantity)
        let closeFee: Double = quantity * markPrice * takerRate
        let closeNet: Double = max(0.0, margin + pnl - closeFee)
        let newMargin: Double = min(margin, closeNet)
        let newQty: Double = contractQuantity(margin: newMargin, leverage: leverage,
                                              entryPrice: markPrice)
        let openFee: Double = newMargin * leverage * takerRate
        return (closeNet, newMargin, newQty, closeFee + openFee)
    }

    struct PositionSize: Equatable {
        var quantity: Double
        var margin: Double
        var notional: Double
        var suggestedLeverage: Double
        var estimatedFee: Double // 开+平吃单费预估
    }

    /// 仓位计算器：最大亏损（含开平手续费预估）÷ 每单位亏损 = 数量。
    /// 每单位亏损 = |开仓-止损| + 开仓价×吃单费率×2。
    /// 建议杠杆：让保证金不超过可用所需的最小整数杠杆（1~100）。
    nonisolated static func positionSize(maxLoss: Double, entryPrice: Double,
                                         stopPrice: Double, leverage: Double,
                                         takerRate: Double,
                                         available: Double) -> PositionSize? {
        guard maxLoss > 0, entryPrice > 0, stopPrice > 0,
              entryPrice != stopPrice else { return nil }
        let perUnitLoss: Double = abs(entryPrice - stopPrice)
            + entryPrice * takerRate * 2.0
        guard perUnitLoss > 0 else { return nil }
        let qty: Double = maxLoss / perUnitLoss
        let notional: Double = qty * entryPrice
        let lev: Double = min(max(leverage, 1.0), 100.0)
        let margin: Double = notional / lev
        var suggested: Double = lev
        if available > 0, notional / lev > available {
            suggested = min(100.0, max(1.0, (notional / available).rounded(.up)))
        }
        let fee: Double = notional * takerRate * 2.0
        return PositionSize(quantity: qty, margin: margin, notional: notional,
                            suggestedLeverage: suggested, estimatedFee: fee)
    }

    // MARK: 复盘指标（只用真实记录；缺字段由调用方显示 --）

    struct ReviewMetrics: Equatable {
        var closedCount: Int = 0
        var winCount: Int = 0
        var winRate: Double? = nil        // 0~1，无平仓记录 nil
        var profitLossRatio: Double? = nil // 平均盈利÷平均亏损绝对值
        var totalPnL: Double = 0          // 已实现盈亏（扣平仓费）
        var totalFees: Double = 0
        var totalFunding: Double? = nil   // 无资金费记录 nil（显示 --）
        var maxDrawdownPercent: Double? = nil // 权益曲线最大回撤 %，点不够 nil
        var avgHoldingSeconds: Double? = nil  // 无 openedAt 的老数据不计；全缺 nil
    }

    nonisolated static func reviewMetrics(closed: [ClosedPosition],
                                          trades: [TradeRecord],
                                          funding: [FundingRecord],
                                          equity: [EquityPoint]) -> ReviewMetrics {
        var metrics = ReviewMetrics()
        metrics.closedCount = closed.count
        var winSum: Double = 0
        var lossSum: Double = 0
        var lossCount: Int = 0
        var holdingSum: Double = 0
        var holdingCount: Int = 0
        for item in closed {
            let net: Double = item.pnl - item.fee
            metrics.totalPnL += net
            if net > 0 {
                metrics.winCount += 1
                winSum += net
            } else if net < 0 {
                lossCount += 1
                lossSum += -net
            }
            if let openedAt = item.openedAt {
                holdingSum += max(0.0, item.closedAt.timeIntervalSince(openedAt))
                holdingCount += 1
            }
        }
        if !closed.isEmpty {
            metrics.winRate = Double(metrics.winCount) / Double(closed.count)
        }
        if metrics.winCount > 0, lossCount > 0, lossSum > 0 {
            let avgWin: Double = winSum / Double(metrics.winCount)
            let avgLoss: Double = lossSum / Double(lossCount)
            metrics.profitLossRatio = avgWin / avgLoss
        }
        metrics.totalFees = trades.reduce(0.0) { $0 + $1.fee }
        if !funding.isEmpty {
            metrics.totalFunding = funding.reduce(0.0) { $0 + $1.amount }
        }
        let sorted = equity.sorted { $0.time < $1.time }
        if sorted.count >= 2 {
            var peak: Double = sorted[0].equity
            var maxDD: Double = 0
            for point in sorted {
                peak = max(peak, point.equity)
                if peak > 0 {
                    let dd: Double = (peak - point.equity) / peak * 100.0
                    maxDD = max(maxDD, dd)
                }
            }
            metrics.maxDrawdownPercent = maxDD
        }
        if holdingCount > 0 {
            metrics.avgHoldingSeconds = holdingSum / Double(holdingCount)
        }
        return metrics
    }
}

// MARK: - v2.0 纯计算（风险率/保证金率/订单进度/资产占比/置顶最近/涨跌提醒/分享图收益率）

extension TradingEngine {
    /// 保证金余额 = 保证金 + 浮动盈亏（逐仓）；全仓传账户权益。
    /// 风险率 = 维持保证金 ÷ 保证金余额（>=100% 即触及强平线）。
    nonisolated static func riskRate(maintenance: Double, marginBalance: Double) -> Double {
        guard marginBalance > 0 else { return maintenance > 0 ? 9.99 : 0 }
        return maintenance / marginBalance
    }
    /// 保证金率 = 保证金余额 ÷ 仓位价值（按标记价）。
    nonisolated static func marginRate(marginBalance: Double, positionValue: Double) -> Double {
        guard positionValue > 0 else { return 0 }
        return marginBalance / positionValue
    }
    /// 单仓风险三件套：(维持保证金, 风险率, 保证金率)。
    nonisolated static func positionRisk(quantity: Double, markPrice: Double,
                                         marginBalance: Double)
        -> (maintenance: Double, risk: Double, marginRate: Double) {
        let value: Double = quantity * markPrice
        let maint: Double = maintenanceMargin(positionValue: value)
        return (maint, riskRate(maintenance: maint, marginBalance: marginBalance),
                marginRate(marginBalance: marginBalance, positionValue: value))
    }
    /// 订单成交进度 0~1：已成交 1，撤单 0，部分按已成交/总量，未成交 0。
    nonisolated static func orderProgress(status: OrderStatus,
                                          filledQuantity: Double?,
                                          totalQuantity: Double) -> Double {
        switch status {
        case .filled: return 1
        case .cancelled: return 0
        case .open, .partialFilled:
            guard totalQuantity > 0, let filled = filledQuantity else { return 0 }
            return min(1, max(0, filled / totalQuantity))
        }
    }
    struct AllocationSlice: Equatable {
        var name: String
        var value: Double
        var fraction: Double
    }
    /// 资产占比：只算正值，按值降序，fraction 合计 1（总值<=0 返回空）。
    nonisolated static func allocation(_ items: [(name: String, value: Double)])
        -> [AllocationSlice] {
        let positive = items.filter { $0.value > 0.000001 }
        let total: Double = positive.reduce(0) { $0 + $1.value }
        guard total > 0 else { return [] }
        return positive.sorted { $0.value > $1.value }.map {
            AllocationSlice(name: $0.name, value: $0.value, fraction: $0.value / total)
        }
    }
    /// 自选排序：置顶的按置顶顺序在前，其余按原自选顺序。
    nonisolated static func sortedFavorites(favorites: [String],
                                            pinned: [String]) -> [String] {
        let favSet = Set(favorites)
        let pinnedValid = pinned.filter { favSet.contains($0) }
        let pinnedSet = Set(pinnedValid)
        return pinnedValid + favorites.filter { !pinnedSet.contains($0) }
    }
    /// 最近看过：新看的放最前去重，最多留 limit 个。
    nonisolated static func updatedRecents(_ recents: [String], viewed: String,
                                           limit: Int = 12) -> [String] {
        var list = recents.filter { $0 != viewed }
        list.insert(viewed, at: 0)
        return Array(list.prefix(max(limit, 0)))
    }
    /// 24h 涨跌是否达到提醒阈值（绝对值）。
    nonisolated static func moveAlertTriggered(changePercent: Double,
                                               thresholdPercent: Double) -> Bool {
        thresholdPercent > 0 && abs(changePercent) >= thresholdPercent
    }
    /// 分享图收益率%：盈亏 ÷ 保证金 × 100，保证金<=0 返回 0。
    nonisolated static func shareROEPercent(pnl: Double, margin: Double) -> Double {
        guard margin > 0 else { return 0 }
        return pnl / margin * 100
    }
    /// 开仓区止盈/止损百分比滑块 -> 触发价（收益率口径，与持仓弹窗一致）。
    /// 数量按保证金×杠杆÷参考价估算；保证金为 0 时按价格涨跌幅等效换算。
    nonisolated static func openTPSLPrice(isLong: Bool, isTakeProfit: Bool,
                                          refPrice: Double, leverage: Double,
                                          percent: Double) -> Double {
        guard refPrice > 0, leverage > 0, percent > 0 else { return 0 }
        let move: Double = percent / 100.0 / leverage
        let favorable: Bool = isLong == isTakeProfit
        return favorable ? refPrice * (1 + move) : max(0, refPrice * (1 - move))
    }
}


// MARK: - v2.2 计算审计（全仓合并 / 强平预估 / 平仓比例 / 止盈止损预计 / 现货成本）

extension TradingEngine {
    /// 平仓比例归一：nil（老数据/没设）= 100% 全部平，超出范围钳到 0~1。
    /// 分批止盈一档触发时平掉当前仓位的比例：按设置时定下的数量算，
    /// 25%+25%+50% 三档先后触发正好全部离场（不是每档平剩余的比例）。
    nonisolated static func trancheCloseFraction(closeQuantity: Double,
                                                 currentQuantity: Double) -> Double {
        guard closeQuantity > 0, currentQuantity > 0 else { return 0 }
        return min(1.0, closeQuantity / currentQuantity)
    }

    nonisolated static func normalizedCloseFraction(_ fraction: Double?) -> Double {
        guard let fraction else { return 1.0 }
        return min(max(fraction, 0.0), 1.0)
    }

    /// 现货买入成本价（含买入手续费摊到每币），卖出已实现盈亏才完整。
    nonisolated static func spotCostBasis(totalSpent: Double, quantity: Double) -> Double {
        guard quantity > 0 else { return 0 }
        return totalSpent / quantity
    }

    /// 两笔同币同向全仓合并成一笔：数量/保证金相加，开仓价按数量加权，
    /// 有效杠杆 = 合并仓位价值 ÷ 合并保证金。新单设了止盈/止损/自动加仓
    /// 就覆盖合并仓位对应侧，没设保留旧的。逐仓不走这里（逐仓分开）。
    nonisolated static func mergedCrossPosition(existing: ContractPosition,
                                                new: ContractPosition) -> ContractPosition {
        var merged = existing
        let totalQty: Double = existing.quantity + new.quantity
        if totalQty > 0 {
            merged.entryPrice = (existing.entryPrice * existing.quantity
                + new.entryPrice * new.quantity) / totalQty
        }
        merged.quantity = totalQty
        merged.margin = existing.margin + new.margin
        merged.initialMargin = existing.displayMargin + new.displayMargin
        if merged.margin > 0, totalQty > 0 {
            merged.leverage = merged.entryPrice * totalQty / merged.margin
        }
        merged.fundingNet = (existing.fundingNet ?? 0) + (new.fundingNet ?? 0)
        if existing.lifecycleOpenFees != nil {
            merged.lifecycleOpenFees = (existing.lifecycleOpenFees ?? 0)
                + (new.lifecycleOpenFees ?? 0)
            merged.lifecycleClosedPnL = (existing.lifecycleClosedPnL ?? 0)
                + (new.lifecycleClosedPnL ?? 0)
            merged.lifecycleClosedFees = (existing.lifecycleClosedFees ?? 0)
                + (new.lifecycleClosedFees ?? 0)
            merged.lifecycleClosedFunding =
                (existing.lifecycleClosedFunding ?? 0)
                + (new.lifecycleClosedFunding ?? 0)
            merged.lifecycleClosedMargin =
                (existing.lifecycleClosedMargin ?? 0)
                + (new.lifecycleClosedMargin ?? 0)
            merged.lifecycleClosedQuantity =
                (existing.lifecycleClosedQuantity ?? 0)
                + (new.lifecycleClosedQuantity ?? 0)
            merged.lifecycleCloseValue = (existing.lifecycleCloseValue ?? 0)
                + (new.lifecycleCloseValue ?? 0)
        }
        merged.createdAt = min(existing.createdAt, new.createdAt)
        // 追踪极值取更有利的一边
        let extremes = [existing.trailingExtreme, new.trailingExtreme]
            .compactMap { $0 }.filter { $0 > 0 }
        if !extremes.isEmpty {
            merged.trailingExtreme = existing.isLong
                ? extremes.max() : extremes.min()
        }
        if new.takeProfit != nil || new.takeProfitAmount != nil
            || new.takeProfitPercent != nil {
            merged.takeProfit = new.takeProfit
            merged.takeProfitAmount = new.takeProfitAmount
            merged.takeProfitPercent = new.takeProfitPercent
            merged.takeProfitCloseFraction = new.takeProfitCloseFraction
        }
        if new.stopLoss != nil || new.stopLossAmount != nil
            || new.stopLossPercent != nil {
            merged.stopLoss = new.stopLoss
            merged.stopLossAmount = new.stopLossAmount
            merged.stopLossPercent = new.stopLossPercent
            merged.stopLossCloseFraction = new.stopLossCloseFraction
        }
        if new.autoAddTriggerPrice != nil {
            merged.autoAddTriggerPrice = new.autoAddTriggerPrice
            merged.autoAddMargin = new.autoAddMargin
            merged.autoAddPercent = new.autoAddPercent
            merged.autoAddAbove = new.autoAddAbove
        }
        if let note = new.note, !note.isEmpty { merged.note = note }
        return merged
    }

    /// 把一笔新仓位放进持仓列表：全仓同币同向合并加仓（拉均价），
    /// 逐仓、或全仓反向/异币，各自独立一笔。返回合并后的仓位 id。
    @discardableResult
    nonisolated static func insertPosition(_ position: ContractPosition,
                                           into positions: inout [ContractPosition]) -> UUID {
        if position.marginMode == .cross,
           let i = positions.firstIndex(where: {
               $0.marginMode == .cross && $0.symbol == position.symbol
                   && $0.isLong == position.isLong
           }) {
            positions[i] = mergedCrossPosition(existing: positions[i], new: position)
            return positions[i].id
        }
        positions.insert(position, at: 0)
        return position.id
    }

    /// 老数据里已有的同币同向全仓重复仓位合并成一笔（顺序保留首次出现位置）。
    nonisolated static func mergingDuplicateCrossPositions(
        _ positions: [ContractPosition]) -> [ContractPosition] {
        var result: [ContractPosition] = []
        for position in positions {
            if position.marginMode == .cross,
               let i = result.firstIndex(where: {
                   $0.marginMode == .cross && $0.symbol == position.symbol
                       && $0.isLong == position.isLong
               }) {
                result[i] = mergedCrossPosition(existing: result[i], new: position)
            } else {
                result.append(position)
            }
        }
        return result
    }

    /// 开仓前预估强平价。
    /// 逐仓：只由杠杆/方向/开仓价决定（保证金变大数量同比例变大，强平价不变）。
    /// 全仓：整个全仓权益兜底，保证金/杠杆越大仓位越大、强平价越靠近开仓价；
    /// equityBase = 开仓后全仓权益 − 该仓位在当前标记价的浮盈（与价格无关的部分），
    /// otherCrossValue = 其他全仓仓位当前价值。
    nonisolated static func estimatedOpenLiquidationPrice(
        isLong: Bool, entryPrice: Double, margin: Double, leverage: Double,
        marginMode: MarginMode, equityBase: Double,
        otherCrossValue: Double) -> Double {
        let qty: Double = contractQuantity(margin: margin, leverage: leverage,
                                           entryPrice: entryPrice)
        guard qty > 0, margin > 0 else { return 0 }
        if marginMode == .isolated {
            return isolatedLiquidationPrice(isLong: isLong, entryPrice: entryPrice,
                                            quantity: qty, margin: margin)
        }
        return crossLiquidationPrice(isLong: isLong, entryPrice: entryPrice,
                                     quantity: qty, equityBase: equityBase,
                                     otherCrossPositionValue: otherCrossValue)
    }

    /// 止盈/止损触发预计：净盈亏（扣平仓费）、平掉部分的收益率、
    /// 相对全部保证金的收益率。平 1% 时三者差 100 倍，界面两个都显示不误导。
    nonisolated static func tpslEstimate(
        isLong: Bool, entryPrice: Double, triggerPrice: Double,
        quantity: Double, margin: Double, closeFraction: Double?,
        takerRate: Double)
        -> (net: Double, closedROEPercent: Double, totalROEPercent: Double) {
        let fraction: Double = normalizedCloseFraction(closeFraction)
        let closeQty: Double = quantity * fraction
        let pnl: Double = contractPnL(isLong: isLong, entryPrice: entryPrice,
                                      markPrice: triggerPrice, quantity: closeQty)
        let fee: Double = triggerPrice * closeQty * takerRate
        let net: Double = pnl - fee
        let closedMargin: Double = margin * fraction
        return (net,
                closedMargin > 0 ? net / closedMargin * 100.0 : 0,
                margin > 0 ? net / margin * 100.0 : 0)
    }
}


extension TradingEngine {
    /// 历史显示汇总：分批止盈/部分平仓只显示本次盈亏（原口径）；
    /// 最终全平那条显示这仓总共赚多少（全部分批+手动+最终，
    /// 扣开仓/加仓/平仓手续费、含资金费），保证金/数量/平仓均价
    /// 同步换成全仓口径，分享图收益率才对。
    /// 新数据认 positionID/isFinalClose/totalPnL；老数据没有这些字段，
    /// 按同币同向同模式同杠杆同开仓价同开仓时间分组回算，
    /// 组内最后一条且已无对应持仓的视为最终平仓。
    nonisolated static func closedDisplaySummary(
        _ closed: ClosedPosition,
        allClosed: [ClosedPosition],
        openPositions: [ContractPosition],
        contractTrades: [TradeRecord]
    ) -> ClosedDisplaySummary {
        func approx(_ a: Double, _ b: Double) -> Bool {
            abs(a - b) <= max(1e-9, abs(a) * 1e-9)
        }
        let peers: [ClosedPosition]
        if let pid = closed.positionID {
            peers = allClosed.filter { $0.positionID == pid }
        } else if let openedAt = closed.openedAt {
            peers = allClosed.filter {
                $0.positionID == nil
                    && $0.symbol == closed.symbol
                    && $0.isLong == closed.isLong
                    && $0.marginMode == closed.marginMode
                    && approx($0.leverage, closed.leverage)
                    && approx($0.entryPrice, closed.entryPrice)
                    && $0.openedAt != nil
                    && abs($0.openedAt!.timeIntervalSince(openedAt)) < 1
            }
        } else {
            peers = [closed]
        }
        let sorted = peers.sorted {
            $0.closedAt != $1.closedAt ? $0.closedAt < $1.closedAt
                                       : $0.id.uuidString < $1.id.uuidString
        }
        let stillOpen: Bool
        if let pid = closed.positionID {
            stillOpen = openPositions.contains { $0.id == pid }
        } else if let openedAt = closed.openedAt {
            stillOpen = openPositions.contains {
                $0.symbol == closed.symbol && $0.isLong == closed.isLong
                    && $0.marginMode == closed.marginMode
                    && approx($0.entryPrice, closed.entryPrice)
                    && abs($0.createdAt.timeIntervalSince(openedAt)) < 1
            }
        } else {
            stillOpen = false
        }
        let isFinal = closed.isFinalClose
            ?? (!stillOpen && sorted.last?.id == closed.id)
        guard isFinal else {
            return ClosedDisplaySummary(
                pnl: closed.pnl, margin: closed.margin,
                quantity: closed.quantity, closePrice: closed.closePrice,
                isFinal: false, closeCount: sorted.count)
        }
        if let totalPnL = closed.totalPnL {
            return ClosedDisplaySummary(
                pnl: totalPnL,
                margin: closed.totalMargin ?? closed.margin,
                quantity: closed.totalQuantity ?? closed.quantity,
                closePrice: closed.totalClosePrice ?? closed.closePrice,
                isFinal: true, closeCount: sorted.count)
        }
        // 老数据回算：价格盈亏 - 平仓费 + 资金费 - 开仓/加仓费
        var pnl: Double = 0
        var margin: Double = 0
        var quantity: Double = 0
        var closeValue: Double = 0
        for peer in sorted {
            pnl += peer.pnl - peer.fee + (peer.fundingNet ?? 0)
            margin += peer.margin
            quantity += peer.quantity
            closeValue += peer.quantity * peer.closePrice
        }
        if let openedAt = closed.openedAt {
            for trade in contractTrades
            where trade.symbol == closed.symbol
                && trade.time >= openedAt.addingTimeInterval(-2)
                && trade.time <= closed.closedAt.addingTimeInterval(2)
                && (trade.kind.contains("开多") || trade.kind.contains("开空")
                    || trade.kind.contains("加仓")) {
                pnl -= trade.fee
            }
        }
        return ClosedDisplaySummary(
            pnl: pnl, margin: margin, quantity: quantity,
            closePrice: quantity > 0 ? closeValue / quantity : closed.closePrice,
            isFinal: true, closeCount: sorted.count)
    }
}
