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
