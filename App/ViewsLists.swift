import SwiftUI

// MARK: - 排行榜 / 选择交易对共用紧凑行与冻结排序

enum RankTab: String, CaseIterable {
    case favorites = "自选"
    case all = "全部"
    case gainers = "涨幅榜"
    case losers = "跌幅榜"
    case volume = "成交额榜"
}

/// 紧凑行：图标、币种、24h成交额、最新价、涨跌幅。
struct CompactTickerRow: View {
    @EnvironmentObject var appStore: AppStore
    var ticker: Ticker
    var body: some View {
        HStack(spacing: 8) {
            CoinIconView(symbol: ticker.symbol, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                CoinNameLabel(symbol: ticker.symbol,
                              font: .system(size: 13, weight: .semibold))
                Text("24h额 \(Fmt.compact(ticker.quoteVolume))")
                    .font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text(Fmt.price(ticker.price))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                Text(Fmt.pct(ticker.changePercent))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.changeColor(
                        ticker.changePercent, redUp: appStore.current?.redUp ?? true))
                    .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 10)
        .contentShape(Rectangle())
    }
}

struct RankTabBar: View {
    var tabs: [RankTab]
    @Binding var selected: RankTab
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(tabs, id: \.self) { tab in
                    Button {
                        selected = tab
                        Haptics.tap()
                    } label: {
                        VStack(spacing: 3) {
                            Text(tab.rawValue)
                                .font(.system(size: 13,
                                              weight: selected == tab ? .bold : .regular))
                                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            Rectangle()
                                .fill(selected == tab ? Color.cyan : Color.clear)
                                .frame(height: 2)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(selected == tab ? Color.primary : Color.secondary)
                }
            }
            .padding(.horizontal, 2)
        }
    }
}

/// 排序冻结的币种列表：数值每秒更新，手指滑动时不重新排序，
/// 停下后每 10 秒刷新一次顺序。懒加载。
struct FrozenRankList: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    var tab: RankTab
    var search: String
    var onPick: (String) -> Void
    @State private var ordered: [String] = []
    @State private var scrolling = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(ordered, id: \.self) { symbol in
                    if let ticker = market.tickers[symbol] {
                        Button { onPick(symbol) } label: {
                            CompactTickerRow(ticker: ticker)
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 44)
                    }
                }
                if ordered.isEmpty {
                    Text(market.tickers.isEmpty ? "等行情连接…"
                         : (tab == .favorites && search.isEmpty ? "还没有自选" : "没搜到这个币"))
                        .font(UI.small).foregroundStyle(.secondary)
                        .padding(.top, 36)
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 120)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 10)
                .onChanged { _ in scrolling = true }
                .onEnded { _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        scrolling = false
                    }
                }
        )
        .onAppear { refreshOrder() }
        .onChange(of: tab) { _, _ in refreshOrder() }
        .onChange(of: search) { _, _ in refreshOrder() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if !scrolling { refreshOrder() }
            }
        }
    }

    private func refreshOrder() {
        var list = Array(market.tickers.values)
        if tab == .favorites {
            let favs = Set(appStore.current?.favorites ?? [])
            list = list.filter { favs.contains($0.symbol) }
        }
        let custom = appStore.current?.customNames ?? [:]
        if !search.isEmpty {
            list = list.filter { CoinAlias.matches(symbol: $0.symbol, query: search, custom: custom) }
            ordered = CoinAlias.sortForSearch(list, query: search, custom: custom).map { $0.symbol }
            return
        }
        if tab == .favorites {
            let order = appStore.current?.favorites ?? []
            let bySymbol = Dictionary(uniqueKeysWithValues: list.map { ($0.symbol, $0) })
            ordered = order.compactMap { bySymbol[$0]?.symbol }
            return
        }
        switch tab {
        case .gainers:
            list.sort { $0.changePercent > $1.changePercent }
        case .losers:
            list.sort { $0.changePercent < $1.changePercent }
        case .favorites, .all, .volume:
            list.sort { $0.quoteVolume > $1.quoteVolume }
        }
        ordered = list.map { $0.symbol }
    }
}

struct SearchField: View {
    @Binding var text: String
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13)).foregroundStyle(.secondary)
            TextField("搜中文/拼音/代码，如 比特币、btc、大饼", text: $text)
                .font(.system(size: 13))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color.primary.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 9))
    }
}

// MARK: - 完整排行榜页

struct RankingView: View {
    @EnvironmentObject var market: MarketStore
    @Binding var tab: Int
    @State private var rankTab: RankTab
    @State private var search = ""

    init(tab: Binding<Int>, initial: RankTab) {
        _tab = tab
        _rankTab = State(initialValue: initial)
    }

    var body: some View {
        VStack(spacing: 8) {
            SearchField(text: $search)
            RankTabBar(tabs: [.gainers, .losers, .volume], selected: $rankTab)
            FrozenRankList(tab: rankTab, search: search) { symbol in
                market.setDetailSymbol(symbol)
                tab = 2
            }
            .refreshable {
                market.reconnectNow()
                await market.loadTradingSymbols()
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .navigationTitle("排行榜")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 选择交易对（现货和合约共用）

struct SymbolPickerView: View {
    @EnvironmentObject var market: MarketStore
    @State private var search = ""
    @State private var rankTab: RankTab = .all
    var onPick: (String) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                SearchField(text: $search)
                RankTabBar(tabs: [.favorites, .all, .gainers, .losers, .volume],
                           selected: $rankTab)
                FrozenRankList(tab: rankTab, search: search, onPick: onPick)
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .navigationTitle("选择交易对")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.large])
    }
}
