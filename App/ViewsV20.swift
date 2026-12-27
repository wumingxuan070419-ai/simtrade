import SwiftUI
import UIKit

// MARK: - v2.0 分享图（按用户参考图布局：黑底、左上头像名字时间、右上品牌、
// 币种图标+永续|方向|杠杆、收益率大字白字、左下开仓/平仓均价、右下大箭头）

struct SharePosterData: Equatable {
    var symbol: String
    var isLong: Bool
    var leverage: Double
    var marginMode: MarginMode
    var roePercent: Double
    var pnl: Double
    var entryPrice: Double
    var exitPrice: Double      // 持仓=标记价，平仓=平仓价
    var exitLabel: String      // "标记价" / "平仓价"
    var quantity: Double
    var margin: Double
    var isClosed: Bool
    var date: Date
    var username: String
}

struct SharePosterView: View {
    var data: SharePosterData
    private var directionColor: Color {
        data.isLong ? Color(red: 0.10, green: 0.72, blue: 0.38)
                    : Color(red: 0.92, green: 0.20, blue: 0.28)
    }
    private var dateText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: data.date) + " (UTC+8)"
    }
    private var roeText: String {
        let v = data.roePercent
        return (v < 0 ? "-" : "") + String(format: "%.2f%%", abs(v))
    }

    // 参考图 558x437 比例逐项缩放：390x306
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color(red: 0.015, green: 0.02, blue: 0.02)
            bigArrow
                .frame(width: 132, height: 118)
                .padding(.trailing, 16).padding(.bottom, 12)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    defaultAvatar
                    VStack(alignment: .leading, spacing: 1) {
                        Text(data.username)
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(.white).lineLimit(1)
                        Text(dateText)
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.62))
                    }
                    Spacer()
                    HStack(spacing: 2) {
                        // 参考图品牌位箭头标
                        Canvas { c, sz in
                            var path = Path()
                            path.move(to: CGPoint(x: 1, y: sz.height * 0.55))
                            path.addLine(to: CGPoint(x: sz.width * 0.55, y: sz.height * 0.55))
                            path.addLine(to: CGPoint(x: sz.width * 0.55, y: sz.height * 0.18))
                            path.addLine(to: CGPoint(x: sz.width, y: sz.height * 0.18))
                            path.addLine(to: CGPoint(x: sz.width, y: sz.height))
                            path.addLine(to: CGPoint(x: sz.width * 0.72, y: sz.height))
                            path.addLine(to: CGPoint(x: sz.width * 0.72, y: sz.height * 0.48))
                            path.addLine(to: CGPoint(x: sz.width * 0.30, y: sz.height * 0.88))
                            path.addLine(to: CGPoint(x: 1, y: sz.height * 0.88))
                            path.closeSubpath()
                            c.fill(path, with: .color(.white))
                        }
                        .frame(width: 15, height: 15)
                        Text("TIDEX")
                            .font(.system(size: 19, weight: .heavy))
                            .italic()
                    }
                    .foregroundStyle(.white)
                    .padding(.top, 1)
                }
                HStack(spacing: 9) {
                    CoinIconView(symbol: data.symbol, size: 27)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(data.symbol)
                            .font(.system(size: 17.5, weight: .bold))
                            .foregroundStyle(.white).lineLimit(1)
                        HStack(spacing: 6) {
                            Text("永續").foregroundStyle(Color.white.opacity(0.72))
                            Text("|").foregroundStyle(Color.white.opacity(0.4))
                            Text(data.isLong ? "做多" : "做空")
                                .foregroundStyle(directionColor)
                            Text("|").foregroundStyle(Color.white.opacity(0.4))
                            Text("\(Int(data.leverage))x")
                                .foregroundStyle(directionColor)
                        }
                        .font(.system(size: 11.5, weight: .medium))
                    }
                }
                .padding(.top, 24)
                Text(roeText)
                    .font(.system(size: 43, weight: .heavy).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .padding(.top, 13)
                Spacer(minLength: 10)
                HStack(alignment: .bottom, spacing: 0) {
                    priceCell("開倉均價", data.entryPrice)
                    priceCell(data.isClosed ? "平倉均價" : "標記價", data.exitPrice)
                    Spacer()
                }
                .frame(width: 205)
            }
            .padding(.horizontal, 20).padding(.top, 17).padding(.bottom, 18)
        }
        .frame(width: 390, height: 306)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func priceCell(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.55))
            Text(Fmt.price(value))
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var defaultAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(Color.white)
            VStack(spacing: 0) {
                Rectangle().fill(Color.clear).frame(height: 4)
                Image(systemName: "diamond.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color(red: 0.05, green: 0.72, blue: 0.80))
                Spacer()
                Ellipse()
                    .fill(Color(red: 0.42, green: 0.45, blue: 0.50))
                    .frame(width: 22, height: 12)
                    .offset(y: 6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .frame(width: 30, height: 30)
    }

    /// 右下金属立体大箭头：多面分色 + 青色反光边，照参考图形状
    private var bigArrow: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w, y: y * h) }
            func poly(_ pts: [(CGFloat, CGFloat)], _ colors: [Color]) {
                var path = Path()
                path.move(to: p(pts[0].0, pts[0].1))
                for pt in pts.dropFirst() { path.addLine(to: p(pt.0, pt.1)) }
                path.closeSubpath()
                context.fill(path, with: .linearGradient(
                    Gradient(colors: colors), startPoint: p(0, 0), endPoint: p(1, 1)))
            }
            // 箭头主体轮廓（斜杆+箭头）
            // 顶部横面
            poly([(0.34,0.18),(0.96,0.18),(0.96,0.34),(0.58,0.34),(0.34,0.42)],
                 [Color(red:0.62,green:0.70,blue:0.74), Color(red:0.20,green:0.26,blue:0.30)])
            // 右侧竖面
            poly([(0.78,0.34),(0.96,0.34),(0.96,0.94),(0.78,0.94)],
                 [Color(red:0.30,green:0.42,blue:0.46), Color(red:0.08,green:0.12,blue:0.14)])
            // 斜杆正面
            poly([(0.06,0.94),(0.58,0.34),(0.78,0.34),(0.78,0.58),(0.34,0.94)],
                 [Color(red:0.48,green:0.58,blue:0.62), Color(red:0.14,green:0.20,blue:0.23)])
            // 斜杆侧面（深色）
            poly([(0.06,0.94),(0.34,0.94),(0.24,1.0),(0.02,1.0)],
                 [Color(red:0.16,green:0.24,blue:0.27), Color(red:0.05,green:0.08,blue:0.10)])
            // 内凹阴影
            poly([(0.34,0.42),(0.58,0.34),(0.42,0.58),(0.34,0.58)],
                 [Color(red:0.10,green:0.14,blue:0.16), Color(red:0.04,green:0.06,blue:0.07)])
            // 青色反光边
            var edge = Path()
            edge.move(to: p(0.34,0.18)); edge.addLine(to: p(0.96,0.18)); edge.addLine(to: p(0.96,0.94))
            context.stroke(edge, with: .color(Color(red:0.55,green:0.85,blue:0.88).opacity(0.75)),
                           style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            var edge2 = Path()
            edge2.move(to: p(0.06,0.94)); edge2.addLine(to: p(0.58,0.34))
            context.stroke(edge2, with: .color(Color.white.opacity(0.45)),
                           style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
        }
    }
}

