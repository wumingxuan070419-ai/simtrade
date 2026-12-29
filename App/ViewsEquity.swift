import SwiftUI

// MARK: - 资产走势图（数据来自本账号真实权益记录，不编造）

enum EquityRange: String, CaseIterable {
    case day = "24H"
    case week = "7D"
    case month = "30D"
    case all = "全部"
    var seconds: TimeInterval? {
        switch self {
        case .day: return 24 * 3600
        case .week: return 7 * 24 * 3600
        case .month: return 30 * 24 * 3600
        case .all: return nil
        }
    }
}

func equityPoints(in history: [EquityPoint], range: EquityRange,
                  now: Date = Date()) -> [EquityPoint] {
    let sorted = history.sorted { $0.time < $1.time }
    guard let seconds = range.seconds else {
        return downsampleEquity(resampleEquity(sorted, range: range))
    }
    let cutoff = now.addingTimeInterval(-seconds)
    var result = sorted.filter { $0.time >= cutoff && $0.time <= now }
    // 区间开始前最后一个点钳到区间起点，曲线从左轴开始画，
    // 不把区间外的时间带进来（否则四档横轴看起来一样）
    if let before = sorted.last(where: { $0.time < cutoff }) {
        result.insert(EquityPoint(time: cutoff, equity: before.equity,
                                  backfilled: before.backfilled), at: 0)
    }
    return downsampleEquity(resampleEquity(result, range: range))
}

/// 按区间重采样聚合（v2.2.2）：24H 分钟点（记录本身分钟级，等于原始点）、
/// 7D 每小时一桶、30D/全部每天一桶，每桶取最后一个真实记录值。
/// 数据只有今天时旧版四档是同一点集、只变时间标签；聚合后点数真变：
/// 24H 细线、7D 粗折线、30D/全部只剩首尾近直（数据攒够天数后
/// 30D 与全部才分得开，这是真实数据如此，不编点）。
/// 首点保留原始点锚住左边缘、末桶末点即最新点贴右边缘，曲线拉满整宽。
func resampleEquity(_ points: [EquityPoint], range: EquityRange) -> [EquityPoint] {
    guard points.count > 2 else { return points }
    let calendar = Calendar.current
    let units: Set<Calendar.Component>
    switch range {
    case .day: units = [.year, .month, .day, .hour, .minute]
    case .week: units = [.year, .month, .day, .hour]
    case .month, .all: units = [.year, .month, .day]
    }
    func bucketStart(_ date: Date) -> Date {
        calendar.date(from: calendar.dateComponents(units, from: date)) ?? date
    }
    var result: [EquityPoint] = []
    var currentBucket: Date? = nil
    for point in points {
        let bucket = bucketStart(point.time)
        if bucket == currentBucket, !result.isEmpty {
            result[result.count - 1] = point // 同桶只留最后值
        } else {
            result.append(point)
            currentBucket = bucket
        }
    }
    // 首桶的最后值不是区间首点时把首点补回最前面，左边缘不悬空
    if let first = points.first, let aggregatedFirst = result.first,
       aggregatedFirst.time != first.time {
        result.insert(first, at: 0)
    }
    return result
}

/// 点太多时抽稀到约 300 个（保留首尾），长区间不卡、形状还在。
func downsampleEquity(_ points: [EquityPoint], limit: Int = 300) -> [EquityPoint] {
    guard points.count > limit, limit > 1 else { return points }
    let strideCount: Int = Int(ceil(Double(points.count) / Double(limit)))
    var result: [EquityPoint] = []
    for (index, point) in points.enumerated() where index % strideCount == 0 {
        result.append(point)
    }
    if let last = points.last, result.last?.time != last.time {
        result.append(last)
    }
    return result
}

/// 平滑曲线 + 渐变填充，长按拖动看当时时间/总资产/盈亏。
struct EquityChartView: View {
    var points: [EquityPoint]
    var redUp: Bool
    var range: EquityRange = .all // 横轴窗口按区间定，不按数据首尾
    var height: CGFloat = 110
    var signedAxis: Bool = false // 盈亏曲线数值带正负号，总资产不带
    var hideAmounts: Bool = false // 隐私隐藏：数值轴/长按提示打码，防推算金额
    @State private var selected: Int? = nil

