import Foundation

struct Ticker: Identifiable, Equatable {
    var symbol: String
    var price: Double = 0
    var open: Double = 0
    var high: Double = 0
    var low: Double = 0
    var volume: Double = 0
    var quoteVolume: Double = 0
    var id: String { symbol }
    var base: String { String(symbol.dropLast(4)) } // 去掉 USDT
    var changePercent: Double {
        guard open > 0 else { return 0 }
        return (price - open) / open * 100
    }
}

struct Candle: Identifiable, Equatable {
    var time: Date
    var open: Double
    var high: Double
    var low: Double
    var close: Double
    var volume: Double
    var id: Date { time }
}

struct BookLevel: Identifiable, Equatable {
    var price: Double
    var qty: Double
    var id: Double { price }
}

struct AggTrade: Identifiable, Equatable {
    var id: Int64
    var price: Double
    var qty: Double
    var time: Date
    var isBuyerMaker: Bool // true = 主动卖出
}

enum OrderSide: String, Codable { case buy, sell }
enum OrderType: String, Codable { case market, limit, takeProfit, stopLoss }
enum OrderStatus: String, Codable { case open, filled, cancelled }

struct SpotOrder: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var symbol: String
    var side: OrderSide
    var type: OrderType
    var price: Double          // 限价价 / 止盈止损触发价，市价单为 0
    var quantity: Double       // 基础币数量（买入限价单为预估数量）
    var frozenUSDT: Double = 0 // 买单冻结的 USDT（含手续费预留）
    var frozenQty: Double = 0  // 卖单冻结的基础币数量
    var status: OrderStatus = .open
    var createdAt: Date = Date()
    var filledAt: Date? = nil
    var avgPrice: Double? = nil
}

struct Holding: Codable, Equatable {
    var symbol: String
    var quantity: Double = 0
    var frozenQuantity: Double = 0
    var avgCost: Double = 0
    var available: Double { max(0, quantity - frozenQuantity) }
}

struct TradeRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var symbol: String
    var side: OrderSide
    var kind: String // 市价/限价/止盈/止损
    var price: Double
    var quantity: Double
    var fee: Double
    var total: Double
    var time: Date = Date()
    var realizedPnL: Double? = nil // 已实现盈亏（老数据没有，显示 --）
}

struct PriceAlert: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var symbol: String
    var targetPrice: Double
    var above: Bool // true 涨到提醒，false 跌到提醒
    var createdAt: Date = Date()
    var triggeredAt: Date? = nil
}

struct EquityPoint: Codable, Equatable {
    var time: Date
    var equity: Double
    var backfilled: Bool? = nil // true = 离线时段按K线补算（老数据没有）
}

enum MarginMode: String, Codable { case isolated, cross }

struct ContractPosition: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var symbol: String
    var isLong: Bool
    var leverage: Double
    var marginMode: MarginMode
    var margin: Double
    var quantity: Double
    var entryPrice: Double
    var takeProfit: Double? = nil
    var stopLoss: Double? = nil
    // 止盈止损金额/收益率与自动加仓（老数据没有，optional 解码为 nil）
    var takeProfitAmount: Double? = nil    // 利润达到该 USDT 自动止盈
    var takeProfitPercent: Double? = nil   // 收益率达到该 % 自动止盈
    var stopLossAmount: Double? = nil      // 亏损达到该 USDT 自动止损
    var stopLossPercent: Double? = nil     // 收益率跌到 -该 % 自动止损
    var autoAddTriggerPrice: Double? = nil // 自动加仓触发价
    var autoAddMargin: Double? = nil       // 自动加仓保证金 USDT
    var autoAddPercent: Double? = nil      // 或按触发时合约可用百分比
    var autoAddAbove: Bool? = nil          // true 涨到触发，false 跌到触发
    var takeProfitCloseFraction: Double? = nil // 止盈触发平仓比例 0~1，nil=全部
    var stopLossCloseFraction: Double? = nil   // 止损触发平仓比例 0~1，nil=全部
    var createdAt: Date = Date()
}

