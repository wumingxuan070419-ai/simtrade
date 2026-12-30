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
enum OrderStatus: String, Codable {
    case open, partialFilled, filled, cancelled
    var isOpen: Bool { self == .open || self == .partialFilled }
    var label: String {
        switch self {
        case .open: return "待成交"
        case .partialFilled: return "部分成交"
        case .filled: return "已成交"
        case .cancelled: return "已撤单"
        }
    }
}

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
    var note: String? = nil // v1.9 笔记（老数据没有）
    var filledQuantity: Double? = nil // v2.0 已成交数量（老数据没有）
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
    var slippagePercent: Double? = nil // v1.9 市价滑点%（老数据没有）
    var isMaker: Bool? = nil           // v1.9 true 挂单费 / false 吃单费
    var note: String? = nil            // v1.9 笔记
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

/// 分批止盈一档：触发价 + 平掉的数量（按设置时仓位数量算，
/// 各档比例独立、合计 100% 就是全部止盈离场）。
struct TakeProfitTranche: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var price: Double
    var closeQuantity: Double
    var closePercent: Double // 设置时占仓位百分比（显示用）
}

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
    var takeProfitTranches: [TakeProfitTranche]? = nil // 分批止盈（老数据没有）
    // v1.9 追踪止损 / 资金费 / 笔记（老数据没有，optional 解码为 nil）
    var trailingPercent: Double? = nil  // 从极值回撤该 % 触发
    var trailingAmount: Double? = nil   // 从极值浮盈回撤该 USDT 触发
    var trailingExtreme: Double? = nil  // 已跟踪到的最有利价
    var fundingNet: Double? = nil       // 累计资金费净额（正=收到，负=付出）
    var lastFundingSettledAt: Date? = nil // 上次已结算的 nextFundingTime
    var note: String? = nil             // 开仓笔记
    // v1.9.1 开仓保证金固定值：持仓卡显示与收益率分母只认它，
    // 不随资金费/权益/可用余额漂移；追加/加仓才增加，部分平仓按比例减少。
    // 老数据没有，optional 解码 nil 时回退 margin。
    var initialMargin: Double? = nil
    // v2.6.4 这仓生命周期累计（老仓没有，nil 时历史总赚按同仓记录回算）：
    // 开仓/加仓手续费 + 已分批平掉的盈亏/手续费/资金费/保证金/数量/平仓额。
    // 最终全平时据此算「这仓总共赚多少」，分批记录仍只显示本次。
    var lifecycleOpenFees: Double? = nil
    var lifecycleClosedPnL: Double? = nil
    var lifecycleClosedFees: Double? = nil
    var lifecycleClosedFunding: Double? = nil
    var lifecycleClosedMargin: Double? = nil
    var lifecycleClosedQuantity: Double? = nil
    var lifecycleCloseValue: Double? = nil
    var createdAt: Date = Date()

    /// 持仓卡显示的保证金（开仓固定值）。
    var displayMargin: Double { initialMargin ?? margin }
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
    var note: String? = nil // v1.9 笔记
    var quantity: Double? = nil // v1.9.1 按步进取整后的数量，老挂单 nil 时按保证金反算
    var filledQuantity: Double? = nil // v2.0 已成交数量（老数据没有）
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
    // v1.9 复盘（老数据没有，显示 --）
    var openedAt: Date? = nil
    var fundingNet: Double? = nil // 该仓累计资金费净额
    var note: String? = nil       // 平仓笔记
    var openNote: String? = nil   // 开仓笔记
    // v2.6.4 最终平仓汇总（老数据没有，显示时按同仓分组回算）：
    // isFinalClose=true 的那条，totalPnL 是这仓总共赚（扣开/平手续费、
    // 含资金费），totalMargin/totalQuantity/totalClosePrice 为全仓口径。
    var positionID: UUID? = nil
    var isFinalClose: Bool? = nil
    var totalPnL: Double? = nil
    var totalMargin: Double? = nil
    var totalQuantity: Double? = nil
    var totalClosePrice: Double? = nil
}

/// 历史平仓显示口径：分批/部分平仓显示本次，最终全平显示这仓总共赚。
struct ClosedDisplaySummary: Equatable {
    var pnl: Double
    var margin: Double
    var quantity: Double
    var closePrice: Double
    var isFinal: Bool
    var closeCount: Int
}

/// v1.9 条件单：价格条件触发后市价/限价开仓或平仓（合约）。
struct ConditionalOrder: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var symbol: String
    var isClose: Bool          // false 开仓，true 平仓
    var isLong: Bool           // 开仓方向；平仓时为被平仓位方向
    var leverage: Double = 10
    var marginMode: MarginMode = .isolated
    var margin: Double = 0     // 开仓保证金
    var triggerPrice: Double
    var triggerAbove: Bool     // true 涨到触发，false 跌到触发
    var limitPrice: Double? = nil // nil=触发后市价；有值=触发后限价
    var closeFraction: Double? = nil // 平仓比例 0~1，nil=全部
    var positionID: UUID? = nil      // 平仓绑定的仓位
    var triggered: Bool = false      // 限价平仓已触发、等限价成交
    var status: OrderStatus = .open
    var createdAt: Date = Date()
    var filledAt: Date? = nil
    var note: String? = nil
}

