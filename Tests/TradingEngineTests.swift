import XCTest
@testable import SimTrade

// 合约公式与现货盘口成交的单元测试（1/50/100 倍杠杆）。
final class TradingEngineTests: XCTestCase {

    // MARK: 现货市价按盘口成交

    func testMarketBuyWalksAsks() {
        let asks = [BookLevel(price: 100, qty: 1), BookLevel(price: 110, qty: 10)]
        let fill = TradingEngine.marketBuy(amountUSDT: 210, asks: asks, feeRate: 0)
        XCTAssertNotNil(fill)
        // 100 花在第一档得 1 个，110 花在第二档得 1 个
        XCTAssertEqual(fill!.qty, 2, accuracy: 0.000001)
        XCTAssertEqual(fill!.avgPrice, 105, accuracy: 0.000001)
    }

    func testMarketBuyFee() {
        let asks = [BookLevel(price: 100, qty: 100)]
        let fill = TradingEngine.marketBuy(amountUSDT: 1000, asks: asks, feeRate: 0.001)
        XCTAssertEqual(fill!.fee, 1, accuracy: 0.000001)
        XCTAssertEqual(fill!.qty, 9.99, accuracy: 0.000001)
    }

    func testMarketSellWalksBids() {
        let bids = [BookLevel(price: 100, qty: 1), BookLevel(price: 90, qty: 10)]
        let fill = TradingEngine.marketSell(quantity: 2, bids: bids, feeRate: 0)
        XCTAssertEqual(fill!.proceeds, 190, accuracy: 0.000001)
        XCTAssertEqual(fill!.avgPrice, 95, accuracy: 0.000001)
    }

    func testMarketOrderInsufficientDepth() {
        XCTAssertNil(TradingEngine.marketBuy(amountUSDT: 10_000,
                                             asks: [BookLevel(price: 100, qty: 1)],
                                             feeRate: 0.001))
        XCTAssertNil(TradingEngine.marketSell(quantity: 5,
                                              bids: [BookLevel(price: 100, qty: 1)],
                                              feeRate: 0.001))
    }

    // MARK: 合约公式 1 / 50 / 100 倍

    func testContractLeverage1() {
        let margin = 1000.0, leverage = 1.0, entry = 100.0
        XCTAssertEqual(TradingEngine.positionValue(margin: margin, leverage: leverage),
                       1000, accuracy: 0.000001)
        let qty = TradingEngine.contractQuantity(margin: margin, leverage: leverage, entryPrice: entry)
        XCTAssertEqual(qty, 10, accuracy: 0.000001)
        let pnl = TradingEngine.contractPnL(isLong: true, entryPrice: entry, markPrice: 110, quantity: qty)
        XCTAssertEqual(pnl, 100, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.contractROE(pnl: pnl, margin: margin), 0.1, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.contractFee(margin: margin, leverage: leverage),
                       0.5, accuracy: 0.000001)
        // 逐仓多单强平价 = 100 * (1 - 1/1) / (1 - 0.004) = 0
        XCTAssertEqual(TradingEngine.isolatedLiquidationPrice(isLong: true, entryPrice: entry, quantity: qty, margin: margin),
                       0, accuracy: 0.000001)
        // 逐仓空单强平价 = (100×10 + 1000) ÷ (10×(1+0.004))
        let expectedShortLiq: Double = 2000.0 / 10.04
        let shortLiq = TradingEngine.isolatedLiquidationPrice(isLong: false, entryPrice: entry, quantity: qty, margin: margin)
        XCTAssertEqual(shortLiq, expectedShortLiq, accuracy: 0.000001)
    }

    func testContractLeverage50() {
        let margin = 1000.0, leverage = 50.0, entry = 100.0
        XCTAssertEqual(TradingEngine.positionValue(margin: margin, leverage: leverage),
                       50_000, accuracy: 0.000001)
        let qty = TradingEngine.contractQuantity(margin: margin, leverage: leverage, entryPrice: entry)
        XCTAssertEqual(qty, 500, accuracy: 0.000001)
        // 多单涨 1%：盈亏 = 1 * 500 = 500，收益率 50%
        let pnlLong = TradingEngine.contractPnL(isLong: true, entryPrice: entry, markPrice: 101, quantity: qty)
        XCTAssertEqual(pnlLong, 500, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.contractROE(pnl: pnlLong, margin: margin), 0.5, accuracy: 0.000001)
        // 空单涨 1%：亏 500
        let pnlShort = TradingEngine.contractPnL(isLong: false, entryPrice: entry, markPrice: 101, quantity: qty)
        XCTAssertEqual(pnlShort, -500, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.contractFee(margin: margin, leverage: leverage),
                       25, accuracy: 0.000001)
        let expectedLongLiq: Double = 49000.0 / 498.0
        let longLiq = TradingEngine.isolatedLiquidationPrice(isLong: true, entryPrice: entry, quantity: qty, margin: margin)
        XCTAssertEqual(longLiq, expectedLongLiq, accuracy: 0.000001)
        let expectedShortLiq: Double = 51000.0 / 502.0
        let shortLiq = TradingEngine.isolatedLiquidationPrice(isLong: false, entryPrice: entry, quantity: qty, margin: margin)
        XCTAssertEqual(shortLiq, expectedShortLiq, accuracy: 0.000001)
    }

    func testContractLeverage100() {
        let margin = 1000.0, leverage = 100.0, entry = 100.0
        XCTAssertEqual(TradingEngine.positionValue(margin: margin, leverage: leverage),
                       100_000, accuracy: 0.000001)
        let qty = TradingEngine.contractQuantity(margin: margin, leverage: leverage, entryPrice: entry)
        XCTAssertEqual(qty, 1000, accuracy: 0.000001)
        // 多单跌 0.5%：盈亏 = -0.5 * 1000 = -500，收益率 -50%
        let pnl = TradingEngine.contractPnL(isLong: true, entryPrice: entry, markPrice: 99.5, quantity: qty)
        XCTAssertEqual(pnl, -500, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.contractROE(pnl: pnl, margin: margin), -0.5, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.contractFee(margin: margin, leverage: leverage),
                       50, accuracy: 0.000001)
        let expectedLongLiq: Double = 99000.0 / 996.0
        let longLiq = TradingEngine.isolatedLiquidationPrice(isLong: true, entryPrice: entry, quantity: qty, margin: margin)
        XCTAssertEqual(longLiq, expectedLongLiq, accuracy: 0.000001)
        let expectedShortLiq: Double = 101000.0 / 1004.0
        let shortLiq = TradingEngine.isolatedLiquidationPrice(isLong: false, entryPrice: entry, quantity: qty, margin: margin)
        XCTAssertEqual(shortLiq, expectedShortLiq, accuracy: 0.000001)
    }

    func testCrossLiquidation() {
        // 两个全仓仓位价值 50,000 + 50,000，维持保证金 = 100,000 * 0.4% = 400
        XCTAssertTrue(TradingEngine.crossShouldLiquidate(totalEquity: 400,
                                                         crossPositionValues: [50_000, 50_000]))
        XCTAssertFalse(TradingEngine.crossShouldLiquidate(totalEquity: 401,
                                                          crossPositionValues: [50_000, 50_000]))
        XCTAssertEqual(TradingEngine.maintenanceMargin(positionValue: 50_000),
                       200, accuracy: 0.000001)
    }

    func testCrossLiquidationPriceEstimate() {
        // 单全仓多单：开仓 100、数量 500、保证金 1000、合约可用 0，
        // equityBase = 保证金 = 1000，应与逐仓强平价一致
        let expectedLong: Double = 49000.0 / 498.0
        let crossLong = TradingEngine.crossLiquidationPrice(
            isLong: true, entryPrice: 100, quantity: 500,
            equityBase: 1000, otherCrossPositionValue: 0)
        XCTAssertEqual(crossLong, expectedLong, accuracy: 0.000001)
        // 合约可用多 9000（equityBase=10000）强平价更低
        let expectedLower: Double = 40000.0 / 498.0
        let lower = TradingEngine.crossLiquidationPrice(
            isLong: true, entryPrice: 100, quantity: 500,
            equityBase: 10000, otherCrossPositionValue: 0)
        XCTAssertEqual(lower, expectedLower, accuracy: 0.000001)
        // 空单单仓与逐仓一致
        let expectedShort: Double = 51000.0 / 502.0
        let crossShort = TradingEngine.crossLiquidationPrice(
            isLong: false, entryPrice: 100, quantity: 500,
            equityBase: 1000, otherCrossPositionValue: 0)
        XCTAssertEqual(crossShort, expectedShort, accuracy: 0.000001)
    }

    func testPnlAndRoeTriggerPrices() {
        // 多单开仓 100、数量 500：利润 500 止盈价 101，亏损 500 止损价 99
        XCTAssertEqual(TradingEngine.pnlTriggerPrice(
            isLong: true, isTakeProfit: true, entryPrice: 100,
            quantity: 500, amount: 500), 101, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.pnlTriggerPrice(
            isLong: true, isTakeProfit: false, entryPrice: 100,
            quantity: 500, amount: 500), 99, accuracy: 0.000001)
        // 空单相反
        XCTAssertEqual(TradingEngine.pnlTriggerPrice(
            isLong: false, isTakeProfit: true, entryPrice: 100,
            quantity: 500, amount: 500), 99, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.pnlTriggerPrice(
            isLong: false, isTakeProfit: false, entryPrice: 100,
            quantity: 500, amount: 500), 101, accuracy: 0.000001)
        // 保证金 1000、收益率 50% = 利润 500，同上
        XCTAssertEqual(TradingEngine.roeTriggerPrice(
            isLong: true, isTakeProfit: true, entryPrice: 100,
            quantity: 500, margin: 1000, percent: 50), 101, accuracy: 0.000001)
    }
}