struct ContractOrder: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var symbol: String
    var isLong: Bool
    var leverage: Double
    var marginMode: MarginMode
    var margin: Double
    var limitPrice: Double
    var frozen: Double = 0 // 冻结的保证金+预估手续费
    var takeProfit: Double? = nil
    var stopLoss: Double? = nil
    // 止盈止损金额/收益率与自动加仓（老数据没有，optional 解码为 nil）
    var takeProfitAmount: Double? = nil    // 利润达到该 USDT 自动止盈
    var takeProfitPercent: Double? = nil   // 收益率达到该 % 自动止盈
    var stopLossAmount: Double? = nil      // 亏损达到该 USDT 自动止损
    var stopLossPercent: Double? = nil     // 收益率跌到 -该 % 自动止损
    var autoAddTriggerPrice: Double? = nil // 自动加仓触发价
    var autoAddMargin: Double? = nil       // 自动加仓保证金 USDT
    var autoAddPercent: Double? = nil      // 或按触发时合约可用百分比
    var autoAddAbove: Bool? = nil          // true 涨到触发，false 跌到触发
    var takeProfitCloseFraction: Double? = nil
    var stopLossCloseFraction: Double? = nil
    var status: OrderStatus = .open
    var createdAt: Date = Date()
    var filledAt: Date? = nil
}

struct ClosedPosition: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var symbol: String
    var isLong: Bool
    var leverage: Double
    var marginMode: MarginMode
    var margin: Double
    var quantity: Double
    var entryPrice: Double
    var closePrice: Double
    var pnl: Double
    var fee: Double
    var reason: String
    var closedAt: Date = Date()
}

struct UserAccount: Codable, Equatable {
    var username: String
    var salt: String
    var passwordHash: String
    var cash: Double = 10_000          // 可用 USDT
    var holdings: [String: Holding] = [:]
    var orders: [SpotOrder] = []
    var trades: [TradeRecord] = []
    var favorites: [String] = ["BTCUSDT", "ETHUSDT", "SOLUSDT"]
    var feeRate: Double = 0.001        // 现货 0.1%
    var redUp: Bool = true             // 红涨绿跌
    var appearance: String = "dark"    // dark / light / system
    var equityHistory: [EquityPoint] = []
    var dayStartEquity: Double = 10_000
    var dayStartDay: String = ""
    var lastActive: Date = Date()
    // 合约账户（老数据没有这些字段，解码时给默认值）
    var contractCash: Double = 0
    var contractPositions: [ContractPosition] = []
    var contractOrders: [ContractOrder] = []
    var closedPositions: [ClosedPosition] = []
    var contractTrades: [TradeRecord] = []
    // v1.6 设置/自定义名/提醒（老数据没有，解码给默认值）
    var uid: String? = nil
    var nickname: String? = nil
    var customNames: [String: String] = [:]
    var priceAlerts: [PriceAlert] = []
    var defaultLeverage: Double = 10
    var defaultMarginMode: String = "isolated"
    var confirmOrder: Bool = false
    var confirmClose: Bool = false
    var notifyPrice: Bool = true
    var notifyTrade: Bool = true
    var notifySound: Bool = true
    var notifyHaptic: Bool = true
    var faceIDEnabled: Bool = false

    enum CodingKeys: String, CodingKey {
        case username, salt, passwordHash, cash, holdings, orders, trades,
             favorites, feeRate, redUp, appearance, equityHistory,
             dayStartEquity, dayStartDay, lastActive,
             contractCash, contractPositions, contractOrders,
             closedPositions, contractTrades,
             uid, nickname, customNames, priceAlerts, defaultLeverage,
             defaultMarginMode, confirmOrder, confirmClose, notifyPrice,
             notifyTrade, notifySound, notifyHaptic, faceIDEnabled
    }

