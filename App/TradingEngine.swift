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

    // MARK: - 合约公式（第二批界面使用，公式先锁死并测好）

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
}
