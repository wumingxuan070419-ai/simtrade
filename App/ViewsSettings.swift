import SwiftUI
import LocalAuthentication
import PhotosUI
import UIKit

// MARK: - 设置（主题卡片式，不用系统 Form，避免纯黑底灰卡与深蓝主题脱节）

struct SettingsView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var coinInfo: CoinInfoStore
    @ObservedObject var endpoints = EndpointManager.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var checkingUpdate = false
    @State private var updateText: String? = nil
    @State private var newerVersion: String? = nil
    @State private var feeText = ""
    @State private var spotMakerText = ""
    @State private var contractMakerText = ""
    @State private var contractTakerText = ""
    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var nicknameText = ""
    @State private var message: String? = nil
    @State private var confirmReset = false
    @State private var confirmLogout = false
    @State private var showAccountSwitch = false
    @State private var avatarItem: PhotosPickerItem? = nil

    private var account: UserAccount? { appStore.current }
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
    }
    private var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "-"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                profileCard
                section(title: "安全") { securityRows }
                section(title: "交易") { tradingRows }
                section(title: "通知") { notifyRows }
                section(title: "网络线路") { networkRows }
                section(title: "外观") { appearanceRows }
                section(title: "其他") { otherRows }
                dangerCard
                if let message {
                    Text(L10n.t(message))
                        .font(UI.smallBold).foregroundStyle(.cyan)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .contentShape(Rectangle())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(13)
                        .solidCard(cornerRadius: 14)
                }
            }
            .padding(.horizontal, UI.pageMargin)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .bottomBarClearance()
        .appBackground()
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .onAppear {
            feeText = String(format: "%.3f", (account?.spotTakerRate ?? 0.001) * 100)
            spotMakerText = String(format: "%.3f", (account?.spotMakerRate ?? 0.001) * 100)
            contractMakerText = String(format: "%.3f", (account?.contractMakerRate ?? 0.0002) * 100)
            contractTakerText = String(format: "%.3f", (account?.contractTakerRate ?? 0.0005) * 100)
            nicknameText = account?.nickname ?? ""
        }
    }

    private func section<Content: View>(title: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t(title))
                .font(.system(size: 12.0, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .solidCard(cornerRadius: 12)
        }
    }

    private var rowDivider: some View {
        Divider().opacity(0.45)
    }

    private var profileCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 13) {
                PhotosPicker(selection: $avatarItem, matching: .images) {
                    ZStack(alignment: .bottomTrailing) {
                        AvatarView(name: account?.nickname ?? account?.username ?? "T",
                                   size: 54, avatarBase64: account?.avatarBase64)
                        Image(systemName: "camera.fill")
                            .font(.system(size: 10.0, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Theme.cyan, in: Circle())
                    }
                }
                .buttonStyle(PressableButtonStyle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(account?.nickname ?? account?.username ?? "")
                        .font(.system(size: 16.0, weight: .bold))
                    Text("UID \(account?.uid ?? "-") · \(account?.username ?? "")")
                        .font(UI.small).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 12)
            rowDivider
            HStack(spacing: 10) {
                Text("昵称").font(UI.body)
                Spacer()
                TextField("改昵称", text: $nicknameText)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 140)
                Button("保存") {
                    let name = nicknameText.trimmingCharacters(in: .whitespaces)
                    appStore.updateAccount { $0.nickname = name.isEmpty ? nil : name }
                    message = "昵称已保存"
                }
                .font(UI.smallBold).foregroundStyle(.cyan)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            .padding(.vertical, 12)
            rowDivider
            HStack(spacing: 10) {
                Text("头像").font(UI.body)
                Spacer()
                Text("点头像从相册选").font(UI.small).foregroundStyle(.secondary)
                if account?.avatarBase64 != nil {
                    Button("移除") {
                        appStore.updateAccount { $0.avatarBase64 = nil }
                        message = "头像已移除"
                    }
                    .font(UI.smallBold).foregroundStyle(.red)
                }
            }
            .padding(.vertical, 12)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 12)
        .onChange(of: avatarItem) { _, item in
            guard let item else { return }
            Task { @MainActor in
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let ui = UIImage(data: data) else {
                    message = "头像读取失败，换一张试试"; return
                }
                let side: CGFloat = 256
                let scale = max(side / ui.size.width, side / ui.size.height)
                let newSize = CGSize(width: ui.size.width * scale,
                                     height: ui.size.height * scale)
                let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
                let cropped = renderer.image { _ in
                    ui.draw(in: CGRect(x: (side - newSize.width) / 2,
                                       y: (side - newSize.height) / 2,
                                       width: newSize.width, height: newSize.height))
                }
                guard let jpeg = cropped.jpegData(compressionQuality: 0.82) else {
                    message = "头像处理失败"; return
                }
                appStore.updateAccount { $0.avatarBase64 = jpeg.base64EncodedString() }
                message = "头像已保存（只存本机）"
                Haptics.success()
            }
        }
    }

    @ViewBuilder private var securityRows: some View {
        SecureField("", text: $oldPassword, prompt: Text("旧密码"))
            .textContentType(.oneTimeCode)
            .padding(.vertical, 12)
        rowDivider
        SecureField("", text: $newPassword, prompt: Text("新密码（至少 6 位）"))
            .textContentType(.oneTimeCode)
            .padding(.vertical, 12)
        rowDivider
        actionRow("修改密码") {
            message = appStore.changePassword(old: oldPassword, new: newPassword)
                ?? "密码已修改"
            oldPassword = ""
            newPassword = ""
        }
        rowDivider
        Toggle("Face ID / 锁屏密码解锁", isOn: Binding(
            get: { account?.faceIDEnabled ?? false },
            set: { value in
                appStore.updateAccount { $0.faceIDEnabled = value }
                message = value ? "已开启，回到 App 时要解锁" : "已关闭解锁"
            }))
            .tint(Theme.cyan)
            .padding(.vertical, 10)
        rowDivider
        actionRow("切换账号（不用退出登录）") { showAccountSwitch = true }
            .sheet(isPresented: $showAccountSwitch) { AccountSwitchSheet() }
    }

    @ViewBuilder private var tradingRows: some View {
        HStack {
            Text("默认杠杆").font(UI.body)
            Spacer()
            Picker("", selection: Binding(
                get: { account?.defaultLeverage ?? 10 },
                set: { value in appStore.updateAccount { $0.defaultLeverage = value } }
            )) {
                ForEach([1.0, 5, 10, 20, 50, 75, 100], id: \.self) { value in
                    Text("\(Int(value))x").tag(value)
                }
            }
            .labelsHidden()
            .tint(.cyan)
        }
        .padding(.vertical, 8)
        rowDivider
        HStack {
            Text("默认保证金模式").font(UI.body)
            Spacer()
            Picker("", selection: Binding(
                get: { account?.defaultMarginMode ?? "isolated" },
                set: { value in appStore.updateAccount { $0.defaultMarginMode = value } }
            )) {
                Text("逐仓").tag("isolated")
                Text("全仓").tag("cross")
            }
            .labelsHidden()
            .tint(.cyan)
        }
        .padding(.vertical, 8)
        rowDivider
        Toggle("下单二次确认", isOn: Binding(
            get: { account?.confirmOrder ?? false },
            set: { value in appStore.updateAccount { $0.confirmOrder = value } }))
            .tint(Theme.cyan)
            .padding(.vertical, 10)
        rowDivider
        Toggle("平仓二次确认", isOn: Binding(
            get: { account?.confirmClose ?? false },
            set: { value in appStore.updateAccount { $0.confirmClose = value } }))
            .tint(Theme.cyan)
            .padding(.vertical, 10)
        rowDivider
        feeRow("现货挂单费率 %", text: $spotMakerText)
        rowDivider
        feeRow("现货吃单费率 %", text: $feeText)
        rowDivider
        feeRow("合约挂单费率 %", text: $contractMakerText)
        rowDivider
        feeRow("合约吃单费率 %", text: $contractTakerText)
        Button("保存费率") {
            guard let spotMaker = Double(spotMakerText),
                  let spotTaker = Double(feeText),
                  let contractMaker = Double(contractMakerText),
                  let contractTaker = Double(contractTakerText) else {
                message = "费率填数字，比如 0.10"
                return
            }
            appStore.updateAccount { account in
                account.spotMakerFeeRate = min(max(spotMaker / 100, 0), 0.01)
                account.spotTakerFeeRate = min(max(spotTaker / 100, 0), 0.01)
                account.feeRate = min(max(spotTaker / 100, 0), 0.01)
                account.contractMakerFeeRate = min(max(contractMaker / 100, 0), 0.01)
                account.contractTakerFeeRate = min(max(contractTaker / 100, 0), 0.01)
            }
            message = "费率已保存"
        }
        .font(UI.smallBold).foregroundStyle(.cyan)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        footnote("默认：现货挂单/吃单 0.10%，合约挂单 0.02%、吃单 0.05%。限价成交算挂单，市价和止盈止损触发算吃单。")
    }

    private func feeRow(_ title: String, text: Binding<String>) -> some View {
        HStack(spacing: 10) {
            Text(L10n.t(title)).font(UI.body)
            Spacer()
            TextField("0.10", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
        }
        .padding(.vertical, 12)
    }

    @ViewBuilder private var notifyRows: some View {
        Toggle("价格提醒", isOn: Binding(
            get: { account?.notifyPrice ?? true },
            set: { value in
                appStore.updateAccount { $0.notifyPrice = value }
                if value { Notifier.requestPermission() }
            }))
            .tint(Theme.cyan).padding(.vertical, 10)
        rowDivider
        Toggle("成交 / 强平提醒", isOn: Binding(
            get: { account?.notifyTrade ?? true },
            set: { value in
                appStore.updateAccount { $0.notifyTrade = value }
                if value { Notifier.requestPermission() }
            }))
            .tint(Theme.cyan).padding(.vertical, 10)
        rowDivider
        Toggle("声音", isOn: Binding(
            get: { account?.notifySound ?? true },
            set: { value in appStore.updateAccount { $0.notifySound = value } }))
            .tint(Theme.cyan).padding(.vertical, 10)
        rowDivider
        Toggle("震动", isOn: Binding(
            get: { account?.notifyHaptic ?? true },
            set: { value in appStore.updateAccount { $0.notifyHaptic = value } }))
            .tint(Theme.cyan).padding(.vertical, 10)
        rowDivider
        Toggle("涨跌提醒（自选/最近/持仓）", isOn: Binding(
            get: { account?.notifyMove ?? true },
            set: { value in
                appStore.updateAccount { $0.notifyMove = value }
                if value { Notifier.requestPermission() }
            }))
            .tint(Theme.cyan).padding(.vertical, 10)
        rowDivider
        HStack {
            Text("涨跌提醒阈值").font(UI.body)
            Spacer()
            Picker("", selection: Binding(
                get: { account?.moveAlertPercent ?? 5 },
                set: { value in appStore.updateAccount { $0.moveAlertPercent = value } }
            )) {
                ForEach([3.0, 5, 10, 20], id: \.self) { value in
                    Text("\(Int(value))%").tag(value)
                }
            }
            .labelsHidden().tint(.cyan)
        }
        .padding(.vertical, 8)
        footnote("提醒靠 App 前台行情检查触发，App 在后台时行情连接会断，可能收不到。涨跌提醒按 24h 涨跌幅，同一币一天只提醒一次。")
    }

    @ViewBuilder private var networkRows: some View {
        valueRow("WebSocket", latencyText(
            name: endpoints.wsName, latencyMs: endpoints.wsLatencyMs))
        rowDivider
        valueRow("REST", latencyText(
            name: endpoints.restName, latencyMs: endpoints.restLatencyMs))
        rowDivider
        HStack {
            Text("WebSocket 线路").font(UI.body)
            Spacer()
            Picker("", selection: Binding(
                get: { endpoints.wsManual },
                set: { endpoints.setManualWS($0) }
            )) {
                Text("自动").tag("auto")
                ForEach(EndpointManager.wsCandidates.map { $0.name }, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            .labelsHidden().tint(.cyan)
            .pickerStyle(.menu)
            .lineLimit(1)
            .frame(maxWidth: 190, alignment: .trailing)
        }
        .padding(.vertical, 8)
        rowDivider
        HStack {
            Text("REST 线路").font(UI.body)
            Spacer()
            Picker("", selection: Binding(
                get: { endpoints.restManual },
                set: { endpoints.setManualREST($0) }
            )) {
                Text("自动").tag("auto")
                ForEach(EndpointManager.restCandidates.map { $0.name }, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            .labelsHidden().tint(.cyan)
            .pickerStyle(.menu)
            .lineLimit(1)
            .frame(maxWidth: 190, alignment: .trailing)
        }
        .padding(.vertical, 8)
        rowDivider
        Button(endpoints.measuring ? "测速中…" : "重新测速") {
            endpoints.remeasure()
        }
        .font(UI.body).foregroundStyle(.cyan)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
        .disabled(endpoints.measuring)
        if endpoints.allDown {
            Text("全部线路连不上，请检查网络")
                .font(.caption.bold()).foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 8)
        }
        footnote("只用币安官方公开地址。启动时自动测速选最快线路，3 秒超时自动切换；手动选定后不自动切换（REST 请求失败仍会试其他线路兜底）。")
    }

    @ViewBuilder private var appearanceRows: some View {
        HStack {
            Text("主题").font(UI.body)
            Spacer()
            Picker("", selection: Binding(
                get: { account?.appearance ?? "dark" },
                set: { appStore.updateSettings(appearance: $0) }
            )) {
                Text("深色").tag("dark")
                Text("浅色").tag("light")
                Text("跟随系统").tag("system")
            }
            .labelsHidden().tint(.cyan)
        }
        .padding(.vertical, 8)
        rowDivider
        Toggle("红涨绿跌", isOn: Binding(
            get: { account?.redUp ?? true },
            set: { appStore.updateSettings(redUp: $0) }))
            .tint(Theme.cyan).padding(.vertical, 10)
    }

    @ViewBuilder private var otherRows: some View {
        actionRow("清除图片缓存") {
            coinInfo.clearCache()
            message = "图片缓存已清除，图标会重新加载"
        }
        rowDivider
        Button { checkUpdate() } label: {
            HStack {
                Text(checkingUpdate ? "检查更新中…" : "检查更新")
                    .font(UI.body).foregroundStyle(.primary)
                Spacer()
                if let newerVersion {
                    Text("有新版 \(newerVersion)")
                        .font(UI.smallBold).foregroundStyle(.orange).noWrap()
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.0, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .padding(.vertical, 12)
        .disabled(checkingUpdate)
        if let updateText {
            Text(L10n.t(updateText))
                .font(.caption)
                .foregroundStyle(newerVersion == nil ? Color.secondary : Color.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 8)
        }
        if newerVersion != nil {
            Button {
                if let url = URL(string: "https://github.com/wumingxuan070419-ai/tidex/releases") {
                    openURL(url)
                }
            } label: {
                Text("打开仓库下载新版")
                    .font(UI.smallBold).foregroundStyle(.cyan)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
        }
        rowDivider
        valueRow("版本", "\(version) (\(build))")
        footnote("数据来源：行情与K线来自币安公开接口，币种图标与简介来自 CoinGecko。账号和交易数据只存在这台手机的 App 沙盒里，密码哈希保存，不联网上传，不用 iCloud，系统备份已关闭。卸载 App 后全部消失。")
    }

    private var dangerCard: some View {
        VStack(spacing: 0) {
            Button("退出登录", role: .destructive) { confirmLogout = true }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(red: 0.96, green: 0.35, blue: 0.35))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 13)
                .confirmationDialog("退出当前账号？", isPresented: $confirmLogout,
                                    titleVisibility: .visible) {
                    Button("退出登录", role: .destructive) {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            appStore.logout()
                        }
                    }
                    Button("取消", role: .cancel) {}
                }
            rowDivider
            Button("重置账户（恢复 10,000 USDT）", role: .destructive) {
                confirmReset = true
            }
            .font(UI.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 13)
            .confirmationDialog(
                "确定重置？持仓、订单、记录全清，恢复 10,000 USDT（账号保留）",
                isPresented: $confirmReset, titleVisibility: .visible) {
                Button("确定重置", role: .destructive) {
                    appStore.resetAccount()
                    message = "账户已重置"
                }
                Button("取消", role: .cancel) {}
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCard(cornerRadius: 12)
    }

    private func actionRow(_ title: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(L10n.t(title)).font(UI.body).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.0, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .padding(.vertical, 12)
    }

    private func valueRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(L10n.t(title)).font(UI.body)
            Spacer()
            Text(value).font(UI.numSmall).foregroundStyle(.secondary).noWrap()
        }
        .padding(.vertical, 12)
    }

    private func footnote(_ text: String) -> some View {
        Text(L10n.t(text))
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
    }

    /// 检查更新：查仓库最新 Release 与当前版本比对。
    /// 有新版显示版本号并可点开仓库；连不上如实说，不假装已是最新。
    private func checkUpdate() {
        guard !checkingUpdate else { return }
        checkingUpdate = true
        updateText = nil
        newerVersion = nil
        let current = version
        Task { @MainActor in
            defer { checkingUpdate = false }
            guard let url = URL(string:
                "https://api.github.com/repos/wumingxuan070419-ai/tidex/releases/latest")
            else {
                updateText = "检查更新失败，稍后再试"
                return
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            request.setValue("application/vnd.github+json",
                             forHTTPHeaderField: "Accept")
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse,
                      http.statusCode == 200,
                      let json = try JSONSerialization.jsonObject(with: data)
                          as? [String: Any],
                      let tag = json["tag_name"] as? String else {
                    updateText = "检查更新失败（GitHub 没返回版本信息），稍后再试"
                    return
                }
                let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                if Self.isNewer(latest, than: current) {
                    newerVersion = latest
                    updateText = "有新版 \(latest)（当前 \(current)），点下面打开仓库下载"
                    Haptics.success()
                } else {
                    updateText = "已是最新版（当前 \(current)）"
                }
            } catch {
                updateText = "连不上 GitHub，检查网络后再试（不代表没有新版）"
                Haptics.error()
            }
        }
    }

    private static func isNewer(_ latest: String, than current: String) -> Bool {
        func parts(_ value: String) -> [Int] {
            value.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parts(latest)
        let b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private func latencyText(name: String, latencyMs: Double?) -> String {
        guard let latencyMs else { return "\(name) · 未测" }
        return "\(name) · \(Int(latencyMs.rounded()))ms"
    }
}


// MARK: - Face ID / 锁屏密码解锁门

struct LockGateView: View {
    @EnvironmentObject var appStore: AppStore
    @Binding var unlocked: Bool
    @State private var message: String? = nil
    @State private var authenticating = false

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(size: 34))
                .foregroundStyle(.cyan)
            Text("TIDEX 已锁定")
                .font(.system(size: 19.0, weight: .bold))
            Text("用 Face ID 或锁屏密码解锁")
                .font(UI.body)
                .foregroundStyle(.secondary)
            if let message {
                Text(L10n.t(message))
                    .font(UI.smallBold)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            Button {
                authenticate()
            } label: {
                Text(authenticating ? "验证中…" : "解锁")
                    .font(.system(size: 14.0, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: 220)
                    .padding(.vertical, 13)
                    .background(Color.cyan, in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(authenticating)
            Button("退出登录") {
                appStore.logout()
            }
            .font(UI.smallBold)
            .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .bottomBarClearance()
        .appBackground()
        .onAppear { authenticate() }
    }

    private func authenticate() {
        guard !authenticating else { return }
        authenticating = true
        message = nil
        let context = LAContext()
        context.localizedFallbackTitle = "用锁屏密码"
        var error: NSError? = nil
        let policy: LAPolicy = .deviceOwnerAuthentication
        guard context.canEvaluatePolicy(policy, error: &error) else {
            authenticating = false
            message = "这台设备没设置 Face ID / 锁屏密码，点退出登录后在设置里关掉解锁"
            return
        }
        context.evaluatePolicy(policy, localizedReason: "解锁 TIDEX") { success, _ in
            DispatchQueue.main.async {
                authenticating = false
                if success {
                    unlocked = true
                } else {
                    message = "没通过验证，再试一次"
                }
            }
        }
    }
}
