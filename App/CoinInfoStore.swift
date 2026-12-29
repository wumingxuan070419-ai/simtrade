import Foundation
import SwiftUI

struct CoinInfo: Codable, Equatable {
    var id: String
    var name: String
    var description: String
    var marketCap: Double?
    var circulatingSupply: Double?
    var totalSupply: Double?
    var homepage: String?
}

private struct CoinCache: Codable {
    var icons: [String: String] = [:]      // base(大写) -> 图标 URL
    var ids: [String: String] = [:]        // base(大写) -> CoinGecko id
    var names: [String: String]? = nil    // base(大写) -> CoinGecko 英文名（老缓存没有）
    var infos: [String: CoinInfo] = [:]    // base(大写) -> 简介
    var marketsPagesFetched: Int = 0
    var marketsComplete: Bool = false
}

/// CoinGecko 免 Key 接口：限流很严（约 5 次/分钟）。
/// 所有请求串行排队、间隔至少 12 秒、429 延后 60 秒重试、
/// 结果永久缓存到 App 沙盒（禁备份），有缓存不重复请求。
@MainActor
final class CoinInfoStore: ObservableObject {
    static let shared = CoinInfoStore()
    @Published private(set) var icons: [String: String] = [:]
    @Published private(set) var names: [String: String] = [:]
    @Published private(set) var infos: [String: CoinInfo] = [:]
    @Published private(set) var loadingInfo: Set<String> = []

    private var cache = CoinCache()
    private var queue: Task<Void, Never>? = nil
    private var lastRequestAt: Date? = nil
    private var infoRequested: Set<String> = []
    private var coverageRequested: Set<String> = []
    private var started = false