/// 分享图预览 + 系统分享（渲染成图片再调分享面板）。
struct SharePosterSheet: View {
    var data: SharePosterData
    @EnvironmentObject var coinInfo: CoinInfoStore
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage? = nil
    @State private var showShare = false

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("分享图").font(.system(size: 17, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary).font(.title3)
                }
                .buttonStyle(PressableButtonStyle())
            }
            ScrollView {
                SharePosterView(data: data)
                    .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
                    .padding(.vertical, 4)
            }
            Button {
                Task { @MainActor in renderAndShare() }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "square.and.arrow.up")
                    Text("分享图片").font(.system(size: 16, weight: .bold))
                }
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(Theme.cyan, in: RoundedRectangle(cornerRadius: 13))
                .contentShape(RoundedRectangle(cornerRadius: 13))
            }
            .buttonStyle(PressableButtonStyle())
        }
        .padding(18)
        .presentationBackground(.thinMaterial)
        .presentationDetents([.fraction(0.94)])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showShare) {
            if let image {
                ActivityShareView(items: [image])
            }
        }
    }

    @MainActor private func renderAndShare() {
        // CoinIconView 要 coinInfo 环境对象，渲染时必须手动注入，
        // 不然 ImageRenderer 里取不到会崩。
        let renderer = ImageRenderer(
            content: SharePosterView(data: data).environmentObject(coinInfo))
        renderer.scale = 3
        image = renderer.uiImage
        if image != nil {
            showShare = true
            Haptics.success()
        } else {
            Haptics.error()
        }
    }
}

