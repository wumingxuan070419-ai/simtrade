import Foundation
import CryptoKit

/// 虚拟账号 + 模拟账户。所有数据只存 App 沙盒文件，
/// 不用 Keychain、不用 iCloud，并关闭系统备份。卸载即全部消失。
@MainActor
final class AppStore: ObservableObject {
    @Published var accounts: [String: UserAccount] = [:]
    @Published private(set) var currentUsername: String? = nil
    @Published var toast: String? = nil
    /// 最近一次市价成交说明（均价/滑点/部分成交），下单区显示。
    @Published var fillNote: String? = nil

    var current: UserAccount? {
        guard let name = currentUsername else { return nil }
        return accounts[name]
    }

    private var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("SimTrade", isDirectory: true)
    }
    private var accountsFile: URL { directory.appendingPathComponent("accounts.json") }
    private var sessionFile: URL { directory.appendingPathComponent("session.json") }

    init() {
        load()
    }

    // MARK: - 持久化（沙盒 + 禁备份）

    private func prepareDirectory() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        excludeFromBackup(directory)
    }
    private func excludeFromBackup(_ url: URL) {
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? u.setResourceValues(values)
    }
    private func load() {
        prepareDirectory()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: accountsFile),
           let decoded = try? decoder.decode([String: UserAccount].self, from: data) {
            accounts = decoded
        }
        for name in Array(accounts.keys) where accounts[name]?.uid == nil {
            accounts[name]?.uid = String(Int.random(in: 10000000...99999999))
        }
        // v2.2：老数据同币同向全仓重复仓位合并成一笔（加仓拉均价），逐仓不动
        var mergedAny = false
        for name in Array(accounts.keys) {
            guard let account = accounts[name] else { continue }
            let merged = TradingEngine.mergingDuplicateCrossPositions(
                account.contractPositions)
            if merged.count != account.contractPositions.count {
                accounts[name]?.contractPositions = merged
                mergedAny = true
            }
        }
        if let data = try? Data(contentsOf: sessionFile),
           let name = try? decoder.decode(String.self, from: data),
           accounts[name] != nil {
            currentUsername = name
        }
        if mergedAny { save() }
    }
    func save() {
        prepareDirectory()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(accounts) {
            try? data.write(to: accountsFile, options: .atomic)
            excludeFromBackup(accountsFile)
        }
        if let name = currentUsername, let data = try? encoder.encode(name) {
            try? data.write(to: sessionFile, options: .atomic)
            excludeFromBackup(sessionFile)
        } else {
            try? FileManager.default.removeItem(at: sessionFile)
        }
    }

    // MARK: - 密码哈希（加盐 SHA-256，只存哈希）

    private func hash(password: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data((salt + "|" + password).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 注册 / 登录 / 退出 / 改密

    func register(username: String, password: String) -> String? {
        let name = username.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { return "先填用户名" }
        if name.count < 3 { return "用户名至少 3 个字符" }
        if password.isEmpty { return "先填密码" }
        if password.count < 6 { return "密码至少 6 位" }
        if accounts[name] != nil { return "这个用户名已被注册（本机）" }
        let salt = UUID().uuidString
        var account = UserAccount(username: name, salt: salt,
                                  passwordHash: hash(password: password, salt: salt))
        account.uid = String(Int.random(in: 10000000...99999999))
        account.dayStartDay = Self.todayKey()
        account.equityHistory = [EquityPoint(time: Date(), equity: 10_000)]
        accounts[name] = account
        currentUsername = name
        save()
        return nil
    }

    func login(username: String, password: String) -> String? {
        let name = username.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { return "先填用户名" }
        if password.isEmpty { return "先填密码" }
        guard let account = accounts[name] else { return "账号不存在，先注册" }
        guard hash(password: password, salt: account.salt) == account.passwordHash else {
            return "密码不对"
        }
        currentUsername = name
        save()
        return nil
    }

    func logout() {
        touchLastActive()
        currentUsername = nil
        save()
    }

    func changePassword(old: String, new: String) -> String? {
        guard var account = current else { return "未登录" }
        guard hash(password: old, salt: account.salt) == account.passwordHash else {
            return "旧密码不对"
        }
        if new.count < 6 { return "新密码至少 6 位" }
        account.salt = UUID().uuidString
        account.passwordHash = hash(password: new, salt: account.salt)
        accounts[account.username] = account
        save()
        return nil
    }

    func resetAccount() {
        guard var account = current else { return }
        account.cash = 10_000
        account.holdings = [:]
        account.orders = []
        account.trades = []
        account.contractCash = 0
        account.contractPositions = []
        account.contractOrders = []
        account.closedPositions = []
        account.contractTrades = []
        account.conditionalOrders = []
        account.fundingRecords = []
        account.fundingRateLog = []
        account.dayStartEquity = 10_000
        account.dayStartDay = Self.todayKey()
        account.equityHistory = [EquityPoint(time: Date(), equity: 10_000)]
        account.lastActive = Date()
        accounts[account.username] = account
        save()
    }

    func updateSettings(redUp: Bool? = nil, appearance: String? = nil, feeRate: Double? = nil) {
        guard var account = current else { return }
        if let redUp { account.redUp = redUp }
        if let appearance { account.appearance = appearance }
        if let feeRate { account.feeRate = min(max(feeRate, 0), 0.01) }
        accounts[account.username] = account
        save()
    }

    func updateAccount(_ mutate: (inout UserAccount) -> Void) {
        guard var account = current else { return }
        mutate(&account)
        accounts[account.username] = account
        save()
    }

    func setCustomName(symbol: String, name: String) {
        updateAccount { account in
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { account.customNames[symbol] = nil }
            else { account.customNames[symbol] = trimmed }
        }
    }

    func addPriceAlert(symbol: String, target: Double, above: Bool) {
        updateAccount { $0.priceAlerts.insert(
            PriceAlert(symbol: symbol, targetPrice: target, above: above), at: 0) }
        Notifier.requestPermission()
    }

    func removePriceAlert(_ id: UUID) {
        updateAccount { account in account.priceAlerts.removeAll { $0.id == id } }
    }

    func moveFavorites(from: IndexSet, to: Int) {
        updateAccount { account in
            var list = TradingEngine.sortedFavorites(
                favorites: account.favorites, pinned: account.pinnedFavorites)
            let moving = from.sorted().compactMap { list.indices.contains($0) ? list[$0] : nil }
            for index in from.sorted(by: >) where list.indices.contains(index) {
                list.remove(at: index)
            }
            let insertAt = min(max(to - from.filter { $0 < to }.count, 0), list.count)
            list.insert(contentsOf: moving, at: insertAt)
            account.favorites = list
            // 拖动后置顶组仍保持在最前：按新顺序重排置顶名单
            let pinnedSet = Set(account.pinnedFavorites)
            account.pinnedFavorites = list.filter { pinnedSet.contains($0) }
        }
    }

    /// v2.0 自选置顶/取消置顶（置顶自动加入自选）。
    func togglePin(_ symbol: String) {
        updateAccount { account in
            if account.pinnedFavorites.contains(symbol) {
                account.pinnedFavorites.removeAll { $0 == symbol }
            } else {
                if !account.favorites.contains(symbol) {
                    account.favorites.append(symbol)
                }
                account.pinnedFavorites.insert(symbol, at: 0)
            }
        }
    }

    /// v2.0 最近看过（去重、最新在前、最多 12 个）。
    func recordRecent(_ symbol: String) {
        guard current != nil, !symbol.isEmpty else { return }
        if current?.recentSymbols.first == symbol { return }
        updateAccount {
            $0.recentSymbols = TradingEngine.updatedRecents($0.recentSymbols, viewed: symbol)
        }
    }

    /// v2.0 多账号切换：不退出当前账号，直接切到本机另一个账号（要验密码）。
    func switchAccount(username: String, password: String) -> String? {
        let name = username.trimmingCharacters(in: .whitespaces)
        guard let account = accounts[name] else { return "账号不存在" }
        if name == currentUsername { return "已经是这个账号" }
        guard hash(password: password, salt: account.salt) == account.passwordHash else {
            return "密码不对"
        }
        touchLastActive()
        currentUsername = name
        save()
        return nil
    }

    var knownUsernames: [String] { accounts.keys.sorted() }

    private var lastMoveCheck: Date = .distantPast
    /// v2.0 涨跌提醒：自选+最近看过的币 24h 涨跌达到阈值发本地通知，
    /// 同一币同一天只提醒一次（UserDefaults 记日期），60 秒检查一次。
    func checkMoveAlerts(tickers: [String: Ticker]) {
        guard let account = current, account.notifyMove else { return }
        guard Date().timeIntervalSince(lastMoveCheck) >= 60 else { return }
        lastMoveCheck = Date()
        let watched = Set(account.favorites + account.recentSymbols
            + account.contractPositions.map { $0.symbol })
        let today = Self.todayKey()
        for symbol in watched {
            guard let ticker = tickers[symbol],
                  TradingEngine.moveAlertTriggered(
                    changePercent: ticker.changePercent,
                    thresholdPercent: account.moveAlertPercent) else { continue }
            let key = "tidex.moveAlert.\(account.username).\(symbol)"
            if UserDefaults.standard.string(forKey: key) == today { continue }
            UserDefaults.standard.set(today, forKey: key)
            let direction = ticker.changePercent >= 0 ? "涨" : "跌"
            Notifier.send(
                title: "\(symbol) 24h\(direction) \(Fmt.pct(ticker.changePercent))",
                body: "最新价 \(Fmt.price(ticker.price)) USDT，已达到你设的 \(String(format: "%.0f", account.moveAlertPercent))% 涨跌提醒。App 在后台时可能收不到。",
                sound: account.notifySound, haptic: account.notifyHaptic)
            toast = "\(symbol) 24h\(direction) \(Fmt.pct(ticker.changePercent))"
        }
    }

    func toggleFavorite(_ symbol: String) {
        guard var account = current else { return }
        if let i = account.favorites.firstIndex(of: symbol) {
            account.favorites.remove(at: i)
            account.pinnedFavorites.removeAll { $0 == symbol }
        } else {
            account.favorites.append(symbol)
        }
        accounts[account.username] = account
        save()
    }

    nonisolated static func todayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private func touchLastActive() {
        guard var account = current else { return }
        account.lastActive = Date()
        accounts[account.username] = account
    }

    // MARK: - 现货下单

    /// 市价买：花 amountUSDT，按卖盘逐档成交（吃单费）。
    /// 深度不够部分成交，没花掉的钱留在账户，fillNote 说明滑点。
    func marketBuy(symbol: String, amountUSDT: Double, asks: [BookLevel],
                   filter: SymbolFilter? = nil) -> String? {
        guard var account = current else { return "未登录" }
        if amountUSDT <= 0 { return "金额要大于 0" }
        if amountUSDT > account.cash { return "可用余额不足" }
        if let error = TradingEngine.validateOrder(
            price: nil, quantity: nil, notional: amountUSDT, filter: filter) {
            return error
        }
        guard let fill = TradingEngine.marketBuyPartial(
            amountUSDT: amountUSDT, asks: asks, feeRate: account.spotTakerRate) else {
            return asks.isEmpty ? "盘口还没加载，等行情连接" : "盘口深度不够，减小金额"
        }
        account.cash -= fill.spentOrProceeds
        addHolding(&account, symbol: symbol, qty: fill.quantity, price: fill.avgPrice,
                   totalCost: fill.spentOrProceeds)
        account.trades.insert(TradeRecord(symbol: symbol, side: .buy, kind: "市价",
                                          price: fill.avgPrice, quantity: fill.quantity,
                                          fee: fill.fee, total: fill.spentOrProceeds,
                                          slippagePercent: fill.slippagePercent,
                                          isMaker: false), at: 0)
        accounts[account.username] = account
        save()
        fillNote = fill.isPartial
            ? "深度不够部分成交：花了 \(Fmt.money(fill.spentOrProceeds)) USDT，均价 \(Fmt.price(fill.avgPrice))，滑点 \(String(format: "%.3f", fill.slippagePercent))%"
            : "成交均价 \(Fmt.price(fill.avgPrice))，滑点 \(String(format: "%.3f", fill.slippagePercent))%"
        Notifier.tradeEvent(account: account, title: "市价买入成交",
                            body: "\(symbol) 均价 \(Fmt.price(fill.avgPrice)) 量 \(Fmt.qty(fill.quantity)) 手续费 \(Fmt.money(fill.fee)) USDT",
                            at: Date())
        return nil
    }

    /// 市价卖：卖 quantity 个币，按买盘逐档成交（吃单费），深度不够部分成交。
    func marketSell(symbol: String, quantity: Double, bids: [BookLevel],
                    filter: SymbolFilter? = nil) -> String? {
        guard var account = current else { return "未登录" }
        let available = account.holdings[symbol]?.available ?? 0
        if quantity <= 0 { return "数量要大于 0" }
        if quantity > available + 0.00000001 { return "可用持仓不足" }
        // 数量自动按步进向下取整，不拦截能卖的单
        let sellQuantity: Double = TradingEngine.floorToStep(
            quantity, step: filter?.stepSize ?? 0)
        if let error = TradingEngine.validateOrder(
            price: nil, quantity: sellQuantity, notional: nil, filter: filter) {
            return error
        }
        guard let fill = TradingEngine.marketSellPartial(
            quantity: sellQuantity, bids: bids, feeRate: account.spotTakerRate) else {
            return bids.isEmpty ? "盘口还没加载，等行情连接" : "盘口深度不够，减小数量"
        }
        let avgCost: Double = account.holdings[symbol]?.avgCost ?? fill.avgPrice
        account.cash += fill.spentOrProceeds
        reduceHolding(&account, symbol: symbol, qty: fill.quantity)
        account.trades.insert(TradeRecord(symbol: symbol, side: .sell, kind: "市价",
                                          price: fill.avgPrice, quantity: fill.quantity,
                                          fee: fill.fee, total: fill.spentOrProceeds,
                                          realizedPnL: (fill.avgPrice - avgCost) * fill.quantity - fill.fee,
                                          slippagePercent: fill.slippagePercent,
                                          isMaker: false), at: 0)
        accounts[account.username] = account
        save()
        fillNote = fill.isPartial
            ? "深度不够部分成交：卖了 \(Fmt.qty(fill.quantity)) 个，均价 \(Fmt.price(fill.avgPrice))，滑点 \(String(format: "%.3f", fill.slippagePercent))%"
            : "成交均价 \(Fmt.price(fill.avgPrice))，滑点 \(String(format: "%.3f", fill.slippagePercent))%"
        Notifier.tradeEvent(account: account, title: "市价卖出成交",
                            body: "\(symbol) 均价 \(Fmt.price(fill.avgPrice)) 量 \(Fmt.qty(fill.quantity)) 手续费 \(Fmt.money(fill.fee)) USDT",
                            at: Date())
        return nil
    }

    /// 限价 / 止盈 / 止损挂单。买单冻结 USDT，卖单冻结币。
    func placeConditional(symbol: String, side: OrderSide, type: OrderType,
                          price: Double, amountUSDT: Double, quantity: Double,
                          filter: SymbolFilter? = nil) -> String? {
        guard var account = current else { return "未登录" }
        if price <= 0 { return "价格要大于 0" }
        let orderQuantity: Double = side == .sell
            ? TradingEngine.floorToStep(quantity, step: filter?.stepSize ?? 0)
            : quantity
        let checkQty: Double = side == .buy
            ? amountUSDT * (1 - account.spotMakerRate) / price : orderQuantity
        let checkNotional: Double = side == .buy ? amountUSDT : quantity * price
        if let error = TradingEngine.validateOrder(
            price: price, quantity: checkQty > 0 ? checkQty : nil,
            notional: checkNotional > 0 ? checkNotional : nil, filter: filter) {
            return error
        }
        var order = SpotOrder(symbol: symbol, side: side, type: type, price: price, quantity: 0)
        if side == .buy {
            if amountUSDT <= 0 { return "金额要大于 0" }
            if amountUSDT > account.cash { return "可用余额不足" }
            account.cash -= amountUSDT
            order.frozenUSDT = amountUSDT
            order.quantity = amountUSDT * (1 - account.spotMakerRate) / price
        } else {
            let available = account.holdings[symbol]?.available ?? 0
            if orderQuantity <= 0 { return "数量要大于 0" }
            if orderQuantity > available + 0.00000001 { return "可用持仓不足" }
            account.holdings[symbol]?.frozenQuantity += orderQuantity
            order.frozenQty = orderQuantity
            order.quantity = orderQuantity
        }
        account.orders.insert(order, at: 0)
        accounts[account.username] = account
        save()
        return nil
    }

    func cancelOrder(_ id: UUID) {
        guard var account = current,
              let i = account.orders.firstIndex(where: { $0.id == id }),
              account.orders[i].status.isOpen else { return }
        let order = account.orders[i]
        unfreeze(&account, order: order)
        account.orders[i].status = .cancelled
        accounts[account.username] = account
        save()
    }

    private func unfreeze(_ account: inout UserAccount, order: SpotOrder) {
        account.cash += order.frozenUSDT
        if order.frozenQty > 0, var holding = account.holdings[order.symbol] {
            holding.frozenQuantity = max(0, holding.frozenQuantity - order.frozenQty)
            account.holdings[order.symbol] = holding
        }
    }

    private func addHolding(_ account: inout UserAccount, symbol: String, qty: Double,
                            price: Double, totalCost spent: Double? = nil) {
        var holding = account.holdings[symbol] ?? Holding(symbol: symbol)
        // 成本价含买入手续费：总花费摊到每币，卖出已实现盈亏才完整
        let totalCost = holding.avgCost * holding.quantity
            + (spent ?? price * qty)
        holding.quantity += qty
        holding.avgCost = holding.quantity > 0 ? totalCost / holding.quantity : 0
        account.holdings[symbol] = holding
    }

    private func reduceHolding(_ account: inout UserAccount, symbol: String, qty: Double) {
        guard var holding = account.holdings[symbol] else { return }
        holding.quantity = max(0, holding.quantity - qty)
        if holding.quantity < 0.00000001 {
            holding.quantity = 0
            holding.avgCost = 0
        }
        account.holdings[symbol] = holding
    }

    // MARK: - 挂单触发（实时价 + 离线 K 线补算共用）

    private func shouldFill(order: SpotOrder, price: Double) -> Bool {
        switch (order.type, order.side) {
        case (.limit, .buy): return price <= order.price
        case (.limit, .sell): return price >= order.price
        case (.takeProfit, .sell): return price >= order.price
        case (.stopLoss, .sell): return price <= order.price
        case (.takeProfit, .buy): return price <= order.price
        case (.stopLoss, .buy): return price >= order.price
        case (.market, _): return false
        }
    }

    /// 用一根 K 线的高低价判断离线期间是否触及。
    private func shouldFill(order: SpotOrder, candle: Candle) -> Bool {
        switch (order.type, order.side) {
        case (.limit, .buy), (.takeProfit, .buy), (.stopLoss, .sell):
            return candle.low <= order.price
        case (.limit, .sell), (.takeProfit, .sell), (.stopLoss, .buy):
            return candle.high >= order.price
        case (.market, _):
            return false
        }
    }

    private func fillOrder(_ account: inout UserAccount, index: Int, fillPrice: Double, at time: Date) {
        var order = account.orders[index]
        let kind: String
        switch order.type {
        case .limit: kind = "限价"
        case .takeProfit: kind = "止盈"
        case .stopLoss: kind = "止损"
        case .market: kind = "市价"
        }
        let isMaker: Bool = order.type == .limit
        let rate: Double = isMaker ? account.spotMakerRate : account.spotTakerRate
        if order.side == .buy {
            let fee = order.frozenUSDT * rate
            let qty = (order.frozenUSDT - fee) / fillPrice
            addHolding(&account, symbol: order.symbol, qty: qty, price: fillPrice,
                       totalCost: order.frozenUSDT)
            account.trades.insert(TradeRecord(symbol: order.symbol, side: .buy, kind: kind,
                                              price: fillPrice, quantity: qty, fee: fee,
                                              total: order.frozenUSDT, time: time,
                                              isMaker: isMaker), at: 0)
            order.quantity = qty
        } else {
            let gross = order.quantity * fillPrice
            let fee = gross * rate
            let avgCost: Double = account.holdings[order.symbol]?.avgCost ?? fillPrice
            account.cash += gross - fee
            if var holding = account.holdings[order.symbol] {
                holding.frozenQuantity = max(0, holding.frozenQuantity - order.frozenQty)
                account.holdings[order.symbol] = holding
            }
            reduceHolding(&account, symbol: order.symbol, qty: order.quantity)
            account.trades.insert(TradeRecord(symbol: order.symbol, side: .sell, kind: kind,
                                              price: fillPrice, quantity: order.quantity, fee: fee,
                                              total: gross - fee, time: time,
                                              realizedPnL: (fillPrice - avgCost) * order.quantity - fee,
                                              isMaker: isMaker), at: 0)
        }
        Notifier.tradeEvent(account: account, title: "挂单成交",
                            body: "\(order.symbol) \(kind)\(order.side == .buy ? "买入" : "卖出") @ \(Fmt.price(fillPrice))",
                            at: time)
        order.status = .filled
        order.filledQuantity = order.quantity
        order.filledAt = time
        order.avgPrice = fillPrice
        order.frozenUSDT = 0
        order.frozenQty = 0
        account.orders[index] = order
    }

    /// 实时行情驱动：检查挂单、更新今日盈亏基准、记录权益曲线、记 lastActive。
    func onTick(prices: [String: Double], markPrices: [String: Double] = [:]) {
        guard var account = current, !prices.isEmpty else { return }
        var changed = false
        for i in account.orders.indices where account.orders[i].status.isOpen {
            let order = account.orders[i]
            if let price = prices[order.symbol], price > 0, shouldFill(order: order, price: price) {
                // 限价单按挂单价或更优价成交；止盈止损按触发后现价成交
                let fillPrice = order.type == .limit
                    ? (order.side == .buy ? min(price, order.price) : max(price, order.price))
                    : price
                fillOrder(&account, index: i, fillPrice: fillPrice, at: Date())
                changed = true
            }
        }
        if checkContractTriggers(&account, prices: prices,
                                 markPrices: markPrices, at: Date()) {
            changed = true
        }
        if checkConditionalOrders(&account, prices: prices,
                                  markPrices: markPrices, at: Date()) {
            changed = true
        }
        // 价格提醒（前台行情检查触发；后台可能收不到，界面已说明）
        for i in account.priceAlerts.indices where account.priceAlerts[i].triggeredAt == nil {
            let alert = account.priceAlerts[i]
            guard let price = prices[alert.symbol], price > 0 else { continue }
            let hit = alert.above ? price >= alert.targetPrice : price <= alert.targetPrice
            if hit {
                account.priceAlerts[i].triggeredAt = Date()
                changed = true
                if account.notifyPrice {
                    Notifier.send(title: "价格提醒",
                                  body: "\(alert.symbol) 已\(alert.above ? "涨到" : "跌到") \(Fmt.price(price))（目标 \(Fmt.price(alert.targetPrice))）",
                                  sound: account.notifySound, haptic: account.notifyHaptic)
                }
                toast = "\(alert.symbol) 价格提醒：\(Fmt.price(price))"
            }
        }
        var equityPrices = prices
        for (symbol, mark) in markPrices where mark > 0 { equityPrices[symbol] = mark }
        let equity = account.equity(prices: equityPrices)
        if account.dayStartDay != Self.todayKey() {
            account.dayStartDay = Self.todayKey()
            account.dayStartEquity = equity
            changed = true
        }
        if let last = account.equityHistory.last {
            if Date().timeIntervalSince(last.time) >= 60 {
                account.equityHistory.append(EquityPoint(time: Date(), equity: equity))
                if account.equityHistory.count > 10_000 {
                    account.equityHistory.removeFirst(account.equityHistory.count - 10_000)
                }
                changed = true
            }
        } else {
            account.equityHistory = [EquityPoint(time: Date(), equity: equity)]
            changed = true
        }
        // 只在真有变化时才发布/存盘，避免每秒行情引起整页重绘；
        // lastActive 仅在存盘时顺带更新（离线补算以分钟级误差可接受，
        // 退出/回前台另有保存点）。
        if changed {
            account.lastActive = Date()
            accounts[account.username] = account
            save()
        }
    }

    /// 重新打开时，用离线期间 K 线补算挂单成交（按挂单价成交）。
    func catchUpOffline(candlesBySymbol: [String: [Candle]]) {
        guard var account = current else { return }
        var changed = false
        for i in account.orders.indices where account.orders[i].status.isOpen {
            let order = account.orders[i]
            guard let candles = candlesBySymbol[order.symbol] else { continue }
            for candle in candles where candle.time >= order.createdAt {
                if shouldFill(order: order, candle: candle) {
                    fillOrder(&account, index: i, fillPrice: order.price, at: candle.time)
                    changed = true
                    break
                }
            }
        }
        if changed {
            accounts[account.username] = account
            save()
            toast = "已按离线期间行情补算挂单"
        }
    }

    /// 离线时段权益补算：以缺口前最后一个真实记录点为基准，
    /// 按当前现货持仓和合约持仓在缺口内各币种K线收盘价的变化推算。
    /// 持仓币种缺K线就不补（留空），不编造。补算点标 backfilled。
    func backfillEquity(candlesBySymbol: [String: [Candle]]) {
        guard var account = current else { return }
        let sorted = account.equityHistory.sorted { $0.time < $1.time }
        guard let last = sorted.last else { return }
        let gap: TimeInterval = Date().timeIntervalSince(last.time)
        guard gap > 10 * 60 else { return }
        let heldSymbols = Set(account.holdings.filter { $0.value.quantity > 0 }.keys)
        let positionSymbols = Set(account.contractPositions.map { $0.symbol })
        let needed = heldSymbols.union(positionSymbols)
        // 有持仓但缺任一币种K线：补不了，留空
        for symbol in needed where (candlesBySymbol[symbol] ?? []).isEmpty { return }
        // 时间轴取任一持仓币种K线；无持仓则资产不变，只补一个当前点由 onTick 记录
        guard let timelineSymbol = needed.sorted().first,
              let timeline = candlesBySymbol[timelineSymbol] else { return }
        func closePrice(_ symbol: String, at time: Date) -> Double? {
            let candles = candlesBySymbol[symbol] ?? []
            return candles.last(where: { $0.time <= time })?.close
        }
        // 基准价：缺口开始时刻各币种收盘价，缺了就放弃补算
        var basePrices: [String: Double] = [:]
        for symbol in needed {
            // 缺口开始前没有K线时，用缺口内第一根收盘价作基准（仍是真实K线）
            let price = closePrice(symbol, at: last.time)
                ?? candlesBySymbol[symbol]?.first(where: { $0.time > last.time })?.close
            guard let price else { return }
            basePrices[symbol] = price
        }
        var points: [EquityPoint] = []
        let gapCandles = timeline.filter { $0.time > last.time && $0.time < Date() }
        let strideCount: Int = max(1, gapCandles.count / 200)
        for (index, candle) in gapCandles.enumerated() where index % strideCount == 0 {
            var delta: Double = 0
            var ok = true
            for (symbol, holding) in account.holdings where holding.quantity > 0 {
                guard let price = closePrice(symbol, at: candle.time),
                      let base = basePrices[symbol] else { ok = false; break }
                delta += holding.quantity * (price - base)
            }
            if !ok { continue }
            for position in account.contractPositions {
                guard let price = closePrice(position.symbol, at: candle.time),
                      let base = basePrices[position.symbol] else { ok = false; break }
                let nowPnL: Double = TradingEngine.contractPnL(
                    isLong: position.isLong, entryPrice: position.entryPrice,
                    markPrice: price, quantity: position.quantity)
                let basePnL: Double = TradingEngine.contractPnL(
                    isLong: position.isLong, entryPrice: position.entryPrice,
                    markPrice: base, quantity: position.quantity)
                delta += nowPnL - basePnL
            }
            if !ok { continue }
            points.append(EquityPoint(time: candle.time,
                                      equity: last.equity + delta,
                                      backfilled: true))
        }
        guard !points.isEmpty else { return }
        account.equityHistory = (sorted + points).sorted { $0.time < $1.time }
        if account.equityHistory.count > 10_000 {
            account.equityHistory.removeFirst(account.equityHistory.count - 10_000)
        }
        accounts[account.username] = account
        save()
    }
}