// MARK: 登录注册逻辑（注册/退出/登录/切换账号/错误提示）

@MainActor
final class AuthLogicTests: XCTestCase {
    func testRegisterLogoutLoginSwitch() {
        let store = AppStore()
        let suffix = String(UUID().uuidString.prefix(8)).lowercased()
        let userA = "testa\(suffix)"
        let userB = "testb\(suffix)"
        // 空密码 / 太短 / 用户名太短
        XCTAssertNotNil(store.register(username: userA, password: ""))
        XCTAssertNotNil(store.register(username: userA, password: "123"))
        XCTAssertNotNil(store.register(username: "ab", password: "123456"))
        // 注册成功自动登录
        XCTAssertNil(store.register(username: userA, password: "123456"))
        XCTAssertEqual(store.currentUsername, userA)
        // 重复注册
        XCTAssertNotNil(store.register(username: userA, password: "123456"))
        // 退出后登录：密码错 / 账号不存在 / 空密码
        store.logout()
        XCTAssertNil(store.currentUsername)
        XCTAssertNotNil(store.login(username: userA, password: "wrong1"))
        XCTAssertNotNil(store.login(username: "nouser\(suffix)", password: "123456"))
        XCTAssertNotNil(store.login(username: userA, password: ""))
        XCTAssertNil(store.login(username: userA, password: "123456"))
        XCTAssertEqual(store.currentUsername, userA)
        // 切换账号，数据分开不丢
        store.logout()
        XCTAssertNil(store.register(username: userB, password: "abcdef"))
        XCTAssertEqual(store.currentUsername, userB)
        XCTAssertEqual(store.current?.cash ?? 0, 10_000, accuracy: 0.001)
        store.logout()
        XCTAssertNil(store.login(username: userA, password: "123456"))
        XCTAssertEqual(store.current?.cash ?? 0, 10_000, accuracy: 0.001)
        store.logout()
    }
}

// MARK: 中文搜索别名表（v1.6）

