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
        data.isLong ? Color(red: 0.13, green: 0.77, blue: 0.37)
                    : Color(red: 0.93, green: 0.26, blue: 0.32)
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

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.black
            bigArrow
                .frame(width: 150, height: 150)
                .padding(.trailing, 18).padding(.bottom, 14)
            VStack(alignment: .leading, spacing: 0) {
                // 顶行：左头像+名字+时间，右品牌
                HStack(alignment: .top, spacing: 10) {
                    defaultAvatar
                    VStack(alignment: .leading, spacing: 2) {
                        Text(data.username)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white).lineLimit(1)
                        Text(dateText)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                    Spacer()
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 17, weight: .heavy))
                        Text("TIDEX")
                            .font(.system(size: 21, weight: .heavy))
                    }
                    .foregroundStyle(.white)
                }
                // 币种行
                HStack(spacing: 10) {
                    CoinIconView(symbol: data.symbol, size: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(data.symbol)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white).lineLimit(1)
                        HStack(spacing: 7) {
                            Text("永续").foregroundStyle(Color.white.opacity(0.65))
                            Text("|").foregroundStyle(Color.white.opacity(0.35))
                            Text(data.isLong ? "做多" : "做空")
                                .foregroundStyle(directionColor)
                            Text("|").foregroundStyle(Color.white.opacity(0.35))
                            Text("\(Int(data.leverage))x")
                                .foregroundStyle(directionColor.opacity(0.85))
                        }
                        .font(.system(size: 13.5, weight: .medium))
                    }
                }
                .padding(.top, 30)
                // 收益率大字
                Text(roeText)
                    .font(.system(size: 56, weight: .heavy).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .padding(.top, 20)
                Spacer(minLength: 18)
                // 底部开仓/平仓均价
                HStack(alignment: .bottom, spacing: 0) {
                    priceCell("开仓均价", data.entryPrice)
                    priceCell(data.isClosed ? "平仓均价" : "标记价", data.exitPrice)
                    Spacer()
                }
                .frame(width: 225)
            }
            .padding(22)
        }
        .frame(width: 390, height: 335)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func priceCell(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12.5))
                .foregroundStyle(Color.white.opacity(0.55))
            Text(Fmt.price(value))
                .font(.system(size: 16, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 参考图默认头像：白底圆角方块 + 青色菱形 + 底部灰色弧形。
    private var defaultAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(Color.white)
            VStack(spacing: 0) {
                Rectangle().fill(Color.clear).frame(height: 7)
                Image(systemName: "diamond.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(Color(red: 0.05, green: 0.72, blue: 0.80))
                Spacer()
                Ellipse()
                    .fill(Color(red: 0.42, green: 0.45, blue: 0.50))
                    .frame(width: 30, height: 16)
                    .offset(y: 8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 9))
        }
        .frame(width: 42, height: 42)
    }

    /// 右下金属质感大箭头（↗），渐变填充模拟参考图立体箭头。
    private var bigArrow: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * w, y: y * h)
            }
            var arrow = Path()
            arrow.move(to: p(0.08, 0.92))
            arrow.addLine(to: p(0.52, 0.48))
            arrow.addLine(to: p(0.52, 0.78))
            arrow.addLine(to: p(0.78, 0.78))
            arrow.addLine(to: p(0.78, 0.22))
            arrow.addLine(to: p(0.22, 0.22))
            arrow.addLine(to: p(0.22, 0.48))
            arrow.addLine(to: p(0.48, 0.48))
            arrow.addLine(to: p(0.30, 0.66))
            arrow.addLine(to: p(0.30, 0.92))
            arrow.closeSubpath()
            context.fill(arrow, with: .linearGradient(
                Gradient(colors: [Color(red: 0.55, green: 0.62, blue: 0.68),
                                  Color(red: 0.16, green: 0.20, blue: 0.24),
                                  Color(red: 0.35, green: 0.55, blue: 0.60)]),
                startPoint: p(0, 0), endPoint: p(1, 1)))
            var edge = Path()
            edge.move(to: p(0.22, 0.22))
            edge.addLine(to: p(0.78, 0.22))
            edge.addLine(to: p(0.78, 0.78))
            context.stroke(edge, with: .color(Color.white.opacity(0.35)),
                           style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
    }
}

/// 分享图预览 + 系统分享（渲染成图片再调分享面板）。
struct SharePosterSheet: View {
    var data: SharePosterData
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
                renderAndShare()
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
        let renderer = ImageRenderer(content: SharePosterView(data: data))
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
        case .cancelled: return .secondary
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
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
                .insetBy(dx: 4, dy: 4)
            var start: Double = -90
            for (index, slice) in slices.enumerated() {
                let sweep: Double = slice.fraction * 360
                var path = Path()
                path.move(to: CGPoint(x: rect.midX, y: rect.midY))
                path.addArc(center: CGPoint(x: rect.midX, y: rect.midY),
                            radius: rect.width / 2,
                            startAngle: .degrees(start),
                            endAngle: .degrees(start + sweep),
                            clockwise: false)
                path.closeSubpath()
                context.fill(path, with: .color(
                    Self.palette[index % Self.palette.count]))
                start += sweep
            }
            // 挖空成环形图
            let hole = rect.insetBy(dx: rect.width * 0.30,
                                    dy: rect.height * 0.30)
            context.blendMode = .destinationOut
            context.fill(Path(ellipseIn: hole), with: .color(.black))
            context.blendMode = .normal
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
