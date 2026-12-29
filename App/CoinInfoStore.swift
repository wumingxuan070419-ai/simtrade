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
    var descriptionTranslated: Bool? = nil // true=无系统语言版，机器翻译兜底
    var descriptionLanguage: String? = nil // 简介语言，跟随手机系统语言
    var descriptionNeedsTranslation: Bool? = nil // 仅解析时用，缓存前清掉
    var iconURL: String? = nil // 详情接口带回的头像，缓存前清掉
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
    private var urgentPending = 0 // 正在看的币插队中：全市场后台补缺全部让路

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

    /// 手机系统语言：中文系统取中文简介，英文系统取英文简介，
    /// 其他语言取对应语言版，没有就翻译兜底。
    nonisolated static var systemLanguage: String {
        let preferred = Locale.preferredLanguages.first ?? "en"
        let code = preferred.split(separator: "-").first.map(String.init) ?? "en"
        return code.lowercased()
    }
    nonisolated static var isChineseSystem: Bool { systemLanguage == "zh" }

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
        urgentPending = 0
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
    private func searchCoin(base: String, urgent: Bool = false) async -> Bool {
        let query = base.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? base
        guard let url = URL(string:
            "https://api.coingecko.com/api/v3/search?query=\(query)"),
              let data = await fetchQueued(url, urgent: urgent),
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

    /// 打开详情时取简介：当前币插队，不排在全市场补缺后面。
    /// 简介跟随手机系统语言：中文系统中文、英文系统英文，
    /// 没有对应语言版就翻译兜底并标明。
    func requestInfo(symbol: String) {
        let base = Self.lookupBase(of: symbol)
        if let cached = infos[base], !cached.description.isEmpty,
           (cached.descriptionLanguage ?? Self.inferredLanguage(cached.description))
            == Self.systemLanguage { return }
        if infoRequested.contains(base) { return }
        infoRequested.insert(base)
        loadingInfo.insert(base)
        urgentPending += 1 // 同步占位，后台请求立刻让路
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.loadInfoUrgent(base: base)
            self.urgentPending = max(0, self.urgentPending - 1)
        }
    }

    private func loadInfoUrgent(base: String) async {
        // 头像/名字/id 缺哪个先补哪个：直接 search 当前币，
        // 不等 markets 八页翻完、不等全市场逐个补缺。
        if cache.ids[base] == nil || icons[base] == nil || names[base] == nil {
            await searchCoin(base: base, urgent: true)
        }
        let id = cache.ids[base] ?? base.lowercased()
        var parsedInfo: CoinInfo? = nil
        if cache.ids[base] != nil {
            let urlString = "https://api.coingecko.com/api/v3/coins/\(id)?localization=true&tickers=false&market_data=true&community_data=false&developer_data=false&sparkline=false"
            if let url = URL(string: urlString),
               let data = await fetchQueued(url, urgent: true) {
                parsedInfo = Self.parseCoin(data: data, fallbackID: id,
                                      language: Self.systemLanguage)
            }
        }
        if parsedInfo == nil {
            parsedInfo = CoinInfo(id: id, name: names[base] ?? base,
                            description: "", marketCap: nil,
                            circulatingSupply: nil, totalSupply: nil,
                            homepage: nil)
        }
        var info: CoinInfo = parsedInfo!
        // 多源兜底（v2.3.3）：CoinGecko 简介为空的币很多
        // （MAGMA 全语言为空），依次换 CoinMarketCap、CoinPaprika、
        // 官网 meta 描述，全部币简介完整，不再「暂无简介」。
        if info.description.isEmpty {
            if let fallback = await Self.fallbackDescription(
                base: base, name: info.name, coinGeckoID: id,
                homepage: info.homepage) {
                info.description = fallback
                info.descriptionNeedsTranslation =
                    Self.systemLanguage != "en" ? true : nil
            }
        }
        if info.descriptionNeedsTranslation == true {
            let from = Self.isChineseSystem ? "en" : "zh-CN"
            let to = Self.isChineseSystem ? "zh-CN" : Self.systemLanguage
            if let translated = await Self.translate(
                info.description, from: from, to: to) {
                info.description = translated
                info.descriptionTranslated = true
            } else {
                // 翻译失败绝不清空成「暂无简介」：先显示原文简介，
                // 语言标成原文语言，下次打开自动重试翻译。
                info.descriptionTranslated = nil
                info.descriptionLanguage = Self.isChineseSystem ? "en" : "zh"
            }
        }
        if info.descriptionLanguage == nil {
            info.descriptionLanguage = Self.systemLanguage
        }
        info.descriptionNeedsTranslation = nil
        if let icon = info.iconURL, !icon.isEmpty, icons[base] == nil {
            cache.icons[base] = icon
            icons[base] = icon
        }
        info.iconURL = nil
        cache.infos[base] = info
        infos[base] = info
        if cache.names == nil { cache.names = [:] }
        cache.names?[base] = info.name
        names[base] = info.name
        loadingInfo.remove(base)
        if info.description.isEmpty
            || info.descriptionLanguage != Self.systemLanguage {
            infoRequested.remove(base) // 没翻成下次打开重试
        }
        saveCache()
    }


    // MARK: - 简介多源兜底（CoinGecko 为空时）

    nonisolated static func slugify(_ name: String) -> String {
        name.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-",
                                  options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    nonisolated static func parseCMCDescription(data: Data,
                                                base: String) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any],
              let payload = root["data"] as? [String: Any],
              (payload["symbol"] as? String)?.uppercased() == base,
              let desc = payload["description"] as? String else { return nil }
        let cleaned = stripHTML(desc)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    nonisolated static func parsePaprikaCoinID(data: Data,
                                               base: String) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any],
              let currencies = root["currencies"] as? [[String: Any]]
        else { return nil }
        let exact = currencies.filter {
            ($0["symbol"] as? String)?.uppercased() == base
        }
        let best = exact.min(by: { a, b in
            let ra = (a["rank"] as? NSNumber)?.intValue ?? Int.max
            let rb = (b["rank"] as? NSNumber)?.intValue ?? Int.max
            return (ra == 0 ? Int.max : ra) < (rb == 0 ? Int.max : rb)
        })
        return best?["id"] as? String
    }

    nonisolated static func parsePaprikaDescription(data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any],
              let desc = root["description"] as? String else { return nil }
        let cleaned = stripHTML(desc)
            .replacingOccurrences(of: "Source: CoinPaprika.com", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    nonisolated static func parseMetaDescription(html: String) -> String? {
        for pattern in [
            "<meta[^>]+(?:name|property)=[\"'](?:description|og:description)[\"'][^>]*content=[\"']([^\"']+)",
            "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]*(?:name|property)=[\"'](?:description|og:description)[\"']"
        ] {
            if let regex = try? NSRegularExpression(
                pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(
                in: html, range: NSRange(html.startIndex..., in: html)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: html) {
                let text = stripHTML(String(html[range]))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if text.count >= 20 { return text }
            }
        }
        return nil
    }

    nonisolated private static func fetchData(_ urlString: String) async -> Data? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    nonisolated static func fallbackDescription(
        base: String, name: String, coinGeckoID: String,
        homepage: String?) async -> String? {
        // 1) CoinMarketCap：slug 多与 CoinGecko id 相同，再试名字 slug
        var slugs: [String] = []
        for slug in [coinGeckoID, slugify(name)] where !slug.isEmpty
            && !slugs.contains(slug) { slugs.append(slug) }
        for slug in slugs {
            if let data = await fetchData(
                "https://api.coinmarketcap.com/data-api/v3/cryptocurrency/detail?slug=\(slug)"),
               let desc = parseCMCDescription(data: data, base: base) {
                return desc
            }
        }
        // 2) CoinPaprika：按代码精确匹配市值最高者
        if let data = await fetchData(
            "https://api.coinpaprika.com/v1/search?q=\(base)&c=currencies"),
           let paprikaID = parsePaprikaCoinID(data: data, base: base),
           let coinData = await fetchData(
            "https://api.coinpaprika.com/v1/coins/\(paprikaID)"),
           let desc = parsePaprikaDescription(data: coinData) {
            return desc
        }
        // 3) 官网 meta 描述
        if let homepage, !homepage.isEmpty,
           let data = await fetchData(homepage),
           let html = String(data: data, encoding: .utf8),
           let desc = parseMetaDescription(html: html) {
            return desc
        }
        return nil
    }

    /// 简介是否已是纯中文（有汉字、没有英文字母）。
    nonisolated static func isChineseOnly(_ text: String) -> Bool {
        var hasHan = false
        for scalar in text.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value) { hasHan = true }
            if (65...90).contains(scalar.value)
                || (97...122).contains(scalar.value) { return false }
        }
        return hasHan
    }

    /// 去掉链接和残留英文字母，保证简介里一个英文不留。
    nonisolated static func chineseOnly(_ text: String) -> String {
        var cleaned = text
        for pattern in ["https?://\\S+", "www\\.\\S+", "\\S+@\\S+"] {
            cleaned = cleaned.replacingOccurrences(
                of: pattern, with: "", options: .regularExpression)
        }
        cleaned = cleaned.replacingOccurrences(
            of: "[A-Za-z]+", with: "", options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(
            of: "[ \\t]{2,}", with: " ", options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(
            of: "\\s+([，。；：、！？）])", with: "$1",
            options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(
            of: "([（])\\s+", with: "$1", options: .regularExpression)
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 推断老缓存简介语言（没有语言字段时）。
    nonisolated static func inferredLanguage(_ text: String) -> String {
        isChineseOnly(text) ? "zh" : "en"
    }

    /// 无系统语言版时翻译简介（免 Key 翻译接口，分句分段）。
    /// 任一段失败就整体放弃，绝不串语言显示。
    nonisolated static func translate(_ text: String, from: String,
                                      to: String) async -> String? {
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return nil }
        var chunks: [String] = []
        var current = ""
        for sentence in source.split(separator: ".", omittingEmptySubsequences: false) {
            let piece = String(sentence)
            if current.count + piece.count > 420, !current.isEmpty {
                chunks.append(current)
                current = piece
            } else {
                current += (current.isEmpty ? "" : ".") + piece
            }
        }
        if !current.isEmpty { chunks.append(current) }
        var parts: [String] = []
        for chunk in chunks.prefix(8) {
            var components = URLComponents(
                string: "https://api.mymemory.translated.net/get")
            components?.queryItems = [
                URLQueryItem(name: "q", value: chunk),
                URLQueryItem(name: "langpair", value: "\(from)|\(to)"),
            ]
            guard let url = components?.url else { return nil }
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data)
                    as? [String: Any],
                  let responseData = root["responseData"] as? [String: Any],
                  let translated = responseData["translatedText"] as? String,
                  !translated.uppercased().contains("MYMEMORY WARNING"),
                  !translated.uppercased().contains("QUERY LENGTH LIMIT")
            else {
                // MyMemory 免费额度用完时换 Lingva 备用源，别让简介变空
                if let backup = await Self.translateLingva(
                    chunk, from: from, to: to) {
                    parts.append(backup)
                    continue
                }
                return nil
            }
            parts.append(translated)
        }
        let joined = parts.joined(separator: to.hasPrefix("zh") ? "" : " ")
        if to.hasPrefix("zh") {
            let result = chineseOnly(joined)
            return isChineseOnly(result) ? result : nil
        }
        // 英文/其他语言：清掉残留汉字，保证不串中文
        let result = joined.replacingOccurrences(
            of: "[\\u4E00-\\u9FFF]+", with: "",
            options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : result
    }

    nonisolated static func translateLingva(_ text: String, from: String,
                                            to: String) async -> String? {
        let src = from.hasPrefix("zh") ? "zh" : from
        let dst = to.hasPrefix("zh") ? "zh" : to
        let encoded = text.addingPercentEncoding(
            withAllowedCharacters: .urlPathAllowed) ?? text
        for host in ["lingva.ml", "translate.igna.wtf",
                     "lingva.thedaviddelta.com"] {
            guard let url = URL(string:
                "https://\(host)/api/v1/\(src)/\(dst)/\(encoded)") else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data)
                    as? [String: Any],
                  let translated = root["translation"] as? String,
                  !translated.isEmpty else { continue }
            return translated
        }
        return nil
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
    private func fetchQueued(_ url: URL, urgent: Bool = false) async -> Data? {
        for attempt in 0..<3 {
            // 当前币插队：后台请求等它取完简介/头像/名字再继续，
            // 只等限流间隔，不排全市场补缺的队。
            while true {
                if !urgent && urgentPending > 0 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    continue
                }
                if let last = lastRequestAt {
                    let wait = 12 - Date().timeIntervalSince(last)
                    if wait > 0 {
                        let nap = urgent ? wait : min(wait, 0.5)
                        try? await Task.sleep(
                            nanoseconds: UInt64(nap * 1_000_000_000))
                        continue
                    }
                }
                break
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

    nonisolated static func parseCoin(data: Data, fallbackID: String,
                                      language: String = "zh") -> CoinInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let name = root["name"] as? String ?? fallbackID
        var description = ""
        var needsTranslation = false
        if let desc = root["description"] as? [String: Any] {
            let zh = stripHTML((desc["zh"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines))
            let en = stripHTML((desc["en"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines))
            let local = language == "zh" ? zh
                : stripHTML((desc[language] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines))
            if language == "zh" {
                if !chineseOnly(zh).isEmpty && zh.contains(where: { $0.isLetter }) {
                    description = chineseOnly(zh) // 中文系统：中文版，残留英文清掉
                } else if !en.isEmpty {
                    description = en
                    needsTranslation = true
                }
            } else if !local.isEmpty {
                description = local // 英文/其他系统：对应语言版
            } else if !en.isEmpty && language != "en" {
                description = en
                needsTranslation = true
            } else if !zh.isEmpty {
                description = zh
                needsTranslation = true
            }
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
        var icon: String? = nil
        if let image = root["image"] as? [String: Any] {
            icon = (image["large"] as? String)
                ?? (image["small"] as? String)
                ?? (image["thumb"] as? String)
        }
        return CoinInfo(id: root["id"] as? String ?? fallbackID,
                        name: name,
                        description: description,
                        marketCap: marketCap,
                        circulatingSupply: circulating,
                        totalSupply: total,
                        homepage: homepage,
                        descriptionTranslated: nil,
                        descriptionNeedsTranslation: needsTranslation,
                        iconURL: icon)
    }

    nonisolated private static func stripHTML(_ text: String) -> String {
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
            // 缓存简介语言与系统不一致不许闪现：清掉描述，打开时按系统语言重取
            for (base, info) in cache.infos where !info.description.isEmpty {
                let lang = info.descriptionLanguage
                    ?? Self.inferredLanguage(info.description)
                if lang != Self.systemLanguage {
                    // 不清空：先显示已有简介，打开时重试翻译成系统语言
                    cache.infos[base]?.descriptionLanguage = lang
                } else if lang == "zh" {
                    cache.infos[base]?.description =
                        Self.chineseOnly(info.description)
                }
            }
            infos = cache.infos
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
            AsyncImage(url: url, transaction: Transaction(
                animation: .spring(response: 0.45, dampingFraction: 0.75))) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    placeholder(base)
                        .transition(.opacity)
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