final class CoinAliasTests: XCTestCase {
    func testAliasTableLoaded() {
        XCTAssertGreaterThan(CoinAlias.entries.count, 500)
        XCTAssertEqual(CoinAlias.entry("BTCUSDT")?.zh, "比特币")
        XCTAssertEqual(CoinAlias.entry("ETHUSDT")?.zh, "以太坊")
        XCTAssertEqual(CoinAlias.entry("SNDKBUSDT")?.zh, "闪迪")
        XCTAssertTrue(CoinAlias.isStock("NVDABUSDT"))
        XCTAssertTrue(CoinAlias.isStock("TSLABUSDT"))
        XCTAssertFalse(CoinAlias.isStock("BNBUSDT"))
        XCTAssertFalse(CoinAlias.isStock("BTCUSDT"))
    }
    func testChinesePinyinInitialSearch() {
        let custom: [String: String] = ["XYZUSDT": "我的币"]
        XCTAssertTrue(CoinAlias.matches(symbol: "BTCUSDT", query: "比特币", custom: [:]))
        XCTAssertTrue(CoinAlias.matches(symbol: "BTCUSDT", query: "大饼", custom: [:]))
        XCTAssertTrue(CoinAlias.matches(symbol: "BTCUSDT", query: "btb", custom: [:]))
        XCTAssertTrue(CoinAlias.matches(symbol: "BTCUSDT", query: "bitcoin", custom: [:]))
        XCTAssertTrue(CoinAlias.matches(symbol: "ETHUSDT", query: "yitaifang", custom: [:]))
        XCTAssertTrue(CoinAlias.matches(symbol: "XYZUSDT", query: "我的币", custom: custom))
        XCTAssertFalse(CoinAlias.matches(symbol: "BTCUSDT", query: "狗狗币", custom: [:]))
        let exact: Int = CoinAlias.score(symbol: "BTCUSDT", query: "比特币", custom: [:])
        let partial: Int = CoinAlias.score(symbol: "BTCUSDT", query: "比特", custom: [:])
        XCTAssertGreaterThan(exact, partial)
    }
    func testOldAccountJSONDecodes() throws {
        let json = """
        {"username":"old","salt":"s","passwordHash":"h","cash":123.0}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let account = try decoder.decode(UserAccount.self, from: Data(json.utf8))
        XCTAssertEqual(account.cash, 123.0, accuracy: 0.001)
        XCTAssertEqual(account.defaultLeverage, 10.0, accuracy: 0.001)
        XCTAssertTrue(account.customNames.isEmpty)
        XCTAssertTrue(account.priceAlerts.isEmpty)
        XCTAssertFalse(account.faceIDEnabled)
    }
}

// MARK: v1.9 深度部分成交 / 滑点

final class DepthPartialTests: XCTestCase {
    func testBuyPartialWhenDepthInsufficient() {
        // 卖盘总共 1 个 @100，花 1000 只能买到 1 个，花费 100（费率 0）
        let asks = [BookLevel(price: 100, qty: 1)]
        let fill = TradingEngine.marketBuyPartial(amountUSDT: 1000, asks: asks, feeRate: 0)
        XCTAssertNotNil(fill)
        XCTAssertTrue(fill!.isPartial)
        let qty: Double = 1.0
        XCTAssertEqual(fill!.quantity, qty, accuracy: 0.000001)
        XCTAssertEqual(fill!.spentOrProceeds, 100.0, accuracy: 0.000001)
        XCTAssertEqual(fill!.filledFraction, 0.1, accuracy: 0.000001)
    }
    func testBuySlippageAndFee() {
        // 100 花第一档 1 个，110 花第二档 1 个，均价 105，最优 100，滑点 5%
        let asks = [BookLevel(price: 100, qty: 1), BookLevel(price: 110, qty: 10)]
        let fill = TradingEngine.marketBuyPartial(amountUSDT: 210, asks: asks, feeRate: 0)
        XCTAssertFalse(fill!.isPartial)
        XCTAssertEqual(fill!.avgPrice, 105.0, accuracy: 0.000001)
        XCTAssertEqual(fill!.slippagePercent, 5.0, accuracy: 0.000001)
        // 含费部分成交：深度总成本 100，费率 0.1%，花费 = 100/0.999
        let partial = TradingEngine.marketBuyPartial(
            amountUSDT: 1000, asks: [BookLevel(price: 100, qty: 1)], feeRate: 0.001)
        let expectedSpent: Double = 100.0 / 0.999
        XCTAssertEqual(partial!.spentOrProceeds, expectedSpent, accuracy: 0.000001)
        let expectedFee: Double = expectedSpent * 0.001
        XCTAssertEqual(partial!.fee, expectedFee, accuracy: 0.000001)
    }
    func testSellPartial() {
        let bids = [BookLevel(price: 100, qty: 1), BookLevel(price: 90, qty: 1)]
        let fill = TradingEngine.marketSellPartial(quantity: 5, bids: bids, feeRate: 0)
        XCTAssertTrue(fill!.isPartial)
        XCTAssertEqual(fill!.quantity, 2.0, accuracy: 0.000001)
        XCTAssertEqual(fill!.avgPrice, 95.0, accuracy: 0.000001)
        XCTAssertEqual(fill!.spentOrProceeds, 190.0, accuracy: 0.000001)
        // 滑点 = (100-95)/100 = 5%
        XCTAssertEqual(fill!.slippagePercent, 5.0, accuracy: 0.000001)
    }
    func testWalkBookByQuantityContract() {
        let asks = [BookLevel(price: 100, qty: 2), BookLevel(price: 120, qty: 2)]
        let fill = TradingEngine.walkBookByQuantity(
            quantity: 3, levels: asks, isBuy: true, feeRate: 0.0005)
        // 2*100 + 1*120 = 320，均价 106.666...
        XCTAssertEqual(fill!.gross, 320.0, accuracy: 0.000001)
        let expectedAvg: Double = 320.0 / 3.0
        XCTAssertEqual(fill!.avgPrice, expectedAvg, accuracy: 0.000001)
        XCTAssertEqual(fill!.fee, 0.16, accuracy: 0.000001)
        let partial = TradingEngine.walkBookByQuantity(
            quantity: 10, levels: asks, isBuy: true, feeRate: 0)
        XCTAssertTrue(partial!.isPartial)
        XCTAssertEqual(partial!.quantity, 4.0, accuracy: 0.000001)
    }
    func testMakerTakerFee() {
        let maker: Double = TradingEngine.feeFor(
            tradeValue: 10_000, isMaker: true, makerRate: 0.0002, takerRate: 0.0005)
        let taker: Double = TradingEngine.feeFor(
            tradeValue: 10_000, isMaker: false, makerRate: 0.0002, takerRate: 0.0005)
        XCTAssertEqual(maker, 2.0, accuracy: 0.000001)
        XCTAssertEqual(taker, 5.0, accuracy: 0.000001)
    }
}

// MARK: v1.9 精度 / 最小下单额

final class FilterValidationTests: XCTestCase {
    func testValidateOrder() {
        let filter = SymbolFilter(tickSize: 0.01, stepSize: 0.001,
                                  minQty: 0.001, minNotional: 5)
        XCTAssertNil(TradingEngine.validateOrder(
            price: 100.25, quantity: 1.234, notional: 100, filter: filter))
        XCTAssertNotNil(TradingEngine.validateOrder(
            price: 100.255, quantity: 1, notional: 100, filter: filter))
        // 数量精度不拦截：下单时自动按步进向下取整
        XCTAssertNil(TradingEngine.validateOrder(
            price: 100, quantity: 1.2345, notional: 100, filter: filter))
        XCTAssertNotNil(TradingEngine.validateOrder(
            price: 100, quantity: 0.0005, notional: 100, filter: filter))
        XCTAssertNotNil(TradingEngine.validateOrder(
            price: 100, quantity: 1, notional: 3, filter: filter))
        // 没拉到过滤器不阻断
        XCTAssertNil(TradingEngine.validateOrder(
            price: 100.255, quantity: 1.2345, notional: 1, filter: nil))
    }
    func testFloorToStepScreenshotCase() {
        // 真机截图：BTC 保证金 873.59、50x、价 49789.01，
        // 可开约 0.877292，步进 0.00001，取整后 0.87729 且不被拦截
        let qty: Double = TradingEngine.contractQuantity(
            margin: 873.59, leverage: 50, entryPrice: 49789.01)
        let floored: Double = TradingEngine.floorToStep(qty, step: 0.00001)
        XCTAssertEqual(floored, 0.87729, accuracy: 0.0000001)
        let filter = SymbolFilter(tickSize: 0.01, stepSize: 0.00001,
                                  minQty: 0.00001, minNotional: 5)
        XCTAssertNil(TradingEngine.validateOrder(
            price: nil, quantity: qty, notional: 873.59 * 50, filter: filter))
        // 提示格式：无科学计数、无长尾小数
        XCTAssertEqual(TradingEngine.formatStepValue(0.00001, step: 0.00001),
                       "0.00001")
        XCTAssertEqual(TradingEngine.formatStepValue(0.87776, step: 0.00001),
                       "0.87776")
        XCTAssertEqual(TradingEngine.floorToStep(1.2345, step: 0.001),
                       1.234, accuracy: 0.0000001)
    }
    func testAddMarginMovesLiquidationPrice() {
        // 逐仓多单：开仓 100、量 500、保证金 1000，追加 500 后强平价下移
        let before: Double = TradingEngine.isolatedLiquidationPrice(
            isLong: true, entryPrice: 100, quantity: 500, margin: 1000)
        let after: Double = TradingEngine.isolatedLiquidationPrice(
            isLong: true, entryPrice: 100, quantity: 500, margin: 1500)
        XCTAssertLessThan(after, before)
        XCTAssertEqual(after, 48500.0 / 498.0, accuracy: 0.000001)
        // 逐仓空单追加后强平价上移
        let shortBefore: Double = TradingEngine.isolatedLiquidationPrice(
            isLong: false, entryPrice: 100, quantity: 500, margin: 1000)
        let shortAfter: Double = TradingEngine.isolatedLiquidationPrice(
            isLong: false, entryPrice: 100, quantity: 500, margin: 1500)
        XCTAssertGreaterThan(shortAfter, shortBefore)
        // 全仓：权益增加 500（新权益反推）后预估强平价下移
        let crossBefore: Double = TradingEngine.crossLiquidationPrice(
            isLong: true, entryPrice: 100, quantity: 500,
            equityBase: 1000, otherCrossPositionValue: 0)
        let crossAfter: Double = TradingEngine.crossLiquidationPrice(
            isLong: true, entryPrice: 100, quantity: 500,
            equityBase: 1500, otherCrossPositionValue: 0)
        XCTAssertLessThan(crossAfter, crossBefore)
        XCTAssertEqual(crossAfter, after, accuracy: 0.000001)
    }
    func testNearestValid() {
        let value: Double = TradingEngine.nearestValid(100.255, step: 0.01)
        XCTAssertEqual(value, 100.26, accuracy: 0.000001)
        XCTAssertTrue(TradingEngine.isMultiple(0.3, of: 0.1))
        XCTAssertFalse(TradingEngine.isMultiple(0.35, of: 0.1))
    }
}

// MARK: v1.9 标记价盈亏强平 / 资金费 / 1000PEPE

final class FundingAndMarkTests: XCTestCase {
    func testMarkPricePnLAndLiquidation() {
        // 用标记价 99 算浮盈（现货价不同也不影响公式）
        let pnl: Double = TradingEngine.contractPnL(
            isLong: true, entryPrice: 100, markPrice: 99, quantity: 500)
        XCTAssertEqual(pnl, -500.0, accuracy: 0.000001)
        let liq: Double = TradingEngine.isolatedLiquidationPrice(
            isLong: true, entryPrice: 100, quantity: 500, margin: 1000)
        let expected: Double = 49000.0 / 498.0
        XCTAssertEqual(liq, expected, accuracy: 0.000001)
    }
    func testFundingAmount() {
        // 费率 +0.01%，仓位价值 50000，多单付 5，空单收 5
        let longPay: Double = TradingEngine.fundingAmount(
            isLong: true, quantity: 500, markPrice: 100, rate: 0.0001)
        XCTAssertEqual(longPay, -5.0, accuracy: 0.000001)
        let shortReceive: Double = TradingEngine.fundingAmount(
            isLong: false, quantity: 500, markPrice: 100, rate: 0.0001)
        XCTAssertEqual(shortReceive, 5.0, accuracy: 0.000001)
        // 负费率反过来
        let longReceive: Double = TradingEngine.fundingAmount(
            isLong: true, quantity: 500, markPrice: 100, rate: -0.0002)
        XCTAssertEqual(longReceive, 10.0, accuracy: 0.000001)
    }
    func testThousandPepeMapping() {
        let futures: Set<String> = ["BTCUSDT", "1000PEPEUSDT", "1000000MOGUSDT"]
        let btc = TradingEngine.futuresMapping(spotSymbol: "BTCUSDT",
                                               futuresSymbols: futures)
        XCTAssertEqual(btc?.symbol, "BTCUSDT")
        XCTAssertEqual(btc?.divisor ?? 0, 1.0, accuracy: 0.000001)
        let pepe = TradingEngine.futuresMapping(spotSymbol: "PEPEUSDT",
                                                futuresSymbols: futures)
        XCTAssertEqual(pepe?.symbol, "1000PEPEUSDT")
        XCTAssertEqual(pepe?.divisor ?? 0, 1000.0, accuracy: 0.000001)
        // 1000PEPE 标记价 12.5 -> 现货单位 0.0125
        let spotMark: Double = TradingEngine.spotUnitMark(
            futuresMark: 12.5, divisor: 1000)
        XCTAssertEqual(spotMark, 0.0125, accuracy: 0.0000001)
        XCTAssertNil(TradingEngine.futuresMapping(
            spotSymbol: "XYZUSDT", futuresSymbols: futures))
    }
}

// MARK: v1.9 追踪止损 / 条件单 / 反手 / 仓位计算器

final class TrailingConditionalTests: XCTestCase {
    func testTrailingPercent() {
        // 多单极值 120，回撤 5% 触发价 114
        let trigger = TradingEngine.trailingTriggerPrice(
            isLong: true, extreme: 120, percent: 5, amount: nil, quantity: 10)
        XCTAssertEqual(trigger ?? 0, 114.0, accuracy: 0.000001)
        XCTAssertTrue(TradingEngine.trailingHit(
            isLong: true, price: 114, extreme: 120, percent: 5,
            amount: nil, quantity: 10))
        XCTAssertFalse(TradingEngine.trailingHit(
            isLong: true, price: 115, extreme: 120, percent: 5,
            amount: nil, quantity: 10))
        // 空单极值 80，回撤 5% 触发价 84
        let shortTrigger = TradingEngine.trailingTriggerPrice(
            isLong: false, extreme: 80, percent: 5, amount: nil, quantity: 10)
        XCTAssertEqual(shortTrigger ?? 0, 84.0, accuracy: 0.000001)
    }
    func testTrailingAmount() {
        // 多单数量 500，回撤金额 250 -> 触发价 = 极值 - 0.5
        let trigger = TradingEngine.trailingTriggerPrice(
            isLong: true, extreme: 101, percent: nil, amount: 250, quantity: 500)
        XCTAssertEqual(trigger ?? 0, 100.5, accuracy: 0.000001)
        // 极值更新
        XCTAssertEqual(TradingEngine.updatedExtreme(
            isLong: true, extreme: 101, price: 102), 102.0, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.updatedExtreme(
            isLong: true, extreme: 101, price: 99), 101.0, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.updatedExtreme(
            isLong: false, extreme: 99, price: 98), 98.0, accuracy: 0.000001)
    }
    func testConditionalHit() {
        XCTAssertTrue(TradingEngine.conditionalHit(
            triggerPrice: 110, triggerAbove: true, price: 110))
        XCTAssertFalse(TradingEngine.conditionalHit(
            triggerPrice: 110, triggerAbove: true, price: 109))
        XCTAssertTrue(TradingEngine.conditionalHit(
            triggerPrice: 90, triggerAbove: false, price: 89))
        let candle = Candle(time: Date(), open: 100, high: 111, low: 95, close: 105, volume: 1)
        XCTAssertTrue(TradingEngine.conditionalHitCandle(
            triggerPrice: 110, triggerAbove: true, candle: candle))
        XCTAssertFalse(TradingEngine.conditionalHitCandle(
            triggerPrice: 90, triggerAbove: false, candle: candle))
    }
    func testReversePlan() {
        // 多单开 100 平 110，量 500，保证金 1000，10x，吃单 0.05%
        // 盈亏 5000，平仓费 500*110*0.0005=27.5，净额 1000+5000-27.5
        let plan = TradingEngine.reversePlan(
            isLong: true, entryPrice: 100, markPrice: 110, quantity: 500,
            margin: 1000, leverage: 10, takerRate: 0.0005)
        XCTAssertEqual(plan.closeNet, 5972.5, accuracy: 0.000001)
        XCTAssertEqual(plan.newMargin, 1000.0, accuracy: 0.000001)
        let expectedQty: Double = 10000.0 / 110.0
        XCTAssertEqual(plan.newQuantity, expectedQty, accuracy: 0.000001)
        // 开仓费 1000*10*0.0005=5，两边合计 32.5
        XCTAssertEqual(plan.totalFee, 32.5, accuracy: 0.000001)
    }
    func testPositionSize() {
        // 最大亏损 100，开仓 100 止损 98，吃单费率 0（隔离验证）
        // 每单位亏损 2，数量 50，仓位价值 5000，10x 保证金 500
        let size = TradingEngine.positionSize(
            maxLoss: 100, entryPrice: 100, stopPrice: 98, leverage: 10,
            takerRate: 0, available: 10_000)
        XCTAssertEqual(size?.quantity ?? 0, 50.0, accuracy: 0.000001)
        XCTAssertEqual(size?.margin ?? 0, 500.0, accuracy: 0.000001)
        XCTAssertEqual(size?.suggestedLeverage ?? 0, 10.0, accuracy: 0.000001)
        // 可用只有 100，保证金 500 不够，建议杠杆 5000/100=50
        let tight = TradingEngine.positionSize(
            maxLoss: 100, entryPrice: 100, stopPrice: 98, leverage: 10,
            takerRate: 0, available: 100)
        XCTAssertEqual(tight?.suggestedLeverage ?? 0, 50.0, accuracy: 0.000001)
        // 含手续费：每单位亏损 = 2 + 100*0.0005*2 = 2.1
        let withFee = TradingEngine.positionSize(
            maxLoss: 210, entryPrice: 100, stopPrice: 98, leverage: 10,
            takerRate: 0.0005, available: 10_000)
        XCTAssertEqual(withFee?.quantity ?? 0, 100.0, accuracy: 0.000001)
        XCTAssertNil(TradingEngine.positionSize(
            maxLoss: 100, entryPrice: 100, stopPrice: 100, leverage: 10,
            takerRate: 0, available: 1000))
    }
}

// MARK: v1.9 复盘指标

final class ReviewMetricsTests: XCTestCase {
    func testReviewMetrics() {
        let now = Date()
        var win = ClosedPosition(symbol: "BTCUSDT", isLong: true, leverage: 10,
                                 marginMode: .isolated, margin: 1000,
                                 quantity: 1, entryPrice: 100, closePrice: 110,
                                 pnl: 110, fee: 10, reason: "手动平仓",
                                 closedAt: now)
        win.openedAt = now.addingTimeInterval(-3600)
        var loss = ClosedPosition(symbol: "ETHUSDT", isLong: false, leverage: 20,
                                  marginMode: .isolated, margin: 1000,
                                  quantity: 1, entryPrice: 100, closePrice: 105,
                                  pnl: -40, fee: 10, reason: "止损",
                                  closedAt: now)
        loss.openedAt = now.addingTimeInterval(-7200)
        let trades = [
            TradeRecord(symbol: "BTCUSDT", side: .buy, kind: "开多",
                        price: 100, quantity: 1, fee: 5, total: 1000),
            TradeRecord(symbol: "BTCUSDT", side: .sell, kind: "平仓",
                        price: 110, quantity: 1, fee: 10, total: 1100)
        ]
        let funding = [FundingRecord(symbol: "BTCUSDT", amount: -3,
                                     rate: 0.0001, markPrice: 100, time: now)]
        let equity = [
            EquityPoint(time: now.addingTimeInterval(-300), equity: 10_000),
            EquityPoint(time: now.addingTimeInterval(-200), equity: 12_000),
            EquityPoint(time: now.addingTimeInterval(-100), equity: 9_000),
            EquityPoint(time: now, equity: 11_000)
        ]
        let m = TradingEngine.reviewMetrics(closed: [win, loss], trades: trades,
                                            funding: funding, equity: equity)
        // 胜率 1/2，平均盈利 100，平均亏损 50，盈亏比 2
        XCTAssertEqual(m.winRate ?? 0, 0.5, accuracy: 0.000001)
        XCTAssertEqual(m.profitLossRatio ?? 0, 2.0, accuracy: 0.000001)
        XCTAssertEqual(m.totalPnL, 50.0, accuracy: 0.000001)
        XCTAssertEqual(m.totalFees, 15.0, accuracy: 0.000001)
        XCTAssertEqual(m.totalFunding ?? 0, -3.0, accuracy: 0.000001)
        // 最大回撤 (12000-9000)/12000 = 25%
        XCTAssertEqual(m.maxDrawdownPercent ?? 0, 25.0, accuracy: 0.000001)
        // 平均持仓 (3600+7200)/2 = 5400 秒
        XCTAssertEqual(m.avgHoldingSeconds ?? 0, 5400.0, accuracy: 1.0)
    }
    func testReviewMetricsOldDataNil() {
        let old = ClosedPosition(symbol: "BTCUSDT", isLong: true, leverage: 10,
                                 marginMode: .isolated, margin: 1000,
                                 quantity: 1, entryPrice: 100, closePrice: 110,
                                 pnl: 100, fee: 0, reason: "手动平仓")
        let m = TradingEngine.reviewMetrics(closed: [old], trades: [],
                                            funding: [], equity: [])
        XCTAssertNil(m.totalFunding)
        XCTAssertNil(m.avgHoldingSeconds)
        XCTAssertNil(m.maxDrawdownPercent)
        XCTAssertNil(m.profitLossRatio)
        XCTAssertEqual(m.winRate ?? 0, 1.0, accuracy: 0.000001)
    }
    func testDisplayMarginFixedAgainstFundingDrift() {
        // 全仓保证金显示固定开仓值：margin 字段被资金费等改动也不漂移，
        // 收益率分母同样用开仓保证金（截图 -149.02 / 9614.68 = -1.55%）。
        var position = ContractPosition(symbol: "PIXELUSDT", isLong: false,
                                        leverage: 20, marginMode: .cross,
                                        margin: 9614.68, quantity: 11645423.92,
                                        entryPrice: 0.0027272)
        position.initialMargin = 9614.68
        position.margin = 9042.90 // 模拟权益/资金费污染 margin 字段
        XCTAssertEqual(position.displayMargin, 9614.68, accuracy: 0.001)
        let pnl: Double = -149.02
        XCTAssertEqual(TradingEngine.contractROE(pnl: pnl,
                                                 margin: position.displayMargin) * 100,
                       -1.55, accuracy: 0.01)
        // 老数据无 initialMargin 时回退 margin
        var old = position
        old.initialMargin = nil
        XCTAssertEqual(old.displayMargin, 9042.90, accuracy: 0.001)
    }
    func testOldAccountJSONDecodesV19() throws {
        let json = """
        {"username":"old","salt":"s","passwordHash":"h","cash":123.0,
         "contractPositions":[{"id":"00000000-0000-0000-0000-000000000001",
         "symbol":"BTCUSDT","isLong":true,"leverage":10,"marginMode":"isolated",
         "margin":100,"quantity":1,"entryPrice":100,
         "createdAt":"2026-12-27T00:00:00Z"}]}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let account = try decoder.decode(UserAccount.self, from: Data(json.utf8))
        XCTAssertEqual(account.contractPositions.count, 1)
        XCTAssertNil(account.contractPositions[0].trailingPercent)
        XCTAssertTrue(account.conditionalOrders.isEmpty)
        XCTAssertTrue(account.fundingRecords.isEmpty)
        XCTAssertEqual(account.contractMakerRate, 0.0002, accuracy: 0.0000001)
        XCTAssertEqual(account.contractTakerRate, 0.0005, accuracy: 0.0000001)
        XCTAssertEqual(account.spotMakerRate, 0.001, accuracy: 0.0000001)
    }
}

