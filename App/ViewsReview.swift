import SwiftUI

// MARK: - 复盘（只用真实记录，老数据缺字段显示 --）

struct ReviewView: View {
    @EnvironmentObject var appStore: AppStore
    @State private var search = ""
    @State private var sideFilter = "全部"     // 全部 / 多 / 空
    @State private var leverageFilter = "全部" // 全部 / ≤10x / 11-50x / >50x
    @State private var timeFilter = "全部"     // 全部 / 7天 / 30天 / 90天
    @State private var selectedClosed: ClosedPosition? = nil

    private var account: UserAccount? { appStore.current }

    private func timeOK(_ date: Date) -> Bool {
        switch timeFilter {
        case "7天": return date >= Date().addingTimeInterval(-7 * 24 * 3600)
        case "30天": return date >= Date().addingTimeInterval(-30 * 24 * 3600)
        case "90天": return date >= Date().addingTimeInterval(-90 * 24 * 3600)
        default: return true
        }
    }
    private func symbolOK(_ symbol: String) -> Bool {
        search.isEmpty || CoinAlias.matches(
            symbol: symbol, query: search, custom: account?.customNames ?? [:])
    }
    private func leverageOK(_ leverage: Double) -> Bool {
        switch leverageFilter {
        case "≤10x": return leverage <= 10
        case "11-50x": return leverage > 10 && leverage <= 50
        case ">50x": return leverage > 50
        default: return true
        }
    }