    private var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("SimTrade", isDirectory: true)
    }
    private var cacheFile: URL { directory.appendingPathComponent("coingecko-cache.json") }

    init() { loadCache() }

    nonisolated static func base(of symbol: String) -> String {
        symbol.hasSuffix("USDT") ? String(symbol.dropLast(4)) : symbol
    }

    /// 查图标/名字/简介用的 base：1000PEPE 这类单位合约去掉数量前缀，
    /// 用 PEPE 的头像和简介（币本身是同一个）。
    nonisolated static func lookupBase(of symbol: String) -> String {
        let base = base(of: symbol)
        for prefix in ["1000000", "10000", "1000"] where base.hasPrefix(prefix) {
            let rest = String(base.dropFirst(prefix.count))
            if let first = rest.first, first.isLetter { return rest }
        }
        return base
    }

    func iconURL(symbol: String) -> URL? {
        guard let s = icons[Self.lookupBase(of: symbol)] else { return nil }
        return URL(string: s)
    }

    /// CoinGecko 英文名（简介拉到后用简介里的名字）。
    func englishName(symbol: String) -> String? {
        let base = Self.lookupBase(of: symbol)
        return infos[base]?.name ?? names[base]
    }

    /// 清除图片缓存：图标/简介缓存全清，下次自动重新排队拉取。
    func clearCache() {
        cache = CoinCache()
        icons = [:]
        names = [:]
        infos = [:]
        infoRequested = []
        coverageRequested = []
        try? FileManager.default.removeItem(at: cacheFile)
        URLCache.shared.removeAllCachedResponses()
        started = false
        start()
    }

    func start() {
        guard !started else { return }
        started = true
        // 老缓存没有英文名：重翻 markets 页补名字/图标（已有 id 不覆盖）。
        if (cache.names ?? [:]).isEmpty && cache.marketsComplete {
            cache.marketsPagesFetched = 0
            cache.marketsComplete = false
        }
        if !cache.marketsComplete {
            enqueue { [weak self] in await self?.fetchMarketsPages() }
        }
    }

    /// 全部币头像/名字别漏：名单里缺图标或名字的，排队逐个去
    /// CoinGecko search 补（串行限流、结果永久缓存）。简介在打开
    /// 详情时按需拉，requestInfo 里同样有 search 兜底。
    func ensureCoverage(symbols: [String]) {
        start()
        var missing: [String] = []
        for symbol in symbols {
            let base = Self.lookupBase(of: symbol)
            guard icons[base] == nil || names[base] == nil,
                  !coverageRequested.contains(base) else { continue }
            coverageRequested.insert(base)
            missing.append(base)
        }
        guard !missing.isEmpty else { return }
        enqueue { [weak self] in
            await self?.fillCoverage(bases: missing.sorted())
        }
    }

    private func fillCoverage(bases: [String]) async {
        if !cache.marketsComplete {
            await fetchMarketsPages()
        }
        var remaining = bases.filter { icons[$0] == nil || names[$0] == nil }
        while let base = remaining.first {
            // 用户正在看简介时先让路：把剩下的重新排到简介请求后面。
            if !loadingInfo.isEmpty {
                let rest = remaining
                enqueue { [weak self] in await self?.fillCoverage(bases: rest) }
                return
            }
            remaining.removeFirst()
            if cache.ids[base] == nil || icons[base] == nil || names[base] == nil {
                await searchCoin(base: base)
            }
        }
    }

    /// markets 前 2000 里没有的币（永续独有小币等），用 search 找：
    /// 代码完全匹配里市值排名最高的那个，填 id/图标/英文名。
    @discardableResult
    private func searchCoin(base: String) async -> Bool {
        let query = base.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? base
        guard let url = URL(string:
            "https://api.coingecko.com/api/v3/search?query=\(query)"),
              let data = await fetchQueued(url),
              let root = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any],
              let coins = root["coins"] as? [[String: Any]] else { return false }
        let exact = coins.filter {
            ($0["symbol"] as? String)?.uppercased() == base
        }
        guard let best = exact.min(by: { a, b in
            let ra = (a["market_cap_rank"] as? NSNumber)?.intValue ?? Int.max
            let rb = (b["market_cap_rank"] as? NSNumber)?.intValue ?? Int.max
            return ra < rb
        }), let id = best["id"] as? String else { return false }
        if cache.ids[base] == nil { cache.ids[base] = id }
        if let image = (best["large"] as? String) ?? (best["thumb"] as? String),
           !image.isEmpty, cache.icons[base] == nil {
            cache.icons[base] = image
            icons[base] = image
        }
        if let name = best["name"] as? String, !name.isEmpty {
            if cache.names == nil { cache.names = [:] }
            cache.names?[base] = name
            names[base] = name
        }
        saveCache()
        return true
    }

    /// 打开详情时取简介（有缓存直接用）。
    func requestInfo(symbol: String) {
        let base = Self.lookupBase(of: symbol)
        if infos[base] != nil || infoRequested.contains(base) { return }
        infoRequested.insert(base)
        loadingInfo.insert(base)
        enqueue { [weak self] in
            guard let self else { return }
            // id 还没匹配到时，先等 markets 翻页补齐再试
            if self.cache.ids[base] == nil && !self.cache.marketsComplete {
                await self.fetchMarketsPages()
            }
            if self.cache.ids[base] == nil {
                await self.searchCoin(base: base)
            }
            guard let id = self.cache.ids[base] else {
                self.loadingInfo.remove(base)
                self.infoRequested.remove(base) // 没找到允许下次重试
                return
            }
            let urlString = "https://api.coingecko.com/api/v3/coins/\(id)?localization=true"
            guard let url = URL(string: urlString),
                  let data = await self.fetchQueued(url),
                  let info = Self.parseCoin(data: data, fallbackID: id) else {
                self.loadingInfo.remove(base)
                self.infoRequested.remove(base) // 失败允许下次重试
                return
            }
            self.cache.infos[base] = info
            self.infos[base] = info
            if self.cache.names == nil { self.cache.names = [:] }
            self.cache.names?[base] = info.name
            self.names[base] = info.name
            self.loadingInfo.remove(base)
            self.saveCache()
        }
    }

    // MARK: - 串行队列 + 限流

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = queue
        queue = Task { @MainActor in
            await previous?.value
            await work()
        }
    }

    /// 真正发请求：保证与上次请求间隔 >= 12 秒；429 延后 60 秒重试（最多 3 次）。
    private func fetchQueued(_ url: URL) async -> Data? {
        for attempt in 0..<3 {
            if let last = lastRequestAt {
                let wait = 12 - Date().timeIntervalSince(last)
                if wait > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                }
            }
            lastRequestAt = Date()
            var request = URLRequest(url: url)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else { return nil }
                if http.statusCode == 429 {
                    if attempt < 2 {
                        try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
                        continue
                    }
                    return nil
                }
                guard http.statusCode == 200 else { return nil }
                return data
            } catch {
                return nil
            }
        }
        return nil
    }

    private func fetchMarketsPages() async {
        // 每页 250 个、按市值排序；同 symbol 先到（市值大）先得。
        // 最多翻 8 页（2000 个币）足够覆盖币安 USDT 交易对。
        while !cache.marketsComplete && cache.marketsPagesFetched < 8 {
            let page = cache.marketsPagesFetched + 1
            let urlString = "https://api.coingecko.com/api/v3/coins/markets?vs_currency=usd&per_page=250&page=\(page)&order=market_cap_desc"
            guard let url = URL(string: urlString),
                  let data = await fetchQueued(url),
                  let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                return // 失败不阻塞，下次启动再续
            }
            if rows.isEmpty {
                cache.marketsComplete = true
                saveCache()
                return
            }
            for row in rows {
                guard let id = row["id"] as? String,
                      let symbol = row["symbol"] as? String else { continue }
                let base = symbol.uppercased()
                if cache.ids[base] == nil {
                    cache.ids[base] = id
                }
                if cache.icons[base] == nil,
                   let image = row["image"] as? String, !image.isEmpty {
                    cache.icons[base] = image
                }
                if let name = row["name"] as? String, !name.isEmpty,
                   cache.names?[base] == nil {
                    if cache.names == nil { cache.names = [:] }
                    cache.names?[base] = name
                }
            }
            cache.marketsPagesFetched = page
            if rows.count < 250 { cache.marketsComplete = true }
            icons = cache.icons
            names = cache.names ?? [:]
            saveCache()
        }
        if cache.marketsPagesFetched >= 8 {
            cache.marketsComplete = true
            saveCache()
        }
    }

    private static func parseCoin(data: Data, fallbackID: String) -> CoinInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let name = root["name"] as? String ?? fallbackID
        var description = ""
        if let desc = root["description"] as? [String: Any] {
            let zh = (desc["zh"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let en = (desc["en"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            description = stripHTML(zh.isEmpty ? en : zh)
        }
        var marketCap: Double? = nil
        var circulating: Double? = nil
        var total: Double? = nil
        if let md = root["market_data"] as? [String: Any] {
            if let mc = md["market_cap"] as? [String: Any] {
                marketCap = (mc["usd"] as? NSNumber)?.doubleValue
            }
            circulating = (md["circulating_supply"] as? NSNumber)?.doubleValue
            total = (md["total_supply"] as? NSNumber)?.doubleValue
        }
        var homepage: String? = nil
        if let links = root["links"] as? [String: Any],
           let pages = links["homepage"] as? [String] {
            homepage = pages.first { !$0.isEmpty }
        }
        return CoinInfo(id: root["id"] as? String ?? fallbackID,
                        name: name,
                        description: description,
                        marketCap: marketCap,
                        circulatingSupply: circulating,
                        totalSupply: total,
                        homepage: homepage)
    }

    private static func stripHTML(_ text: String) -> String {
        var result = ""
        var inTag = false
        for ch in text {
            if ch == "<" { inTag = true }
            else if ch == ">" { inTag = false }
            else if !inTag { result.append(ch) }
        }
        return result
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 本地永久缓存（沙盒 + 禁备份）

    private func loadCache() {
        if let data = try? Data(contentsOf: cacheFile),
           let decoded = try? JSONDecoder().decode(CoinCache.self, from: data) {
            cache = decoded
            icons = decoded.icons
            names = decoded.names ?? [:]
            infos = decoded.infos
        }
    }

    private func saveCache() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(cache) {
            try? data.write(to: cacheFile, options: .atomic)
            var u = cacheFile
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? u.setResourceValues(values)
        }
    }
}

/// 币种图标：有 CoinGecko 图标显示图片，没有显示首字母圆形占位。
struct CoinIconView: View {
    @EnvironmentObject var coinInfo: CoinInfoStore
    var symbol: String
    var size: CGFloat = 32

    var body: some View {
        let base = CoinInfoStore.lookupBase(of: symbol)
        if let url = coinInfo.iconURL(symbol: symbol) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                } else {
                    placeholder(base)
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        } else {
            placeholder(base)
                .frame(width: size, height: size)
        }
    }

    private func placeholder(_ base: String) -> some View {
        ZStack {
            Circle().fill(Color.cyan.opacity(0.18))
            Text(String(base.prefix(1)))
                .font(.system(size: size * 0.45, weight: .bold))
                .foregroundStyle(.cyan)
        }
    }
}
