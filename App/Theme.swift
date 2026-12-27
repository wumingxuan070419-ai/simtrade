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
    /// 列表/交易面板用纯色，不用液态玻璃（玻璃只留底栏/顶栏/弹窗）。
    func solidCard(cornerRadius: CGFloat = 12) -> some View {
        background(Color.primary.opacity(0.05),
                   in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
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

enum Theme {
    static func up(redUp: Bool) -> Color { redUp ? .red : .green }
    static func down(redUp: Bool) -> Color { redUp ? .green : .red }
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
            context.stroke(path, with: .color(color), lineWidth: 1.5)
        }
    }
}
