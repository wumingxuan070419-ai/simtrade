import SwiftUI
import UserNotifications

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
            KeyboardDismissHelper.shared.install()
            UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
            KlineWebViewPool.prewarm()
            FuturesStore.shared.start()
            market.start()
            coinInfo.start()
            let store = appStore
            let mkt = market
            market.onAggTrade = { symbol, price in
                store.handleAggTrade(
                    symbol: symbol, price: price, prices: mkt.prices,
                    markPrices: FuturesStore.shared.marks.mapValues { $0.markPrice })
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
                KeyboardDismissHelper.shared.install()
                market.reconnectNow()
                catchUp()
            } else if phase == .background {
                if appStore.current?.faceIDEnabled == true { unlocked = false }
            }
        }
        .onChange(of: market.detailSymbol) { _, symbol in
            appStore.recordRecent(symbol)
        }
        .onChange(of: market.tickers) { _, _ in
            appStore.checkMoveAlerts(tickers: market.tickers)
            appStore.onTick(
                prices: market.prices,
                markPrices: FuturesStore.shared.marks.mapValues { $0.markPrice })
        }
        .onReceive(NotificationCenter.default.publisher(
            for: Notifier.detailNotification)) { note in
            if let text = note.userInfo?["text"] as? String {
                appStore.toast = text
            }
        }
        .task {
            // 资金费结算检查（真实费率记录+到点结算），每 10 秒一次
            while !Task.isCancelled {
                appStore.settleFunding(infos: FuturesStore.shared.marks)
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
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
        symbols.formUnion(account.contractOrders.filter { $0.status.isOpen }.map { $0.symbol })
        market.setPositionSymbols(symbols)
    }

    /// 回到前台/登录时，按离线期间 K 线补算挂单。
    private func catchUp() {
        guard let account = appStore.current else { return }
        var symbolSet = Set(account.orders.filter { $0.status.isOpen }.map { $0.symbol })
        symbolSet.formUnion(account.contractOrders.filter { $0.status.isOpen }.map { $0.symbol })
        symbolSet.formUnion(account.contractPositions.map { $0.symbol })
        symbolSet.formUnion(account.holdings.filter { $0.value.quantity > 0 }.keys)
        symbolSet.formUnion(account.conditionalOrders
            .filter { $0.status.isOpen }.map { $0.symbol })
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

/// v1.8.0：彻底不用系统 TabView（真机系统栏会和自定义栏叠两层），
/// 五个页面 ZStack 保活手工切换，只保留一套左右留边的圆角液态玻璃浮动栏；
/// safeAreaInset 占位，页面底部留足空间不遮内容。
struct MainTabView: View {
    @Binding var tab: Int
    var body: some View {
        ZStack {
            page(0) { HomeView(tab: $tab) }
            page(1) { MarketView(tab: $tab) }
            page(2) { DetailView() }
            page(3) { OrdersView() }
            page(4) { AssetsView() }
        }
        .tint(Theme.cyan)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TidexTabBar(tab: $tab)
        }
    }

    @ViewBuilder
    private func page<Content: View>(_ index: Int,
                                     @ViewBuilder content: () -> Content) -> some View {
        content()
            .opacity(tab == index ? 1 : 0)
            .allowsHitTesting(tab == index)
            .accessibilityHidden(tab != index)
    }
}

/// v2.2 底栏：悬浮胶囊、选中项青金渐变药丸、中间交易凸起圆钮带光环，
/// 近不透明底，内容滚到下面不糊字；五项等宽、整块可点。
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
        HStack(alignment: .center, spacing: 2) {
            ForEach(Array(items.enumerated()), id: \.offset) { pair in
                if pair.offset == 2 {
                    centerButton
                } else {
                    tabButton(index: pair.offset,
                              title: pair.element.0, icon: pair.element.1)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(barBackground)
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous)
            .stroke(LinearGradient(
                colors: [Theme.cyan.opacity(0.55),
                         Color.white.opacity(0.14),
                         Theme.gold.opacity(0.45)],
                startPoint: .leading, endPoint: .trailing),
                    lineWidth: 1)
            .allowsHitTesting(false))
        .shadow(color: Color.black.opacity(0.42), radius: 16, y: 6)
        .shadow(color: Theme.cyan.opacity(0.14), radius: 10, y: 2)
        .padding(.horizontal, 14)
        .padding(.top, 18)
        .padding(.bottom, 6)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: tab)
    }

    private var barBackground: some View {
        RoundedRectangle(cornerRadius: 30, style: .continuous)
            .fill(LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.08, green: 0.12, blue: 0.20).opacity(0.98),
                       Color(red: 0.04, green: 0.06, blue: 0.11).opacity(0.98)]
                    : [Color.white.opacity(0.98),
                       Color(red: 0.94, green: 0.97, blue: 1.0).opacity(0.98)],
                startPoint: .top, endPoint: .bottom))
            .allowsHitTesting(false)
    }

    private func tabButton(index: Int, title: String, icon: String) -> some View {
        let selected: Bool = tab == index
        return Button {
            tab = index
            Haptics.tap()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .scaleEffect(selected ? 1.08 : 1.0)
                Text(title)
                    .font(.system(size: 10,
                                  weight: selected ? .bold : .semibold))
            }
            .foregroundStyle(selected ? Color.white : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                Group {
                    if selected {
                        Capsule().fill(LinearGradient(
                            colors: [Theme.cyan,
                                     Color(red: 0.12, green: 0.48, blue: 0.98)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                            .shadow(color: Theme.cyan.opacity(0.40),
                                    radius: 7, y: 2)
                    } else {
                        Capsule().fill(Color.clear)
                    }
                })
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var centerButton: some View {
        Button {
            tab = 2
            Haptics.tap()
        } label: {
            VStack(spacing: 3) {
                ZStack {
                    Circle().fill(LinearGradient(
                        colors: [Color(red: 0.16, green: 0.88, blue: 0.96),
                                 Color(red: 0.10, green: 0.45, blue: 0.98),
                                 Color(red: 0.42, green: 0.30, blue: 0.95)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 54, height: 54)
                        .shadow(color: Theme.cyan.opacity(0.55), radius: 12, y: 4)
                    Circle().stroke(LinearGradient(
                        colors: [Color.white.opacity(0.65),
                                 Theme.gold.opacity(0.55)],
                        startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1.2)
                        .frame(width: 54, height: 54)
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(.white)
                }
                Text("交易")
                    .font(.system(size: 10,
                                  weight: tab == 2 ? .bold : .semibold))
                    .foregroundStyle(tab == 2 ? Theme.cyan : Color.secondary)
            }
            .frame(maxWidth: .infinity)
            .offset(y: -18)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
    }
}
