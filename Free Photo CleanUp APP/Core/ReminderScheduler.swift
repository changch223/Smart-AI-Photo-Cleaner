//
//  ReminderScheduler.swift
//  Free Photo CleanUp APP
//

import Foundation
import UserNotifications

enum ReminderScheduler {
    private static let enabledKey = "ReminderScheduler.isEnabled"
    private static let identifier = "monthly_cleanup_reminder"

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    /// 実際の通知許可状態を反映した有効状態（保存フラグ ON でも許可が無ければ false）
    static func effectiveState() async -> (isOn: Bool, storedOnButUnauthorized: Bool) {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let status = settings.authorizationStatus
        let authorized = status == .authorized || status == .provisional || status == .ephemeral
        let stored = isEnabled
        Log.reminder("state stored=\(stored) authorization=\(status.rawValue)")
        return (stored && authorized, stored && !authorized)
    }

    /// 回傳套用後的啟用狀態
    static func setEnabled(_ on: Bool) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard on else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            UserDefaults.standard.set(false, forKey: enabledKey)
            Log.reminder("disabled")
            return false
        }

        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else {
            UserDefaults.standard.set(false, forKey: enabledKey)
            Log.reminder("authorization denied")
            return false
        }

        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString("reminder_title", comment: "")
        content.body = NSLocalizedString("reminder_body", comment: "")
        content.sound = .default

        var comps = DateComponents()
        comps.day = 1
        comps.hour = 10
        comps.minute = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        do {
            try await center.add(request)
            UserDefaults.standard.set(true, forKey: enabledKey)
            Log.reminder("enabled (monthly)")
            return true
        } catch {
            UserDefaults.standard.set(false, forKey: enabledKey)
            Log.reminder("schedule failed: \(error.localizedDescription)")
            return false
        }
    }
}
