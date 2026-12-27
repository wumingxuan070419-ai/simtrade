import SwiftUI
import LocalAuthentication

// MARK: - 设置（完整页面，从资产页进入）

struct SettingsView: View {
    @EnvironmentObject var appStore: AppStore
    @EnvironmentObject var coinInfo: CoinInfoStore
    @ObservedObject var endpoints = EndpointManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var feeText = ""
    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var nicknameText = ""
    @State private var message: String? = nil
    @State private var confirmReset = false
    @State private var confirmLogout = false

    private var account: UserAccount? { appStore.current }
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
    }
    private var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "-"
    }

    var body: some View {
        Form {
            profileSection
            securitySection
            tradingSection
            notifySection
            networkSection
            appearanceSection
            otherSection
            logoutSection
            messageSection
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { dismiss() } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                }
            }
        }
        .padding(.bottom, 120)
        .onAppear {
            feeText = String(format: "%.2f", (account?.feeRate ?? 0.001) * 100)
            nicknameText = account?.nickname ?? ""
        }
        .confirmationDialog("确定重置？持仓、订单、记录全清，恢复 10,000 USDT（账号保留）",
                            isPresented: $confirmReset, titleVisibility: .visible) {
            Button("确定重置", role: .destructive) {
                appStore.resetAccount()
                message = "账户已重置"
            }
            Button("取消", role: .cancel) {}
        }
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
    }

    @ViewBuilder private var profileSection: some View {
        Section {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(Color.cyan.opacity(0.20))
                        .frame(width: 54, height: 54)
                    Text(String((account?.nickname ?? account?.username ?? "T").prefix(1)))
                        .font(.system(size: 24, weight: .bold)).foregroundStyle(.cyan)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(account?.nickname ?? account?.username ?? "")
                        .font(.system(size: 17, weight: .bold))
                    Text("UID \(account?.uid ?? "-") · \(account?.username ?? "")")
                        .font(UI.small).foregroundStyle(.secondary)
                }
            }
            HStack {
                Text("昵称")
                Spacer()
                TextField("改昵称", text: $nicknameText)
                    .multilineTextAlignment(.trailing).frame(width: 140)
                Button("保存") {
                    let name = nicknameText.trimmingCharacters(in: .whitespaces)
                    appStore.updateAccount { $0.nickname = name.isEmpty ? nil : name }
                    message = "昵称已保存"
                }
            }
        }
    }

    @ViewBuilder private var securitySection: some View {
        Section("安全") {
            SecureField("", text: $oldPassword, prompt: Text("旧密码"))
                .textContentType(.oneTimeCode)
            SecureField("", text: $newPassword, prompt: Text("新密码（至少 6 位）"))
                .textContentType(.oneTimeCode)
            Button("修改密码") {
                message = appStore.changePassword(old: oldPassword, new: newPassword)
                    ?? "密码已修改"
                oldPassword = ""
                newPassword = ""
            }
            Toggle("Face ID / 锁屏密码解锁", isOn: Binding(
                get: { account?.faceIDEnabled ?? false },
                set: { value in
                    appStore.updateAccount { $0.faceIDEnabled = value }
                    message = value ? "已开启，回到 App 时要解锁" : "已关闭解锁"
                }))
            Button("切换账号") { confirmLogout = true }
        }
    }

    @ViewBuilder private var tradingSection: some View {
        Section("交易") {
            HStack {
                Text("默认杠杆")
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
            }
            Picker("默认保证金模式", selection: Binding(
                get: { account?.defaultMarginMode ?? "isolated" },
                set: { value in appStore.updateAccount { $0.defaultMarginMode = value } }
            )) {
                Text("逐仓").tag("isolated")
                Text("全仓").tag("cross")
            }
            Toggle("下单二次确认", isOn: Binding(
                get: { account?.confirmOrder ?? false },
                set: { value in appStore.updateAccount { $0.confirmOrder = value } }))
            Toggle("平仓二次确认", isOn: Binding(
                get: { account?.confirmClose ?? false },
                set: { value in appStore.updateAccount { $0.confirmClose = value } }))
            HStack {
                Text("现货手续费率 %")
                Spacer()
                TextField("0.10", text: $feeText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing).frame(width: 90)
                Button("保存") {
                    if let value = Double(feeText) {
                        appStore.updateSettings(feeRate: value / 100)
                        message = "手续费率已保存"
                    } else {
                        message = "手续费率填数字，比如 0.10"
                    }
                }
            }
            Text("默认 0.10%。合约手续费固定为仓位价值的 0.05%，开平各一次。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var notifySection: some View {
        Section("通知") {
            Toggle("价格提醒", isOn: Binding(
                get: { account?.notifyPrice ?? true },
                set: { value in
                    appStore.updateAccount { $0.notifyPrice = value }
                    if value { Notifier.requestPermission() }
                }))
            Toggle("成交 / 强平提醒", isOn: Binding(
                get: { account?.notifyTrade ?? true },
                set: { value in
                    appStore.updateAccount { $0.notifyTrade = value }
                    if value { Notifier.requestPermission() }
                }))
            Toggle("声音", isOn: Binding(
                get: { account?.notifySound ?? true },
                set: { value in appStore.updateAccount { $0.notifySound = value } }))
            Toggle("震动", isOn: Binding(
                get: { account?.notifyHaptic ?? true },
                set: { value in appStore.updateAccount { $0.notifyHaptic = value } }))
            Text("提醒靠 App 前台行情检查触发，App 在后台时行情连接会断，可能收不到。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var networkSection: some View {
        Section("网络线路") {
            LabeledContent("WebSocket", value: latencyText(
                name: endpoints.wsName, latencyMs: endpoints.wsLatencyMs))
            LabeledContent("REST", value: latencyText(
                name: endpoints.restName, latencyMs: endpoints.restLatencyMs))
            Picker("WebSocket 线路", selection: Binding(
                get: { endpoints.wsManual },
                set: { endpoints.setManualWS($0) }
            )) {
                Text("自动（测速选最快）").tag("auto")
                ForEach(EndpointManager.wsCandidates.map { $0.name }, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            Picker("REST 线路", selection: Binding(
                get: { endpoints.restManual },
                set: { endpoints.setManualREST($0) }
            )) {
                Text("自动（测速选最快）").tag("auto")
                ForEach(EndpointManager.restCandidates.map { $0.name }, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            Button(endpoints.measuring ? "测速中…" : "重新测速") {
                endpoints.remeasure()
            }
            .disabled(endpoints.measuring)
            if endpoints.allDown {
                Text("全部线路连不上，请检查网络")
                    .font(.caption.bold())
                    .foregroundStyle(.red)
            }
            Text("只用币安官方公开地址。启动时自动测速选最快线路，3 秒超时自动切换；手动选定后不自动切换（REST 请求失败仍会试其他线路兜底）。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func latencyText(name: String, latencyMs: Double?) -> String {
        guard let latencyMs else { return "\(name) · 未测" }
        return "\(name) · \(Int(latencyMs.rounded()))ms"
    }

    @ViewBuilder private var appearanceSection: some View {
        Section("外观") {
            Picker("主题", selection: Binding(
                get: { account?.appearance ?? "dark" },
                set: { appStore.updateSettings(appearance: $0) }
            )) {
                Text("深色").tag("dark")
                Text("浅色").tag("light")
                Text("跟随系统").tag("system")
            }
            Toggle("红涨绿跌", isOn: Binding(
                get: { account?.redUp ?? true },
                set: { appStore.updateSettings(redUp: $0) }))
        }
    }

    @ViewBuilder private var otherSection: some View {
        Section("其他") {
            Button("清除图片缓存") {
                coinInfo.clearCache()
                message = "图片缓存已清除，图标会重新加载"
            }
            LabeledContent("版本", value: "\(version) (\(build))")
            Text("数据来源：行情与K线来自币安公开接口，币种图标与简介来自 CoinGecko。账号和交易数据只存在这台手机的 App 沙盒里，密码哈希保存，不联网上传，不用 iCloud，系统备份已关闭。卸载 App 后全部消失。没有充值、提现、转账。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var logoutSection: some View {
        Section {
            Button("退出登录", role: .destructive) { confirmLogout = true }
            Button("重置账户（恢复 10,000 USDT）", role: .destructive) {
                confirmReset = true
            }
        }
    }

    @ViewBuilder private var messageSection: some View {
        if let message {
            Section { Text(message).font(.footnote.bold()) }
        }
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
                .font(.system(size: 44))
                .foregroundStyle(.cyan)
            Text("TIDEX 已锁定")
                .font(.system(size: 22, weight: .bold))
            Text("用 Face ID 或锁屏密码解锁")
                .font(UI.body)
                .foregroundStyle(.secondary)
            if let message {
                Text(message)
                    .font(UI.smallBold)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            Button {
                authenticate()
            } label: {
                Text(authenticating ? "验证中…" : "解锁")
                    .font(.system(size: 16, weight: .bold))
                    .frame(maxWidth: 220)
                    .padding(.vertical, 13)
            }
            .buttonStyle(.plain)
            .background(Color.cyan, in: RoundedRectangle(cornerRadius: 12))
            .foregroundStyle(.black)
            .disabled(authenticating)
            Button("退出登录") {
                appStore.logout()
            }
            .font(UI.smallBold)
            .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