    init(username: String, salt: String, passwordHash: String) {
        self.username = username
        self.salt = salt
        self.passwordHash = passwordHash
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        username = try c.decode(String.self, forKey: .username)
        salt = try c.decode(String.self, forKey: .salt)
        passwordHash = try c.decode(String.self, forKey: .passwordHash)
        cash = try c.decodeIfPresent(Double.self, forKey: .cash) ?? 10_000
        holdings = try c.decodeIfPresent([String: Holding].self, forKey: .holdings) ?? [:]
        orders = try c.decodeIfPresent([SpotOrder].self, forKey: .orders) ?? []
        trades = try c.decodeIfPresent([TradeRecord].self, forKey: .trades) ?? []
        favorites = try c.decodeIfPresent([String].self, forKey: .favorites) ?? ["BTCUSDT", "ETHUSDT", "SOLUSDT"]
        feeRate = try c.decodeIfPresent(Double.self, forKey: .feeRate) ?? 0.001
        redUp = try c.decodeIfPresent(Bool.self, forKey: .redUp) ?? true
        appearance = try c.decodeIfPresent(String.self, forKey: .appearance) ?? "dark"
        equityHistory = try c.decodeIfPresent([EquityPoint].self, forKey: .equityHistory) ?? []
        dayStartEquity = try c.decodeIfPresent(Double.self, forKey: .dayStartEquity) ?? 10_000
        dayStartDay = try c.decodeIfPresent(String.self, forKey: .dayStartDay) ?? ""
        lastActive = try c.decodeIfPresent(Date.self, forKey: .lastActive) ?? Date()
        contractCash = try c.decodeIfPresent(Double.self, forKey: .contractCash) ?? 0
        contractPositions = try c.decodeIfPresent([ContractPosition].self, forKey: .contractPositions) ?? []
        contractOrders = try c.decodeIfPresent([ContractOrder].self, forKey: .contractOrders) ?? []
        closedPositions = try c.decodeIfPresent([ClosedPosition].self, forKey: .closedPositions) ?? []
        contractTrades = try c.decodeIfPresent([TradeRecord].self, forKey: .contractTrades) ?? []
        uid = try c.decodeIfPresent(String.self, forKey: .uid)
        nickname = try c.decodeIfPresent(String.self, forKey: .nickname)
        customNames = try c.decodeIfPresent([String: String].self, forKey: .customNames) ?? [:]
        priceAlerts = try c.decodeIfPresent([PriceAlert].self, forKey: .priceAlerts) ?? []
        defaultLeverage = try c.decodeIfPresent(Double.self, forKey: .defaultLeverage) ?? 10
        defaultMarginMode = try c.decodeIfPresent(String.self, forKey: .defaultMarginMode) ?? "isolated"
        confirmOrder = try c.decodeIfPresent(Bool.self, forKey: .confirmOrder) ?? false
        confirmClose = try c.decodeIfPresent(Bool.self, forKey: .confirmClose) ?? false
        notifyPrice = try c.decodeIfPresent(Bool.self, forKey: .notifyPrice) ?? true
        notifyTrade = try c.decodeIfPresent(Bool.self, forKey: .notifyTrade) ?? true
        notifySound = try c.decodeIfPresent(Bool.self, forKey: .notifySound) ?? true
        notifyHaptic = try c.decodeIfPresent(Bool.self, forKey: .notifyHaptic) ?? true
        faceIDEnabled = try c.decodeIfPresent(Bool.self, forKey: .faceIDEnabled) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(username, forKey: .username)
        try c.encode(salt, forKey: .salt)
        try c.encode(passwordHash, forKey: .passwordHash)
        try c.encode(cash, forKey: .cash)
        try c.encode(holdings, forKey: .holdings)
        try c.encode(orders, forKey: .orders)
        try c.encode(trades, forKey: .trades)
        try c.encode(favorites, forKey: .favorites)
        try c.encode(feeRate, forKey: .feeRate)
        try c.encode(redUp, forKey: .redUp)
        try c.encode(appearance, forKey: .appearance)
        try c.encode(equityHistory, forKey: .equityHistory)
        try c.encode(dayStartEquity, forKey: .dayStartEquity)
        try c.encode(dayStartDay, forKey: .dayStartDay)
        try c.encode(lastActive, forKey: .lastActive)
        try c.encode(contractCash, forKey: .contractCash)
        try c.encode(contractPositions, forKey: .contractPositions)
        try c.encode(contractOrders, forKey: .contractOrders)
        try c.encode(closedPositions, forKey: .closedPositions)
        try c.encode(contractTrades, forKey: .contractTrades)
        try c.encodeIfPresent(uid, forKey: .uid)
        try c.encodeIfPresent(nickname, forKey: .nickname)
        try c.encode(customNames, forKey: .customNames)
        try c.encode(priceAlerts, forKey: .priceAlerts)
        try c.encode(defaultLeverage, forKey: .defaultLeverage)
        try c.encode(defaultMarginMode, forKey: .defaultMarginMode)
        try c.encode(confirmOrder, forKey: .confirmOrder)
        try c.encode(confirmClose, forKey: .confirmClose)
        try c.encode(notifyPrice, forKey: .notifyPrice)
        try c.encode(notifyTrade, forKey: .notifyTrade)
        try c.encode(notifySound, forKey: .notifySound)
        try c.encode(notifyHaptic, forKey: .notifyHaptic)
        try c.encode(faceIDEnabled, forKey: .faceIDEnabled)
    }