    private var pnl: Double {
        guard let first = points.first, let last = points.last else { return 0 }
        return last.equity - first.equity
    }
    private var color: Color { pnl == 0 ? Theme.cyan : Theme.changeColor(pnl, redUp: redUp) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if let selected, points.indices.contains(selected) {
                    let point = points[selected]
                    let base: Double = points.first?.equity ?? point.equity
                    let diff: Double = point.equity - base
                    Text(hideAmounts
                         ? "\(Fmt.day(point.time))  总资产 ••••  盈亏 ••••"
                         : "\(Fmt.day(point.time))  总资产 \(Fmt.money(point.equity))  盈亏 \(diff >= 0 ? "+" : "")\(Fmt.money(diff))")
                        .font(UI.numSmall).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.75)
                } else if points.count > 1 {
                    Text("长按看当时资产")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .frame(height: 16)
            if points.count < 2 {
                placeholderChart
            } else {
                GeometryReader { geo in
                    Canvas { context, size in
                        draw(context: context, size: size)
                    }
                    .gesture(
                        LongPressGesture(minimumDuration: 0.25)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .onChanged { value in
                                guard case .second(true, let drag?) = value else { return }
                                // 按拉满后的实际 x 坐标找最近点，
                                // 点疏密不均时也对得上手指位置
                                let pts = coordinates(size: geo.size)
                                guard !pts.isEmpty else { return }
                                var best = 0
                                var bestDist = CGFloat.greatestFiniteMagnitude
                                for (index, point) in pts.enumerated() {
                                    let dist = abs(point.x - drag.location.x)
                                    if dist < bestDist {
                                        bestDist = dist
                                        best = index
                                    }
                                }
                                selected = best
                            }
                            .onEnded { _ in selected = nil }
                    )
                }
                .frame(height: height)
            }
        }
    }

    /// 记录不够时的设计稿式占位：虚线网格 + 发光平线 + 说明，不编走势数据。
    private var placeholderChart: some View {
        VStack(spacing: 2) {
            Canvas { context, size in
                let plotH: CGFloat = max(size.height - 18, 10)
                for i in 0...3 {
                    let gy: CGFloat = plotH * CGFloat(i) / 3
                    var grid = Path()
                    grid.move(to: CGPoint(x: 0, y: gy))
                    grid.addLine(to: CGPoint(x: size.width, y: gy))
                    context.stroke(grid, with: .color(.primary.opacity(0.08)),
                                   style: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                }
                let midY: CGFloat = plotH * 0.55
                var line = Path()
                line.move(to: CGPoint(x: 0, y: midY))
                line.addLine(to: CGPoint(x: size.width, y: midY))
                var fill = line
                fill.addLine(to: CGPoint(x: size.width, y: plotH))
                fill.addLine(to: CGPoint(x: 0, y: plotH))
                fill.closeSubpath()
                context.fill(fill, with: .linearGradient(
                    Gradient(colors: [Theme.cyan.opacity(0.22),
                                      Theme.cyan.opacity(0.02)]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: plotH)))
                context.stroke(line, with: .color(Theme.cyan.opacity(0.35)),
                               lineWidth: 5)
                context.stroke(line, with: .color(Theme.cyan), lineWidth: 2)
                context.fill(Path(ellipseIn: CGRect(
                    x: size.width - 4, y: midY - 4, width: 8, height: 8)),
                    with: .color(Theme.cyan))
                context.fill(Path(ellipseIn: CGRect(
                    x: size.width - 2, y: midY - 2, width: 4, height: 4)),
                    with: .color(.white))
                let domain = timeDomain
                let midTime = Date(timeIntervalSince1970:
                    (domain.start.timeIntervalSince1970
                     + domain.end.timeIntervalSince1970) / 2)
                for (text, x) in [(axisTimeLabel(domain.start), CGFloat(30)),
                                  (axisTimeLabel(midTime), size.width / 2),
                                  (axisTimeLabel(domain.end),
                                   max(size.width - 30, 30))] {
                    context.draw(Text(L10n.t(text))
                        .font(.system(size: 9.0).monospacedDigit())
                        .foregroundColor(.secondary),
                        at: CGPoint(x: x, y: plotH + 9))
                }
            }
            // 提示文字放曲线下方，不盖住曲线
            Text("记录积累中，交易一段时间后显示真实走势")
                .font(.caption2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: height)
    }

    // 绘图区拉满整宽：数值刻度画在图内右上角，不再在右侧留 52pt
    // 把曲线挤窄；只给底部时间轴留位置。
    private var axisBottomInset: CGFloat { 18 }

    private func valueRange() -> (lo: Double, hi: Double) {
        let values = points.map { $0.equity }
        let minV = values.min() ?? 0
        let maxV = values.max() ?? 0
        let span: Double = max(maxV - minV, max(abs(maxV) * 0.001, 0.01))
        let pad: Double = span * 0.12
        return (minV - pad, maxV + pad)
    }

    /// 横轴窗口（v2.2.1）：按区间内实际数据首尾定宽，首点贴左边缘、
    /// 末点贴右边缘，曲线拉满整宽。旧版按 [现在-区间, 现在] 定宽，
    /// 数据只有一两天时 7D/30D 曲线只剩右边一小段挤着。
    /// 区间过滤仍在 equityPoints 做：切区间进来的点不同、形状和
    /// 时间轴标签（首/中/末实际时间）都跟着变。
    private var timeDomain: (start: Date, end: Date) {
        if let first = points.first, let last = points.last,
           last.time > first.time {
            return (first.time, last.time)
        }
        if let only = points.first {
            return (only.time.addingTimeInterval(-3600),
                    only.time.addingTimeInterval(3600))
        }
        let end = Date()
        let seconds = range.seconds ?? 24 * 3600
        return (end.addingTimeInterval(-seconds), end)
    }

    private func coordinates(size: CGSize) -> [CGPoint] {
        guard points.count > 1 else { return [] }
        let range = valueRange()
        let plotW = max(size.width, 10)
        let plotH = max(size.height - axisBottomInset, 10)
        let domain = timeDomain
        let t0 = domain.start.timeIntervalSince1970
        let tSpan: Double = max(domain.end.timeIntervalSince1970 - t0, 1)
        return points.map { point in
            let ratio = (point.time.timeIntervalSince1970 - t0) / tSpan
            let x = plotW * CGFloat(min(max(ratio, 0), 1))
            let y = plotH * CGFloat(1.0 - (point.equity - range.lo) / (range.hi - range.lo))
            return CGPoint(x: x, y: y)
        }
    }

    private func axisTimeLabel(_ date: Date) -> String {
        let f = DateFormatter()
        switch range {
        case .day, .week: f.dateFormat = "M/d HH:mm"
        case .month: f.dateFormat = "M/d"
        case .all: f.dateFormat = "yyyy/M/d"
        }
        return f.string(from: date)
    }

    private func smoothPath(_ pts: [CGPoint]) -> Path {
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: first)
        if pts.count == 2 {
            path.addLine(to: pts[1])
            return path
        }
        for i in 1..<pts.count {
            let prev = pts[i - 1]
            let cur = pts[i]
            let mid = CGPoint(x: (prev.x + cur.x) / 2, y: (prev.y + cur.y) / 2)
            if i == 1 {
                path.addLine(to: mid)
            } else {
                path.addQuadCurve(to: mid, control: prev)
            }
            if i == pts.count - 1 {
                path.addQuadCurve(to: cur, control: cur)
            }
        }
        return path
    }

    private func draw(context: GraphicsContext, size: CGSize) {
        let pts = coordinates(size: size)
        guard pts.count > 1, let first = pts.first, let last = pts.last else { return }
        let plotW = max(size.width, 10)
        let plotH = max(size.height - axisBottomInset, 10)
        // 数值轴：网格线拉满整宽，刻度值画在图内右缘（右对齐），
        // 不占绘图宽度，曲线两边都贴边。
        let range = valueRange()
        for i in 0...3 {
            let gy = plotH * CGFloat(i) / 3
            var grid = Path()
            grid.move(to: CGPoint(x: 0, y: gy))
            grid.addLine(to: CGPoint(x: plotW, y: gy))
            context.stroke(grid, with: .color(.primary.opacity(0.08)), lineWidth: 0.5)
            let value = range.hi - (range.hi - range.lo) * Double(i) / 3
            context.draw(
                Text(hideAmounts ? "••••"
                     : (signedAxis && value >= 0 ? "+\(Fmt.money(value))" : Fmt.money(value)))
                    .font(.system(size: 9.0).monospacedDigit())
                    .foregroundColor(.secondary),
                at: CGPoint(x: plotW - 2, y: gy + (i == 0 ? 6 : -6)),
                anchor: .trailing)
        }
        // 时间轴：区间内数据首 / 中 / 末的实际时间，随 24H/7D/30D/全部变
        do {
            let domain = timeDomain
            let midTime = Date(timeIntervalSince1970:
                (domain.start.timeIntervalSince1970
                 + domain.end.timeIntervalSince1970) / 2)
            let labels: [(String, CGFloat)] = [
                (axisTimeLabel(domain.start), 30),
                (axisTimeLabel(midTime), plotW / 2),
                (axisTimeLabel(domain.end), max(plotW - 30, 30))
            ]
            for (text, x) in labels {
                context.draw(
                    Text(L10n.t(text)).font(.system(size: 9.0).monospacedDigit())
                        .foregroundColor(.secondary),
                    at: CGPoint(x: x, y: plotH + axisBottomInset / 2 + 1))
            }
        }
        let line = smoothPath(pts)
        var fill = line
        fill.addLine(to: CGPoint(x: last.x, y: plotH))
        fill.addLine(to: CGPoint(x: first.x, y: plotH))
        fill.closeSubpath()
        context.fill(fill, with: .linearGradient(
            Gradient(colors: [color.opacity(0.32), color.opacity(0.02)]),
            startPoint: CGPoint(x: 0, y: 0),
            endPoint: CGPoint(x: 0, y: plotH)))
        context.stroke(line, with: .color(color.opacity(0.35)), lineWidth: 5)
        context.stroke(line, with: .color(color), lineWidth: 2)
        context.fill(Path(ellipseIn: CGRect(x: last.x - 3.5, y: last.y - 3.5,
                                            width: 7, height: 7)),
                     with: .color(color))
        context.fill(Path(ellipseIn: CGRect(x: last.x - 1.5, y: last.y - 1.5,
                                            width: 3, height: 3)),
                     with: .color(.white))
        if let selected, pts.indices.contains(selected) {
            let p = pts[selected]
            var guide = Path()
            guide.move(to: CGPoint(x: p.x, y: 0))
            guide.addLine(to: CGPoint(x: p.x, y: plotH))
            context.stroke(guide, with: .color(.secondary.opacity(0.5)),
                           style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            context.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)),
                         with: .color(color))
        }
    }
}