/// v1.9 资金费结算记录（真实费率结算才有，老数据没有）。
struct FundingRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var symbol: String
    var amount: Double      // 正=收到，负=付出
    var rate: Double        // 当时真实资金费率
    var markPrice: Double   // 当时标记价（现货单位）
    var time: Date = Date() // 结算时间（nextFundingTime）
}

/// v1.9 真实资金费率记录：离线补算只用记录过的费率，不编造。
struct FundingRateRecord: Codable, Equatable {
    var symbol: String        // 现货交易对
    var futuresSymbol: String // 对应合约（如 1000PEPEUSDT）
    var rate: Double
    var markPrice: Double     // 现货单位标记价
    var nextFundingTime: Date
    var recordedAt: Date = Date()
}

/// 币安 exchangeInfo 过滤器（价格/数量精度、最小下单额）。
struct SymbolFilter: Codable, Equatable {
    var tickSize: Double = 0
    var stepSize: Double = 0
    var minQty: Double = 0
    var minNotional: Double = 0
}

/// v2.4 模拟充值/转账记录（虚拟资金，不接真钱）。
struct FundRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: String        // deposit / transferOut
    var amount: Double
    var network: String
    var address: String
    var status: String      // 已完成
    var time = Date()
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
    // v1.9 挂单/吃单费率与条件单/资金费（老数据没有，解码给默认值）
    var spotMakerFeeRate: Double? = nil     // nil 时用 feeRate
    var spotTakerFeeRate: Double? = nil
    var contractMakerFeeRate: Double? = nil // 默认 0.02%
    var contractTakerFeeRate: Double? = nil // 默认 0.05%
    var conditionalOrders: [ConditionalOrder] = []
    var fundingRecords: [FundingRecord] = []
    var fundingRateLog: [FundingRateRecord] = []
    // v2.0 自选置顶 / 最近看过 / 涨跌提醒（老数据没有，解码给默认值）
    var pinnedFavorites: [String] = []
    var recentSymbols: [String] = []
    var notifyMove: Bool = true
    var moveAlertPercent: Double = 5
    var fundRecords: [FundRecord] = [] // v2.4
    var avatarBase64: String? = nil // v2.1 自己头像（相册选图压缩后本地存）

    var spotMakerRate: Double { spotMakerFeeRate ?? feeRate }
    var spotTakerRate: Double { spotTakerFeeRate ?? feeRate }
    var contractMakerRate: Double { contractMakerFeeRate ?? 0.0002 }
    var contractTakerRate: Double { contractTakerFeeRate ?? 0.0005 }

    enum CodingKeys: String, CodingKey {
        case username, salt, passwordHash, cash, holdings, orders, trades,
             favorites, feeRate, redUp, appearance, equityHistory,
             dayStartEquity, dayStartDay, lastActive,
             contractCash, contractPositions, contractOrders,
             closedPositions, contractTrades,
             uid, nickname, customNames, priceAlerts, defaultLeverage,
             defaultMarginMode, confirmOrder, confirmClose, notifyPrice,
             notifyTrade, notifySound, notifyHaptic, faceIDEnabled,
             spotMakerFeeRate, spotTakerFeeRate,
             contractMakerFeeRate, contractTakerFeeRate,
             conditionalOrders, fundingRecords, fundingRateLog,
             pinnedFavorites, recentSymbols, notifyMove, moveAlertPercent, avatarBase64, fundRecords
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
        spotMakerFeeRate = try c.decodeIfPresent(Double.self, forKey: .spotMakerFeeRate)
        spotTakerFeeRate = try c.decodeIfPresent(Double.self, forKey: .spotTakerFeeRate)
        contractMakerFeeRate = try c.decodeIfPresent(Double.self, forKey: .contractMakerFeeRate)
        contractTakerFeeRate = try c.decodeIfPresent(Double.self, forKey: .contractTakerFeeRate)
        conditionalOrders = try c.decodeIfPresent([ConditionalOrder].self, forKey: .conditionalOrders) ?? []
        fundingRecords = try c.decodeIfPresent([FundingRecord].self, forKey: .fundingRecords) ?? []
        fundingRateLog = try c.decodeIfPresent([FundingRateRecord].self, forKey: .fundingRateLog) ?? []
        pinnedFavorites = try c.decodeIfPresent([String].self, forKey: .pinnedFavorites) ?? []
        recentSymbols = try c.decodeIfPresent([String].self, forKey: .recentSymbols) ?? []
        notifyMove = try c.decodeIfPresent(Bool.self, forKey: .notifyMove) ?? true
        moveAlertPercent = try c.decodeIfPresent(Double.self, forKey: .moveAlertPercent) ?? 5
        avatarBase64 = try c.decodeIfPresent(String.self, forKey: .avatarBase64)
        fundRecords = try c.decodeIfPresent([FundRecord].self, forKey: .fundRecords) ?? []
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
        try c.encodeIfPresent(spotMakerFeeRate, forKey: .spotMakerFeeRate)
        try c.encodeIfPresent(spotTakerFeeRate, forKey: .spotTakerFeeRate)
        try c.encodeIfPresent(contractMakerFeeRate, forKey: .contractMakerFeeRate)
        try c.encodeIfPresent(contractTakerFeeRate, forKey: .contractTakerFeeRate)
        try c.encode(conditionalOrders, forKey: .conditionalOrders)
        try c.encode(fundingRecords, forKey: .fundingRecords)
        try c.encode(fundingRateLog, forKey: .fundingRateLog)
        try c.encode(pinnedFavorites, forKey: .pinnedFavorites)
        try c.encode(recentSymbols, forKey: .recentSymbols)
        try c.encode(notifyMove, forKey: .notifyMove)
        try c.encode(moveAlertPercent, forKey: .moveAlertPercent)
        try c.encodeIfPresent(avatarBase64, forKey: .avatarBase64)
        try c.encode(fundRecords, forKey: .fundRecords)
    }

    var frozenUSDT: Double {
        orders.filter { $0.status.isOpen }.reduce(0) { $0 + $1.frozenUSDT }
    }
    var contractFrozen: Double {
        contractOrders.filter { $0.status.isOpen }.reduce(0) { $0 + $1.frozen }
    }
    /// 全仓委托冻结（逐仓委托的保证金锁在逐仓里，不能拿来给全仓兜底）。
    var crossContractFrozen: Double {
        contractOrders.filter { $0.status.isOpen && $0.marginMode == .cross }
            .reduce(0) { $0 + $1.frozen }
    }
    var crossConditionalFrozen: Double {
        conditionalOrders.filter {
            $0.status.isOpen && !$0.isClose && $0.marginMode == .cross
        }.reduce(0) { sum, order in
            let rate: Double = order.limitPrice != nil
                ? contractMakerRate : contractTakerRate
            return sum + order.margin + order.margin * order.leverage * rate
        }
    }
    /// 条件单开仓冻结（保证金+预扣手续费）：已从合约可用扣掉，
    /// 权益里加回一次；触发转限价委托后由 contractFrozen 接手，不重复。
    var conditionalFrozen: Double {
        conditionalOrders.filter { $0.status.isOpen && !$0.isClose }
            .reduce(0) { sum, order in
                let rate: Double = order.limitPrice != nil
                    ? contractMakerRate : contractTakerRate
                return sum + order.margin + order.margin * order.leverage * rate
            }
    }
    func contractEquity(prices: [String: Double]) -> Double {
        // 合约可用 + 委托冻结 + 条件单冻结 + Σ(持仓保证金+浮盈)。
        // 开仓时保证金已从合约可用扣除，这里加回保证金不是重复计入。
        var total = contractCash + contractFrozen + conditionalFrozen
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
    /// 这个币总共赚多少：已实现(历史平仓价格盈亏) + 浮动(当前持仓价格盈亏)
    /// + 资金费净额(已平+持仓，正=收到) - 手续费(开仓/加仓记录费 + 历史平仓费)。
    /// 当前持仓还没平，平仓费还没收，不预扣；老数据缺资金费按 0。
    struct SymbolProfit: Equatable {
        var realized: Double = 0
        var floating: Double = 0
        var fundingNet: Double = 0
        var fees: Double = 0
        var total: Double { realized + floating + fundingNet - fees }
    }
    func symbolProfit(symbol: String, markPrice: Double) -> SymbolProfit {
        var result = SymbolProfit()
        for closed in closedPositions where closed.symbol == symbol {
            result.realized += closed.pnl
            result.fundingNet += closed.fundingNet ?? 0
            result.fees += closed.fee
        }
        for position in contractPositions where position.symbol == symbol {
            let mark = markPrice > 0 ? markPrice : position.entryPrice
            result.floating += TradingEngine.contractPnL(
                isLong: position.isLong, entryPrice: position.entryPrice,
                markPrice: mark, quantity: position.quantity)
            result.fundingNet += position.fundingNet ?? 0
        }
        for trade in contractTrades where trade.symbol == symbol {
            // 开仓/加仓手续费在成交记录里；平仓费已在上面按历史平仓计，不重复
            if trade.kind.contains("开多") || trade.kind.contains("开空")
                || trade.kind.contains("加仓") {
                result.fees += trade.fee
            }
        }
        return result
    }
    /// 全仓权益：合约可用 + 全仓冻结 + Σ(全仓保证金+浮盈)。
    /// 逐仓保证金/浮盈锁在逐仓仓位里，不计入全仓兜底（旧口径混算会延迟全仓强平）。
    func crossEquity(prices: [String: Double]) -> Double {
        var total = contractCash + crossContractFrozen + crossConditionalFrozen
        for position in contractPositions where position.marginMode == .cross {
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
    /// 杠杆显示：整数不带小数，合并仓位的有效杠杆带一位小数。
    static func leverage(_ v: Double) -> String {
        if abs(v - v.rounded()) < 0.001 { return "\(Int(v.rounded()))x" }
        return String(format: "%.1fx", v)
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