struct ActivityShareView: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - 订单状态 + 成交进度条

struct OrderProgressView: View {
    var status: OrderStatus
    var filledQuantity: Double?
    var totalQuantity: Double
    private var progress: Double {
        TradingEngine.orderProgress(status: status,
                                    filledQuantity: filledQuantity,
                                    totalQuantity: totalQuantity)
    }
    private var color: Color {
        switch status {
        case .filled: return .green
        case .partialFilled: return .orange
        case .open: return Theme.cyan
        case .cancelled: return Color.gray
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(status.label).font(.caption.bold()).foregroundStyle(color)
                Text("成交 \(String(format: "%.0f", progress * 100))%")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                if let filled = filledQuantity, totalQuantity > 0 {
                    Text("\(Fmt.qty(filled)) / \(Fmt.qty(totalQuantity))")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule().fill(color)
                        .frame(width: geo.size.width * CGFloat(progress))
                }
            }
            .frame(height: 5)
            .animation(.easeInOut(duration: 0.35), value: progress)
        }
    }
}

// MARK: - 资产占比饼图

struct AllocationPieView: View {
    var slices: [TradingEngine.AllocationSlice]
    var hideAmounts: Bool = false
    private static let palette: [Color] = [
        Theme.cyan, Theme.gold, Color(red: 0.45, green: 0.80, blue: 0.45),
        Color(red: 0.95, green: 0.45, blue: 0.55),
        Color(red: 0.60, green: 0.50, blue: 0.95),
        Color(red: 0.95, green: 0.65, blue: 0.30),
        Color(red: 0.40, green: 0.70, blue: 0.95), .gray
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("资产占比").font(UI.bodyBold)
            if slices.isEmpty {
                Text("暂无资产").font(UI.small).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .center, spacing: 18) {
                    pie.frame(width: 128, height: 128)
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(Array(slices.prefix(6).enumerated()),
                                id: \.offset) { pair in
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(Self.palette[pair.offset % Self.palette.count])
                                    .frame(width: 9, height: 9)
                                Text(pair.element.name).font(UI.small).noWrap()
                                Spacer(minLength: 8)
                                Text(hideAmounts ? "•••%"
                                     : String(format: "%.1f%%",
                                              pair.element.fraction * 100))
                                    .font(UI.numSmall).noWrap()
                                Text(hideAmounts ? "••••"
                                     : Fmt.money(pair.element.value))
                                    .font(UI.numSmall).foregroundStyle(.secondary)
                                    .noWrap()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 18)
    }

    private var pie: some View {
        // 环形图：粗描边圆弧拼占比，不用 blendMode 挖空
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
                .insetBy(dx: 4, dy: 4)
            let radius: CGFloat = rect.width / 2
            var start: Double = -90
            for (index, slice) in slices.enumerated() {
                let sweep: Double = slice.fraction * 360
                var path = Path()
                path.addArc(center: CGPoint(x: rect.midX, y: rect.midY),
                            radius: radius * 0.72,
                            startAngle: .degrees(start),
                            endAngle: .degrees(start + sweep),
                            clockwise: false)
                context.stroke(path, with: .color(
                    Self.palette[index % Self.palette.count]),
                    style: StrokeStyle(lineWidth: radius * 0.56))
                start += sweep
            }
        }
    }
}

// MARK: - 首页公告条（真实行情生成，不编造消息）

struct AnnouncementBar: View {
    var text: String
    var onClose: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "megaphone.fill")
                .font(.system(size: 13)).foregroundStyle(Theme.gold)
            Text(text).font(UI.small)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button { onClose() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
        }
        .padding(.horizontal, 13).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.gold.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13)
            .stroke(Theme.gold.opacity(0.35), lineWidth: 0.8))
    }
}

