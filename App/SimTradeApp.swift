import SwiftUI

@main
struct SimTradeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appStore = AppStore()
    @StateObject private var market = MarketStore()
    @StateObject private var coinInfo = CoinInfoStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appStore)
                .environmentObject(market)
                .environmentObject(coinInfo)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @EnvironmentObject var coinInfo: CoinInfoStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @State private var unlocked = false

    private var colorScheme: ColorScheme? {
        switch appStore.current?.appearance ?? "dark" {
        case "light": return .light
        case "system": return nil
        default: return .dark
        }
    }

    var body: some View {
        Group {
            if appStore.current == nil {
                AuthView()
            } else if (appStore.current?.faceIDEnabled ?? false) && !unlocked {
                LockGateView(unlocked: $unlocked)
            } else {
                MainTabView(tab: $tab)
            }
        }
        .preferredColorScheme(colorScheme)
        .onAppear {
            KlineWebViewPool.prewarm()
            market.start()
            coinInfo.start()
            let store = appStore
            let mkt = market
            market.onAggTrade = { symbol, price in
                store.handleAggTrade(symbol: symbol, price: price, prices: mkt.prices)
            }
            syncPositionSymbols()
            catchUp()
        }
        .onChange(of: appStore.current?.contractPositions.count ?? 0) { _, _ in
            syncPositionSymbols()
        }
        .onChange(of: appStore.current?.contractOrders.count ?? 0) { _, _ in
            syncPositionSymbols()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                market.reconnectNow()
                catchUp()
            } else if phase == .background {
                if appStore.current?.faceIDEnabled == true { unlocked = false }
            }
        }
        .onChange(of: market.tickers) { _, _ in
            appStore.onTick(prices: market.prices)
        }
        .onChange(of: appStore.currentUsername) { _, _ in
            unlocked = false
            catchUp()
        }
        .alert("提示", isPresented: Binding(
            get: { appStore.toast != nil },
            set: { if !$0 { appStore.toast = nil } }
        )) {
            Button("好", role: .cancel) { appStore.toast = nil }
        } message: {
            Text(appStore.toast ?? "")
        }
    }

    private func syncPositionSymbols() {
        guard let account = appStore.current else {
            market.setPositionSymbols([])
            return
        }
        var symbols = Set(account.contractPositions.map { $0.symbol })
        symbols.formUnion(account.contractOrders.filter { $0.status == .open }.map { $0.symbol })
        market.setPositionSymbols(symbols)
    }

    /// 回到前台/登录时，按离线期间 K 线补算挂单。
    private func catchUp() {
        guard let account = appStore.current else { return }
        var symbolSet = Set(account.orders.filter { $0.status == .open }.map { $0.symbol })
        symbolSet.formUnion(account.contractOrders.filter { $0.status == .open }.map { $0.symbol })
        symbolSet.formUnion(account.contractPositions.map { $0.symbol })
        symbolSet.formUnion(account.holdings.filter { $0.value.quantity > 0 }.keys)
        let openSymbols = Array(symbolSet)
        guard !openSymbols.isEmpty else { return }
        let offline = Date().timeIntervalSince(account.lastActive)
        let interval: String
        if offline < 16 * 3600 { interval = "1m" }
        else if offline < 7 * 24 * 3600 { interval = "15m" }
        else { interval = "1h" }
        let lastEquity = account.equityHistory.map { $0.time }.max() ?? account.lastActive
        let since = min(account.lastActive, lastEquity)
        Task {
            var result: [String: [Candle]] = [:]
            for symbol in openSymbols {
                result[symbol] = await MarketStore.fetchKlines(
                    symbol: symbol, interval: interval, limit: 1000, startTime: since)
            }
            appStore.catchUpOffline(candlesBySymbol: result)
            appStore.catchUpContractOffline(candlesBySymbol: result)
            appStore.backfillEquity(candlesBySymbol: result)
        }
    }
}

struct MainTabView: View {
    @Binding var tab: Int
    var body: some View {
        TabView(selection: $tab) {
            HomeView(tab: $tab).tag(0)
            MarketView(tab: $tab).tag(1)
            DetailView().tag(2)
            OrdersView().tag(3)
            AssetsView().tag(4)
        }
        .tint(Theme.cyan)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TidexTabBar(tab: $tab)
        }
    }
}

/// 设计稿底栏：首页/行情/交易（中间突出圆钮）/订单/资产，液态玻璃。
/// 系统 TabView 保留保活与状态，只隐藏系统栏换自定义栏；
/// safeAreaInset 占位，内容不会被栏遮挡。
struct TidexTabBar: View {
    @Binding var tab: Int
    @Environment(\.colorScheme) private var colorScheme

    private let items: [(String, String)] = [
        ("首页", "house.fill"),
        ("行情", "chart.line.uptrend.xyaxis"),
        ("交易", "arrow.left.arrow.right"),
        ("订单", "list.bullet.rectangle.fill"),
        ("资产", "wallet.pass.fill")
    ]

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { pair in
                if pair.offset == 2 {
                    centerButton
                } else {
                    tabButton(index: pair.offset,
                              title: pair.element.0, icon: pair.element.1)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(barBackground)
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private var barBackground: some View {
        ZStack {
            if #available(iOS 26.0, *) {
                Rectangle().fill(.clear)
                    .glassEffect(.regular, in: .rect(cornerRadius: 0))
            } else {
                Rectangle().fill(.ultraThinMaterial)
            }
            VStack {
                Rectangle()
                    .fill(LinearGradient(
                        colors: [Theme.cyan.opacity(0.35),
                                 Color.primary.opacity(0.08),
                                 Theme.gold.opacity(0.25)],
                        startPoint: .leading, endPoint: .trailing))
                    .frame(height: 0.8)
                Spacer()
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private func tabButton(index: Int, title: String, icon: String) -> some View {
        Button {
            tab = index
            Haptics.tap()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                Text(title).font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(tab == index ? Theme.cyan : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var centerButton: some View {
        Button {
            tab = 2
            Haptics.tap()
        } label: {
            VStack(spacing: 3) {
                ZStack {
                    Circle().fill(LinearGradient(
                        colors: [Theme.cyan,
                                 Color(red: 0.12, green: 0.48, blue: 0.98)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 50, height: 50)
                        .shadow(color: Theme.cyan.opacity(0.45), radius: 10, y: 3)
                    Circle().stroke(Color.white.opacity(0.35), lineWidth: 0.8)
                        .frame(width: 50, height: 50)
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                }
                Text("交易")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tab == 2 ? Theme.cyan : Color.secondary)
            }
            .frame(maxWidth: .infinity)
            .offset(y: -14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
