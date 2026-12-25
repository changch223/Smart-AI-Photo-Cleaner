//
//  ReminderScheduler.swift
//  Free Photo CleanUp APP
//
//  曜日と時刻を選べるお知らせ。端末内で予約する
//

import Foundation
import UserNotifications

struct ReminderPlan: Codable, Equatable {
    /// 1 = 日曜 … 7 = 土曜。空なら毎月 1 日（4.0 までの動き）
    var days: Set<Int>
    var hour: Int
    var minute: Int

    static let monthly = ReminderPlan(days: [], hour: 10, minute: 0)
    static let weekend = ReminderPlan(days: [1, 7], hour: 20, minute: 0)

    static let monthlyID = "monthly_cleanup_reminder"
    static let allIDs = [monthlyID] + (1...7).map { "pack_reminder_\($0)" }

    var triggers: [(id: String, date: DateComponents)] {
        if days.isEmpty { return [(Self.monthlyID, DateComponents(day: 1, hour: hour, minute: minute))] }
        return days.filter { (1...7).contains($0) }.sorted().map {
            ("pack_reminder_\($0)", DateComponents(hour: hour, minute: minute, weekday: $0))
        }
    }
}

enum ReminderScheduler {
    private static let enabledKey = "ReminderScheduler.isEnabled"
    private static let planKey = "ReminderScheduler.plan"

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    /// 前のバージョンで月 1 回をオンにしていた人は、自分で曜日を選ぶまで月 1 回のまま
    static var plan: ReminderPlan {
        plan(stored: UserDefaults.standard.data(forKey: planKey), wasEnabled: isEnabled)
    }

    static func plan(stored: Data?, wasEnabled: Bool) -> ReminderPlan {
        stored.flatMap { try? JSONDecoder().decode(ReminderPlan.self, from: $0) } ?? (wasEnabled ? .monthly : .weekend)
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
    static func apply(on: Bool, plan: ReminderPlan) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard on else {
            center.removePendingNotificationRequests(withIdentifiers: ReminderPlan.allIDs)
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
        content.title = L("reminder_title")
        content.body = L("reminder_body")
        content.sound = .default

        center.removePendingNotificationRequests(withIdentifiers: ReminderPlan.allIDs)
        do {
            for t in plan.triggers {
                try await center.add(UNNotificationRequest(
                    identifier: t.id, content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: t.date, repeats: true)))
            }
            UserDefaults.standard.set(true, forKey: enabledKey)
            UserDefaults.standard.set(try JSONEncoder().encode(plan), forKey: planKey)
            Log.reminder("enabled days=\(plan.days.sorted()) \(plan.hour):\(plan.minute)")
            return true
        } catch {
            center.removePendingNotificationRequests(withIdentifiers: ReminderPlan.allIDs)
            UserDefaults.standard.set(false, forKey: enabledKey)
            Log.reminder("schedule failed: \(error.localizedDescription)")
            return false
        }
    }
}