// MARK: - 多账号切换（不用退出登录）

struct AccountSwitchSheet: View {
    @EnvironmentObject var appStore: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var target: String? = nil
    @State private var password = ""
    @State private var message: String? = nil
    @State private var showAdd = false
    @State private var addName = ""
    @State private var addPassword = ""
    @State private var addIsRegister = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("切换账号").font(.system(size: 17, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary).font(.title3)
                }
                .buttonStyle(PressableButtonStyle())
            }
            Text("不用退出登录，直接切到本机其他账号，数据分开存。")
                .font(UI.small).foregroundStyle(.secondary)
            ForEach(appStore.knownUsernames, id: \.self) { name in
                let isCurrent = name == appStore.currentUsername
                Button {
                    if !isCurrent {
                        target = name
                        password = ""
                        message = nil
                    }
                } label: {
                    HStack(spacing: 11) {
                        AvatarView(name: appStore.accounts[name]?.nickname ?? name,
                                   size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(appStore.accounts[name]?.nickname ?? name)
                                .font(UI.bodyBold).foregroundStyle(.primary)
                            Text("UID \(appStore.accounts[name]?.uid ?? "-") · \(name)")
                                .font(UI.small).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if isCurrent {
                            Text("当前").font(UI.smallBold).foregroundStyle(.cyan)
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.cyan)
                        } else {
                            Image(systemName: "chevron.right")
                                .font(.caption.bold()).foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
                .solidCard(cornerRadius: 14)
            }
            if let target {
                VStack(alignment: .leading, spacing: 10) {
                    Text("输入 \(target) 的密码切换").font(UI.bodyBold)
                    SecureField("", text: $password,
                                prompt: Text("密码"))
                        .textContentType(.oneTimeCode)
                        .padding(.horizontal, 12).padding(.vertical, 11)
                        .background(Color.primary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 10))
                    Button {
                        message = appStore.switchAccount(username: target,
                                                         password: password)
                        if message == nil {
                            Haptics.success()
                            dismiss()
                        } else { Haptics.error() }
                    } label: {
                        Text("切换到 \(target)").font(UI.bodyBold)
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(Theme.cyan,
                                        in: RoundedRectangle(cornerRadius: 11))
                            .contentShape(RoundedRectangle(cornerRadius: 11))
                    }
                    .buttonStyle(PressableButtonStyle())
                }
                .padding(13)
                .solidCard(cornerRadius: 14)
            }
            Button {
                showAdd.toggle()
                message = nil
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                    Text("添加账号（注册/登录后直接切换）").font(UI.bodyBold)
                }
                .foregroundStyle(.cyan)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            if showAdd {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("", selection: $addIsRegister) {
                        Text("注册新账号").tag(true)
                        Text("登录已有").tag(false)
                    }
                    .pickerStyle(.segmented)
                    TextField("", text: $addName, prompt: Text("用户名"))
                        .textContentType(.oneTimeCode)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12).padding(.vertical, 11)
                        .background(Color.primary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 10))
                    SecureField("", text: $addPassword, prompt: Text("密码"))
                        .textContentType(.oneTimeCode)
                        .padding(.horizontal, 12).padding(.vertical, 11)
                        .background(Color.primary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 10))
                    Button {
                        let error = addIsRegister
                            ? appStore.register(username: addName, password: addPassword)
                            : appStore.login(username: addName, password: addPassword)
                        message = error
                        if error == nil {
                            Haptics.success()
                            dismiss()
                        } else { Haptics.error() }
                    } label: {
                        Text(addIsRegister ? "注册并切换" : "登录并切换")
                            .font(UI.bodyBold).foregroundStyle(.black)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(Theme.cyan,
                                        in: RoundedRectangle(cornerRadius: 11))
                            .contentShape(RoundedRectangle(cornerRadius: 11))
                    }
                    .buttonStyle(PressableButtonStyle())
                }
                .padding(13)
                .solidCard(cornerRadius: 14)
            }
            if let message {
                Text(message).font(UI.smallBold).foregroundStyle(.red)
            }
            Spacer()
        }
        .padding(18)
        .presentationBackground(.thinMaterial)
        .presentationDetents([.fraction(0.88)])
        .presentationDragIndicator(.visible)
    }
}
