import SwiftUI
import UIKit

// v2.4 客服 / 充值 / 转账：模拟流程，虚拟资金，不接真钱。
// 客服只能发送、对方不回复；充值到账加虚拟 USDT，转账扣虚拟 USDT。

struct SupportChatView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var messages: [(String, Bool)] = [
        ("您好，我是 TIDEX 客服，请问有什么可以帮您？", false)
    ]
    @State private var input = ""
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(Theme.cyan.opacity(0.18)).frame(width: 38, height: 38)
                        Image(systemName: "headset").foregroundStyle(Theme.cyan)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("TIDEX 客服").font(UI.bodyBold)
                        HStack(spacing: 4) {
                            Circle().fill(.green).frame(width: 6, height: 6)
                            Text("在线 · 通常几分钟内回复").font(UI.small).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                Divider().opacity(0.4)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(Array(messages.enumerated()), id: \.offset) { pair in
                                HStack {
                                    if pair.element.1 { Spacer(minLength: 50) }
                                    Text(pair.element.0)
                                        .font(UI.body)
                                        .padding(.horizontal, 12).padding(.vertical, 9)
                                        .background(pair.element.1 ? Theme.cyan.opacity(0.85)
                                                    : Color.primary.opacity(0.08),
                                                    in: RoundedRectangle(cornerRadius: 16))
                                        .foregroundStyle(pair.element.1 ? .black : .primary)
                                    if !pair.element.1 { Spacer(minLength: 50) }
                                }
                                .id(pair.offset)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                        .padding(16)
                    }
                    .onChange(of: messages.count) { _, count in
                        withAnimation(Motion.spring) { proxy.scrollTo(count - 1, anchor: .bottom) }
                    }
                }
                HStack(spacing: 8) {
                    ForEach(["充值没到账", "怎么开合约", "手续费多少"], id: \.self) { q in
                        Button(q) { send(q) }
                            .font(UI.small)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                            .buttonStyle(PressableButtonStyle())
                    }
                    Spacer()
                }
                .padding(.horizontal, 16).padding(.bottom, 6)
                HStack(spacing: 10) {
                    TextField("输入消息…", text: $input)
                        .font(UI.body)
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .onSubmit { send(input) }
                    Button { send(input) } label: {
                        Image(systemName: "paperplane.fill")
                            .foregroundStyle(.black)
                            .frame(width: 42, height: 42)
                            .background(Theme.cyan, in: Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                }
                .padding(.horizontal, 16).padding(.bottom, 14)
            }
            .appBackground()
            .navigationTitle("客服")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button("关闭") { dismiss() } } }
        }
    }
    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        withAnimation(Motion.spring) { messages.append((trimmed, true)) }
        input = ""
        Haptics.tap()
    }
}

struct DepositView: View {
    @EnvironmentObject var appStore: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var network = "TRC20"
    @State private var amount = ""
    @State private var done = false
    @State private var copied = false
    private var address: String {
        let uid = appStore.current?.uid ?? "000000"
        return network == "TRC20" ? "T\(uid)Xk9mPq2wRt7vN4sLd8fGhJ3cB6aZe" : "0x\(uid)aB3dEf5Gh7Jk9Mn2Pq4Rs6Tu8Vw0XyZ1"
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("充值 USDT").font(.system(size: 20, weight: .bold)).entrance()
                    HStack(spacing: 8) {
                        ForEach(["TRC20", "ERC20", "BEP20"], id: \.self) { net in
                            Button {
                                withAnimation(Motion.spring) { network = net }
                                Haptics.tap()
                            } label: {
                                Text(net).font(UI.bodyBold)
                                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                                    .background(network == net ? Theme.cyan.opacity(0.85)
                                                : Color.primary.opacity(0.07),
                                                in: RoundedRectangle(cornerRadius: 12))
                                    .foregroundStyle(network == net ? .black : .primary)
                            }
                            .buttonStyle(PressableButtonStyle())
                        }
                    }
                    VStack(spacing: 12) {
                        FakeQRView(seed: address)
                            .frame(width: 168, height: 168)
                            .padding(12)
                            .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        Text(address).font(.system(size: 11).monospaced())
                            .multilineTextAlignment(.center)
                        Button {
                            UIPasteboard.general.string = address
                            copied = true; Haptics.success()
                        } label: {
                            Label(copied ? "已复制" : "复制地址", systemImage: "doc.on.doc")
                                .font(UI.bodyBold).foregroundStyle(Theme.cyan)
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16).solidCard(cornerRadius: 20)
                    Text("充值金额 (USDT)").font(UI.bodyBold)
                    TextField("0.00", text: $amount)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 22, weight: .bold).monospacedDigit())
                        .padding(14)
                        .background(Color.primary.opacity(0.07),
                                    in: RoundedRectangle(cornerRadius: 14))
                    HStack(spacing: 8) {
                        ForEach([100.0, 500.0, 1000.0, 5000.0], id: \.self) { value in
                            Button("\(Int(value))") {
                                amount = String(Int(value)); Haptics.tap()
                            }
                            .font(UI.bodyBold)
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(Color.primary.opacity(0.07),
                                        in: RoundedRectangle(cornerRadius: 10))
                            .buttonStyle(PressableButtonStyle())
                        }
                    }
                    Button {
                        guard let value = Double(amount), value > 0 else { return }
                        appStore.updateAccount { account in
                            account.cash += value
                            account.fundRecords.insert(FundRecord(
                                kind: "deposit", amount: value, network: network,
                                address: address, status: "已完成"), at: 0)
                        }
                        withAnimation(Motion.bouncy) { done = true }
                        Haptics.success()
                    } label: {
                        Text(done ? "充值成功 ✓" : "确认充值")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(done ? Color.green : Theme.cyan,
                                        in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(PressableButtonStyle())
                    Text("最小充值 10 USDT · 1 个网络确认后到账 · 请勿充入其他币种")
                        .font(UI.small).foregroundStyle(.secondary)
                    fundHistory
                }
                .padding(16)
            }
            .appBackground()
            .navigationTitle("充值")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button("关闭") { dismiss() } } }
        }
    }
    @ViewBuilder private var fundHistory: some View {
        let records = appStore.current?.fundRecords ?? []
        if !records.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("资金记录").font(UI.bodyBold)
                ForEach(records.prefix(10)) { record in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.kind == "deposit" ? "充值" : "转账")
                                .font(UI.bodyBold)
                            Text("\(record.network) · \(record.status)")
                                .font(UI.small).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(record.kind == "deposit" ? "+" : "-")\(Fmt.money(record.amount)) USDT")
                            .font(UI.num)
                            .foregroundStyle(record.kind == "deposit" ? Theme.cyan : .primary)
                    }
                    .padding(12).solidCard(cornerRadius: 14)
                }
            }
        }
    }
}