    var frozenUSDT: Double {
        orders.filter { $0.status == .open }.reduce(0) { $0 + $1.frozenUSDT }
    }
    var contractFrozen: Double {
        contractOrders.filter { $0.status == .open }.reduce(0) { $0 + $1.frozen }
    }
    func contractEquity(prices: [String: Double]) -> Double {
        var total = contractCash + contractFrozen
        for position in contractPositions {
            let mark = prices[position.symbol] ?? position.entryPrice
            let pnl = TradingEngine.contractPnL(isLong: position.isLong,
                                                entryPrice: position.entryPrice,
                                                markPrice: mark,
                                                quantity: position.quantity)
            total += position.margin + pnl
        }
        return total
    }
    func equity(prices: [String: Double]) -> Double {
        var total = cash + frozenUSDT + contractEquity(prices: prices)
        for (symbol, holding) in holdings {
            total += holding.quantity * (prices[symbol] ?? holding.avgCost)
        }
        return total
    }
}

enum Fmt {
    static func price(_ v: Double) -> String {
        if v == 0 { return "--" }
        let digits: Int
        if v >= 1000 { digits = 2 }
        else if v >= 10 { digits = 3 }
        else if v >= 1 { digits = 4 }
        else if v >= 0.01 { digits = 5 }
        else { digits = 8 }
        return String(format: "%.\(digits)f", v)
    }
    static func money(_ v: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: v)) ?? String(format: "%.2f", v)
    }
    static func qty(_ v: Double) -> String {
        if v >= 100 { return String(format: "%.2f", v) }
        if v >= 1 { return String(format: "%.4f", v) }
        return String(format: "%.6f", v)
    }
    static func pct(_ v: Double) -> String {
        String(format: "%@%.2f%%", v >= 0 ? "+" : "", v)
    }
    static func compact(_ v: Double) -> String {
        if v >= 1_000_000_000 { return String(format: "%.2fB", v / 1_000_000_000) }
        if v >= 1_000_000 { return String(format: "%.2fM", v / 1_000_000) }
        if v >= 1_000 { return String(format: "%.2fK", v / 1_000) }
        return String(format: "%.0f", v)
    }
    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: d)
    }
    static func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: d)
    }
}
