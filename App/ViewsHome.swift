import SwiftUI

// MARK: - 虚拟登录

struct AuthView: View {
    @EnvironmentObject var appStore: AppStore
    @Environment(\.colorScheme) private var colorScheme
    private var dark: Bool { colorScheme == .dark }
    private var fg: Color { dark ? .white : Color(red: 0.04, green: 0.12, blue: 0.28) }
    @State private var isRegister = false
    @State private var username = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var error: String? = nil
    @FocusState private var focused: Int?

    var body: some View {
        ZStack {
            LinearGradient(colors: dark
                               ? [Color(red: 0.02, green: 0.05, blue: 0.12),
                                  Color(red: 0.05, green: 0.10, blue: 0.22)]
                               : [Color(red: 0.92, green: 0.96, blue: 1.0),
                                  Color(red: 0.99, green: 1.0, blue: 1.0)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            RadialGradient(colors: [Theme.cyan.opacity(dark ? 0.20 : 0.16), .clear],
                           center: .top, startRadius: 0, endRadius: 380)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    Spacer(minLength: 36)
                    Image(systemName: "water.waves")
                        .font(.system(size: 46))
                        .foregroundStyle(.cyan)
                    Text("TIDEX")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(LinearGradient(
                            colors: [Theme.cyan, Theme.gold],
                            startPoint: .leading, endPoint: .trailing))
                    Text("真实行情 · 虚拟资金")
                        .font(UI.body)
                        .foregroundStyle(fg.opacity(0.75))

                    VStack(spacing: 12) {
                        Picker("", selection: $isRegister) {
                            Text("登录").tag(false)
                            Text("注册").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: isRegister) { _, _ in error = nil }

                        field(placeholder: "用户名（至少 3 个字符）", text: $username,
                              secure: false, tag: 0)
                        field(placeholder: "密码（至少 6 位）", text: $password,
                              secure: true, tag: 1)
                        if isRegister {
                            field(placeholder: "再输一次密码", text: $confirm,
                                  secure: true, tag: 2)
                        }
                        if let error {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.circle.fill")
                                Text(error).font(UI.smallBold)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                            }
                            .foregroundStyle(.red)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(Color.red.opacity(0.14),
                                        in: RoundedRectangle(cornerRadius: 9))
                        }
                        Button { submit() } label: {
                            Text(isRegister ? "注册" : "登录")
                                .font(.system(size: 16, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                        }
                        .buttonStyle(.plain)
                        .background(LinearGradient(
                            colors: [Theme.cyan, Color(red: 0.10, green: 0.45, blue: 0.95)],
                            startPoint: .leading, endPoint: .trailing),
                            in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)

                        Text("虚拟账号，请勿使用其他平台的真实密码")
                            .font(UI.smallBold)
                            .foregroundStyle(.orange)
                        Text("账号只存在这台手机里，不联网上传。每个新账号发 10,000 USDT 虚拟资金，卸载 App 后记录全部消失。")
                            .font(UI.small)
                            .foregroundStyle(fg.opacity(0.65))
                            .multilineTextAlignment(.center)
                    }
                    .padding(11)
                    .background(dark ? Color.white.opacity(0.07) : Color.white.opacity(0.85),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(dark ? Theme.cyan.opacity(0.25)
                                     : Color(red: 0.85, green: 0.90, blue: 0.97),
                                lineWidth: 0.8))
                    Spacer(minLength: 30)
                }
                .padding(.horizontal, 20)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            // 退出回来时重置状态，避免残留导致点按没反应/旧错误
            password = ""
            confirm = ""
            error = nil
            focused = nil
        }
    }

    private func field(placeholder: String, text: Binding<String>,
                       secure: Bool, tag: Int) -> some View {
        Group {
            if secure {
                SecureField("", text: text,
                            prompt: Text(placeholder)
                                .foregroundStyle(fg.opacity(0.45)))
                    .textContentType(.oneTimeCode)
            } else {
                TextField("", text: text,
                          prompt: Text(placeholder)
                              .foregroundStyle(fg.opacity(0.45)))
                    .textContentType(.oneTimeCode)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .font(.system(size: 15))
        .foregroundStyle(fg)
        .tint(.cyan)
        .focused($focused, equals: tag)
        .submitLabel(tag == 0 ? .next : .go)
        .onSubmit {
            if tag == 0 { focused = 1 }
            else if isRegister && tag == 1 { focused = 2 }
            else { submit() }
        }
        .padding(.horizontal, 14).padding(.vertical, 13)
        .background(dark ? Color.white.opacity(0.10)
                         : Color(red: 0.95, green: 0.97, blue: 1.0),
                    in: RoundedRectangle(cornerRadius: 11))
    }

    private func submit() {
        error = nil
        focused = nil
        let name = username.trimmingCharacters(in: .whitespaces)
        if name.isEmpty {
            error = "先填用户名"; Haptics.error(); return
        }
        if password.isEmpty {
            error = "先填密码"; Haptics.error(); return
        }
        if isRegister {
            if confirm.isEmpty {
                error = "再输一次密码确认"; Haptics.error(); return
            }
            if password != confirm {
                error = "两次密码不一样"; Haptics.error(); return
            }
            error = appStore.register(username: name, password: password)
        } else {
            error = appStore.login(username: name, password: password)
        }
        if error == nil {
            Haptics.success()
            password = ""; confirm = ""
        } else {
            Haptics.error()
        }
    }
}

// MARK: - 首页

struct HomeView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @Binding var tab: Int
    @State private var equityRange: EquityRange = .day

    private var account: UserAccount? { appStore.current }
    private var equity: Double { account?.equity(prices: market.prices) ?? 0 }
    private var todayPnL: Double { equity - (account?.dayStartEquity ?? equity) }
    private var sortedByVolume: [Ticker] {
        market.tickers.values.sorted { $0.quoteVolume > $1.quoteVolume }
    }
    private var gainers: [Ticker] {
        market.tickers.values.sorted { $0.changePercent > $1.changePercent }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    assetCard
                    section(title: "热门币", tickers: Array(sortedByVolume.filter { !CoinAlias.isStable($0.symbol) }.prefix(5)),
                            rankTab: .volume)
                    section(title: "涨幅榜", tickers: Array(gainers.prefix(10)),
                            rankTab: .gainers)
                    section(title: "跌幅榜", tickers: Array(gainers.suffix(10).reversed()),
                            rankTab: .losers)
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 120)
            }
            .appBackground()
            .navigationTitle("TIDEX")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(market.isConnected ? Color.green : Color.orange)
                .frame(width: 9, height: 9)
            Text(market.status)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let t = market.lastUpdate {
                Text("更新 \(Fmt.time(t))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !market.isConnected {
                Button("重连") { market.reconnectNow() }
                    .font(.footnote.bold())
            }
        }
    }

    private var assetCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink {
                PnLAnalysisView()
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("总资产（USDT）")
                            .font(UI.body)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(account?.username ?? "")
                            .font(UI.body)
                            .foregroundStyle(.secondary)
                        Text("盈亏分析 >")
                            .font(UI.smallBold)
                            .foregroundStyle(.cyan)
                    }
                    Text(Fmt.money(equity))
                        .font(.system(size: 34, weight: .bold).monospacedDigit())
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.25), value: equity)
                    HStack(spacing: 14) {
                        balanceCell("今日盈亏",
                                    "\(todayPnL >= 0 ? "+" : "")\(Fmt.money(todayPnL))",
                                    color: Theme.changeColor(todayPnL,
                                                             redUp: account?.redUp ?? true))
                        balanceCell("现货可用", Fmt.money(account?.cash ?? 0))
                        balanceCell("合约可用", Fmt.money(account?.contractCash ?? 0))
                        balanceCell("挂单冻结", Fmt.money(account?.frozenUSDT ?? 0))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            EquityRangePicker(range: $equityRange)
            EquityChartView(
                points: equityPoints(in: account?.equityHistory ?? [], range: equityRange),
                redUp: account?.redUp ?? true, height: 100)
            if market.tickers.isEmpty {
                Text("行情连接中，资产按成本价暂估，连上后自动变实时。")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 14)
    }

    private func balanceCell(_ title: String, _ value: String,
                             color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary).noWrap()
            Text(value).font(UI.num).foregroundStyle(color).noWrap()
        }
    }

    private func section(title: String, tickers: [Ticker], rankTab: RankTab) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(UI.bodyBold)
                Spacer()
                NavigationLink {
                    RankingView(tab: $tab, initial: rankTab)
                } label: {
                    Text("更多 >").font(UI.smallBold).foregroundStyle(.cyan)
                }
            }
            if tickers.isEmpty {
                Text("等行情连接…").font(UI.body).foregroundStyle(.secondary)
            }
            ForEach(tickers) { ticker in
                Button {
                    market.setDetailSymbol(ticker.symbol)
                    tab = 2
                } label: {
                    TickerRow(ticker: ticker, showSparkline: true)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 行情列表行

struct TickerRow: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    var ticker: Ticker
    var showStar: Bool = false
    var showSparkline: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            if showStar {
                Button {
                    appStore.toggleFavorite(ticker.symbol)
                } label: {
                    Image(systemName: (appStore.current?.favorites.contains(ticker.symbol) ?? false)
                          ? "star.fill" : "star")
                        .foregroundStyle(.yellow)
                }
                .buttonStyle(.plain)
            }
            CoinIconView(symbol: ticker.symbol, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                CoinNameLabel(symbol: ticker.symbol)
                Text("24h量 \(Fmt.compact(ticker.quoteVolume))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let values = market.sparklines[ticker.symbol], values.count > 1 {
                Sparkline(values: values,
                          color: Theme.changeColor(ticker.changePercent,
                                                   redUp: appStore.current?.redUp ?? true))
                    .frame(width: 64, height: 26)
            }
            VStack(alignment: .trailing, spacing: 2) {
                PriceText(value: ticker.price,
                          flashDirection: market.flash[ticker.symbol] ?? 0,
                          redUp: appStore.current?.redUp ?? true,
                          font: .headline.monospacedDigit())
                Text(Fmt.pct(ticker.changePercent))
                    .font(UI.numSmall)
                    .foregroundStyle(Theme.changeColor(ticker.changePercent,
                                                       redUp: appStore.current?.redUp ?? true))
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(Color.primary.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 14))
        .onAppear { if showSparkline { market.ensureSparkline(ticker.symbol) } }
    }
}

// MARK: - 行情页

struct MarketView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @Binding var tab: Int
    @State private var search = ""
    @State private var favoritesOnly = false
    @State private var sortMode = "成交额"

    private var rows: [Ticker] {
        var list = Array(market.tickers.values)
        let custom = appStore.current?.customNames ?? [:]
        if favoritesOnly && search.isEmpty {
            // 自选按保存顺序，可拖动排序
            let order = appStore.current?.favorites ?? []
            let bySymbol = Dictionary(uniqueKeysWithValues: list.map { ($0.symbol, $0) })
            return order.compactMap { bySymbol[$0] }
        }
        if favoritesOnly {
            let favs = Set(appStore.current?.favorites ?? [])
            list = list.filter { favs.contains($0.symbol) }
        }
        if !search.isEmpty {
            list = list.filter { CoinAlias.matches(symbol: $0.symbol, query: search, custom: custom) }
            return CoinAlias.sortForSearch(list, query: search, custom: custom)
        }
        switch sortMode {
        case "涨幅": list.sort { $0.changePercent > $1.changePercent }
        case "跌幅": list.sort { $0.changePercent < $1.changePercent }
        case "价格": list.sort { $0.price > $1.price }
        default: list.sort { $0.quoteVolume > $1.quoteVolume }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Picker("", selection: $favoritesOnly) {
                        Text("全部").tag(false)
                        Text("自选").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                    Menu {
                        ForEach(["成交额", "涨幅", "跌幅", "价格"], id: \.self) { mode in
                            Button(mode) { sortMode = mode }
                        }
                    } label: {
                        Label(sortMode, systemImage: "arrow.up.arrow.down")
                            .font(.subheadline.bold())
                    }
                    Spacer()
                    Text(market.isConnected ? "实时" : "重连中")
                        .font(.caption.bold())
                        .foregroundStyle(market.isConnected ? .green : .orange)
                }
                .padding(.horizontal, 16)

                if market.tickers.isEmpty {
                    Spacer()
                    ProgressView()
                    Text("正在连接币安公开行情…")
                        .foregroundStyle(.secondary)
                    Text("连不上就开节点，或点下面重连。不会用假数据代替。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("重新连接") { market.reconnectNow() }
                        .buttonStyle(.borderedProminent)
                    Spacer()
                } else {
                    if favoritesOnly && search.isEmpty {
                        List {
                            ForEach(rows) { ticker in
                                Button {
                                    market.setDetailSymbol(ticker.symbol)
                                    tab = 2
                                } label: {
                                    TickerRow(ticker: ticker, showStar: true)
                                }
                                .buttonStyle(.plain)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                            }
                            .onMove { from, to in
                                appStore.moveFavorites(from: from, to: to)
                            }
                            if rows.isEmpty {
                                Text("还没有自选，点星星添加")
                                    .foregroundStyle(.secondary)
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                            }
                        }
                        .listStyle(.plain)
                        .padding(.bottom, 70)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(rows) { ticker in
                                    Button {
                                        market.setDetailSymbol(ticker.symbol)
                                        tab = 2
                                    } label: {
                                        TickerRow(ticker: ticker, showStar: true)
                                    }
                                    .buttonStyle(.plain)
                                }
                                if rows.isEmpty {
                                    Text("没搜到这个币")
                                        .foregroundStyle(.secondary)
                                        .padding(.top, 40)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.bottom, 120)
                        }
                    }
                }
            }
            .appBackground()
            .navigationTitle("行情")
            .searchable(text: $search, prompt: "搜中文/拼音/代码，如 比特币、btc、大饼")
        }
    }
}
