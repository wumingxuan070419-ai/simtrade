import SwiftUI
import UIKit

/// iOS 26+ 用系统液态玻璃，低版本用 Material 毛玻璃。
struct GlassModifier: ViewModifier {
    var cornerRadius: CGFloat = 16
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            content.background(.ultraThinMaterial,
                               in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 16) -> some View {
        modifier(GlassModifier(cornerRadius: cornerRadius))
    }
    /// 深蓝黑卡片：海军蓝渐变 + 青金细描边（设计稿方向）。
    func solidCard(cornerRadius: CGFloat = 12) -> some View {
        modifier(SolidCardModifier(cornerRadius: cornerRadius))
    }
    /// 深蓝黑全屏背景，顶部青色/金色微光。
    func appBackground() -> some View {
        modifier(AppBackgroundModifier())
    }
    func noWrap() -> some View {
        lineLimit(1).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true)
    }
}

enum UI {
    static let body: Font = .system(size: 14)
    static let bodyBold: Font = .system(size: 14, weight: .semibold)
    static let small: Font = .system(size: 12)
    static let smallBold: Font = .system(size: 12, weight: .semibold)
    static let num: Font = .system(size: 14, weight: .semibold).monospacedDigit()
    static let numSmall: Font = .system(size: 12).monospacedDigit()
    static let corner: CGFloat = 12
}

/// iOS 26+ 用 GlassEffectContainer 把相邻玻璃元素成组，低版本直接透传。
struct GlassGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer { content() }
        } else {
            content()
        }
    }
}

struct SolidCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 12
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if colorScheme == .dark {
            content
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.05, green: 0.10, blue: 0.20),
                                 Color(red: 0.02, green: 0.05, blue: 0.11)],
                        startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: shape)
                .overlay(shape.stroke(
                    LinearGradient(colors: [Theme.cyan.opacity(0.35),
                                            Theme.gold.opacity(0.18),
                                            Color.white.opacity(0.05)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 0.8))
                .shadow(color: Color.black.opacity(0.35), radius: 8, y: 3)
        } else {
            // 浅色：白卡 + 淡蓝描边 + 柔和阴影（浅色设计稿方向）
            content
                .background(Color.white, in: shape)
                .overlay(shape.stroke(Color(red: 0.85, green: 0.90, blue: 0.97),
                                      lineWidth: 0.8))
                .shadow(color: Color(red: 0.10, green: 0.25, blue: 0.55).opacity(0.08),
                        radius: 10, y: 3)
        }
    }
}

