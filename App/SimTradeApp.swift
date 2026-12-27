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
            HomeView(tab: $tab)
                .tabItem { Label("首页", systemImage: "house.fill") }
                .tag(0)
            MarketView(tab: $tab)
                .tabItem { Label("行情", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(1)
            DetailView()
                .tabItem { Label("交易", systemImage: "arrow.left.arrow.right") }
                .tag(2)
            OrdersView()
                .tabItem { Label("订单", systemImage: "list.bullet.rectangle") }
                .tag(3)
            AssetsView()
                .tabItem { Label("资产", systemImage: "wallet.pass.fill") }
                .tag(4)
        }
        .tint(Theme.cyan)
    }
}
