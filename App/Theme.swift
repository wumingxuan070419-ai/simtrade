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

/// 真液态玻璃（v2.2.1 底栏）：iOS 26+ 走系统 glassEffect
/// （regular，可带 tint 着色、interactive 按压形变），
/// 不是半透明色块冒充；低版本退回 ultraThinMaterial 毛玻璃 + tint 薄染，
/// 透出底下滚动内容但不糊字。底栏本体、选中药丸、中间圆钮共用，
/// 外层套 GlassGroup（GlassEffectContainer）让相邻玻璃融合形变。
struct LiquidGlassModifier: ViewModifier {
    var cornerRadius: CGFloat = 30
    var tint: Color? = nil
    var interactive: Bool = false
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if let tint, interactive {
                content.glassEffect(.regular.tint(tint).interactive(),
                                    in: .rect(cornerRadius: cornerRadius))
            } else if let tint {
                content.glassEffect(.regular.tint(tint),
                                    in: .rect(cornerRadius: cornerRadius))
            } else if interactive {
                content.glassEffect(.regular.interactive(),
                                    in: .rect(cornerRadius: cornerRadius))
            } else {
                content.glassEffect(.regular,
                                    in: .rect(cornerRadius: cornerRadius))
            }
        } else {
            let shape = RoundedRectangle(cornerRadius: cornerRadius,
                                         style: .continuous)
            content.background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint {
                        shape.fill(tint.opacity(0.55))
                    }
                }
            }
        }
    }
}

/// 底栏选中药丸：选中时青色 tint 液态玻璃，未选中完全透明不垫底。
struct SelectedPillGlass: ViewModifier {
    var selected: Bool
    func body(content: Content) -> some View {
        if selected {
            content
                .liquidGlass(cornerRadius: 22,
                             tint: Color(red: 0.10, green: 0.62, blue: 0.98),
                             interactive: true)
                // 液态金属胶囊：顶部镜面高光 + 底部暗边
                .overlay(
                    Capsule().stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.75),
                                     Color.white.opacity(0.12),
                                     Color.black.opacity(0.25)],
                            startPoint: .top, endPoint: .bottom),
                        lineWidth: 1)
                    .allowsHitTesting(false))
                .shadow(color: Color(red: 0.10, green: 0.62, blue: 0.98)
                    .opacity(0.45), radius: 10, y: 3)
        } else {
            content
        }
    }
}

/// 全 App 统一按压反馈：按下轻微缩放+变淡，整块区域可点。
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.955 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(.spring(response: 0.28, dampingFraction: 0.72),
                       value: configuration.isPressed)
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 16) -> some View {
        modifier(GlassModifier(cornerRadius: cornerRadius))
    }
    /// 真液态玻璃：iOS 26 glassEffect，低版本毛玻璃（见 LiquidGlassModifier）。
    func liquidGlass(cornerRadius: CGFloat = 30, tint: Color? = nil,
                     interactive: Bool = false) -> some View {
        modifier(LiquidGlassModifier(cornerRadius: cornerRadius,
                                     tint: tint, interactive: interactive))
    }
    /// 深蓝黑卡片：海军蓝渐变 + 青金细描边（设计稿方向）。
    func solidCard(cornerRadius: CGFloat = 12) -> some View {
        modifier(SolidCardModifier(cornerRadius: cornerRadius))
    }
    /// 深蓝黑全屏背景，顶部青色/金色微光。
    func appBackground() -> some View {
        modifier(AppBackgroundModifier())
    }
    /// 给浮动底栏预留高度：滚动内容能滚到最底，不被底栏挡住。
    /// 用在各页 ScrollView/List 上（safeAreaInset 之外再加一层保险，
    /// NavigationStack push 页的 safe area 传播在真机上不可靠）。
    func bottomBarClearance() -> some View {
        contentMargins(.bottom, 24, for: .scrollContent)
    }
    func noWrap() -> some View {
        lineLimit(1).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true)
    }
}