struct TransferOutView: View {
    @EnvironmentObject var appStore: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var target = ""
    @State private var amount = ""
    @State private var done = false
    @State private var error: String? = nil
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("转账 USDT").font(.system(size: 20, weight: .bold)).entrance()
                    Text("可用 \(Fmt.money(appStore.current?.cash ?? 0)) USDT")
                        .font(UI.body).foregroundStyle(.secondary)
                    Text("对方 UID / 地址").font(UI.bodyBold)
                    TextField("输入 UID 或钱包地址", text: $target)
                        .font(UI.body).padding(14)
                        .background(Color.primary.opacity(0.07),
                                    in: RoundedRectangle(cornerRadius: 14))
                    Text("转账金额 (USDT)").font(UI.bodyBold)
                    TextField("0.00", text: $amount)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 22, weight: .bold).monospacedDigit())
                        .padding(14)
                        .background(Color.primary.opacity(0.07),
                                    in: RoundedRectangle(cornerRadius: 14))
                    if let error {
                        Text(error).font(UI.small).foregroundStyle(.red)
                    }
                    Button {
                        guard !target.trimmingCharacters(in: .whitespaces).isEmpty else {
                            error = "请输入对方 UID / 地址"; return
                        }
                        guard let value = Double(amount), value > 0 else {
                            error = "请输入金额"; return
                        }
                        guard value <= (appStore.current?.cash ?? 0) else {
                            error = "可用余额不足"; return
                        }
                        appStore.updateAccount { account in
                            account.cash -= value
                            account.fundRecords.insert(FundRecord(
                                kind: "transferOut", amount: value, network: "内部转账",
                                address: target, status: "已完成"), at: 0)
                        }
                        error = nil
                        withAnimation(Motion.bouncy) { done = true }
                        Haptics.success()
                    } label: {
                        Text(done ? "转账成功 ✓" : "确认转账")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(done ? Color.green : Theme.cyan,
                                        in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(PressableButtonStyle())
                    Text("内部转账 0 手续费 · 实时到账 · 请核对地址，转账不可撤销")
                        .font(UI.small).foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .appBackground()
            .navigationTitle("转账")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button("关闭") { dismiss() } } }
        }
    }
}

/// 地址二维码样式图（本地绘制）。
struct FakeQRView: View {
    var seed: String
    var body: some View {
        Canvas { context, size in
            let cells = 25
            let cell = size.width / CGFloat(cells)
            var hash = 0
            for scalar in seed.unicodeScalars { hash = hash &* 31 &+ Int(scalar.value) }
            for row in 0..<cells {
                for col in 0..<cells {
                    hash = hash &* 1103515245 &+ 12345
                    let on = (hash >> 16) & 1 == 1
                    let corner = (row < 7 && col < 7) || (row < 7 && col >= cells - 7)
                        || (row >= cells - 7 && col < 7)
                    if corner {
                        let r = row % (cells - 7) < 7 ? row : row - (cells - 7)
                        let c = col < 7 ? col : col - (cells - 7)
                        let border = r == 0 || r == 6 || c == 0 || c == 6
                        let center = r >= 2 && r <= 4 && c >= 2 && c <= 4
                        if border || center {
                            context.fill(Path(CGRect(x: CGFloat(col) * cell,
                                                     y: CGFloat(row) * cell,
                                                     width: cell, height: cell)),
                                         with: .color(.black))
                        }
                    } else if on {
                        context.fill(Path(CGRect(x: CGFloat(col) * cell,
                                                 y: CGFloat(row) * cell,
                                                 width: cell, height: cell)),
                                     with: .color(.black))
                    }
                }
            }
        }
    }
}
