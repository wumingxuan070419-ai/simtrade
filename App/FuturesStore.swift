import Foundation

/// 合约标记价 / 资金费率：币安永续公开接口 premiumIndex，每 3 秒更新。
/// 1000PEPE 类单位合约按 fapi exchangeInfo 映射（标记价÷1000 对应现货）。
/// 连不上或没有该合约时 marks 为空，界面退回现货价并注明，不编造、不计资金费。
@MainActor
final class FuturesStore: ObservableObject {
    static let shared = FuturesStore()

    struct MarkInfo: Equatable {
        var futuresSymbol: String
        var divisor: Double
        var markPrice: Double       // 现货单位
        var fundingRate: Double
        var nextFundingTime: Date
        var updatedAt: Date
    }

    /// 现货交易对 -> 标记信息（只含有对应合约且拉取成功的）。
    @Published private(set) var marks: [String: MarkInfo] = [:]
    /// fapi 全部永续合约名（exchangeInfo 拉取）。
    @Published private(set) var futuresSymbols: Set<String> = []
    /// 合约过滤器（合约名 -> 过滤器，价格为合约单位）。
    @Published private(set) var futuresFilters: [String: SymbolFilter] = [:]
    private(set) var lastSuccess: Date? = nil // 界面不用，不发布
    @Published private(set) var reachable: Bool = false

    private var started = false
    private var pollTask: Task<Void, Never>? = nil

    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 5
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    func start() {
        guard !started else { return }
        started = true
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.futuresSymbols.isEmpty {
                    await self.loadExchangeInfo()
                }
                await self.loadPremiumIndex()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    func markInfo(for spotSymbol: String) -> MarkInfo? {
        marks[spotSymbol]
    }

    /// 现货价字典叠加标记价（有合约的用标记价，其余保留现货价）。
    func mergedPrices(spot: [String: Double]) -> [String: Double] {
        var result = spot
        for (symbol, info) in marks where info.markPrice > 0 {
            result[symbol] = info.markPrice
        }
        return result
    }

    /// 该币标记价来源说明（界面注明退回原因）。
    func sourceNote(for spotSymbol: String) -> String {
        if let info = marks[spotSymbol] {
            if info.divisor > 1 {
                return "标记价来自合约 \(info.futuresSymbol)（÷\(Int(info.divisor)) 换算）"
            }
            return "标记价来自永续合约"
        }
        if !reachable {
            return "合约接口连不上，暂用现货价，不计资金费"
        }
        if futuresSymbols.isEmpty {
            return "合约列表还没拉到，暂用现货价，不计资金费"
        }
        return "该币没有永续合约，用现货价，不计资金费"
    }

    private func loadExchangeInfo() async {
        guard let url = URL(string: "https://fapi.binance.com/fapi/v1/exchangeInfo"),
              let (data, response) = try? await Self.session.data(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["symbols"] as? [[String: Any]] else { return }
        var symbols: Set<String> = []
        var filters: [String: SymbolFilter] = [:]
        for row in rows {
            guard let symbol = row["symbol"] as? String,
                  row["status"] as? String == "TRADING",
                  row["quoteAsset"] as? String == "USDT",
                  row["contractType"] as? String == "PERPETUAL" else { continue }
            symbols.insert(symbol)
            filters[symbol] = Self.parseFilter(row["filters"])
        }
        if !symbols.isEmpty {
            futuresSymbols = symbols
            futuresFilters = filters
        }
    }

    private func loadPremiumIndex() async {
        guard let url = URL(string: "https://fapi.binance.com/fapi/v1/premiumIndex"),
              let (data, response) = try? await Self.session.data(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else {
            if reachable { reachable = false }
            return
        }
        // 原始合约数据：合约名 -> (标记价, 费率, 下次结算毫秒)
        var raw: [String: (mark: Double, rate: Double, nextMs: Double)] = [:]
        for row in rows {
            guard let symbol = row["symbol"] as? String,
                  let mark = Double(row["markPrice"] as? String ?? ""), mark > 0,
                  let rate = Double(row["lastFundingRate"] as? String ?? ""),
                  let nextMs = (row["nextFundingTime"] as? NSNumber)?.doubleValue
            else { continue }
            raw[symbol] = (mark, rate, nextMs)
        }
        guard !raw.isEmpty else {
            if reachable { reachable = false }
            return
        }
        // 合约列表还没拉到时，先用 premiumIndex 出现的合约名做映射集合
        let known: Set<String> = futuresSymbols.isEmpty
            ? Set(raw.keys) : futuresSymbols
        // 候选现货交易对：合约名本身 + 去掉 1000/1000000 前缀的现货名
        var spotCandidates: Set<String> = []
        for symbol in raw.keys {
            spotCandidates.insert(symbol)
            for prefix in ["1000000", "10000", "1000"] where symbol.hasPrefix(prefix) {
                spotCandidates.insert(String(symbol.dropFirst(prefix.count)))
            }
        }
        var newMarks: [String: MarkInfo] = [:]
        let now = Date()
        for spot in spotCandidates {
            guard let mapping = TradingEngine.futuresMapping(
                spotSymbol: spot, futuresSymbols: known),
                  let entry = raw[mapping.symbol] else { continue }
            newMarks[spot] = MarkInfo(
                futuresSymbol: mapping.symbol,
                divisor: mapping.divisor,
                markPrice: TradingEngine.spotUnitMark(
                    futuresMark: entry.mark, divisor: mapping.divisor),
                fundingRate: entry.rate,
                nextFundingTime: Date(timeIntervalSince1970: entry.nextMs / 1000),
                updatedAt: now)
        }
        marks = newMarks
        if !reachable { reachable = true }
        lastSuccess = now
    }

    nonisolated static func parseFilter(_ raw: Any?) -> SymbolFilter {
        var filter = SymbolFilter()
        guard let rows = raw as? [[String: Any]] else { return filter }
        for row in rows {
            switch row["filterType"] as? String {
            case "PRICE_FILTER":
                filter.tickSize = Double(row["tickSize"] as? String ?? "") ?? 0
            case "LOT_SIZE":
                filter.stepSize = Double(row["stepSize"] as? String ?? "") ?? 0
                filter.minQty = Double(row["minQty"] as? String ?? "") ?? 0
            case "MIN_NOTIONAL", "NOTIONAL":
                let value = Double(row["minNotional"] as? String ?? "")
                    ?? Double(row["notional"] as? String ?? "") ?? 0
                if value > 0 { filter.minNotional = value }
            default:
                break
            }
        }
        return filter
    }
}
