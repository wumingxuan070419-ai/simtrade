import Foundation
import UserNotifications
import UIKit

/// 本地通知（价格提醒 / 成交 / 强平）。App 在后台时行情连接会断，
/// 可能收不到提醒，界面上已写明。
enum Notifier {
    static func requestPermission() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// 点通知后发这个通知，界面弹明细。
    static let detailNotification = Notification.Name("tidex.notificationDetail")

    static func send(title: String, body: String, sound: Bool, haptic: Bool) {
        let content = UNMutableNotificationContent()
        content.title = L10n.t(title)
        content.body = L10n.t(body)
        content.userInfo = ["title": title, "body": body]
        if sound { content.sound = .default }
        let request = UNNotificationRequest(
            identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
        if haptic {
            DispatchQueue.main.async {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
    }

    /// 成交/强平提醒（受设置开关控制；离线补算的旧事件不发）。
    static func tradeEvent(account: UserAccount, title: String, body: String, at time: Date) {
        guard account.notifyTrade else { return }
        guard Date().timeIntervalSince(time) < 180 else { return }
        send(title: title, body: body, sound: account.notifySound,
             haptic: account.notifyHaptic)
    }
}


/// 点本地通知 -> 把明细发给界面显示。
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let title = info["title"] as? String
            ?? response.notification.request.content.title
        let body = info["body"] as? String
            ?? response.notification.request.content.body
        NotificationCenter.default.post(
            name: Notifier.detailNotification, object: nil,
            userInfo: ["text": "\(title)\n\(body)"])
        completionHandler()
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler:
                                    @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