struct AppBackgroundModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    func body(content: Content) -> some View {
        ZStack {
            if colorScheme == .dark {
                LinearGradient(
                    colors: [Color(red: 0.01, green: 0.03, blue: 0.08),
                             Color(red: 0.02, green: 0.06, blue: 0.14),
                             Color(red: 0.01, green: 0.02, blue: 0.05)],
                    startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                RadialGradient(colors: [Theme.cyan.opacity(0.16), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 420)
                    .ignoresSafeArea()
                RadialGradient(colors: [Theme.gold.opacity(0.10), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 360)
                    .ignoresSafeArea()
            } else {
                LinearGradient(
                    colors: [Color(red: 0.93, green: 0.96, blue: 1.0),
                             Color(red: 0.98, green: 0.99, blue: 1.0)],
                    startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                RadialGradient(colors: [Theme.cyan.opacity(0.14), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 420)
                    .ignoresSafeArea()
            }
            content
        }
    }
}

enum Theme {
    static let cyan = Color(red: 0.13, green: 0.83, blue: 0.93)
    static let gold = Color(red: 0.91, green: 0.77, blue: 0.42)
    static func up(redUp: Bool) -> Color {
        redUp ? Color(red: 0.96, green: 0.27, blue: 0.36)
              : Color(red: 0.18, green: 0.74, blue: 0.52)
    }
    static func down(redUp: Bool) -> Color {
        redUp ? Color(red: 0.18, green: 0.74, blue: 0.52)
              : Color(red: 0.96, green: 0.27, blue: 0.36)
    }
    static func changeColor(_ value: Double, redUp: Bool) -> Color {
        if value > 0 { return up(redUp: redUp) }
        if value < 0 { return down(redUp: redUp) }
        return .secondary
    }
}


/// 价格数字滚动 + 闪色。
struct PriceText: View {
    var value: Double
    var flashDirection: Int = 0
    var redUp: Bool = true
    var font: Font = .body.monospacedDigit()
    var body: some View {
        Text(Fmt.price(value))
            .font(font)
            .foregroundStyle(flashDirection == 0 ? Color.primary
                             : Theme.changeColor(Double(flashDirection), redUp: redUp))
            .contentTransition(.numericText())
            .animation(.easeOut(duration: 0.25), value: value)
    }
}

enum Haptics {
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    static func sliderTick() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

/// 迷你走势图
struct Sparkline: View {
    var values: [Double]
    var color: Color
    var body: some View {
        Canvas { context, size in
            guard values.count > 1,
                  let minV = values.min(), let maxV = values.max(), maxV > minV else { return }
            var path = Path()
            for (i, v) in values.enumerated() {
                let x = size.width * CGFloat(i) / CGFloat(values.count - 1)
                let y = size.height - (size.height * CGFloat((v - minV) / (maxV - minV)))
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            var fill = path
            fill.addLine(to: CGPoint(x: size.width, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            fill.closeSubpath()
            context.fill(fill, with: .linearGradient(
                Gradient(colors: [color.opacity(0.30), color.opacity(0.02)]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(path, with: .color(color.opacity(0.35)), lineWidth: 3.5)
            context.stroke(path, with: .color(color), lineWidth: 1.5)
        }
    }
}

/// 百分比滑块：气泡实时显示百分比、右侧固定百分比、0/25/50/75/100 节点、1% 步进。
struct PercentSlider: View {
    @Binding var value: Double
    var disabled: Bool = false
    @State private var lastTick: Int = -1

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { geo in
                let width: CGFloat = max(geo.size.width, 1)
                let ratio: CGFloat = CGFloat(min(max(value, 0.0), 100.0) / 100.0)
                let thumbX: CGFloat = 11 + (width - 22) * ratio
                ZStack(alignment: .topLeading) {
                    // 气泡
                    Text("\(Int(value.rounded()))%")
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(.black)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.cyan, in: Capsule())
                        .fixedSize()
                        .offset(x: min(max(thumbX - 17, 0), max(width - 36, 0)), y: 0)
                    // 轨道
                    Capsule().fill(Color.primary.opacity(0.15))
                        .frame(width: width, height: 4)
                        .offset(y: 27)
                    Capsule().fill(LinearGradient(
                        colors: [Theme.cyan, Theme.gold],
                        startPoint: .leading, endPoint: .trailing))
                        .frame(width: thumbX, height: 4)
                        .offset(y: 27)
                    // 节点 0/25/50/75/100
                    ForEach([0.0, 25.0, 50.0, 75.0, 100.0], id: \.self) { node in
                        let nx: CGFloat = 11 + (width - 22) * CGFloat(node / 100.0)
                        Circle()
                            .fill(value >= node ? Color.cyan : Color.primary.opacity(0.35))
                            .frame(width: 7, height: 7)
                            .offset(x: nx - 3.5, y: 25.5)
                    }
                    // 滑块
                    Circle().fill(Color.white)
                        .frame(width: 22, height: 22)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                        .offset(x: thumbX - 11, y: 18)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            guard !disabled else { return }
                            let r: Double = Double((drag.location.x - 11) / max(width - 22, 1))
                            let pct: Double = (min(max(r, 0.0), 1.0) * 100.0).rounded()
                            if pct != value {
                                value = pct
                                let tick: Int = Int(pct)
                                if tick != lastTick {
                                    lastTick = tick
                                    Haptics.sliderTick()
                                }
                            }
                        }
                )
            }
            .frame(height: 46)
            Text("\(Int(value.rounded()))%")
                .font(UI.num)
                .foregroundStyle(.cyan)
                .frame(width: 46, alignment: .trailing)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
        .opacity(disabled ? 0.4 : 1)
    }
}

/// 25/50/75/100 快捷按钮：纯文字、无外层底色、完整单行不截断。
struct PercentQuickButtons: View {
    @Binding var value: Double
    var disabled: Bool = false
    var onPick: (() -> Void)? = nil
    var body: some View {
        HStack(spacing: 0) {
            ForEach([25.0, 50.0, 75.0, 100.0], id: \.self) { pct in
                Button {
                    value = pct
                    onPick?()
                    Haptics.tap()
                } label: {
                    Text("\(Int(pct))%")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(value == pct ? Color.cyan : Color.secondary)
                .disabled(disabled)
            }
        }
        .opacity(disabled ? 0.4 : 1)
    }
}

// MARK: - 设计稿组件（v1.7.1 UI 还原）

/// TIDEX 标志：三道斜切竖条，青→蓝→金渐变（对设计稿左上小标）。
struct TidexLogoMark: View {
    var size: CGFloat = 22
    var body: some View {
        Canvas { context, canvasSize in
            let w: CGFloat = canvasSize.width
            let h: CGFloat = canvasSize.height
            let bars: [(CGFloat, CGFloat, CGFloat)] = [
                (0.02, 0.00, 0.62), (0.36, 0.00, 0.92), (0.70, 0.00, 0.62)
            ]
            let colors: [Color] = [Theme.cyan,
                                   Color(red: 0.20, green: 0.62, blue: 0.98),
                                   Theme.gold]
            for (index, bar) in bars.enumerated() {
                var path = Path()
                let x0: CGFloat = w * bar.0
                let bw: CGFloat = w * 0.24
                let top: CGFloat = h * bar.1
                let bottom: CGFloat = h * (bar.1 + bar.2)
                let slant: CGFloat = w * 0.14
                path.move(to: CGPoint(x: x0 + slant, y: top))
                path.addLine(to: CGPoint(x: x0 + slant + bw, y: top))
                path.addLine(to: CGPoint(x: x0 + bw, y: bottom))
                path.addLine(to: CGPoint(x: x0, y: bottom))
                path.closeSubpath()
                context.fill(path, with: .color(colors[index]))
            }
            var cross = Path()
            cross.move(to: CGPoint(x: 0, y: h * 0.16))
            cross.addLine(to: CGPoint(x: w, y: h * 0.16))
            cross.addLine(to: CGPoint(x: w - w * 0.10, y: h * 0.34))
            cross.addLine(to: CGPoint(x: w * 0.10, y: h * 0.34))
            cross.closeSubpath()
            context.fill(cross, with: .linearGradient(
                Gradient(colors: [Theme.cyan, Theme.gold]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: w, y: 0)))
        }
        .frame(width: size, height: size)
    }
}

/// 小标 + TIDEX 字标（首页顶栏）。
struct TidexWordmark: View {
    var markSize: CGFloat = 21
    var fontSize: CGFloat = 17
    var body: some View {
        HStack(spacing: 7) {
            TidexLogoMark(size: markSize)
            Text("TIDEX")
                .font(.system(size: fontSize, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(.primary)
        }
    }
}

/// 渐变头像圆（昵称首字）。
struct AvatarView: View {
    var name: String
    var size: CGFloat = 32
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(
                colors: [Theme.cyan, Color(red: 0.25, green: 0.35, blue: 0.95),
                         Color(red: 0.55, green: 0.30, blue: 0.95)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
            Text(String(name.prefix(1)).uppercased())
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 0.8))
    }
}

/// 顶栏圆形图标按钮。
struct CircleIconButton: View {
    var systemName: String
    var badge: Bool = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
                    .background(Color.primary.opacity(0.06), in: Circle())
                    .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 0.8))
                if badge {
                    Circle().fill(Color.red)
                        .frame(width: 8, height: 8)
                        .offset(x: -2, y: 2)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// 涨跌徽章（设计稿总资产卡右上 +12.36% 绿底小标）。
struct ChangeBadge: View {
    var text: String
    var value: Double
    var redUp: Bool
    var body: some View {
        let color: Color = Theme.changeColor(value, redUp: redUp)
        HStack(spacing: 3) {
            Image(systemName: value >= 0 ? "arrowtriangle.up.fill"
                                         : "arrowtriangle.down.fill")
                .font(.system(size: 8, weight: .bold))
            Text(text)
                .font(.system(size: 12, weight: .bold).monospacedDigit())
                .noWrap()
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 7))
    }
}

/// 下划线标签栏（设计稿 自选/现货/合约/涨幅、持仓/当前委托/历史订单）。
struct UnderlineTabs: View {
    var titles: [String]
    @Binding var selected: Int
    var fontSize: CGFloat = 15
    var body: some View {
        HStack(spacing: 22) {
            ForEach(Array(titles.enumerated()), id: \.offset) { pair in
                tabButton(title: pair.element, index: pair.offset)
            }
            Spacer(minLength: 0)
        }
    }
    private func tabButton(title: String, index: Int) -> some View {
        Button {
            selected = index
            Haptics.tap()
        } label: {
            VStack(spacing: 5) {
                Text(title)
                    .font(.system(size: fontSize,
                                  weight: selected == index ? .bold : .regular))
                    .foregroundStyle(selected == index ? Color.primary
                                                       : Color.secondary)
                    .noWrap()
                Capsule()
                    .fill(selected == index
                          ? LinearGradient(colors: [Theme.cyan,
                                                    Color(red: 0.15, green: 0.55, blue: 0.98)],
                                           startPoint: .leading, endPoint: .trailing)
                          : LinearGradient(colors: [Color.clear, Color.clear],
                                           startPoint: .leading, endPoint: .trailing))
                    .frame(width: 22, height: 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 分区标题行（涨幅榜 + 查看全部）。
struct SectionHeader: View {
    var title: String
    var subtitle: String? = nil
    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 16, weight: .bold))
            if let subtitle {
                Text(subtitle).font(UI.small).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

/// 设计稿式空状态：圆图标 + 标题 + 说明。
struct EmptyStateView: View {
    var systemName: String
    var title: String
    var subtitle: String
    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().fill(Theme.cyan.opacity(0.12))
                    .frame(width: 56, height: 56)
                Image(systemName: systemName)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.cyan)
            }
            Text(title).font(UI.bodyBold)
            Text(subtitle).font(UI.small).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
    }
}

/// 快捷入口（设计稿快捷入口位置，换成现有功能）。
struct QuickEntry: View {
    var systemName: String
    var title: String
    var tint: Color
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle().fill(tint.opacity(0.14))
                        .frame(width: 46, height: 46)
                    Circle().stroke(tint.opacity(0.35), lineWidth: 0.8)
                        .frame(width: 46, height: 46)
                    Image(systemName: systemName)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(tint)
                }
                Text(title).font(UI.small).foregroundStyle(.primary).noWrap()
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