struct EquityRangePicker: View {
    @Binding var range: EquityRange
    var body: some View {
        HStack(spacing: 0) {
            ForEach(EquityRange.allCases, id: \.self) { item in
                Button {
                    range = item
                    Haptics.tap()
                } label: {
                    Text(L10n.t(item.rawValue))
                        .font(.system(size: 11.0, weight: .semibold))
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(range == item
                                    ? LinearGradient(
                                        colors: [Theme.cyan,
                                                 Color(red: 0.12, green: 0.48, blue: 0.98)],
                                        startPoint: .leading, endPoint: .trailing)
                                    : LinearGradient(
                                        colors: [Color.clear, Color.clear],
                                        startPoint: .leading, endPoint: .trailing),
                                    in: Capsule())
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
                .foregroundStyle(range == item ? Color.white : Color.secondary)
            }
        }
    }
}

// MARK: - 盈亏分析页

struct PnLAnalysisView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var market: MarketStore
    @State private var range: EquityRange = .week

    private var account: UserAccount? { appStore.current }
    private var redUp: Bool { account?.redUp ?? true }
    private var history: [EquityPoint] {
        (account?.equityHistory ?? []).sorted { $0.time < $1.time }
    }
    /// 累计收益 = 总资产 - 初始 10,000 虚拟资金（真实记录推导，不手动改）。
    private var cumulativePoints: [EquityPoint] {
        equityPoints(in: history, range: range)
            .map { EquityPoint(time: $0.time, equity: $0.equity - 10_000.0) }
    }
    private var totalPnL: Double {
        (account?.equity(prices: FuturesStore.shared.mergedPrices(spot: market.prices)) ?? 10_000) - 10_000.0
    }

