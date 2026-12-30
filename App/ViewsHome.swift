import SwiftUI

// MARK: - 登录 / 注册（设计稿 01：大标志、欢迎回来、图标输入框、青蓝渐变按钮）

struct AuthView: View {
    @EnvironmentObject var appStore: AppStore
    @Environment(\.colorScheme) private var colorScheme
    private var dark: Bool { colorScheme == .dark }
    private var fg: Color { dark ? .white : Color(red: 0.04, green: 0.12, blue: 0.28) }
    @State private var isRegister = false
    @State private var username = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var showPassword = false
    @AppStorage("tidex.rememberMe") private var rememberMe = true
    @State private var error: String? = nil
    @FocusState private var focused: Int?

    var body: some View {
        ZStack {
            LinearGradient(colors: dark
                               ? [Color.black, Color.black, Color.black]
                               : [Color(red: 0.93, green: 0.96, blue: 1.0),
                                  Color(red: 0.99, green: 1.0, blue: 1.0)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false)
            RadialGradient(colors: [Theme.cyan.opacity(dark ? 0.22 : 0.16), .clear],
                           center: .top, startRadius: 0, endRadius: 400)
                .ignoresSafeArea().allowsHitTesting(false)
            RadialGradient(colors: [Theme.gold.opacity(dark ? 0.12 : 0.06), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 360)
                .ignoresSafeArea().allowsHitTesting(false)
            waveDecoration
            ScrollView {
                VStack(spacing: 0) {
                    HStack { Spacer(); Text("中文 ⌄").font(UI.small).foregroundStyle(fg.opacity(0.8)) }
                    Spacer(minLength: 54)
                    logoBlock
                    authTabs
                    Spacer(minLength: 18)
                    formBlock
                    Spacer(minLength: 26)
                    switchHint
                    Spacer(minLength: 30)
                }
                .padding(.horizontal, 28)
            }
            // v1.8.0：不用 interactively 收键盘手势，真机键盘弹起时
            // 它会吞掉登录/注册按钮的点击（只有键盘确认键能提交）
            .scrollDismissesKeyboard(.never)
        }
        .onAppear {
            password = ""
            confirm = ""
            error = nil
            focused = nil
            showPassword = false // 密码默认圆点，进页面重置
        }
        .onChange(of: isRegister) { _, _ in
            showPassword = false // 切登录/注册也回到圆点
        }
    }

    private var waveDecoration: some View {
        VStack {
            Spacer()
            Canvas { context, size in
                for line in 0..<3 {
                    var path = Path()
                    let baseY: CGFloat = size.height * (0.45 + CGFloat(line) * 0.16)
                    let amp: CGFloat = 16 - CGFloat(line) * 3
                    var x: CGFloat = 0
                    while x <= size.width {
                        let ratio: Double = Double(x / max(size.width, 1))
                        let y: CGFloat = baseY + amp * CGFloat(sin(ratio * 6.28 + Double(line)))
                        if x == 0 { path.move(to: CGPoint(x: x, y: y)) }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                        x += 6
                    }
                    let color: Color = line == 1 ? Theme.gold : Theme.cyan
                    context.stroke(path, with: .color(color.opacity(0.35 - Double(line) * 0.08)),
                                   lineWidth: 1.4)
                }
            }
            .frame(height: 110)
        }
        .ignoresSafeArea(edges: .bottom)
        .allowsHitTesting(false)
    }

    private var authTabs: some View {
        HStack(spacing: 26) {
            Spacer()
            authTab(title: "登录", selected: !isRegister) { isRegister = false }
            authTab(title: "注册", selected: isRegister) { isRegister = true }
        }
        .padding(.top, 10)
    }

    private func authTab(title: String, selected: Bool,
                         action: @escaping () -> Void) -> some View {
        Button {
            action()
            error = nil
            Haptics.tap()
        } label: {
            VStack(spacing: 5) {
                Text(L10n.t(title))
                    .font(.system(size: 13.0, weight: selected ? .bold : .regular))
                    .foregroundStyle(selected ? Theme.cyan : fg.opacity(0.55))
                Capsule().fill(selected ? Theme.cyan : Color.clear)
                    .frame(width: 24, height: 2.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var logoBlock: some View {
        VStack(spacing: 10) {
            TidexLogoMark(size: 76)
            Text("TIDEX")
                .font(.system(size: 34, weight: .heavy))
                .tracking(4)
                .foregroundStyle(fg)
            Text(isRegister ? "创建你的 TIDEX 账号" : "欢迎使用 TIDEX")
                .font(.system(size: 16.0, weight: .semibold))
                .foregroundStyle(fg)
                .padding(.top, 14)
            Text(isRegister ? "注册开启安全、极速的交易体验"
                            : "登录、开启全球数字资产交易")
                .font(UI.body)
                .foregroundStyle(fg.opacity(0.65))
        }
    }

    private var formBlock: some View {
        VStack(spacing: 14) {
            field(icon: "person", placeholder: "用户名（至少 3 个字符）",
                  text: $username, secure: false, tag: 0)
            field(icon: "lock", placeholder: "请输入登录密码",
                  text: $password, secure: !showPassword, tag: 1, eye: true)
            if isRegister {
                field(icon: "lock.shield", placeholder: "再输一次密码（至少 6 位）",
                      text: $confirm, secure: !showPassword, tag: 2)
            }
            if let error {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                    Text(L10n.t(error)).font(UI.smallBold)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .foregroundStyle(.red)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Color.red.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 10))
            }
            HStack {
                Button { rememberMe.toggle(); Haptics.tap() } label: {
                    HStack(spacing: 7) {
                        Image(systemName: rememberMe ? "checkmark.square.fill" : "square")
                            .foregroundStyle(Theme.cyan)
                        Text("记住我").font(UI.body).foregroundStyle(fg)
                    }.contentShape(Rectangle())
                }.buttonStyle(PressableButtonStyle())
                Spacer()
                Text("Face ID 在设置中开启").font(UI.small).foregroundStyle(fg.opacity(0.55))
            }
            Button { submit() } label: {
                Text(isRegister ? "注册" : "登录")
                    .font(.system(size: 15.0, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Theme.cyan, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(PressableButtonStyle())
            .shadow(color: Theme.cyan.opacity(0.35), radius: 12, y: 4)
            HStack(spacing: 54) {
                VStack(spacing: 6) {
                    Image(systemName: "apple.logo").font(.system(size: 20))
                        .frame(width: 48, height: 48)
                        .overlay(Circle().stroke(fg.opacity(0.25), lineWidth: 0.8))
                    Text("Apple").font(UI.small)
                }
                VStack(spacing: 6) {
                    Image(systemName: "faceid").font(.system(size: 20))
                        .frame(width: 48, height: 48)
                        .overlay(Circle().stroke(fg.opacity(0.25), lineWidth: 0.8))
                    Text("Face ID").font(UI.small)
                }
            }
            .foregroundStyle(fg)
            .padding(.top, 8)
            Text("虚拟账号，请勿使用真实密码")
                .font(UI.smallBold)
                .foregroundStyle(.orange)
            Text("账号只存在这台手机里，不联网上传。每个新账号发 10,000 USDT 虚拟资金，卸载 App 后记录全部消失。")
                .font(UI.small)
                .foregroundStyle(fg.opacity(0.6))
                .multilineTextAlignment(.center)
        }
    }

    private var switchHint: some View {
        HStack(spacing: 6) {
            Text(isRegister ? "已经有账号？" : "还没有账号？")
                .font(UI.body).foregroundStyle(fg.opacity(0.7))
            Button {
                isRegister.toggle()
                error = nil
                Haptics.tap()
            } label: {
                Text(isRegister ? "立即登录" : "立即注册")
                    .font(.system(size: 12.0, weight: .bold))
                    .foregroundStyle(Theme.gold)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(PressableButtonStyle())
        }
    }

    private func field(icon: String, placeholder: String, text: Binding<String>,
                       secure: Bool, tag: Int, eye: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13.0))
                .foregroundStyle(fg.opacity(0.5))
                .frame(width: 20)
            Group {
                if secure {
                    SecureField("", text: text,
                                prompt: Text(L10n.t(placeholder))
                                    .foregroundStyle(fg.opacity(0.42)))
                        .textContentType(.oneTimeCode)
                } else {
                    TextField("", text: text,
                              prompt: Text(L10n.t(placeholder))
                                  .foregroundStyle(fg.opacity(0.42)))
                        .textContentType(.oneTimeCode)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.system(size: 13.0))
            .foregroundStyle(fg)
            .tint(.cyan)
            .focused($focused, equals: tag)
            .submitLabel(tag == 0 ? .next : .go)
            .onSubmit {
                if tag == 0 { focused = 1 }
                else if isRegister && tag == 1 { focused = 2 }
                else { submit() }
            }
            if eye {
                Button {
                    showPassword.toggle()
                    Haptics.tap()
                    // SecureField/TextField 切换会丢焦点，下一帧把焦点还回去
                    let keepFocus = focused
                    DispatchQueue.main.async { focused = keepFocus }
                } label: {
                    Image(systemName: showPassword ? "eye" : "eye.slash")
                        .font(.system(size: 13.0))
                        .foregroundStyle(fg.opacity(0.5))
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 15)
        .background(dark ? Color.white.opacity(0.04) : Color.white.opacity(0.9),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .stroke(focused == tag ? Theme.cyan.opacity(0.6)
                                   : fg.opacity(0.12), lineWidth: 0.9))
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
            password = ""
            confirm = ""
        } else {
            Haptics.error()
        }
    }
}

// MARK: - 首页（设计稿 02：小标顶栏、总资产大卡、快捷入口、涨幅榜）

struct HomeView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @Binding var tab: Int
    @State private var equityRange: EquityRange = .day
    @State private var hideAmounts = false
    @State private var showTransfer = false
    @State private var showDeposit = false
    @State private var showTransferOut = false
    @State private var showSupport = false
    @State private var showAccountSwitch = false
    @AppStorage("tidex.announcementDismissedDay") private var announcementDay = ""

    private var account: UserAccount? { appStore.current }
    private var equity: Double { account?.equity(prices: FuturesStore.shared.mergedPrices(spot: market.prices)) ?? 0 }
    private var todayPnL: Double { equity - (account?.dayStartEquity ?? equity) }
    private var todayPct: Double {
        let base: Double = account?.dayStartEquity ?? 0
        guard base > 0 else { return 0 }
        return todayPnL / base * 100.0
    }
    private var redUp: Bool { account?.redUp ?? true }
    // 只用前五名：线性挑前五，不再每秒对五百多个币全排序两遍。
    private var gainers: [Ticker] { topFive { $0.changePercent } }
    private var hot: [Ticker] {
        topFive(excludingStable: true) { $0.quoteVolume }
    }
    private func topFive(excludingStable: Bool = false,
                         by key: (Ticker) -> Double) -> [Ticker] {
        var top: [Ticker] = []
        top.reserveCapacity(6)
        for ticker in market.tickers.values {
            if excludingStable && CoinAlias.isStable(ticker.symbol) { continue }
            let value = key(ticker)
            if top.count == 5, let last = top.last, value <= key(last) { continue }
            let at = top.firstIndex { value > key($0) } ?? top.count
            top.insert(ticker, at: at)
            if top.count > 5 { top.removeLast() }
        }
        return top
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    assetCard
                    bigEntries
                    circleEntries
                    promoBanner
                    announcementRow
                    coinSection(title: "热门", subtitle: "自选",
                                tickers: Array(hot.prefix(5)),
                                rankTab: .volume)
                    recentSection
                    if let announcement {
                        AnnouncementBar(text: announcement) {
                            announcementDay = AppStore.todayKey()
                        }
                    }
                }
                .padding(.horizontal, UI.pageMargin)
                .padding(.top, 10)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .bottomBarClearance()
            .appBackground()
            .navigationBarHidden(true)
            .sheet(isPresented: $showTransfer) { TransferView() }
            .sheet(isPresented: $showDeposit) { DepositView() }
            .sheet(isPresented: $showTransferOut) { TransferOutView() }
            .sheet(isPresented: $showSupport) { SupportChatView() }
            .sheet(isPresented: $showAccountSwitch) { AccountSwitchSheet() }
        }
    }

    /// v2.0 公告：用真实行情生成（涨幅第一/连接状态），不编造消息；
    /// 当天关掉后不再显示。
    private var announcement: String? {
        guard announcementDay != AppStore.todayKey() else { return nil }
        if !market.isConnected {
            return "行情连接中，全部线路连不上时会明确提示，不会用假数据代替。"
        }
        guard let top = gainers.first else { return nil }
        let pinned = account?.pinnedFavorites ?? []
        if !pinned.isEmpty {
            return "自选置顶 \(pinned.count) 个币在行情页最前；24h 涨幅第一 \(top.symbol) \(Fmt.pct(top.changePercent))，涨跌提醒已\((account?.notifyMove ?? true) ? "开" : "关")。"
        }
        return "24h 涨幅第一 \(top.symbol) \(Fmt.pct(top.changePercent))；在行情页长按自选可置顶，涨跌达到 \(String(format: "%.0f", account?.moveAlertPercent ?? 5))% 会提醒你。"
    }

    /// v2.0 最近看过：横向滑动，点进交易页。
    @ViewBuilder private var recentSection: some View {
        let recents = (account?.recentSymbols ?? [])
            .compactMap { market.tickers[$0] }
        if !recents.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "最近看过", subtitle: "点币种进交易")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(recents) { ticker in
                            Button {
                                market.setDetailSymbol(ticker.symbol)
                                tab = 2
                                Haptics.tap()
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 6) {
                                        CoinIconView(symbol: ticker.symbol, size: 24)
                                        Text(CoinInfoStore.base(of: ticker.symbol))
                                            .font(UI.bodyBold).noWrap()
                                        if (account?.pinnedFavorites ?? [])
                                            .contains(ticker.symbol) {
                                            Image(systemName: "pin.fill")
                                                .font(.caption2)
                                                .foregroundStyle(Theme.gold)
                                        }
                                    }
                                    Text(Fmt.price(ticker.price))
                                        .font(UI.numSmall).noWrap()
                                    Text(Fmt.pct(ticker.changePercent))
                                        .font(UI.numSmall)
                                        .foregroundStyle(Theme.changeColor(
                                            ticker.changePercent, redUp: redUp))
                                }
                                .padding(12)
                                .frame(width: 150, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressableButtonStyle())
                            .solidCard(cornerRadius: 24)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxWidth: .infinity)
                .clipped()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button { showAccountSwitch = true; Haptics.tap() } label: {
                HStack(spacing: 6) {
                    TidexWordmark()
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("切换账号")
            Spacer()
            Button { hideAmounts.toggle() } label: {
                Image(systemName: hideAmounts ? "eye.slash" : "eye")
                    .font(.system(size: 16)).foregroundStyle(.primary)
                    .frame(width: 34, height: 34).contentShape(Rectangle())
            }.buttonStyle(PressableButtonStyle())
            Button { tab = 3; Haptics.tap() } label: {
                Image(systemName: "bell").font(.system(size: 16)).foregroundStyle(.primary)
                    .frame(width: 34, height: 34).contentShape(Rectangle())
            }.buttonStyle(PressableButtonStyle())
        }
    }

    private var statusPill: some View {
        Button {
            if !market.isConnected { market.reconnectNow() }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(market.isConnected ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(market.isConnected ? "实时" : "重连中")
                    .font(.system(size: 11.0, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .noWrap()
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Color.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var assetCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("总资产估值 (USDT)")
                    .font(UI.small).foregroundStyle(.secondary)
                Button { hideAmounts.toggle() } label: {
                    Image(systemName: hideAmounts ? "eye.slash" : "eye")
                        .font(.system(size: 12.0)).foregroundStyle(.secondary)
                }
                .buttonStyle(PressableButtonStyle())
                Spacer()
                NavigationLink {
                    PnLAnalysisView()
                } label: {
                    Text("盈亏分析 >")
                        .font(UI.smallBold).foregroundStyle(.cyan).noWrap()
                }
            }
            HStack(alignment: .center, spacing: 10) {
                RollingNumber(
                    text: hideAmounts ? "••••••" : Fmt.money(equity),
                    font: .system(size: 30, weight: .semibold))
                    .tracking(-1.2)
                    .foregroundStyle(.primary)
                    .noWrap()
                Spacer()
                ChangeBadge(text: hideAmounts ? "•••%" : Fmt.pct(todayPct), value: todayPnL,
                            redUp: redUp)
            }
            Text("今日盈亏 \(hideAmounts ? "••••" : ((todayPnL >= 0 ? "+" : "") + Fmt.money(todayPnL))) USDT")
                .font(UI.numSmall)
                .foregroundStyle(Theme.changeColor(todayPnL, redUp: redUp))
            if market.tickers.isEmpty {
                Text("行情连接中，资产按成本价暂估，连上后自动变实时。")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func balanceCell(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.t(title)).font(.caption2).foregroundStyle(.secondary).noWrap()
            Text(hideAmounts ? "••••" : Fmt.money(value))
                .font(UI.num).noWrap()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bigEntries: some View {
        HStack(spacing: 10) {
            bigEntry("arrow.left.arrow.right", "划转", filled: true) { showTransfer = true }
            NavigationLink { PnLAnalysisView() } label: { bigLabel("chart.pie.fill", "盈亏分析", filled: false) }.buttonStyle(PressableButtonStyle())
            NavigationLink { PositionCalculatorView(isLong: true, entryPrice: market.prices[market.detailSymbol] ?? 0, available: account?.contractCash ?? 0, onApply: { _, _ in }) } label: { bigLabel("function", "仓位计算", filled: false) }.buttonStyle(PressableButtonStyle())
            NavigationLink { RankingView(tab: $tab, initial: .volume) } label: { bigLabel("list.number", "排行榜", filled: false) }.buttonStyle(PressableButtonStyle())
        }
    }
    private func bigEntry(_ icon: String, _ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { bigLabel(icon, title, filled: filled) }.buttonStyle(PressableButtonStyle())
    }
    private func bigLabel(_ icon: String, _ title: String, filled: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
            Text(L10n.t(title)).font(.system(size: 12, weight: .semibold)).noWrap()
        }
        .foregroundStyle(filled ? Color.black : Color.primary)
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .background(filled ? Theme.cyan : Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border, lineWidth: 0.8).allowsHitTesting(false))
        .contentShape(Rectangle())
    }
    private var circleEntries: some View {
        HStack(spacing: 10) {
            QuickEntry(systemName: "chart.bar.fill", title: "现货", tint: Theme.cyan) { tab = 1 }
            QuickEntry(systemName: "chart.line.uptrend.xyaxis", title: "合约", tint: Theme.cyan) { tab = 2 }
            QuickEntry(systemName: "briefcase.fill", title: "持仓", tint: Theme.cyan) { tab = 3 }.buttonStyle(PressableButtonStyle())
            QuickEntry(systemName: "star.fill", title: "自选", tint: Theme.cyan) { tab = 1 }
        }
    }
    private func circleLabel(_ icon: String, _ title: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.cyan)
                .frame(width: 46, height: 46).background(Color.white.opacity(0.03), in: Circle())
                .overlay(Circle().stroke(Theme.cyan.opacity(0.55), lineWidth: 1).allowsHitTesting(false))
            Text(L10n.t(title)).font(.system(size: 12)).foregroundStyle(Color.primary).noWrap()
        }.frame(maxWidth: .infinity).contentShape(Rectangle())
    }
    private var announcementRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "megaphone.fill").foregroundStyle(Theme.cyan)
            Text(market.isConnected ? "行情已连接 · 币安实时数据" : "行情连接中 · 不使用假数据")
                .font(UI.small).foregroundStyle(.secondary).noWrap()
            Spacer()
            statusPill
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border, lineWidth: 0.8).allowsHitTesting(false))
    }
    private var promoBanner: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("复盘摘要").font(.caption).foregroundStyle(Theme.cyan)
                Text("交易复盘").font(.system(size: 16, weight: .bold))
                Text("胜率 · 盈亏比 · 手续费").font(UI.small).foregroundStyle(.secondary)
            }
            Spacer()
            TidexLogoMark(size: 44).opacity(0.9)
            NavigationLink { ReviewView() } label: {
                Text("查看复盘 >").font(UI.smallBold).foregroundStyle(.black)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Theme.cyan, in: Capsule()).contentShape(Capsule())
            }.buttonStyle(PressableButtonStyle())
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.cyan.opacity(0.35), lineWidth: 0.8).allowsHitTesting(false))
    }

    private var quickEntries: some View {
        HStack(spacing: 10) {
            QuickEntry(systemName: "arrow.down", title: "充值", tint: Theme.cyan) { showDeposit = true }
            QuickEntry(systemName: "arrow.up", title: "转账",
                       tint: Theme.cyan) { showTransferOut = true }
            QuickEntry(systemName: "arrow.left.arrow.right", title: "划转",
                       tint: Theme.cyan) { showTransfer = true }
            QuickEntry(systemName: "square.grid.2x2", title: "更多",
                       tint: Theme.cyan) { showSupport = true }
        }
        .frame(maxWidth: .infinity)
    }

    private func quickLabel(systemName: String, title: String,
                            tint: Color) -> some View {
        VStack(spacing: 7) {
            ZStack {
                Circle().fill(tint.opacity(0.20)).frame(width: 52, height: 52)
                Circle().stroke(tint.opacity(0.55), lineWidth: 1)
                    .frame(width: 52, height: 52)
                Image(systemName: systemName)
                    .font(.system(size: 16.0, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text(L10n.t(title)).font(UI.small).foregroundStyle(.primary).noWrap()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .solidCard(cornerRadius: 22)
    }

    private func coinSection(title: String, subtitle: String,
                             tickers: [Ticker], rankTab: RankTab) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: title, subtitle: subtitle)
                NavigationLink {
                    RankingView(tab: $tab, initial: rankTab)
                } label: {
                    Text("查看全部 >").font(UI.small).foregroundStyle(.secondary)
                        .noWrap()
                }
            }
            VStack(spacing: 0) {
                if tickers.isEmpty {
                    Text("等行情连接…").font(UI.body).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 22)
                }
                ForEach(Array(tickers.enumerated()), id: \.element.id) { pair in
                    Button {
                        market.setDetailSymbol(pair.element.symbol)
                        tab = 2
                    } label: {
                        TickerRow(ticker: pair.element, showSparkline: true, pricePill: false)
                    }
                    .buttonStyle(PressableButtonStyle())
                    if pair.offset < tickers.count - 1 {
                        Divider().padding(.leading, 52).opacity(0.5)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - 行情列表行（设计稿：图标 / 币种+成交额 / 走势 / 最新价+涨跌）

struct TickerRow: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    var ticker: Ticker
    var showStar: Bool = false
    var showSparkline: Bool = false
    var pricePill: Bool = false

    private var redUp: Bool { appStore.current?.redUp ?? true }
    private var changeColor: Color {
        Theme.changeColor(ticker.changePercent, redUp: redUp)
    }

    var body: some View {
        HStack(spacing: 10) {
            if showStar {
                Button {
                    appStore.toggleFavorite(ticker.symbol)
                    Haptics.tap()
                } label: {
                    Image(systemName: (appStore.current?.favorites
                        .contains(ticker.symbol) ?? false) ? "star.fill" : "star")
                        .font(.system(size: 12.0))
                        .foregroundStyle(.yellow)
                }
                .buttonStyle(PressableButtonStyle())
            }
            CoinIconView(symbol: ticker.symbol, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                CoinNameLabel(symbol: ticker.symbol,
                              font: .system(size: 13.0, weight: .semibold))
                Text("24h量 \(Fmt.compact(ticker.quoteVolume))")
                    .font(.caption).foregroundStyle(.secondary).noWrap()
            }
            Spacer(minLength: 6)
            if showSparkline {
                if let values = market.sparklines[ticker.symbol],
                   values.count > 1 {
                    Sparkline(values: values, color: changeColor)
                        .frame(width: 58, height: 26)
                } else {
                    Color.clear.frame(width: 58, height: 26)
                }
            }
            VStack(alignment: .trailing, spacing: 3) {
                PriceText(value: ticker.price,
                          flashDirection: market.flash[ticker.symbol] ?? 0,
                          redUp: redUp,
                          font: .system(size: 13.0, weight: .semibold)
                              .monospacedDigit())
                if pricePill {
                    Text(Fmt.pct(ticker.changePercent))
                        .font(.system(size: 11.0, weight: .bold).monospacedDigit())
                        .foregroundStyle(.black)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(changeColor,
                                    in: RoundedRectangle(cornerRadius: 8))
                } else {
                    Text(Fmt.pct(ticker.changePercent))
                        .font(.system(size: 11.0, weight: .semibold).monospacedDigit())
                        .foregroundStyle(changeColor)
                }
            }
        }
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .onAppear { if showSparkline { market.ensureSparkline(ticker.symbol) } }
    }
}

// MARK: - 行情页（设计稿 03：标题、搜索框、自选/现货/合约/涨幅、列头）

struct MarketView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @Binding var tab: Int
    @AppStorage("tidexTradeContract") private var tradeContract = false
    @State private var search = ""
    @State private var mode = 0 // 0 自选 1 最近 2 现货 3 合约 4 涨幅
    @State private var sortMode = "成交额"

    private var rows: [Ticker] {
        // 现货页只列现货全部，合约页列永续全部（永续价），
        // 搜索时跨全部币（现货+永续独有）都能搜到。
        var list: [Ticker]
        if mode == 3 && search.isEmpty && !market.perpTickers.isEmpty {
            list = Array(market.perpTickers.values)
        } else {
            list = Array(market.tickers.values)
            if mode == 2 && search.isEmpty && !market.spotSymbols.isEmpty {
                list = list.filter { market.spotSymbols.contains($0.symbol) }
            }
            if mode == 3 && search.isEmpty && !market.perpSymbols.isEmpty {
                list = list.filter { market.perpSymbols.contains($0.symbol) }
            }
        }
        let custom = appStore.current?.customNames ?? [:]
        if mode == 0 && search.isEmpty {
            let order = TradingEngine.sortedFavorites(
                favorites: appStore.current?.favorites ?? [],
                pinned: appStore.current?.pinnedFavorites ?? [])
            let bySymbol = Dictionary(uniqueKeysWithValues: list.map { ($0.symbol, $0) })
            return order.compactMap { bySymbol[$0] }
        }
        if mode == 1 && search.isEmpty {
            let order = appStore.current?.recentSymbols ?? []
            let bySymbol = Dictionary(uniqueKeysWithValues: list.map { ($0.symbol, $0) })
            return order.compactMap { bySymbol[$0] }
        }
        if mode == 0 {
            let favs = Set(appStore.current?.favorites ?? [])
            list = list.filter { favs.contains($0.symbol) }
        }
        if !search.isEmpty {
            list = list.filter {
                CoinAlias.matches(symbol: $0.symbol, query: search, custom: custom)
            }
            return CoinAlias.sortForSearch(list, query: search, custom: custom)
        }
        if mode == 4 {
            list.sort { $0.changePercent > $1.changePercent }
            return list
        }
        if mode == 5 {
            list.sort { $0.changePercent < $1.changePercent }
            return list
        }
        if mode == 1 {
            let recentSet = Set(appStore.current?.recentSymbols ?? [])
            list = list.filter { recentSet.contains($0.symbol) }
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
            VStack(spacing: 12) {
                header
                SearchField(text: $search)
                    .padding(.horizontal, UI.pageMargin)
                tabRow
                columnHeader
                content
            }
            .padding(.top, 6)
            .bottomBarClearance()
            .appBackground()
            .navigationBarHidden(true)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Spacer(); Text("行情").font(.system(size: 17.0, weight: .bold)); Spacer()
            Spacer()
            HStack(spacing: 5) {
                Circle()
                    .fill(market.isConnected ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(market.isConnected ? "实时" : "重连中")
                    .font(.system(size: 11.0, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            NavigationLink {
                SettingsView()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 16.0, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(PressableButtonStyle())
        }
        .padding(.horizontal, UI.pageMargin)
    }

    private var tabRow: some View {
        HStack(spacing: 8) {
            UnderlineTabs(titles: ["自选", "现货", "合约", "涨幅榜", "跌幅榜"],
                          selected: Binding(get: { [0,2,3,4,5][min(max(mode,0),5)] }, set: { mode = [0,2,3,4,5][min(max($0,0),5)] }))
            Menu {
                ForEach(["成交额", "涨幅", "跌幅", "价格"], id: \.self) { item in
                    Button(L10n.t(item)) { sortMode = item }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(L10n.t(sortMode)).font(UI.smallBold).noWrap()
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 11.0, weight: .semibold))
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, UI.pageMargin)
        .onChange(of: mode) { _, newMode in
            if newMode == 2 { tradeContract = false }
            if newMode == 3 { tradeContract = true }
        }
    }

    private var columnHeader: some View {
        HStack(spacing: 10) {
            Text("交易对 / 24h成交额")
            Spacer()
            Text("走势").frame(width: 58, alignment: .center)
            Text("最新价 / 24h涨跌").frame(width: 104, alignment: .trailing)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.horizontal, UI.pageMargin)
    }

    @ViewBuilder
    private var content: some View {
        if market.tickers.isEmpty {
            Spacer()
            ProgressView()
            Text("正在连接币安公开行情…").foregroundStyle(.secondary)
            Text("连不上就开节点，或点下面重连。不会用假数据代替。")
                .font(.caption).foregroundStyle(.secondary)
            Button("重新连接") { market.reconnectNow() }
                .buttonStyle(.borderedProminent)
            Spacer()
        } else if mode == 0 && search.isEmpty {
            favoritesList
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { pair in
                        Button {
                            pick(pair.element.symbol)
                        } label: {
                            TickerRow(ticker: pair.element, showStar: true,
                                      showSparkline: true)
                        }
                        .buttonStyle(PressableButtonStyle())
                        if pair.offset < rows.count - 1 {
                            Divider().padding(.leading, 76).opacity(0.45)
                        }
                    }
                    if rows.isEmpty {
                        EmptyStateView(systemName: "magnifyingglass",
                                       title: "没搜到这个币",
                                       subtitle: "换中文名、拼音或代码再试")
                    }
                }
                .padding(.horizontal, UI.pageMargin)
                .padding(.bottom, 28)
            }
        }
    }

    private var favoritesList: some View {
        List {
            ForEach(rows) { ticker in
                Button {
                    pick(ticker.symbol)
                } label: {
                    TickerRow(ticker: ticker, showStar: true,
                              showSparkline: true)
                }
                .buttonStyle(PressableButtonStyle())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 20,
                                          bottom: 0, trailing: 20))
                .swipeActions(edge: .leading) {
                    let pinned = (appStore.current?.pinnedFavorites ?? [])
                        .contains(ticker.symbol)
                    Button {
                        appStore.togglePin(ticker.symbol)
                        Haptics.tap()
                    } label: {
                        Label(pinned ? "取消置顶" : "置顶",
                              systemImage: pinned ? "pin.slash" : "pin.fill")
                    }
                    .tint(Theme.gold)
                }
                .contextMenu {
                    let pinned = (appStore.current?.pinnedFavorites ?? [])
                        .contains(ticker.symbol)
                    Button {
                        appStore.togglePin(ticker.symbol)
                    } label: {
                        Label(pinned ? "取消置顶" : "置顶自选",
                              systemImage: pinned ? "pin.slash" : "pin.fill")
                    }
                }
            }
            .onMove { from, to in
                appStore.moveFavorites(from: from, to: to)
            }
            if rows.isEmpty {
                EmptyStateView(systemName: "star",
                               title: "还没有自选",
                               subtitle: "在现货列表点星星添加，右滑置顶，长按拖动排序")
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16,
                                              bottom: 0, trailing: 16))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func pick(_ symbol: String) {
        if mode == 2 { tradeContract = false }
        if mode == 3 { tradeContract = true }
        market.setDetailSymbol(symbol)
        tab = 2
    }
}
