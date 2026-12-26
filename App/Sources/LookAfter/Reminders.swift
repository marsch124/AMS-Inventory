import Foundation
import UIKit
import UserNotifications
import InventoryCore

/// The reminders at 9:00 on the day something is due (care, warranty, complaint right, spare parts, lent things,
/// the quarterly check). Planned again every time the app opens or goes to the background; at most 56 are kept
/// (iOS allows 64 pending). Overdue ones are skipped: they show in Look after and in its badge.
enum Reminders {
    @MainActor
    static func plan(_ store: Store) {
        // The things cannot be read: the reminders already waiting stay as they are.
        guard store.packing != nil else { return }
        let d = store.data
        let today = Day.today
        let cal = Calendar.current
        let now = Date()
        var chosen: [(LookAfterItem, Date)] = []
        for item in LookAfter.items(d, days: 365) where item.day >= today {
            guard let day = Day.date(item.day), let at = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day), at > now else { continue }
            chosen.append((item, at))
            if chosen.count == 56 { break }
        }
        let requests = chosen.map { item, at in
            let content = UNMutableNotificationContent()
            content.title = item.kind.word
            content.body = item.text
            content.sound = .default
            let parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
            return UNNotificationRequest(identifier: "inv-\(item.id)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
        }
        let awake = StayAwake()
        line.async {
            newest += 1
            let mine = newest
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
                line.async {
                    guard newest == mine else { awake.done(); return }
                    DispatchQueue.main.async { ReminderState.shared.allowed(ok) }
                    if ok { put(requests, mine, awake) } else { awake.done() }
                }
            }
        }
    }

    /// One plan after the other, and never on the screen's thread: taking a planned reminder away WAITS for iOS's
    /// notification service.
    private static let line = DispatchQueue(label: "com.schabbauer.AMSInventory.notices", qos: .utility)
    /// The number of the newest plan; only touched on `line`. An older plan never lands on a newer one.
    private static var newest = 0

    /// Makes the waiting reminders equal to `requests`. One that stays is only replaced (same id), never taken away
    /// first: an app closed half-way loses nothing.
    private static func put(_ requests: [UNNotificationRequest], _ mine: Int, _ awake: StayAwake) {
        let center = UNUserNotificationCenter.current()
        let answered = DispatchSemaphore(value: 0)
        var waiting: [String] = []
        center.getPendingNotificationRequests { waiting = $0.map(\.identifier); answered.signal() }
        // No answer within 10 seconds: nothing is taken away this time, but the reminders are still set.
        if answered.wait(timeout: .now() + 10) == .success {
            let keep = Set(requests.map(\.identifier))
            let old = waiting.filter { $0.hasPrefix("inv-") && !keep.contains($0) }
            if !old.isEmpty { center.removePendingNotificationRequests(withIdentifiers: old) }
        }
        let all = DispatchGroup()
        var failure: String?
        for r in requests {
            all.enter()
            center.add(r) { error in
                let words = error?.localizedDescription
                line.async { if let words { failure = words }; all.leave() }
            }
        }
        all.notify(queue: line) {
            let words = failure
            if newest == mine { DispatchQueue.main.async { ReminderState.shared.took(failure: words) } }
            awake.done()
        }
    }
}

/// Why a reminder will not come, in plain words, for Look after; nil when all is well.
@MainActor
final class ReminderState: ObservableObject {
    static let shared = ReminderState()
    @Published private(set) var problem: String?
    private var refused = false
    private var failed: String?
    func allowed(_ ok: Bool) { refused = !ok; show() }
    /// What became of the newest plan: nil when iOS took every reminder, and an older line goes.
    func took(failure: String?) { failed = failure; show() }
    private func show() {
        let now = refused ? "Notifications are switched off for AMS Inventory, so no reminder can come. Allow them in the device's Settings, under Notifications."
            : failed.map { "A reminder could not be set: \($0)" }
        if problem != now { problem = now }
    }
}

/// Keeps the app running after it was left, until the reminders are handed over. iOS may ask for an earlier end.
@MainActor
final class StayAwake {
    private var id = UIBackgroundTaskIdentifier.invalid
    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "Reminders") { MainActor.assumeIsolated { self.end() } }
    }
    private func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id); id = .invalid
    }
    nonisolated func done() { DispatchQueue.main.async { MainActor.assumeIsolated { self.end() } } }
}

/// A tapped reminder, kept until the screens are there to open Look after.
@MainActor
final class ReminderTap: ObservableObject {
    static let shared = ReminderTap()
    @Published var waiting = false
}
