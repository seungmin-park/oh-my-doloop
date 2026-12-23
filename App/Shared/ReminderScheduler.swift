import DoloopCore
import Foundation
import UserNotifications

/// 할 일 알림을 이 기기에 예약한다. 원격 푸시 없이 기기 안 알림만 쓴다.
/// 데이터를 다시 읽을 때마다 앞으로 7일 치를 지우고 새로 건다. 허락을 받기 전에는 아무것도 걸지 않는다. iPhone은 예약을 64개까지만 두므로 가까운 60개만 건다.
@MainActor
final class ReminderScheduler {
    static let shared = ReminderScheduler()
    nonisolated private static let prefix = "doloop.reminder."
    private static let arrivalID = "doloop.flight.arrival"
    private static let runID = "doloop.run.step"

    /// 처음 알림을 걸 때 한 번 묻는다. 거절하면 예약하지 않는다.
    /// 허락하면 바로 다시 예약한다.
    func requestPermission(then store: DoloopStore, flights: FlightModel? = nil, runs: RunModel? = nil) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            Task { @MainActor in
                ReminderScheduler.shared.reschedule(from: store)
                // 허락하기 전에 이륙하거나 실행을 시작했으면 알림이 걸리지 않았으므로 다시 건다.
                if let flights { ReminderScheduler.shared.scheduleArrival(flights) }
                if let runs { ReminderScheduler.shared.scheduleRunStep(runs) }
            }
        }
    }

    /// 비행이 도착하는 시각에 알린다. 정지·연장·착륙하면 다시 부르고, 나는 중이 아니면 알림을 지운다.
    func scheduleArrival(_ flights: FlightModel) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.arrivalID])
        guard let flight = flights.active, let progress = flights.progress, progress.phase == .flying, progress.remainingSeconds >= 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(flights.city(flight.destination))에 도착했습니다"
        content.body = "달성, 건너뛰기, 연장 중에서 골라 주세요."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: progress.remainingSeconds, repeats: false)
        center.add(UNNotificationRequest(identifier: Self.arrivalID, content: content, trigger: trigger))
    }

    /// 실행 중인 습관의 시간이 다 되면 알린다. 스스로 다음으로 넘어가지는 않는다.
    func scheduleRunStep(_ runs: RunModel) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.runID])
        guard let run = runs.run, let step = run.current, run.isRunning else { return }
        let left = run.remaining(at: Date())
        guard left >= 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(step.title) 시간이 다 됐습니다"
        if let next = run.next { content.body = "다음: \(next.title)" }
        content.sound = .default
        center.add(UNNotificationRequest(identifier: Self.runID, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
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