    /// 每日盈亏：当天最后一个记录点 - 前一个有记录日的最后点。
    /// 没记录的日子不编，柱状图只画有记录的相邻日。
    private var dailyPnL: [DailyPnL] {
        let calendar = Calendar.current
        var lastByDay: [Date: EquityPoint] = [:]
        for point in history {
            let day = calendar.startOfDay(for: point.time)
            if let existing = lastByDay[day], existing.time > point.time { continue }
            lastByDay[day] = point
        }
        let days = lastByDay.keys.sorted()
        var result: [DailyPnL] = []
        for i in days.indices {
            guard let point = lastByDay[days[i]] else { continue }
            let base: Double
            if i == 0 {
                base = 10_000.0
            } else if let prev = lastByDay[days[i - 1]] {
                base = prev.equity
            } else { continue }
            result.append(DailyPnL(day: days[i], pnl: point.equity - base))
        }
        return result
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("累计收益（USDT）").font(UI.body)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    Text("\(totalPnL >= 0 ? "+" : "")\(Fmt.money(totalPnL))")
                        .font(.system(size: 20, weight: .bold).monospacedDigit())
                        .foregroundStyle(Theme.changeColor(totalPnL, redUp: redUp))
                    EquityRangePicker(range: $range)
                    EquityChartView(points: cumulativePoints, redUp: redUp, range: range, height: 150, signedAxis: true)
                    Text("数据来自本账号真实成交与行情记录；App 没打开的时段按持仓币种历史K线补算，补不了的留空，不编造。")
                        .font(.caption2).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .solidCard(cornerRadius: 14)

                dailyBars
                calendarView
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .bottomBarClearance()
        .appBackground()
        .navigationTitle("盈亏分析")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var dailyBars: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("每日盈亏").font(UI.bodyBold)
            let rows = Array(dailyPnL.suffix(30))
            if rows.isEmpty {
                Text("还没有记录").font(UI.small).foregroundStyle(.secondary)
            } else {
                let maxAbs: Double = max(rows.map { abs($0.pnl) }.max() ?? 1.0, 0.01)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(rows) { row in
                            VStack(spacing: 3) {
                                Text("\(row.pnl >= 0 ? "+" : "")\(Fmt.money(row.pnl))")
                                    .font(.system(size: 9.0).monospacedDigit())
                                    .foregroundStyle(Theme.changeColor(row.pnl, redUp: redUp))
                                    .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                ZStack(alignment: .bottom) {
                                    Rectangle().fill(Color.clear)
                                        .frame(width: 22, height: 90)
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Theme.changeColor(row.pnl, redUp: redUp))
                                        .frame(width: 22,
                                               height: max(3, 90 * CGFloat(abs(row.pnl) / maxAbs)))
                                }
                                Text(dayLabel(row.day))
                                    .font(.system(size: 9.0).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 14)
    }

    private var calendarView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("盈亏日历（本月）").font(UI.bodyBold)
            let calendar = Calendar.current
            let now = Date()
            let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
            let dayCount = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
            let firstWeekday = calendar.component(.weekday, from: monthStart) // 1=周日
            let blanks = firstWeekday - 1
            let pnlByDay = Dictionary(uniqueKeysWithValues: dailyPnL.map {
                (calendar.startOfDay(for: $0.day), $0.pnl)
            })
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7),
                      spacing: 4) {
                ForEach(["日", "一", "二", "三", "四", "五", "六"], id: \.self) { label in
                    Text(L10n.t(label)).font(.caption2).foregroundStyle(.secondary)
                }
                ForEach(0..<blanks, id: \.self) { _ in
                    Color.clear.frame(height: 40)
                }
                ForEach(1...dayCount, id: \.self) { day in
                    let date = calendar.date(byAdding: .day, value: day - 1, to: monthStart) ?? monthStart
                    let pnl = pnlByDay[calendar.startOfDay(for: date)]
                    VStack(spacing: 1) {
                        Text("\(day)").font(.system(size: 11.0, weight: .semibold))
                        if let pnl {
                            Text("\(pnl >= 0 ? "+" : "")\(Fmt.money(pnl))")
                                .font(.system(size: 8.0).monospacedDigit())
                                .lineLimit(1).minimumScaleFactor(0.6)
                        } else {
                            Text("--").font(.system(size: 8.0)).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(
                        pnl.map { Theme.changeColor($0, redUp: redUp).opacity(0.16) }
                            ?? Color.primary.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: 7))
                    .foregroundStyle(pnl.map { Theme.changeColor($0, redUp: redUp) } ?? Color.primary)
                }
            }
            Text("没记录的日子显示 --，不编造。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 14)
    }

    private func dayLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f.string(from: date)
    }
}


struct DailyPnL: Identifiable {
    var day: Date
    var pnl: Double
    var id: Date { day }
}