    private var closed: [ClosedPosition] {
        (account?.closedPositions ?? []).filter { item in
            symbolOK(item.symbol) && timeOK(item.closedAt)
                && leverageOK(item.leverage)
                && (sideFilter == "全部"
                    || (sideFilter == "多") == item.isLong)
        }
    }
    private var trades: [TradeRecord] {
        let all = (account?.trades ?? []) + (account?.contractTrades ?? [])
        return all.filter { symbolOK($0.symbol) && timeOK($0.time) }
    }
    private var funding: [FundingRecord] {
        (account?.fundingRecords ?? []).filter {
            symbolOK($0.symbol) && timeOK($0.time)
        }
    }
    private var metrics: TradingEngine.ReviewMetrics {
        TradingEngine.reviewMetrics(
            closed: closed, trades: trades, funding: funding,
            equity: account?.equityHistory ?? [])
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SearchField(text: $search)
                filterRow
                metricsCard
                Text("平仓记录（点开看明细和K线买卖点）")
                    .font(UI.bodyBold)
                if closed.isEmpty {
                    EmptyStateView(systemName: "chart.bar.xaxis",
                                   title: "暂无平仓记录",
                                   subtitle: "平仓后这里出胜率、盈亏比等复盘数据")
                }
                ForEach(closed) { item in
                    Button { selectedClosed = item } label: {
                        closedRow(item)
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
            .padding(.horizontal, UI.pageMargin)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .bottomBarClearance()
        .appBackground()
        .navigationTitle("复盘")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedClosed) { item in
            ClosedDetailView(closedID: item.id)
        }
    }

    private var filterRow: some View {
        HStack(spacing: 14) {
            menu(title: "多空：\(sideFilter)", options: ["全部", "多", "空"]) {
                sideFilter = $0
            }
            menu(title: "杠杆：\(leverageFilter)",
                 options: ["全部", "≤10x", "11-50x", ">50x"]) {
                leverageFilter = $0
            }
            menu(title: "时间：\(timeFilter)",
                 options: ["全部", "7天", "30天", "90天"]) {
                timeFilter = $0
            }
            Spacer()
        }
    }

    private func menu(title: String, options: [String],
                      pick: @escaping (String) -> Void) -> some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button(L10n.t(option)) { pick(option) }
            }
        } label: {
            HStack(spacing: 3) {
                Text(L10n.t(title)).font(UI.smallBold).noWrap()
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.0, weight: .bold))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4).padding(.vertical, 6)
            .contentShape(Rectangle())
        }
    }

    private var metricsCard: some View {
        let m = metrics
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                metric("胜率", m.winRate.map {
                    "\(String(format: "%.1f", $0 * 100))% (\(m.winCount)/\(m.closedCount))"
                } ?? "--")
                metric("盈亏比", m.profitLossRatio.map {
                    String(format: "%.2f", $0)
                } ?? "--")
                metric("已实现盈亏",
                       "\(m.totalPnL >= 0 ? "+" : "")\(Fmt.money(m.totalPnL))")
            }
            HStack(spacing: 8) {
                metric("总手续费", Fmt.money(m.totalFees))
                metric("总资金费", m.totalFunding.map {
                    "\($0 >= 0 ? "+" : "")\(Fmt.money($0))"
                } ?? "--")
                metric("最大回撤", m.maxDrawdownPercent.map {
                    "\(String(format: "%.2f", $0))%"
                } ?? "--")
            }
            HStack(spacing: 8) {
                metric("平均持仓", m.avgHoldingSeconds.map {
                    Self.durationText($0)
                } ?? "--")
                metric("平仓笔数", "\(m.closedCount)")
                metric("成交笔数", "\(trades.count)")
            }
            Text("只统计本账号真实记录；老数据没有资金费/开仓时间时显示 --。手续费为筛选范围内全部成交手续费，资金费为真实结算记录。")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .solidCard(cornerRadius: 16)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.t(title)).font(.caption2).foregroundStyle(.secondary).noWrap()
            Text(value).font(UI.num).noWrap()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func closedRow(_ item: ClosedPosition) -> some View {
        let summary = TradingEngine.closedDisplaySummary(
            item, allClosed: account?.closedPositions ?? [],
            openPositions: account?.contractPositions ?? [],
            contractTrades: account?.contractTrades ?? [])
        return HStack(spacing: 10) {
            CoinIconView(symbol: item.symbol, size: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(item.symbol).font(UI.bodyBold).noWrap()
                    Text(item.isLong ? "多" : "空")
                        .font(.caption.bold())
                        .foregroundStyle(item.isLong ? .red : .green)
                    Text("\(Int(item.leverage))x · \(item.reason)")
                        .font(.caption).foregroundStyle(.secondary).noWrap()
                }
                Text("开 \(Fmt.price(item.entryPrice)) → 平 \(Fmt.price(summary.closePrice)) · 量 \(Fmt.qty(summary.quantity))")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Text(Fmt.day(item.closedAt))
                    .font(.caption2).foregroundStyle(.secondary)
                if let note = item.note, !note.isEmpty {
                    Text("笔记：\(note)").font(UI.small).foregroundStyle(.cyan)
                        .lineLimit(1)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(summary.pnl >= 0 ? "+" : "")\(Fmt.money(summary.pnl))")
                    .font(UI.num)
                    .foregroundStyle(Theme.changeColor(
                        summary.pnl, redUp: account?.redUp ?? true))
                    .noWrap()
                if summary.isFinal {
                    Text("总共赚").font(.caption2.bold())
                        .foregroundStyle(Theme.cyan).noWrap()
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.0, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 14)
    }

    static func durationText(_ seconds: Double) -> String {
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟" }
        if seconds < 24 * 3600 {
            return String(format: L10n.t("%.1f 小时"), seconds / 3600)
        }
        return String(format: L10n.t("%.1f 天"), seconds / 86400)
    }
}

// MARK: - 历史平仓明细（K线标买卖点 + 笔记）

struct ClosedDetailView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @Environment(\.dismiss) private var dismiss
    var closedID: UUID
    @State private var candles: [Candle] = []
    @State private var openNoteText = ""
    @State private var noteText = ""
    @State private var message: String? = nil
    @State private var showShare = false

    private var closed: ClosedPosition? {
        appStore.current?.closedPositions.first(where: { $0.id == closedID })
    }
    private var redUp: Bool { appStore.current?.redUp ?? true }
    private func summary(_ closed: ClosedPosition) -> ClosedDisplaySummary {
        TradingEngine.closedDisplaySummary(
            closed, allClosed: appStore.current?.closedPositions ?? [],
            openPositions: appStore.current?.contractPositions ?? [],
            contractTrades: appStore.current?.contractTrades ?? [])
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let closed {
                    header(closed)
                    Button { showShare = true; Haptics.tap() } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "square.and.arrow.up")
                            Text("分享图").font(.system(size: 13.0, weight: .bold))
                        }
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Theme.cyan, in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(PressableButtonStyle())
                    .sheet(isPresented: $showShare) {
                        SharePosterSheet(data: SharePosterData(
                            symbol: closed.symbol, isLong: closed.isLong,
                            leverage: closed.leverage, marginMode: closed.marginMode,
                            roePercent: TradingEngine.shareROEPercent(
                                pnl: summary(closed).pnl,
                                margin: summary(closed).margin),
                            pnl: summary(closed).pnl,
                            entryPrice: closed.entryPrice,
                            exitPrice: summary(closed).closePrice,
                            exitLabel: "平仓价",
                            quantity: summary(closed).quantity,
                            margin: summary(closed).margin,
                            isClosed: true, date: closed.closedAt,
                            username: appStore.current?.nickname
                                ?? appStore.current?.username ?? "TIDEX",
                            avatarBase64: appStore.current?.avatarBase64,
                            isFinalTotal: summary(closed).isFinal))
                    }
                    detailCard(closed)
                    chartCard(closed)
                    noteCard(closed)
                } else {
                    Text("记录不存在").font(UI.body).foregroundStyle(.secondary)
                }
                if let message {
                    Text(L10n.t(message)).font(UI.smallBold).foregroundStyle(.cyan)
                }
            }
            .padding(18)
        }
        .bottomBarClearance()
        .presentationBackground(.thinMaterial)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task { await loadCandles() }
        .onAppear {
            openNoteText = closed?.openNote ?? ""
            noteText = closed?.note ?? ""
        }
    }

    private func header(_ closed: ClosedPosition) -> some View {
        HStack(spacing: 10) {
            CoinIconView(symbol: closed.symbol, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(closed.symbol) \(closed.isLong ? "多" : "空") \(Int(closed.leverage))x")
                    .font(.system(size: 15.0, weight: .bold))
                Text("\(closed.reason) · \(Fmt.day(closed.closedAt))")
                    .font(UI.small).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(summary(closed).pnl >= 0 ? "+" : "")\(Fmt.money(summary(closed).pnl)) USDT")
                .font(UI.num)
                .foregroundStyle(Theme.changeColor(summary(closed).pnl, redUp: redUp))
                .noWrap()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12.0, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .background(Color.primary.opacity(0.07), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(PressableButtonStyle())
        }
    }

    private func detailCard(_ closed: ClosedPosition) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            row("开仓价", Fmt.price(closed.entryPrice))
            row("平仓价", Fmt.price(closed.closePrice))
            row("数量", Fmt.qty(closed.quantity))
            row("保证金", "\(Fmt.money(closed.margin)) USDT")
            row("平仓手续费", "\(Fmt.money(closed.fee)) USDT")
            if summary(closed).isFinal {
                row("这仓总共赚",
                    "\(summary(closed).pnl >= 0 ? "+" : "")\(Fmt.money(summary(closed).pnl)) USDT")
                row("总保证金", "\(Fmt.money(summary(closed).margin)) USDT")
                row("总数量", Fmt.qty(summary(closed).quantity))
            }
            row("资金费", closed.fundingNet.map {
                "\($0 >= 0 ? "+" : "")\(Fmt.money($0)) USDT"
            } ?? "--")
            row("开仓时间", closed.openedAt.map { Fmt.day($0) } ?? "--")
            row("持仓时长", closed.openedAt.map {
                ReviewView.durationText(
                    closed.closedAt.timeIntervalSince($0))
            } ?? "--")
        }
        .padding(14)
        .solidCard(cornerRadius: 14)
    }

    private func chartCard(_ closed: ClosedPosition) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("K线买卖点").font(UI.bodyBold)
            if candles.isEmpty {
                Text("K线加载中或拉不到（不编造）")
                    .font(UI.small).foregroundStyle(.secondary)
                    .frame(height: 60)
            } else {
                KlineWebView(
                    poolID: "review",
                    symbol: closed.symbol,
                    interval: "15m",
                    candles: candles,
                    redUp: redUp,
                    dark: (appStore.current?.appearance ?? "dark") != "light",
                    mainIndicator: "MA",
                    subIndicators: ["VOL"],
                    positionLines: [
                        (closed.entryPrice, "开仓", "#22d3ee"),
                        (closed.closePrice, "平仓", "#f59e0b")
                    ],
                    tradeMarkers: markers(closed),
                    onNeedMore: { ([], false) })
                    .frame(height: 260)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(12)
        .solidCard(cornerRadius: 14)
    }

    private func markers(_ closed: ClosedPosition)
        -> [(time: Date, price: Double, label: String, color: String)] {
        var result: [(Date, Double, String, String)] = []
        if let openedAt = closed.openedAt {
            result.append((openedAt, closed.entryPrice,
                           closed.isLong ? "买开" : "卖开", "#22d3ee"))
        }
        result.append((closed.closedAt, closed.closePrice,
                       closed.isLong ? "卖平" : "买平", "#f59e0b"))
        return result
    }

    private func noteCard(_ closed: ClosedPosition) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("笔记（本地保存）").font(UI.bodyBold)
            TextField("开仓笔记", text: $openNoteText)
                .font(UI.small)
                .padding(.horizontal, 10).padding(.vertical, 10)
                .background(Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 9))
            TextField("平仓笔记", text: $noteText)
                .font(UI.small)
                .padding(.horizontal, 10).padding(.vertical, 10)
                .background(Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 9))
            Button("保存笔记") {
                appStore.setClosedNote(id: closed.id, note: openNoteText,
                                       isOpenNote: true)
                appStore.setClosedNote(id: closed.id, note: noteText,
                                       isOpenNote: false)
                message = "笔记已保存"
                Haptics.success()
            }
            .font(UI.bodyBold).foregroundStyle(.cyan)
        }
        .padding(14)
        .solidCard(cornerRadius: 14)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(L10n.t(title)).font(UI.small).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(UI.numSmall).noWrap()
        }
    }

    private func loadCandles() async {
        guard let closed else { return }
        let start = (closed.openedAt ?? closed.closedAt)
            .addingTimeInterval(-2 * 24 * 3600)
        let fetched = await MarketStore.fetchKlines(
            symbol: closed.symbol, interval: "15m", limit: 500, startTime: start,
            perpOnly: market.isPerpOnly(closed.symbol))
        candles = fetched.filter {
            $0.time <= closed.closedAt.addingTimeInterval(24 * 3600)
        }
    }
}

