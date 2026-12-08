import DoloopCore
import Foundation
import UserNotifications

/// 할 일 알림을 이 기기에 예약한다. 원격 푸시 없이 기기 안 알림만 쓴다.
/// 데이터를 다시 읽을 때마다 앞으로 7일 치를 지우고 새로 건다. 허락을 받기 전에는 아무것도 걸지 않는다. iPhone은 예약을 64개까지만 두므로 가까운 60개만 건다.
@MainActor
final class ReminderScheduler {
    static let shared = ReminderScheduler()
    nonisolated private static let prefix = "doloop.reminder."

    /// 처음 알림을 걸 때 한 번 묻는다. 거절하면 예약하지 않는다.
    /// 허락하면 바로 다시 예약한다.
    func requestPermission(then store: DoloopStore) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            Task { @MainActor in ReminderScheduler.shared.reschedule(from: store) }
        }
    }

    func reschedule(from store: DoloopStore) {
        guard let upcoming = try? store.upcomingReminders() else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            center.getPendingNotificationRequests { pending in
                let ours = pending.map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
                center.removePendingNotificationRequests(withIdentifiers: ours)
                for reminder in upcoming {
                    let content = UNMutableNotificationContent()
                    content.title = reminder.title
                    content.sound = .default
                    content.threadIdentifier = reminder.taskID
                    let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                    center.add(UNNotificationRequest(identifier: Self.prefix + reminder.id, content: content, trigger: trigger))
                }
            }
        }
    }
}
