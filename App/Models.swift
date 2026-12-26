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
}

struct EquityPoint: Codable, Equatable {
    var time: Date
    var equity: Double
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

    var frozenUSDT: Double {
        orders.filter { $0.status == .open }.reduce(0) { $0 + $1.frozenUSDT }
    }
    func equity(prices: [String: Double]) -> Double {
        var total = cash + frozenUSDT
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
