import Foundation
import UserNotifications
import InventoryCore

/// The reminders at 9:00 on the day something is due (care, warranty, complaint right, spare parts, lent things,
/// the quarterly check). Planned again every time the app opens or goes to the background; at most 56 are kept
/// (iOS allows 64 pending). Overdue ones are skipped: they show in Look after and in its badge.
enum Reminders {
    static func plan(_ d: InventoryData) {
        let today = Day.today
        let cal = Calendar.current
        let now = Date()
        var chosen: [(LookAfterItem, Date)] = []
        for item in LookAfter.items(d, days: 365) where item.day >= today {
            guard let day = Day.date(item.day), let at = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day), at > now else { continue }
            chosen.append((item, at))
            if chosen.count == 56 { break }
        }
        let list = chosen
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            }
            let after = await center.notificationSettings()
            guard after.authorizationStatus == .authorized || after.authorizationStatus == .provisional else { return }
            let pending = await center.pendingNotificationRequests()
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("inv-") })
            for (item, at) in list {
                let content = UNMutableNotificationContent()
                content.title = item.kind.word
                content.body = item.text
                content.sound = .default
                let parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: "inv-\(item.id)", content: content, trigger: trigger))
            }
        }
    }
}
