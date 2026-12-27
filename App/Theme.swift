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