// MARK: - 成交明细（历史订单点开）

struct TradeDetailView: View {
    @EnvironmentObject var appStore: AppStore
    @Environment(\.dismiss) private var dismiss
    var trade: TradeRecord
    @State private var noteText = ""
    @State private var message: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                CoinIconView(symbol: trade.symbol, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(trade.symbol) \(trade.kind)")
                        .font(.system(size: 15.0, weight: .bold))
                    Text(Fmt.day(trade.time))
                        .font(UI.small).foregroundStyle(.secondary)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12.0, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .background(Color.primary.opacity(0.07), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(PressableButtonStyle())
            }
            VStack(alignment: .leading, spacing: 7) {
                row("方向", trade.side == .buy ? "买入" : "卖出")
                row("价格", Fmt.price(trade.price))
                row("数量", Fmt.qty(trade.quantity))
                row("手续费", "\(Fmt.money(trade.fee)) USDT")
                row("挂单/吃单", trade.isMaker.map { $0 ? "挂单" : "吃单" } ?? "--")
                row("滑点", trade.slippagePercent.map {
                    "\(String(format: "%.3f", $0))%"
                } ?? "--")
                row("金额", "\(Fmt.money(trade.total)) USDT")
                row("已实现盈亏", trade.realizedPnL.map {
                    "\($0 >= 0 ? "+" : "")\(Fmt.money($0)) USDT"
                } ?? "--")
            }
            .padding(14)
            .solidCard(cornerRadius: 14)
            TextField("笔记（本地保存）", text: $noteText)
                .font(UI.small)
                .padding(.horizontal, 10).padding(.vertical, 10)
                .background(Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 9))
            Button("保存笔记") {
                appStore.setTradeNote(id: trade.id, note: noteText)
                message = "笔记已保存"
                Haptics.success()
            }
            .font(UI.bodyBold).foregroundStyle(.cyan)
            if let message {
                Text(L10n.t(message)).font(UI.smallBold).foregroundStyle(.cyan)
            }
            Spacer()
        }
        .padding(18)
        .presentationBackground(.thinMaterial)
        .presentationDetents([.fraction(0.6)])
        .presentationDragIndicator(.visible)
        .onAppear { noteText = trade.note ?? "" }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(L10n.t(title)).font(UI.small).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(UI.numSmall).noWrap()
        }
    }
}