// MARK: v2.0 风险率/进度/占比/置顶最近/提醒/分享/止盈止损滑块

final class V20Tests: XCTestCase {
    func testRiskAndMarginRate() {
        // 数量 2、标记 100 -> 仓位价值 200，维持保证金 0.8
        // 保证金余额 20 -> 风险率 4%，保证金率 10%
        let risk = TradingEngine.positionRisk(quantity: 2, markPrice: 100,
                                              marginBalance: 20)
        XCTAssertEqual(risk.maintenance, 0.8, accuracy: 0.000001)
        XCTAssertEqual(risk.risk, 0.04, accuracy: 0.000001)
        XCTAssertEqual(risk.marginRate, 0.10, accuracy: 0.000001)
        // 余额跌到维持保证金 -> 风险率 100%（强平线）
        XCTAssertEqual(TradingEngine.riskRate(maintenance: 0.8, marginBalance: 0.8),
                       1.0, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.marginRate(marginBalance: 20, positionValue: 0), 0)
    }
    func testOrderProgress() {
        XCTAssertEqual(TradingEngine.orderProgress(
            status: .filled, filledQuantity: nil, totalQuantity: 10), 1)
        XCTAssertEqual(TradingEngine.orderProgress(
            status: .cancelled, filledQuantity: 5, totalQuantity: 10), 0)
        XCTAssertEqual(TradingEngine.orderProgress(
            status: .partialFilled, filledQuantity: 2.5, totalQuantity: 10),
                       0.25, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.orderProgress(
            status: .open, filledQuantity: nil, totalQuantity: 10), 0)
        XCTAssertTrue(OrderStatus.partialFilled.isOpen)
        XCTAssertFalse(OrderStatus.filled.isOpen)
    }
    func testAllocation() {
        let slices = TradingEngine.allocation([
            ("现货 USDT", 6000), ("合约账户", 3000), ("BTC", 1000), ("空", 0)])
        XCTAssertEqual(slices.count, 3)
        XCTAssertEqual(slices[0].fraction, 0.6, accuracy: 0.000001)
        XCTAssertEqual(slices.reduce(0) { $0 + $1.fraction }, 1, accuracy: 0.000001)
        XCTAssertTrue(TradingEngine.allocation([("x", -5)]).isEmpty)
    }
    func testPinnedAndRecents() {
        XCTAssertEqual(
            TradingEngine.sortedFavorites(
                favorites: ["BTCUSDT", "ETHUSDT", "SOLUSDT"],
                pinned: ["SOLUSDT", "DOGEUSDT"]),
            ["SOLUSDT", "BTCUSDT", "ETHUSDT"])
        XCTAssertEqual(
            TradingEngine.updatedRecents(["ETHUSDT", "BTCUSDT"], viewed: "BTCUSDT"),
            ["BTCUSDT", "ETHUSDT"])
        let many = TradingEngine.updatedRecents(
            (0..<20).map { "S\($0)USDT" }, viewed: "NEWUSDT")
        XCTAssertEqual(many.count, 12)
        XCTAssertEqual(many.first, "NEWUSDT")
    }
    func testMoveAlertAndShareROE() {
        XCTAssertTrue(TradingEngine.moveAlertTriggered(
            changePercent: -5.2, thresholdPercent: 5))
        XCTAssertFalse(TradingEngine.moveAlertTriggered(
            changePercent: 4.9, thresholdPercent: 5))
        XCTAssertEqual(TradingEngine.shareROEPercent(pnl: 250, margin: 1000),
                       25, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.shareROEPercent(pnl: 250, margin: 0), 0)
    }
    func testOpenTPSLPercentPrice() {
        // 多单 10x 止盈 50% -> 价格涨 5%：100 -> 105；止损 20% -> 跌 2% -> 98
        XCTAssertEqual(TradingEngine.openTPSLPrice(
            isLong: true, isTakeProfit: true, refPrice: 100,
            leverage: 10, percent: 50), 105, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.openTPSLPrice(
            isLong: true, isTakeProfit: false, refPrice: 100,
            leverage: 10, percent: 20), 98, accuracy: 0.000001)
        // 空单止盈 50% -> 价格跌 5% -> 95；止损 20% -> 涨 2% -> 102
        XCTAssertEqual(TradingEngine.openTPSLPrice(
            isLong: false, isTakeProfit: true, refPrice: 100,
            leverage: 10, percent: 50), 95, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.openTPSLPrice(
            isLong: false, isTakeProfit: false, refPrice: 100,
            leverage: 10, percent: 20), 102, accuracy: 0.000001)
        // 与持仓弹窗 roeTriggerPrice 一致：保证金 1000、10x、价 100、量 100
        let viaROE: Double = TradingEngine.roeTriggerPrice(
            isLong: true, isTakeProfit: true, entryPrice: 100,
            quantity: 100, margin: 1000, percent: 50)
        XCTAssertEqual(viaROE, 105, accuracy: 0.000001)
    }
    func testOldAccountJSONDecodesV20() throws {
        let json = """
        {"username":"old","salt":"s","passwordHash":"h","cash":123.0,
         "favorites":["BTCUSDT"]}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let account = try decoder.decode(UserAccount.self, from: Data(json.utf8))
        XCTAssertTrue(account.pinnedFavorites.isEmpty)
        XCTAssertTrue(account.recentSymbols.isEmpty)
        XCTAssertTrue(account.notifyMove)
        XCTAssertEqual(account.moveAlertPercent, 5, accuracy: 0.000001)
    }
    func testTPSLCloseFractionsIndependentAndOldData() throws {
        // v2.1.1：止盈平 25%、止损平 100% 两侧独立存；老数据没字段 = nil（触发按 100%）
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let base = """
        {"id":"00000000-0000-0000-0000-000000000001","symbol":"BTCUSDT",
         "isLong":true,"leverage":10,"marginMode":"cross","margin":1000,
         "quantity":1,"entryPrice":100,"createdAt":"2026-12-28T00:00:00Z"%@}
        """
        let old = try decoder.decode(ContractPosition.self,
            from: Data(String(format: base, "").utf8))
        XCTAssertNil(old.takeProfitCloseFraction)
        XCTAssertNil(old.stopLossCloseFraction)
        let split = try decoder.decode(ContractPosition.self, from: Data(
            String(format: base,
                   ",\"takeProfitCloseFraction\":0.25,\"stopLossCloseFraction\":1.0").utf8))
        XCTAssertEqual(split.takeProfitCloseFraction ?? 0, 0.25, accuracy: 0.000001)
        XCTAssertEqual(split.stopLossCloseFraction ?? 0, 1.0, accuracy: 0.000001)
    }

    func testEquityRangeFilteringAndAxisStart() {
        // 固定本地中午，12h 前与现在同属一天，30D 每日桶结果与时区无关
        let now = Calendar.current.date(from: DateComponents(
            year: 2026, month: 12, day: 29, hour: 12, minute: 0))!
        func pt(_ daysAgo: Double, _ equity: Double) -> EquityPoint {
            EquityPoint(time: now.addingTimeInterval(-daysAgo * 24 * 3600),
                        equity: equity)
        }
        let history = [pt(40, 10000), pt(20, 10100), pt(3, 10200),
                       pt(0.5, 10300), pt(0, 10400)]
        let day = equityPoints(in: history, range: .day, now: now)
        XCTAssertEqual(day.count, 3) // 区间起点钳位点 + 12h前 + 现在
        XCTAssertEqual(day.first?.time, now.addingTimeInterval(-24 * 3600))
        XCTAssertEqual(day.first?.equity ?? 0, 10200, accuracy: 0.001)
        let week = equityPoints(in: history, range: .week, now: now)
        XCTAssertEqual(week.count, 4)
        XCTAssertEqual(week.first?.time, now.addingTimeInterval(-7 * 24 * 3600))
        let month = equityPoints(in: history, range: .month, now: now)
        // 30D 每天一桶：钳位首点 + 20天前 + 3天前 + 今天末点
        //（12h 前与现在同属近一天的桶，只留最后值）
        XCTAssertEqual(month.count, 4)
        XCTAssertEqual(month.first?.time, now.addingTimeInterval(-30 * 24 * 3600))
        XCTAssertEqual(month.last?.equity ?? 0, 10400, accuracy: 0.001)
        let all = equityPoints(in: history, range: .all, now: now)
        XCTAssertEqual(all.count, 4) // 全部每天一桶，40天前首点保留
        XCTAssertEqual(all.first?.time, now.addingTimeInterval(-40 * 24 * 3600))
        XCTAssertEqual(all.last?.equity ?? 0, 10400, accuracy: 0.001)
    }

    /// 数据只有今天上午时四档点数/形状必须真变（v2.2.2 重采样）：
    /// 24H 分钟细线、7D 小时粗线、30D/全部首尾两点。
    func testEquityResampleTodayOnly() {
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(
            year: 2026, month: 12, day: 29, hour: 9, minute: 0))!
        var history: [EquityPoint] = []
        for i in 0...18 { // 09:00 起每 10 分钟一个点，到 12:00
            let equity: Double = 10_000.0 + Double(i * i) - Double(i * 7)
            history.append(EquityPoint(
                time: start.addingTimeInterval(Double(i) * 600),
                equity: equity))
        }
        let now = start.addingTimeInterval(3 * 3600)
        let day = equityPoints(in: history, range: .day, now: now)
        let week = equityPoints(in: history, range: .week, now: now)
        let month = equityPoints(in: history, range: .month, now: now)
        let all = equityPoints(in: history, range: .all, now: now)
        XCTAssertEqual(day.count, 19) // 分钟点全保留
        // 7D 每小时一桶取最后值 + 首点锚左：09:00,09:50,10:50,11:50,12:00
        XCTAssertEqual(week.count, 5)
        XCTAssertEqual(week[1].time, start.addingTimeInterval(50 * 60))
        XCTAssertEqual(month.count, 2) // 每天一桶：首点 + 今天末点
        XCTAssertEqual(all.count, 2)
        // 四档首尾都是真实首末点，拉满两边
        for points in [day, week, month, all] {
            XCTAssertEqual(points.first?.time, history.first?.time)
            XCTAssertEqual(points.first?.equity ?? 0,
                           history.first?.equity ?? -1, accuracy: 0.001)
            XCTAssertEqual(points.last?.time, history.last?.time)
            XCTAssertEqual(points.last?.equity ?? 0,
                           history.last?.equity ?? -1, accuracy: 0.001)
        }
    }
    func testTrancheCloseFractionOriginalBasis() {
        // 25%+25%+50% 按设置时数量：先后触发正好全部离场
        var qty: Double = 100
        let f1: Double = TradingEngine.trancheCloseFraction(
            closeQuantity: 25, currentQuantity: qty)
        XCTAssertEqual(f1, 0.25, accuracy: 0.0001)
        qty -= qty * f1
        let f2: Double = TradingEngine.trancheCloseFraction(
            closeQuantity: 25, currentQuantity: qty)
        XCTAssertEqual(f2, 25.0 / 75.0, accuracy: 0.0001)
        qty -= qty * f2
        let f3: Double = TradingEngine.trancheCloseFraction(
            closeQuantity: 50, currentQuantity: qty)
        XCTAssertEqual(f3, 1.0, accuracy: 0.0001)
        // 档位数量超过剩余（手动平过一部分）钳到全部
        XCTAssertEqual(TradingEngine.trancheCloseFraction(
            closeQuantity: 80, currentQuantity: 50), 1.0, accuracy: 0.0001)
    }

    func testPerpOnlySymbolsAndLookupBase() {
        let spot: Set<String> = ["BTCUSDT", "PEPEUSDT"]
        let perp: Set<String> = ["BTCUSDT", "BTWUSDT", "1000PEPEUSDT"]
        // BTW 只有永续：算永续独有，行情/K线/盘口走合约接口
        XCTAssertTrue(MarketStore.isPerpOnly("BTWUSDT", spot: spot, perp: perp))
        XCTAssertTrue(MarketStore.isPerpOnly("1000PEPEUSDT", spot: spot, perp: perp))
        XCTAssertFalse(MarketStore.isPerpOnly("BTCUSDT", spot: spot, perp: perp))
        XCTAssertFalse(MarketStore.isPerpOnly("PEPEUSDT", spot: spot, perp: perp))
        // 头像/名字/简介：单位合约去掉数量前缀查同一个币
        XCTAssertEqual(CoinInfoStore.lookupBase(of: "1000PEPEUSDT"), "PEPE")
        XCTAssertEqual(CoinInfoStore.lookupBase(of: "1000000MOGUSDT"), "MOG")
        XCTAssertEqual(CoinInfoStore.lookupBase(of: "BTWUSDT"), "BTW")
        XCTAssertTrue(["佩佩", "Pepe"].contains(
            CoinAlias.displayName("1000PEPEUSDT", custom: [:])))
    }

    func testCoinIntroChineseOnly() {
        // 官方中文版优先，残留英文和链接清掉，一个英文不留
        let zhJSON = """
        {"id":"home","name":"HOME","description":{"zh":"HOME 是去中心化平台，官网 https://example.com 了解更多。","en":"English text."},"image":{"large":"https://img.example/home.png"}}
        """
        let zhInfo = CoinInfoStore.parseCoin(
            data: Data(zhJSON.utf8), fallbackID: "home")
        XCTAssertNotNil(zhInfo)
        XCTAssertTrue(CoinInfoStore.isChineseOnly(zhInfo!.description))
        XCTAssertEqual(zhInfo!.descriptionNeedsTranslation, false)
        XCTAssertEqual(zhInfo!.iconURL, "https://img.example/home.png")
        // 没有中文版：标记待翻译，绝不直接显示英文
        let enJSON = """
        {"id":"x","name":"X","description":{"zh":"","en":"A decentralized platform."}}
        """
        let enInfo = CoinInfoStore.parseCoin(
            data: Data(enJSON.utf8), fallbackID: "x")
        XCTAssertEqual(enInfo!.descriptionNeedsTranslation, true)
        XCTAssertFalse(CoinInfoStore.isChineseOnly(enInfo!.description))
        XCTAssertEqual(CoinInfoStore.chineseOnly("DeFi 平台 TVL 增长"),
                       "平台 增长")
        // 英文系统取英文版，不翻译
        let enSys = CoinInfoStore.parseCoin(
            data: Data(zhJSON.utf8), fallbackID: "home", language: "en")
        XCTAssertEqual(enSys!.description, "English text.")
        XCTAssertEqual(enSys!.descriptionNeedsTranslation, false)
    }

    func testIntroFallbackSources() {
        // MAGMA 在 CoinGecko 简介全语言为空，CoinMarketCap 有完整简介
        let cmc = """
        {"data":{"name":"Magma Finance","symbol":"MAGMA","slug":"magma-finance","description":"Magma Finance is a decentralized liquidity protocol on Sui."}}
        """
        XCTAssertEqual(CoinInfoStore.parseCMCDescription(
            data: Data(cmc.utf8), base: "MAGMA"),
            "Magma Finance is a decentralized liquidity protocol on Sui.")
        // 代码对不上不许串币简介
        XCTAssertNil(CoinInfoStore.parseCMCDescription(
            data: Data(cmc.utf8), base: "HOME"))
        let paprika = """
        {"currencies":[{"id":"mgm-magma","symbol":"MGM","rank":0},{"id":"magma-magma-finance","symbol":"MAGMA","rank":156}]}
        """
        XCTAssertEqual(CoinInfoStore.parsePaprikaCoinID(
            data: Data(paprika.utf8), base: "MAGMA"), "magma-magma-finance")
        XCTAssertEqual(CoinInfoStore.parsePaprikaDescription(
            data: Data(#"{"description":"A protocol. Source: CoinPaprika.com"}"#.utf8)),
            "A protocol.")
        XCTAssertEqual(CoinInfoStore.slugify("Magma Finance"), "magma-finance")
        XCTAssertEqual(CoinInfoStore.parseMetaDescription(
            html: "<meta name=\"description\" content=\"A decentralized liquidity protocol built on Sui blockchain\">"),
            "A decentralized liquidity protocol built on Sui blockchain")
    }
    func testCrossEquityNoDoubleCount() {
        var account = UserAccount(username: "t", salt: "s", passwordHash: "h")
        account.cash = 0
        account.contractCash = 9000 // 开仓已扣保证金 1000
        account.contractPositions = [ContractPosition(
            symbol: "BTCUSDT", isLong: true, leverage: 10, marginMode: .cross,
            margin: 1000, quantity: 100, entryPrice: 100)]
        // 权益 = 可用9000 + 保证金1000 + 浮盈(110-100)*100=1000，不重复
        XCTAssertEqual(account.contractEquity(prices: ["BTCUSDT": 110]),
                       11000, accuracy: 0.001)
        XCTAssertEqual(account.equity(prices: ["BTCUSDT": 110]),
                       11000, accuracy: 0.001)
        // 条件单冻结只加回一次：500 + 500*10*0.05% = 502.5
        account.conditionalOrders = [ConditionalOrder(
            symbol: "ETHUSDT", isClose: false, isLong: true, leverage: 10,
            marginMode: .cross, margin: 500, triggerPrice: 3000,
            triggerAbove: true)]
        XCTAssertEqual(account.contractEquity(prices: ["BTCUSDT": 110]),
                       11502.5, accuracy: 0.001)
    }
    func testWrongSymbolBookRejected() {
        // 拿 BTC 盘口（9万）平小币仓位（标记价 0.01）必须被拦
        let btcBook = [BookLevel(price: 90000, qty: 5),
                       BookLevel(price: 89990, qty: 5)]
        XCTAssertFalse(TradingEngine.bookMatchesMark(
            levels: btcBook, isBuy: false, markPrice: 0.01))
        let ownBook = [BookLevel(price: 0.0101, qty: 1000),
                       BookLevel(price: 0.0102, qty: 1000)]
        XCTAssertTrue(TradingEngine.bookMatchesMark(
            levels: ownBook, isBuy: true, markPrice: 0.01))
        XCTAssertFalse(TradingEngine.bookMatchesMark(
            levels: [], isBuy: true, markPrice: 0.01))
    }

    func testSymbolTotalProfit() {
        var account = UserAccount(username: "t", salt: "s", passwordHash: "h")
        // 历史平仓：价格盈亏 +500，平仓费 10，资金费收到 +20
        account.closedPositions = [ClosedPosition(
            symbol: "BTCUSDT", isLong: true, leverage: 10, marginMode: .cross,
            margin: 1000, quantity: 10, entryPrice: 100, closePrice: 150,
            pnl: 500, fee: 10, reason: "手动平仓", fundingNet: 20)]
        // 当前持仓：浮动 (110-100)*100=+1000，资金费付出 -30
        var position = ContractPosition(
            symbol: "BTCUSDT", isLong: true, leverage: 10, marginMode: .cross,
            margin: 1000, quantity: 100, entryPrice: 100)
        position.fundingNet = -30
        account.contractPositions = [position]
        // 开仓手续费记录 5+7，平仓记录费 10 不在这里重复计
        account.contractTrades = [
            TradeRecord(symbol: "BTCUSDT", side: .buy, kind: "合约开多 10x",
                        price: 100, quantity: 100, fee: 5, total: 1005),
            TradeRecord(symbol: "BTCUSDT", side: .buy, kind: "合约加仓 10x",
                        price: 100, quantity: 10, fee: 7, total: 107),
            TradeRecord(symbol: "BTCUSDT", side: .sell, kind: "合约平仓·手动平仓",
                        price: 150, quantity: 10, fee: 10, total: 1490),
            TradeRecord(symbol: "ETHUSDT", side: .buy, kind: "合约开多 10x",
                        price: 100, quantity: 1, fee: 99, total: 199)]
        let profit = account.symbolProfit(symbol: "BTCUSDT", markPrice: 110)
        XCTAssertEqual(profit.realized, 500, accuracy: 0.001)
        XCTAssertEqual(profit.floating, 1000, accuracy: 0.001)
        XCTAssertEqual(profit.fundingNet, -10, accuracy: 0.001)
        XCTAssertEqual(profit.fees, 22, accuracy: 0.001)
        XCTAssertEqual(profit.total, 1468, accuracy: 0.001)
    }

    func testDepthBlendedFillExactQuantity() {
        // 盘口只有 1 个量、请求平 5282 个：总量必须精确等于请求量，
        // 剩余按标记价，不能只平 1 个（10564→10563 的 bug）
        let book = [BookLevel(price: 0.42, qty: 1)]
        let fill = TradingEngine.depthBlendedFill(
            quantity: 5282, levels: book, isBuy: false,
            markPrice: 0.427, feeRate: 0.0005)
        XCTAssertEqual(fill?.quantity ?? 0, 5282, accuracy: 0.000001)
        XCTAssertEqual(fill?.avgPrice ?? 0, 0.427, accuracy: 0.001)
        XCTAssertTrue(fill?.isPartial ?? false)
        // 错币盘口（BTC 9万 vs 标记价 0.427）整本不用，按标记价
        let wrong = TradingEngine.depthBlendedFill(
            quantity: 5282, levels: [BookLevel(price: 90000, qty: 5)],
            isBuy: false, markPrice: 0.427, feeRate: 0.0005)
        XCTAssertEqual(wrong?.avgPrice ?? 0, 0.427, accuracy: 0.000001)
        XCTAssertEqual(wrong?.quantity ?? 0, 5282, accuracy: 0.000001)
    }
    @MainActor func testPartialCloseHalvesQuantityAndMargin() {
        // 真机数：数量 10564、保证金 451.79，平 50% 必须各减半
        let store = AppStore()
        var account = UserAccount(username: "t", salt: "s", passwordHash: "h")
        account.notifyTrade = false
        account.contractCash = 0
        var position = ContractPosition(
            symbol: "XYZUSDT", isLong: true, leverage: 10, marginMode: .cross,
            margin: 451.79, quantity: 10564, entryPrice: 0.427)
        position.initialMargin = 451.79
        account.contractPositions = [position]
        store.closePositionInAccount(&account, id: position.id, fraction: 0.5,
                                     price: 0.427, reason: "手动平仓",
                                     at: Date())
        XCTAssertEqual(account.contractPositions.first?.quantity ?? 0,
                       5282, accuracy: 0.000001)
        XCTAssertEqual(account.contractPositions.first?.margin ?? 0,
                       225.895, accuracy: 0.000001)
        XCTAssertEqual(account.contractPositions.first?.displayMargin ?? 0,
                       225.895, accuracy: 0.000001)
        // 按开仓价平：入账 = 半保证金 - 平仓费，权益不跳
        let fee: Double = 5282 * 0.427 * 0.0005
        XCTAssertEqual(account.contractCash, 225.895 - fee, accuracy: 0.000001)
        // 再平 100% 必须全平掉
        store.closePositionInAccount(&account, id: position.id, fraction: 1,
                                     price: 0.427, reason: "手动平仓",
                                     at: Date())
        XCTAssertTrue(account.contractPositions.isEmpty)
    }
}

// MARK: v2.2 计算大改（可开 USDT / 强平预估 / 平仓默认 / 全仓合并 / 审计）

final class V22CalcTests: XCTestCase {
    func testLeverage10AndOpenValueUSDT() {
        // 10x：保证金 600、价 1500，可开价值 6000 USDT，数量 4
        XCTAssertEqual(TradingEngine.positionValue(margin: 600, leverage: 10),
                       6000, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.contractQuantity(
            margin: 600, leverage: 10, entryPrice: 1500), 4, accuracy: 0.000001)
        // 多单涨 10% 赚 600（收益率 100%），空单亏 600
        XCTAssertEqual(TradingEngine.contractPnL(
            isLong: true, entryPrice: 1500, markPrice: 1650, quantity: 4),
            600, accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.contractPnL(
            isLong: false, entryPrice: 1500, markPrice: 1650, quantity: 4),
            -600, accuracy: 0.000001)
    }

    func testIsolatedLiqOnlyLeverageCrossLiqMovesWithMargin() {
        // 逐仓：保证金 700 和 5900 同为 50x 空单，强平价相同（只看杠杆）
        let isoSmall: Double = TradingEngine.estimatedOpenLiquidationPrice(
            isLong: false, entryPrice: 1546, margin: 700, leverage: 50,
            marginMode: .isolated, equityBase: 700, otherCrossValue: 0)
        let isoBig: Double = TradingEngine.estimatedOpenLiquidationPrice(
            isLong: false, entryPrice: 1546, margin: 5900, leverage: 50,
            marginMode: .isolated, equityBase: 5900, otherCrossValue: 0)
        XCTAssertEqual(isoSmall, isoBig, accuracy: 0.000001)
        // 全仓：账户权益 10000 兜底，仓位越大强平价越靠近开仓价（空单越低）
        let crossSmall: Double = TradingEngine.estimatedOpenLiquidationPrice(
            isLong: false, entryPrice: 1546, margin: 700, leverage: 50,
            marginMode: .cross, equityBase: 10000, otherCrossValue: 0)
        let crossBig: Double = TradingEngine.estimatedOpenLiquidationPrice(
            isLong: false, entryPrice: 1546, margin: 5900, leverage: 50,
            marginMode: .cross, equityBase: 10000, otherCrossValue: 0)
        XCTAssertGreaterThan(crossSmall, crossBig)
        XCTAssertGreaterThan(crossBig, 1546)
        // 手算 crossBig：qty=5900*50/1546，(1546*qty+10000)/(qty*1.004)
        let qty: Double = 5900.0 * 50.0 / 1546.0
        let expected: Double = (1546.0 * qty + 10000.0) / (qty * 1.004)
        XCTAssertEqual(crossBig, expected, accuracy: 0.000001)
        // 全仓多单同理：仓位越大强平价越高（越靠近开仓价）
        let crossLongSmall: Double = TradingEngine.estimatedOpenLiquidationPrice(
            isLong: true, entryPrice: 1546, margin: 700, leverage: 50,
            marginMode: .cross, equityBase: 10000, otherCrossValue: 0)
        let crossLongBig: Double = TradingEngine.estimatedOpenLiquidationPrice(
            isLong: true, entryPrice: 1546, margin: 5900, leverage: 50,
            marginMode: .cross, equityBase: 10000, otherCrossValue: 0)
        XCTAssertLessThan(crossLongSmall, crossLongBig)
        XCTAssertLessThan(crossLongBig, 1546)
        // 杠杆越大逐仓强平越近：1x 多单强平 0，100x 贴近开仓价
        let lev1: Double = TradingEngine.estimatedOpenLiquidationPrice(
            isLong: true, entryPrice: 100, margin: 1000, leverage: 1,
            marginMode: .isolated, equityBase: 1000, otherCrossValue: 0)
        let lev100: Double = TradingEngine.estimatedOpenLiquidationPrice(
            isLong: true, entryPrice: 100, margin: 1000, leverage: 100,
            marginMode: .isolated, equityBase: 1000, otherCrossValue: 0)
        XCTAssertEqual(lev1, 0, accuracy: 0.000001)
        XCTAssertGreaterThan(lev100, 99)
    }

    func testCloseFractionDefault100AndTPSLEstimate() {
        XCTAssertEqual(TradingEngine.normalizedCloseFraction(nil), 1,
                       accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.normalizedCloseFraction(0.25), 0.25,
                       accuracy: 0.000001)
        XCTAssertEqual(TradingEngine.normalizedCloseFraction(2), 1,
                       accuracy: 0.000001)
        // 真机数：保证金 10000、50x、价 1544.09，止盈 500% 价 1699.48，
        // 平 1% 只赚约 500（占全部保证金约 5%），平 100% 赚约 50000
        let qty: Double = TradingEngine.contractQuantity(
            margin: 10000, leverage: 50, entryPrice: 1544.09)
        let one = TradingEngine.tpslEstimate(
            isLong: true, entryPrice: 1544.09, triggerPrice: 1699.48,
            quantity: qty, margin: 10000, closeFraction: 0.01,
            takerRate: 0.0005)
        XCTAssertEqual(one.net, 500, accuracy: 5)
        XCTAssertEqual(one.totalROEPercent, 5, accuracy: 0.1)
        XCTAssertEqual(one.closedROEPercent, 500, accuracy: 5)
        let all = TradingEngine.tpslEstimate(
            isLong: true, entryPrice: 1544.09, triggerPrice: 1699.48,
            quantity: qty, margin: 10000, closeFraction: nil,
            takerRate: 0.0005)
        XCTAssertEqual(all.net, 50000, accuracy: 500)
        XCTAssertEqual(all.totalROEPercent, 500, accuracy: 5)
    }

    func testCrossSameSymbolSameDirectionMergesIsolatedSeparate() {
        var positions: [ContractPosition] = []
        // 第一笔全仓 BTC 多 50x：保证金 7600.29、量 7.8188、开仓 48602.41
        var first = ContractPosition(
            symbol: "BTCUSDT", isLong: true, leverage: 50, marginMode: .cross,
            margin: 7600.29, quantity: 7.8188, entryPrice: 48602.41)
        first.initialMargin = 7600.29
        first.fundingNet = -10
        TradingEngine.insertPosition(first, into: &positions)
        // 第二笔同币同向全仓：保证金 2033.08、量 2.0924、开仓 48582.06
        var second = ContractPosition(
            symbol: "BTCUSDT", isLong: true, leverage: 50, marginMode: .cross,
            margin: 2033.08, quantity: 2.0924, entryPrice: 48582.06)
        second.initialMargin = 2033.08
        second.fundingNet = 3
        TradingEngine.insertPosition(second, into: &positions)
        XCTAssertEqual(positions.count, 1)
        let merged = positions[0]
        XCTAssertEqual(merged.quantity, 9.9112, accuracy: 0.000001)
        XCTAssertEqual(merged.margin, 9633.37, accuracy: 0.000001)
        XCTAssertEqual(merged.displayMargin, 9633.37, accuracy: 0.000001)
        let expectedEntry: Double =
            (48602.41 * 7.8188 + 48582.06 * 2.0924) / 9.9112
        XCTAssertEqual(merged.entryPrice, expectedEntry, accuracy: 0.000001)
        XCTAssertEqual(merged.fundingNet ?? 0, -7, accuracy: 0.000001)
        XCTAssertEqual(merged.leverage, 50, accuracy: 0.01)
        // 逐仓同币同向分开两笔
        TradingEngine.insertPosition(ContractPosition(
            symbol: "BTCUSDT", isLong: true, leverage: 50,
            marginMode: .isolated, margin: 100, quantity: 0.1,
            entryPrice: 48566), into: &positions)
        TradingEngine.insertPosition(ContractPosition(
            symbol: "BTCUSDT", isLong: true, leverage: 50,
            marginMode: .isolated, margin: 100, quantity: 0.1,
            entryPrice: 48566), into: &positions)
        XCTAssertEqual(positions.count, 3)
        // 全仓反向不合并
        TradingEngine.insertPosition(ContractPosition(
            symbol: "BTCUSDT", isLong: false, leverage: 50,
            marginMode: .cross, margin: 100, quantity: 0.1,
            entryPrice: 48566), into: &positions)
        XCTAssertEqual(positions.count, 4)
        // 老数据重复全仓合并，逐仓不动
        let deduped = TradingEngine.mergingDuplicateCrossPositions(
            [first, second, positions[1]])
        XCTAssertEqual(deduped.count, 2)
        XCTAssertEqual(deduped[0].quantity, 9.9112, accuracy: 0.000001)
    }

    func testCrossEquityExcludesIsolated() {
        var account = UserAccount(username: "t", salt: "s", passwordHash: "h")
        account.contractCash = 1000
        account.contractPositions = [
            ContractPosition(symbol: "BTCUSDT", isLong: true, leverage: 10,
                             marginMode: .cross, margin: 1000,
                             quantity: 100, entryPrice: 100),
            ContractPosition(symbol: "ETHUSDT", isLong: true, leverage: 10,
                             marginMode: .isolated, margin: 5000,
                             quantity: 100, entryPrice: 100)
        ]
        // 全仓权益 = 可用1000 + 全仓保证金1000 + 全仓浮盈1000，不含逐仓
        XCTAssertEqual(account.crossEquity(
            prices: ["BTCUSDT": 110, "ETHUSDT": 110]), 3000, accuracy: 0.001)
        // 合约总权益含逐仓：3000 + 5000 + 1000
        XCTAssertEqual(account.contractEquity(
            prices: ["BTCUSDT": 110, "ETHUSDT": 110]), 9000, accuracy: 0.001)
    }

    @MainActor func testCrossSettlementNegativeOffsetsAndFundingScales() {
        let store = AppStore()
        var account = UserAccount(username: "t", salt: "s", passwordHash: "h")
        account.notifyTrade = false
        account.contractCash = 0
        var loser = ContractPosition(
            symbol: "BTCUSDT", isLong: true, leverage: 10, marginMode: .cross,
            margin: 1000, quantity: 100, entryPrice: 100)
        loser.initialMargin = 1000
        loser.fundingNet = -40
        let winner = ContractPosition(
            symbol: "ETHUSDT", isLong: true, leverage: 10, marginMode: .cross,
            margin: 1000, quantity: 100, entryPrice: 100)
        account.contractPositions = [loser, winner]
        // 先部分平 loser 50% @90：剩余资金费只留一半，不重复计
        store.closePositionInAccount(&account, id: loser.id, fraction: 0.5,
                                     price: 90, reason: "手动平仓", at: Date())
        let remaining = account.contractPositions.first(where: { $0.id == loser.id })
        XCTAssertEqual(remaining?.fundingNet ?? 0, -20, accuracy: 0.000001)
        XCTAssertEqual(account.closedPositions.first?.fundingNet ?? 0, -20,
                       accuracy: 0.000001)
        // 全平 loser 剩余 @80（亏超保证金）+ winner @105：
        // 结算不能逐笔钳 0 造钱，总入账 = 两笔保证金+盈亏-手续费
        let cashBefore: Double = account.contractCash
        store.closePositionInAccount(&account, id: loser.id, fraction: 1,
                                     price: 80, reason: "全仓强平", at: Date())
        store.closePositionInAccount(&account, id: winner.id, fraction: 1,
                                     price: 105, reason: "全仓强平", at: Date())
        // loser剩余: 保证金500 + (80-100)*50 - 费80*50*0.05% = -502
        // winner: 1000 + 500 - 费105*100*0.05% = 1494.75
        XCTAssertEqual(account.contractCash - cashBefore, 992.75,
                       accuracy: 0.000001)
        XCTAssertTrue(account.contractPositions.isEmpty)
    }

    func testSpotCostBasisIncludesBuyFee() {
        // 花 1000（含费 1）买到 9.99 个，成本价 = 1000/9.99
        let basis: Double = TradingEngine.spotCostBasis(
            totalSpent: 1000, quantity: 9.99)
        XCTAssertEqual(basis, 1000.0 / 9.99, accuracy: 0.000001)
        // 按 100 全卖：已实现 = (100-成本价)*9.99 - 卖费0.999 = -1.999（两边费）
        let realized: Double = (100 - basis) * 9.99 - 0.999
        XCTAssertEqual(realized, -1.999, accuracy: 0.000001)
    }

    func testFundingAndFeeAtLeverages() {
        // 1/10/50/100x 保证金 1000、价 100：开仓费 = 仓位价值*0.05%
        for (lev, fee) in [(1.0, 0.5), (10.0, 5.0), (50.0, 25.0), (100.0, 50.0)] {
            XCTAssertEqual(TradingEngine.contractFee(margin: 1000, leverage: lev),
                           fee, accuracy: 0.000001)
        }
        // 资金费按仓位价值：50x 仓位价值 50000，费率 0.01% 多单付 5
        XCTAssertEqual(TradingEngine.fundingAmount(
            isLong: true, quantity: 500, markPrice: 100, rate: 0.0001),
            -5, accuracy: 0.000001)
    }

    func testClosedSummaryTrancheVsFinalTotalLegacy() {
        // 老数据：一仓分三笔平（分批+手动+最终），无 positionID/total 字段
        let opened = Date(timeIntervalSince1970: 1_700_000_000)
        func closed(_ pnl: Double, _ fee: Double, _ margin: Double,
                    _ qty: Double, _ close: Double, _ offset: Double,
                    _ reason: String) -> ClosedPosition {
            ClosedPosition(
                symbol: "ENAUSDT", isLong: true, leverage: 20,
                marginMode: .cross, margin: margin, quantity: qty,
                entryPrice: 0.1, closePrice: close, pnl: pnl, fee: fee,
                reason: reason, closedAt: opened.addingTimeInterval(offset),
                openedAt: opened, fundingNet: 0)
        }
        let tranche = closed(100, 1, 100, 1000, 0.2, 3600, "止盈分批")
        let manual = closed(50, 1, 100, 1000, 0.15, 7200, "手动平仓")
        let final = closed(30, 1, 100, 1000, 0.13, 10800, "一键平仓")
        let all = [final, manual, tranche]
        let trades = [TradeRecord(
            symbol: "ENAUSDT", side: .buy, kind: "合约开多 20x",
            price: 0.1, quantity: 3000, fee: 3, total: 303,
            time: opened)]
        // 分批只显示本次
        let trancheSummary = TradingEngine.closedDisplaySummary(
            tranche, allClosed: all, openPositions: [], contractTrades: trades)
        XCTAssertFalse(trancheSummary.isFinal)
        XCTAssertEqual(trancheSummary.pnl, 100, accuracy: 0.000001)
        // 最终显示总共赚：100+50+30 - 平仓费3 - 开仓费3 = 174
        let finalSummary = TradingEngine.closedDisplaySummary(
            final, allClosed: all, openPositions: [], contractTrades: trades)
        XCTAssertTrue(finalSummary.isFinal)
        XCTAssertEqual(finalSummary.pnl, 174, accuracy: 0.000001)
        XCTAssertEqual(finalSummary.margin, 300, accuracy: 0.000001)
        XCTAssertEqual(finalSummary.quantity, 3000, accuracy: 0.000001)
        XCTAssertEqual(finalSummary.closePrice, 0.16, accuracy: 0.000001)
        XCTAssertEqual(finalSummary.closeCount, 3)
    }

    @MainActor func testFinalCloseStoresLifecycleTotal() {
        // 新仓：分批平一半再全平，最终记录带总共赚
        let store = AppStore()
        var account = UserAccount(username: "t", salt: "s", passwordHash: "h")
        account.notifyTrade = false
        var position = ContractPosition(
            symbol: "ENAUSDT", isLong: true, leverage: 20, marginMode: .cross,
            margin: 100, quantity: 1000, entryPrice: 1)
        position.initialMargin = 100
        position.lifecycleOpenFees = 1
        account.contractPositions = [position]
        store.closePositionInAccount(&account, id: position.id, fraction: 0.5,
                                     price: 1.2, reason: "止盈分批", at: Date())
        let tranche = account.closedPositions.first
        XCTAssertEqual(tranche?.isFinalClose, false)
        XCTAssertNil(tranche?.totalPnL)
        store.closePositionInAccount(&account, id: position.id, fraction: 1,
                                     price: 1.1, reason: "一键平仓", at: Date())
        let final = account.closedPositions.first
        XCTAssertEqual(final?.isFinalClose, true)
        // 分批 (1.2-1)*500=100，最终 (1.1-1)*500=50；
        // 平仓费 500*1.2*.05% + 500*1.1*.05% = .3+.275；开仓费 1
        XCTAssertEqual(final?.totalPnL ?? 0, 150 - 0.575 - 1,
                       accuracy: 0.000001)
        XCTAssertEqual(final?.totalMargin ?? 0, 100, accuracy: 0.000001)
        XCTAssertEqual(final?.totalQuantity ?? 0, 1000, accuracy: 0.000001)
        XCTAssertEqual(final?.totalClosePrice ?? 0, 1.15, accuracy: 0.000001)
        // 历史三笔都在，不合并去重
        XCTAssertEqual(account.closedPositions.count, 2)
    }

    func testTradeMarkersAggregateSameCandle() {
        // 同一根15分K线三笔卖平合并为卖平×3，时间对齐K线起点；
        // 下午另一根的单独一笔保留
        let base = Date(timeIntervalSince1970: 1_700_000_100) // 15分边界后
        let markers: [(time: Date, price: Double, label: String, color: String)] = [
            (base.addingTimeInterval(60), 0.125, "卖平", "#f59e0b"),
            (base.addingTimeInterval(120), 0.126, "卖平", "#f59e0b"),
            (base.addingTimeInterval(180), 0.124, "卖平", "#f59e0b"),
            (base.addingTimeInterval(-5 * 3600), 0.12, "卖平", "#f59e0b")
        ]
        let result = KlineOverlays.aggregatedMarkers(
            markers, intervalSeconds: 900)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.last?.label, "卖平×3")
        let bucket = floor(base.timeIntervalSince1970 / 900) * 900
        XCTAssertEqual(result.last?.time.timeIntervalSince1970 ?? 0, bucket,
                       accuracy: 0.001)
        XCTAssertEqual(result.last?.price ?? 0, 0.125, accuracy: 0.000001)
    }
}
