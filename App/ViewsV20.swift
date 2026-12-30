import SwiftUI
import UIKit
import Photos

// MARK: - 分享图（TIDEX 自己设计：顶部大 TIDEX+头像醒目）

struct SharePosterData: Equatable {
    var symbol: String
    var isLong: Bool
    var leverage: Double
    var marginMode: MarginMode
    var roePercent: Double
    var pnl: Double
    var entryPrice: Double
    var exitPrice: Double
    var exitLabel: String
    var quantity: Double
    var margin: Double
    var isClosed: Bool
    var date: Date
    var username: String
    var avatarBase64: String? = nil
    var isFinalTotal: Bool = false // 最终平仓：盈亏为这仓总共赚
}

/// TIDEX 自己设计的分享图：深蓝黑底、青金光效、顶部大 TIDEX + 头像，
/// 一眼看到交易所名字和头像。币种/方向/杠杆/收益率/开平价齐全。
struct SharePosterView: View {
    var data: SharePosterData
    private var up: Bool { data.roePercent >= 0 }
    private var accent: Color {
        up ? Color(red: 0.16, green: 0.90, blue: 0.55)
           : Color(red: 1.0, green: 0.32, blue: 0.38)
    }
    private var dateText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: data.date)
    }
    private var roeText: String {
        (data.roePercent >= 0 ? "+" : "-")
            + String(format: "%.2f%%", abs(data.roePercent))
    }
    private var pnlText: String {
        (data.pnl >= 0 ? "+" : "-") + Fmt.money(abs(data.pnl)) + " USDT"
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.015, green: 0.05, blue: 0.13),
                         Color(red: 0.01, green: 0.02, blue: 0.06),
                         Color(red: 0.03, green: 0.10, blue: 0.16)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            // 青金光晕 + 潮汐波浪线
            Circle().fill(Theme.cyan.opacity(0.28))
                .frame(width: 280, height: 280).blur(radius: 70)
                .offset(x: 150, y: -170)
            Circle().fill(Theme.gold.opacity(0.20))
                .frame(width: 220, height: 220).blur(radius: 65)
                .offset(x: -160, y: 180)
            Canvas { context, size in
                for i in 0..<3 {
                    var wave = Path()
                    let baseY = size.height * (0.72 + Double(i) * 0.07)
                    wave.move(to: CGPoint(x: 0, y: baseY))
                    for x in stride(from: 0.0, through: Double(size.width), by: 8) {
                        let y = baseY + sin(x / 55 + Double(i)) * 14
                        wave.addLine(to: CGPoint(x: x, y: y))
                    }
                    context.stroke(wave,
                        with: .color(Theme.cyan.opacity(0.16 - Double(i) * 0.04)),
                        style: StrokeStyle(lineWidth: 2))
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                // 顶部：大标志 + TIDEX 醒目，右头像
                HStack(alignment: .center, spacing: 12) {
                    TidexLogoMark(size: 52)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("TIDEX")
                            .font(.system(size: 30, weight: .heavy))
                            .tracking(2)
                            .foregroundStyle(.white)
                        Text("真实行情 · 虚拟资金")
                            .font(.system(size: 11.0, weight: .semibold))
                            .foregroundStyle(Theme.cyan)
                    }
                    Spacer()
                    VStack(spacing: 5) {
                        AvatarView(name: data.username, size: 58,
                                   avatarBase64: data.avatarBase64)
                            .overlay(Circle().stroke(Theme.gold, lineWidth: 2))
                        Text(data.username)
                            .font(.system(size: 11.0, weight: .bold))
                            .foregroundStyle(.white).lineLimit(1)
                            .frame(maxWidth: 92)
                    }
                }
                // 币种 + 方向杠杆（标签独占一行横排，不被日期挤成竖排）
                VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(LinearGradient(
                            colors: [Theme.cyan, Theme.gold],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                        Text(String(data.symbol.prefix(1)))
                            .font(.system(size: 16.0, weight: .heavy))
                            .foregroundStyle(.black)
                    }
                    .frame(width: 38, height: 38)
                    Text(data.symbol)
                        .font(.system(size: 20.0, weight: .heavy))
                        .foregroundStyle(.white).lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer()
                    Text(dateText)
                        .font(.system(size: 11.0).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                HStack(spacing: 6) {
                    tag("永续", .white.opacity(0.75))
                    tag(data.isLong ? "做多" : "做空", accent)
                    tag("\(Int(data.leverage))x", Theme.gold)
                    tag(data.marginMode == .cross ? "全仓" : "逐仓",
                        .white.opacity(0.75))
                    tag(data.isClosed ? "已平仓" : "持仓中",
                        .white.opacity(0.75))
                    if data.isFinalTotal { tag("总共赚", Theme.cyan) }
                }
                .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.top, 26)
                // 收益率大字
                Text(data.isFinalTotal ? "这仓总收益率" : "收益率")
                    .font(.system(size: 12.0, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.top, 22)
                Text(L10n.t(roeText))
                    .font(.system(size: 50, weight: .heavy).monospacedDigit())
                    .foregroundStyle(accent)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .shadow(color: accent.opacity(0.45), radius: 18)
                Text(L10n.t(pnlText))
                    .font(.system(size: 15.0, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.top, 2)
                Spacer(minLength: 16)
                // 开平价卡
                HStack(spacing: 0) {
                    priceCell("开仓均价", data.entryPrice)
                    Divider().frame(height: 38)
                        .overlay(Color.white.opacity(0.15))
                    priceCell(data.isClosed ? "平仓均价" : "标记价",
                              data.exitPrice)
                    Divider().frame(height: 38)
                        .overlay(Color.white.opacity(0.15))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("保证金").font(.system(size: 11.0))
                            .foregroundStyle(.white.opacity(0.55))
                        Text(Fmt.money(data.margin))
                            .font(.system(size: 14.0, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white).lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 14)
                }
                .padding(.horizontal, UI.pageMargin).padding(.vertical, 14)
                .background(Color.white.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1))
                // 底部品牌条
                HStack(spacing: 8) {
                    TidexLogoMark(size: 22)
                    Text("TIDEX")
                        .font(.system(size: 14.0, weight: .heavy)).tracking(1.5)
                        .foregroundStyle(.white)
                    Text("开源免费 · 学交易练手")
                        .font(.system(size: 11.0, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                    Spacer()
                    Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 17.0, weight: .heavy))
                        .foregroundStyle(accent)
                }
                .padding(.top, 16)
            }
            .padding(24)
        }
        .frame(width: 390, height: 520)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(L10n.t(text))
            .font(.system(size: 11.0, weight: .bold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
            .overlay(Capsule().stroke(color.opacity(0.35), lineWidth: 0.8))
    }

    private func priceCell(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.t(title)).font(.system(size: 11.0))
                .foregroundStyle(.white.opacity(0.55))
            Text(Fmt.price(value))
                .font(.system(size: 14.0, weight: .bold).monospacedDigit())
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 分享图预览 + 保存相册 + 系统分享。
/// 先本地渲染成 PNG 文件再预览/分享，不嵌套 sheet、不联网取图，避免黑屏。
struct SharePosterSheet: View {
    var data: SharePosterData
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage? = nil
    @State private var fileURL: URL? = nil
    @State private var message: String? = nil
    @State private var saving = false

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("分享图").font(.system(size: 15.0, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary).font(.headline)
                }
                .buttonStyle(PressableButtonStyle())
            }
            ScrollView {
                if let image {
                    Image(uiImage: image)
                        .resizable().scaledToFit()
                        .frame(maxWidth: 390)
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                        .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
                        .padding(.vertical, 4)
                } else {
                    SharePosterView(data: data)
                        .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
                        .padding(.vertical, 4)
                }
            }
            if let message {
                Text(L10n.t(message)).font(UI.smallBold)
                    .foregroundStyle(message.contains("失败") || message.contains("没权限")
                                     ? Color.red : Color.cyan)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 10) {
                Button {
                    saveToPhotos()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.down")
                        Text(saving ? "保存中" : "保存到相册")
                            .font(.system(size: 13.0, weight: .bold))
                    }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Color.primary.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(PressableButtonStyle())
                .disabled(saving)
                if let fileURL {
                    ShareLink(item: fileURL) {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                            Text("分享图片").font(.system(size: 13.0, weight: .bold))
                        }
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Theme.cyan, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .buttonStyle(PressableButtonStyle())
                } else {
                    Button { render() } label: {
                        Text("生成图片").font(.system(size: 13.0, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Theme.cyan, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
        }
        .padding(18)
        .presentationBackground(.thinMaterial)
        .presentationDetents([.fraction(0.94)])
        .presentationDragIndicator(.visible)
        .onAppear { render() }
    }

    @MainActor private func render() {
        guard image == nil else { return }
        let renderer = ImageRenderer(content: SharePosterView(data: data))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let ui = renderer.uiImage, let png = ui.pngData() else {
            message = "图片生成失败，点生成图片重试"
            return
        }
        image = ui
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TIDEX-share-\(data.symbol).png")
        do {
            try png.write(to: url, options: .atomic)
            fileURL = url
        } catch {
            message = "图片生成失败：\(error.localizedDescription)"
        }
    }

    private func saveToPhotos() {
        render()
        guard let image else {
            message = "图片生成失败，保存不了"
            return
        }
        saving = true
        message = nil
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else {
                    saving = false
                    message = "没权限存相册，去设置里给 TIDEX 开相册权限"
                    Haptics.error()
                    return
                }
                PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                } completionHandler: { ok, error in
                    DispatchQueue.main.async {
                        saving = false
                        if ok {
                            message = "已保存到相册"
                            Haptics.success()
                        } else {
                            message = "保存失败：\(error?.localizedDescription ?? "未知错误")"
                            Haptics.error()
                        }
                    }
                }
            }
        }
    }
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
                Text(L10n.t(status.label)).font(.caption.bold()).foregroundStyle(color)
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
                .font(.system(size: 12.0)).foregroundStyle(Theme.gold)
            Text(L10n.t(text)).font(UI.small)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button { onClose() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.0, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.gold.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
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
                Text("切换账号").font(.system(size: 15.0, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary).font(.headline)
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
                                   size: 38,
                                   avatarBase64: appStore.accounts[name]?.avatarBase64)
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
                Text(L10n.t(message)).font(UI.smallBold).foregroundStyle(.red)
            }
            Spacer()
        }
        .padding(18)
        .presentationBackground(.thinMaterial)
        .presentationDetents([.fraction(0.88)])
        .presentationDragIndicator(.visible)
    }
}
