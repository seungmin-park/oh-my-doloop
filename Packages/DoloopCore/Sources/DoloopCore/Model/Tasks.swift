import Foundation

public enum TaskWeight: String, CaseIterable, Codable, Hashable, Sendable {
    /// 1시간 이상.
    case heavy
    /// 30분 이내.
    case light
}

/// 목록을 묶는 폴더.
public struct ListFolder: Hashable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var sortOrder: Double
}

/// 할 일 목록. 목록이 없는 할 일은 수집함에 있다.
public struct TaskList: Hashable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var folderID: String?
    public var sortOrder: Double
    /// 색 번호(1~`LabelColor.count`). 안의 할 일이 이 색을 따른다. 색을 더하기 전에 만든 목록은 `nil`이다.
    public var color: Int?
}

/// 목록과 루틴 묶음에 정하는 색. 실제 색 값은 앱의 디자인 토큰에 있다.
public enum LabelColor {
    public static let count = 6
}

public struct Tag: Hashable, Identifiable, Sendable {
    public let id: String
    public var name: String
}

/// 할 일. Swift의 `Task`와 겹치지 않게 이름을 구분한다.
public struct DoloopTask: Hashable, Identifiable, Sendable {
    public let id: String
    public var listID: String?
    public var parentID: String?
    public var title: String
    public var note: String
    public var schedule: Schedule
    /// 마감일. 반복하는 일은 반복의 기준일이다.
    public var dueDay: LogicalDay?
    public var weight: TaskWeight
    public var repeatRule: RepeatRule?
    /// 한 번 하는 일을 실제로 끝낸 날. 반복하는 일은 날짜별로 따로 기록한다.
    public var completedDay: LogicalDay?
    public let createdAt: Date
}

public struct ChecklistItem: Hashable, Identifiable, Sendable {
    public let id: String
    public var taskID: String
    public var title: String
    public var isDone: Bool
    public var sortOrder: Double
}

public enum ReminderOwner: String, CaseIterable, Codable, Hashable, Sendable {
    case task, routine
}

/// 언제 알릴지. 할 일의 날짜와 시간에서 계산한다.
public enum ReminderRule: Hashable, Sendable, CustomStringConvertible {
    /// 할 일 시작 시각 몇 분 전. 시각이 없으면 시간대 시작(아침 9시, 낮 12시, 저녁 18시)을 쓰고, 시간대도 없으면 알리지 않는다.
    case beforeStart(minutes: Int)
    /// 마감일에서 며칠 앞(0이면 그날)의 정한 시각.
    case onDay(daysBefore: Int, at: WallTime)

    /// `before:15`, `day:1@20:00`.
    public var description: String {
        switch self {
        case .beforeStart(let minutes): "before:\(minutes)"
        case .onDay(let days, let time): "day:\(days)@\(time)"
        }
    }

    public init?(_ text: String) {
        if text.hasPrefix("before:"), let minutes = Int(text.dropFirst("before:".count)), (0...10_080).contains(minutes) {
            self = .beforeStart(minutes: minutes)
            return
        }
        if text.hasPrefix("day:") {
            let parts = text.dropFirst("day:".count).split(separator: "@", omittingEmptySubsequences: false)
            if parts.count == 2, let days = Int(parts[0]), (0...365).contains(days), let time = WallTime(String(parts[1])) {
                self = .onDay(daysBefore: days, at: time)
                return
            }
        }
        return nil
    }

    /// 알릴 순간. 하루 경계(새벽 4시) 전의 시각은 그 날짜의 밤이므로 다음 달력 날로 넘긴다.
    public func fireDate(due day: LogicalDay, schedule: Schedule, timeZone: TimeZone) -> Date? {
        switch self {
        case .beforeStart(let minutes):
            let start: WallTime? = switch schedule {
            case .none: nil
            case .time(let time): time
            case .band(let band): band.reminderTime
            }
            guard let start else { return nil }
            return day.date(at: start, timeZone: timeZone)?.addingTimeInterval(-Double(minutes) * 60)
        case .onDay(let days, let time):
            return day.adding(days: -days).date(at: time, timeZone: timeZone)
        }
    }
}

public struct Reminder: Hashable, Identifiable, Sendable {
    public let id: String
    public var ownerType: ReminderOwner
    public var ownerID: String
    public var rule: ReminderRule
}

/// 기기에 예약할 알림 하나.
public struct ScheduledReminder: Hashable, Sendable {
    /// 알림·회차마다 유일하다. 같은 알림을 다시 예약하면 덮어쓴다.
    public let id: String
    public let taskID: String
    public let title: String
    public let day: LogicalDay
    public let fireDate: Date
}

extension TimeBand {
    /// 시간대만 정한 일을 알릴 때 쓰는 시각.
    var reminderTime: WallTime {
        switch self {
        case .morning: WallTime(hour: 9, minute: 0)!
        case .day: WallTime(hour: 12, minute: 0)!
        case .evening: WallTime(hour: 18, minute: 0)!
        }
    }
}

extension LogicalDay {
    /// 이 날의 벽시계 시각. 새벽 4시 전은 다음 달력 날이다. 그 시각이 없는 날(일광 절약 시간)은 바로 뒤 시각을 쓴다.
    public func date(at time: WallTime, timeZone: TimeZone) -> Date? {
        let civil = time.hour < DayBoundary.startHour ? adding(days: 1) : self
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: civil.year, month: civil.month, day: civil.day, hour: time.hour, minute: time.minute))
    }
}

/// 날짜별 조회 결과. 반복하는 일은 날짜마다 완료 여부가 따로 있다.
public struct TaskOccurrence: Hashable, Sendable {
    public let task: DoloopTask
    public let day: LogicalDay
    public let isCompleted: Bool
}
