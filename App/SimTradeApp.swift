import SwiftUI
import UserNotifications

@main
struct SimTradeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appStore = AppStore()
    @StateObject private var market = MarketStore()
    @StateObject private var coinInfo = CoinInfoStore.shared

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
        .overlay(alignment: .top) {
            if let toast = appStore.toast {
                HStack(spacing: 8) {
                    Image(systemName: "bell.fill").foregroundStyle(Theme.cyan)
                    Text(toast).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary).lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.cyan.opacity(0.35), lineWidth: 0.8))
                .padding(.horizontal, 16).padding(.top, 8)
                .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appStore.toast)
        .task(id: appStore.toast) {
            guard appStore.toast != nil else { return }
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { appStore.toast = nil }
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
                    symbol: symbol, interval: interval, limit: 1000,
                    startTime: since, perpOnly: market.isPerpOnly(symbol))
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
    @EnvironmentObject var market: MarketStore
    @Binding var tab: Int
    /// v2.2.1 丝滑：没打开过的页面先不建。旧版五页一启动全保活，
    /// 隐藏页也跟着每秒行情重绘；打开过的仍保活，状态不丢。
    @State private var visited: Set<Int> = [0]
    var body: some View {
        // v2.3.1：底栏进正常布局占位，不再 safeAreaInset 浮在内容上。
        // 旧版真机 NavigationStack 内滚动区不吃 inset，底栏直接挡住
        // 最近看过/榜单；现在页面高度先扣掉底栏，内容永远滚不到栏下。
        ZStack {
                page(0) { HomeView(tab: $tab) }
                page(1) { MarketView(tab: $tab) }
                page(2) { DetailView() }
                page(3) { OrdersView() }
                page(4) { AssetsView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) { TidexTabBar(tab: $tab) }
        .appBackground()
        .tint(Theme.cyan)
        .toggleStyle(GlassToggleStyle())
        .onChange(of: tab) { _, newTab in visited.insert(newTab) }
        .onChange(of: market.jumpToTradeToken) { _, _ in
            tab = 2 // 点持仓币头像/名字跳交易页
        }
    }

    @ViewBuilder
    private func page<Content: View>(_ index: Int,
                                     @ViewBuilder content: () -> Content) -> some View {
        if visited.contains(index) || tab == index {
            content()
                .opacity(tab == index ? 1 : 0)
                .offset(x: tab == index ? 0 : (index > tab ? 18 : -18))
                .scaleEffect(tab == index ? 1 : 0.985)
                .animation(.easeOut(duration: 0.25), value: tab)
                .allowsHitTesting(tab == index)
                .accessibilityHidden(tab != index)
        }
    }
}

/// v2.2.1 底栏：真液态玻璃。底栏本体、选中药丸、中间交易圆钮
/// iOS 26+ 全部走系统 glassEffect（regular/tint/interactive），
/// 外层 GlassEffectContainer 让三块玻璃融合形变；低版本毛玻璃。
/// 不再用近不透明渐变冒充（v2.2.0 的问题）；五项等宽、整块可点。
struct TidexTabBar: View {
    @Binding var tab: Int
    @Namespace private var droplet
    @Environment(\.colorScheme) private var colorScheme

    private let items: [(String, String)] = [
        ("首页", "house"),
        ("行情", "chart.line.uptrend.xyaxis"),
        ("交易", "chart.line.uptrend.xyaxis"),
        ("订单", "doc.text"),
        ("资产", "wallet.pass")
    ]

    var body: some View {
        GlassGroup {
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
            // 底栏本体：真液态玻璃，透出底下内容并折射，
            // 只留一圈极淡高光描边勾轮廓，不再垫不透明底。
            .liquidGlass(cornerRadius: 32, tint: Theme.cyan.opacity(0.08))
            .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous)
                .stroke(LinearGradient(
                    colors: [Color.white.opacity(colorScheme == .dark ? 0.28 : 0.55),
                             Theme.cyan.opacity(0.18),
                             Theme.gold.opacity(0.22)],
                    startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.8)
                .allowsHitTesting(false))
            .overlay(
                // 液态金属胶囊顶部镜面高光线
                Capsule().stroke(
                    LinearGradient(colors: [Color.white.opacity(0.65),
                                            Color.white.opacity(0.05),
                                            Color.black.opacity(0.20)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
                .allowsHitTesting(false))
            .shadow(color: Color.black.opacity(0.35), radius: 18, y: 8)
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: tab)
    }

    private func tabButton(index: Int, title: String, icon: String) -> some View {
        let selected: Bool = tab == index
        return Button {
            tab = index
            Haptics.tap()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 16.0, weight: .semibold))
                    .scaleEffect(selected ? 1.18 : 1.0)
                    .rotationEffect(.degrees(selected ? -6 : 0))
                    .symbolEffect(.bounce, value: selected)
                    .animation(.spring(response: 0.38, dampingFraction: 0.55), value: selected)
                Text(L10n.t(title))
                    .font(.system(size: 10.0,
                                  weight: selected ? .bold : .semibold))
            }
            .foregroundStyle(selected ? Theme.cyan : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            // 选中药丸：青色 tint 液态玻璃（interactive 按压形变），
            // 与底栏玻璃在同一 GlassEffectContainer 里融合；
            // 未选中不垫任何底，纯图标文字浮在底栏玻璃上。
            .background { if selected { Capsule().fill(Theme.cyan.opacity(0.18)).overlay(Capsule().stroke(Theme.cyan.opacity(0.45), lineWidth: 0.8)).matchedGeometryEffect(id: "tabDroplet", in: droplet) } }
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
                // 中间交易圆钮：蓝色 tint 液态玻璃圆（interactive），
                // 与底栏玻璃同容器融合；不再是实心渐变圆。
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 18.0, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 42, height: 42)
                    .liquidGlass(cornerRadius: 21,
                                 tint: Theme.cyan,
                                 interactive: true)
                    .overlay(Circle().stroke(LinearGradient(
                        colors: [Color.white.opacity(0.55),
                                 Theme.gold.opacity(0.45)],
                        startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1)
                        .frame(width: 42, height: 42)
                        .allowsHitTesting(false))
                    .shadow(color: Theme.cyan.opacity(0.35), radius: 12, y: 4)
                Text("交易")
                    .font(.system(size: 10.0,
                                  weight: tab == 2 ? .bold : .semibold))
                    .foregroundStyle(tab == 2 ? Theme.cyan : Color.secondary)
            }
            .frame(maxWidth: .infinity)
            .offset(y: 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
    }
}