enum UI {
    static let body: Font = .system(size: 12.0)
    static let bodyBold: Font = .system(size: 12.0, weight: .semibold)
    static let small: Font = .system(size: 11.0)
    static let smallBold: Font = .system(size: 11.0, weight: .semibold)
    static let num: Font = .system(size: 12.0, weight: .semibold).monospacedDigit()
    static let numSmall: Font = .system(size: 11.0).monospacedDigit()
    static let corner: CGFloat = 24
    static let pageMargin: CGFloat = 16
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

/// 液态金属卡片（参考 stringers 的 iOS 26 Liquid Glass + 石墨实体卡）：
/// 深蓝石墨斜向金属渐变、顶部镜面高光线、青金边缘反光、柔和投影。
struct SolidCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 12
    func body(content: Content) -> some View {
        let radius = min(max(cornerRadius, 18), 24)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                ZStack {
                    if #available(iOS 26.0, *) {
                        Color.clear
                            .glassEffect(.regular.tint(Theme.cyan.opacity(0.10)),
                                         in: .rect(cornerRadius: radius))
                    } else {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(LinearGradient(
                            colors: [Theme.cyan.opacity(0.14),
                                     Color(red: 0.35, green: 0.45, blue: 0.95).opacity(0.10),
                                     Theme.gold.opacity(0.08)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                    LinearGradient(colors: [Color.white.opacity(colorScheme == .dark ? 0.16 : 0.35), .clear],
                                   startPoint: .top, endPoint: .center)
                        .clipShape(shape)
                }
            }
            .overlay(shape.stroke(
                LinearGradient(colors: [Color.white.opacity(0.55),
                                        Theme.cyan.opacity(0.35),
                                        Theme.gold.opacity(0.30),
                                        Color.white.opacity(0.10)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 1)
                .allowsHitTesting(false))
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.10),
                    radius: 10, y: 5)
    }
}

struct AppBackgroundModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    func body(content: Content) -> some View {
        ZStack {
            if colorScheme == .dark {
                LinearGradient(
                    colors: [Color.black, Color(red: 0.02, green: 0.03, blue: 0.05), Color.black],
                    startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea().allowsHitTesting(false)
                RadialGradient(colors: [Theme.cyan.opacity(0.34), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 420)
                    .ignoresSafeArea().allowsHitTesting(false)
                RadialGradient(colors: [Theme.gold.opacity(0.22), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 360)
                    .ignoresSafeArea().allowsHitTesting(false)
                RadialGradient(colors: [Color(red: 0.35, green: 0.45, blue: 0.95)
                                            .opacity(0.26), .clear],
                               center: .bottomLeading, startRadius: 0, endRadius: 460)
                    .ignoresSafeArea().allowsHitTesting(false)
            } else {
                LinearGradient(
                    colors: [Color(red: 0.93, green: 0.96, blue: 1.0),
                             Color(red: 0.98, green: 0.99, blue: 1.0)],
                    startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea().allowsHitTesting(false)
                RadialGradient(colors: [Theme.cyan.opacity(0.14), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 420)
                    .ignoresSafeArea().allowsHitTesting(false)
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


/// 价格数字 + 闪色。v1.8.0 去掉 numericText 滚动动画：
/// 真机末位重影/错位就是它引起的，改等宽数字直接换值。
struct PriceText: View {
    var value: Double
    var flashDirection: Int = 0
    var redUp: Bool = true
    var font: Font = .body.monospacedDigit()
    var body: some View {
        Text(Fmt.price(value))
            .font(font)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(flashDirection == 0 ? Color.primary
                             : Theme.changeColor(Double(flashDirection), redUp: redUp))
            .transaction { $0.animation = nil }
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
        .allowsHitTesting(false)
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
                        .font(.system(size: 11.0, weight: .bold).monospacedDigit())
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

/// 全 App 点空白收键盘 + 数字键盘「完成」按钮。
/// 用 window 手势且 cancelsTouchesInView=false，不吞按钮/滚动点击；
/// 不用 scrollDismissesKeyboard(.interactively)（会吞点击）。
final class KeyboardDismissHelper: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardDismissHelper()
    private var installedWindow: UIWindow? = nil
    private var observing = false

    @MainActor func install() {
        if !observing {
            observing = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(textFieldBegan(_:)),
                name: UITextField.textDidBeginEditingNotification, object: nil)
        }
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0 is UIWindowScene }) as? UIWindowScene,
              let window = scene.keyWindow ?? scene.windows.first,
              installedWindow !== window else { return }
        installedWindow = window
        let tap = UITapGestureRecognizer(
            target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        window.addGestureRecognizer(tap)
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        // 点在输入框里不收（要放光标），点其他地方收键盘
        if let view = gesture.view,
           let hit = view.hitTest(gesture.location(in: view), with: nil) {
            var current: UIView? = hit
            while let node = current {
                if node is UITextField || node is UITextView { return }
                current = node.superview
            }
        }
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil, from: nil, for: nil)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    @objc private func textFieldBegan(_ note: Notification) {
        guard let field = note.object as? UITextField else { return }
        switch field.keyboardType {
        case .decimalPad, .numberPad, .phonePad, .numbersAndPunctuation:
            if field.inputAccessoryView == nil {
                let bar = UIToolbar(frame: CGRect(
                    x: 0, y: 0, width: UIScreen.main.bounds.width, height: 44))
                bar.items = [
                    UIBarButtonItem(barButtonSystemItem: .flexibleSpace,
                                    target: nil, action: nil),
                    UIBarButtonItem(title: "完成", style: .done,
                                    target: self, action: #selector(doneTapped))
                ]
                bar.sizeToFit()
                field.inputAccessoryView = bar
                field.reloadInputViews()
            }
        default:
            break
        }
    }

    @objc private func doneTapped() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil, from: nil, for: nil)
    }
}

/// 百分比快捷按钮：文字 fixedSize 完整显示（10%/25%/50%/100% 不省略成 1…），
/// 窄列时靠 minimumScaleFactor 缩字，不截断。
struct PercentQuickButton: View {
    var value: Double
    var selected: Bool = false
    var accent: Color = .cyan
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text("\(Int(value))%")
                .font(.system(size: 11.0, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 1).padding(.vertical, 6)
                .background(selected ? accent.opacity(0.28)
                                     : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .foregroundStyle(.primary)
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
                        .font(.system(size: 12.0, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
                .foregroundStyle(value == pct ? Color.cyan : Color.secondary)
                .disabled(disabled)
            }
        }
        .opacity(disabled ? 0.4 : 1)
    }
}

// MARK: - 设计稿组件（v1.7.1 UI 还原）

/// TIDEX 标志 v2.2：粗几何 T（左青右金）+ 潮汐波浪镂空 + 双星点，
/// 与桌面图标同一套坐标，小尺寸也认得出。
struct TidexLogoMark: View {
    var size: CGFloat = 22
    var body: some View {
        Canvas { context, canvasSize in
            let w: CGFloat = canvasSize.width
            let h: CGFloat = canvasSize.height
            let cyan = Color(red: 0.08, green: 0.82, blue: 0.95)
            let cyanDeep = Color(red: 0.05, green: 0.55, blue: 0.98)
            let gold = Color(red: 0.98, green: 0.80, blue: 0.38)
            let goldDeep = Color(red: 0.94, green: 0.58, blue: 0.18)
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * w, y: y * h)
            }
            func poly(_ points: [CGPoint]) -> Path {
                var path = Path()
                path.move(to: points[0])
                for point in points.dropFirst() { path.addLine(to: point) }
                path.closeSubpath()
                return path
            }
            // T 横梁（斜切端）+ T 竖干（收尖），中线分青金
            let shapes: [(Path, Color, Color)] = [
                (poly([pt(0.06, 0.17), pt(0.50, 0.17), pt(0.50, 0.35),
                       pt(0.19, 0.35), pt(0.06, 0.27)]), cyan, cyanDeep),
                (poly([pt(0.50, 0.17), pt(0.94, 0.17), pt(0.94, 0.27),
                       pt(0.81, 0.35), pt(0.50, 0.35)]), gold, goldDeep),
                (poly([pt(0.50, 0.35), pt(0.50, 0.91), pt(0.38, 0.79),
                       pt(0.38, 0.35)]), cyanDeep, cyan),
                (poly([pt(0.50, 0.35), pt(0.62, 0.35), pt(0.62, 0.79),
                       pt(0.50, 0.91)]), goldDeep, gold)
            ]
            for (path, top, bottom) in shapes {
                context.fill(path, with: .linearGradient(
                    Gradient(colors: [top, bottom]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: h)))
            }
            // 潮汐波浪镂空横切竖干
            var wave = Path()
            wave.move(to: pt(0.28, 0.67))
            wave.addCurve(to: pt(0.50, 0.67),
                          control1: pt(0.36, 0.57), control2: pt(0.42, 0.77))
            wave.addCurve(to: pt(0.72, 0.67),
                          control1: pt(0.58, 0.57), control2: pt(0.64, 0.77))
            context.blendMode = .destinationOut
            context.stroke(wave, with: .color(.black),
                           style: StrokeStyle(lineWidth: max(w * 0.055, 1.1),
                                              lineCap: .round))
            context.blendMode = .normal
            // 双星点
            for (x, color) in [(CGFloat(0.15), cyan), (CGFloat(0.85), gold)] {
                let r: CGFloat = w * 0.035
                let diamond = poly([pt(x, 0.02), CGPoint(x: x * w + r, y: 0.075 * h),
                                    pt(x, 0.13), CGPoint(x: x * w - r, y: 0.075 * h)])
                context.fill(diamond, with: .color(color))
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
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
                .font(.system(size: fontSize, weight: .heavy))
                .tracking(1.6)
                .foregroundStyle(LinearGradient(
                    colors: [Color.primary, Theme.cyan],
                    startPoint: .leading, endPoint: .trailing))
        }
    }
}

/// 渐变头像圆（昵称首字）。
struct AvatarView: View {
    var name: String
    var size: CGFloat = 32
    var avatarBase64: String? = nil
    var body: some View {
        if let avatarBase64,
           let data = Data(base64Encoded: avatarBase64),
           let ui = UIImage(data: data) {
            Image(uiImage: ui)
                .resizable().scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 0.8))
        } else {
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
                    .font(.system(size: 14.0, weight: .semibold))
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
        .buttonStyle(PressableButtonStyle())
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
                .font(.system(size: 8.0, weight: .bold))
            Text(L10n.t(text))
                .font(.system(size: 11.0, weight: .bold).monospacedDigit())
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
                Text(L10n.t(title))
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
        .buttonStyle(PressableButtonStyle())
    }
}

/// 分区标题行（涨幅榜 + 查看全部）。
struct SectionHeader: View {
    var title: String
    var subtitle: String? = nil
    var body: some View {
        HStack(spacing: 6) {
            Text(L10n.t(title)).font(.system(size: 14, weight: .bold)).entrance()
            if let subtitle {
                Text(L10n.t(subtitle)).font(UI.small).foregroundStyle(.secondary)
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
                    .font(.system(size: 21.0, weight: .semibold))
                    .foregroundStyle(Theme.cyan)
            }
            Text(L10n.t(title)).font(UI.bodyBold)
            Text(L10n.t(subtitle)).font(UI.small).foregroundStyle(.secondary)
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
                    Circle().fill(tint.opacity(0.20))
                        .frame(width: 52, height: 52)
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
        }
        .buttonStyle(PressableButtonStyle())
        .solidCard(cornerRadius: 22)
    }
}

// MARK: - 动效系统（学主流 UI 动效库核心，原生 SwiftUI 实现）
// 弹簧物理、数字滚动、拖拽开关、文字入场、微交互、缓动曲线。

enum Motion {
    static let spring = Animation.spring(response: 0.38, dampingFraction: 0.72)
    static let bouncy = Animation.spring(response: 0.45, dampingFraction: 0.55)
    static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.85)
    static let easeOut = Animation.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.45)
    static let easeInOut = Animation.timingCurve(0.65, 0.0, 0.35, 1.0, duration: 0.35)
}

/// 数字滚动：数值变化时逐位滚动过渡（总资产大数字）。
struct RollingNumber: View {
    var text: String
    var font: Font
    var body: some View {
        Text(text)
            .font(font)
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(Motion.easeOut, value: text)
    }
}

/// 液态玻璃拖拽开关：可拖可点，玻璃轨道 + 弹簧滑块。
struct GlassToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule()
                    .fill(configuration.isOn
                          ? Theme.cyan.opacity(0.55)
                          : Color.primary.opacity(0.14))
                    .frame(width: 50, height: 30)
                    .overlay(Capsule().stroke(
                        Color.white.opacity(0.35), lineWidth: 0.8))
                Circle()
                    .fill(.white)
                    .frame(width: 24, height: 24)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .padding(.horizontal, 3)
            }
            .animation(Motion.bouncy, value: configuration.isOn)
            .gesture(DragGesture(minimumDistance: 0).onEnded { drag in
                if abs(drag.translation.width) > 12 {
                    configuration.isOn = drag.translation.width > 0
                } else {
                    configuration.isOn.toggle()
                }
                Haptics.tap()
            })
        }
    }
}

/// 文字入场：上浮 + 淡入 + 轻微缩放，缓动收尾。
struct EntranceModifier: ViewModifier {
    @State private var shown = false
    var delay: Double = 0
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 14)
            .scaleEffect(shown ? 1 : 0.98)
            .onAppear {
                withAnimation(Motion.easeOut.delay(delay)) { shown = true }
            }
    }
}

extension View {
    func entrance(delay: Double = 0) -> some View {
        modifier(EntranceModifier(delay: delay))
    }
}
