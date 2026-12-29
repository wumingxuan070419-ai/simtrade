import Foundation
import SwiftUI

struct CoinAliasEntry: Codable {
    var symbol: String
    var base: String
    var zh: String
    var en: String
    var pinyin: String
    var initials: String
    var aliases: [String]
    var stock: Bool
}

/// 内置别名表（coin_aliases.json，逐个核对币安 exchangeInfo 全部
/// TRADING+USDT 交易对；有通用中文名的收录，没有的 zh 为空不编造）。
enum CoinAlias {
    static let entries: [CoinAliasEntry] = {
        if let url = Bundle.main.url(forResource: "coin_aliases", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([CoinAliasEntry].self, from: data),
           !decoded.isEmpty {
            return decoded
        }
        guard let data = Data(base64Encoded: CoinAliasData.base64),
              let decoded = try? JSONDecoder().decode([CoinAliasEntry].self, from: data)
        else { return [] }
        return decoded
    }()
    static let bySymbol: [String: CoinAliasEntry] = {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.symbol, $0) })
    }()
    static let stableBases: Set<String> = [
        "USDC", "USD1", "FDUSD", "DAI", "TUSD", "USDP", "USDE", "USDS",
        "USTC", "RLUSD", "BFUSD", "EUR", "EURI", "XUSD", "RWUSD", "KGST", "U",
    ]

    static func entry(_ symbol: String) -> CoinAliasEntry? {
        // 1000PEPEUSDT 这类单位合约回退到 PEPEUSDT 的别名条目。
        bySymbol[symbol]
            ?? bySymbol[CoinInfoStore.lookupBase(of: symbol) + "USDT"]
    }
    static func isStock(_ symbol: String) -> Bool { entry(symbol)?.stock ?? false }
    static func isStable(_ symbol: String) -> Bool {
        stableBases.contains(CoinInfoStore.base(of: symbol))
    }
    /// 显示名：自定义中文名 > 通用中文名 > 代码。
    /// v1.8.0：生硬直译名已从 zh 清掉（保留在 aliases 里供搜索），
    /// 没有通用叫法的只显示代码，不再拿英文名凑数。
    static func displayName(_ symbol: String, custom: [String: String]) -> String {
        if let name = custom[symbol], !name.isEmpty { return name }
        // 跟随系统语言：中文系统中文名，英文系统英文名
        if CoinInfoStore.isChineseSystem {
            if let e = entry(symbol), !e.zh.isEmpty { return e.zh }
        } else if let e = entry(symbol), !e.en.isEmpty {
            return e.en
        }
        return CoinInfoStore.base(of: symbol)
    }

    /// 搜索评分：0 不匹配，数值越大越靠前。完全匹配最高。
    static func score(symbol: String, query: String, custom: [String: String]) -> Int {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return 1 }
        let base = CoinInfoStore.base(of: symbol).lowercased()
        let e = entry(symbol)
        var fields: [String] = [base, symbol.lowercased()]
        if let e {
            fields += [e.zh.lowercased(), e.en.lowercased(), e.pinyin, e.initials]
            fields += e.aliases.map { $0.lowercased() }
        }
        if let name = custom[symbol], !name.isEmpty { fields.append(name.lowercased()) }
        var best = 0
        for field in fields where !field.isEmpty {
            if field == q { best = max(best, 100) }
            else if field.hasPrefix(q) { best = max(best, 60) }
            else if field.contains(q) { best = max(best, 30) }
        }
        return best
    }

    static func matches(symbol: String, query: String, custom: [String: String]) -> Bool {
        query.isEmpty || score(symbol: symbol, query: query, custom: custom) > 0
    }

    /// 搜索排序：完全匹配最前，其余按成交额。
    static func sortForSearch(_ tickers: [Ticker], query: String,
                              custom: [String: String]) -> [Ticker] {
        tickers.sorted { a, b in
            let sa = score(symbol: a.symbol, query: query, custom: custom)
            let sb = score(symbol: b.symbol, query: query, custom: custom)
            if sa != sb { return sa > sb }
            return a.quoteVolume > b.quoteVolume
        }
    }
}

/// 币种名两行：第一行代码（不截断），第二行通用中文名（没有就不显示）。
struct CoinNameLabel: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @EnvironmentObject var coinInfo: CoinInfoStore
    var symbol: String
    var font: Font = UI.bodyBold
    var body: some View {
        let base = CoinInfoStore.base(of: symbol)
        // 名字别漏：自定义 > 中文名 > CoinGecko 英文名 > 代码。
        let aliasName = CoinAlias.displayName(
            symbol, custom: appStore.current?.customNames ?? [:])
        let name = aliasName != base ? aliasName
            : (coinInfo.englishName(symbol: symbol) ?? base)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text("\(base)/USDT").font(font)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                if market.isPerpOnly(symbol) {
                    Text("永续").font(.caption2.bold()).foregroundStyle(Theme.gold)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Theme.gold.opacity(0.16), in: Capsule())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                if CoinAlias.isStock(symbol) {
                    Text("股票代币").font(.caption2.bold()).foregroundStyle(.cyan)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.cyan.opacity(0.14), in: Capsule())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            if name != base {
                Text(name).font(UI.small).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }
}

final class CoinAliasBundleMarker {}
