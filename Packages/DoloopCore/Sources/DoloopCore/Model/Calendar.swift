import Foundation

/// 고정 일정. 회사나 약속처럼 그 시간에 다른 일을 못 하는 블록이다. 빈 시간을 셀 때 뺀다.
public struct TimeBlock: Hashable, Identifiable, Sendable {
    public let id: String
    public var title: String
    /// 첫 날. 반복하면 반복의 기준일이다.
    public var day: LogicalDay
    public var start: WallTime
    public var minutes: Int
    public var repeatRule: RepeatRule?

    public func occurs(on other: LogicalDay) -> Bool {
        guard let repeatRule else { return other == day }
        return repeatRule.occurs(on: other, anchor: day)
    }
}

public struct TimeBlockDraft: Hashable, Sendable {
    public var title: String
    public var day: LogicalDay
    public var start: WallTime
    public var minutes: Int
    public var repeatRule: RepeatRule?

    public init(title: String, day: LogicalDay, start: WallTime, minutes: Int, repeatRule: RepeatRule? = nil) {
        self.title = title
        self.day = day
        self.start = start
        self.minutes = minutes
        self.repeatRule = repeatRule
    }
}

/// 캘린더 시간표의 범위와 칸. 빈 시간은 이 범위 안에서 센다.
public enum CalendarWindow {
    public static let startHour = 7
    public static let endHour = 23
    public static let slotMinutes = 30

    /// 자정부터 센 분.
    public static var startMinute: Int { startHour * 60 }
    public static var endMinute: Int { endHour * 60 }
    public static var totalMinutes: Int { endMinute - startMinute }
    public static var slotCount: Int { totalMinutes / slotMinutes }

    /// 할 일이 차지하는 시간: 무거움 1시간, 가벼움 30분.
    public static func minutes(for weight: TaskWeight) -> Int {
        weight == .heavy ? 60 : 30
    }

    /// 시각이 정해진 습관이 차지하는 시간.
    public static let routineMinutes = 30
}

extension WallTime {
    /// 자정부터 센 분.
    public var minuteOfDay: Int { hour * 60 + minute }
}

/// 시간표에 놓인 블록 하나.
public struct CalendarBlock: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case fixed(TimeBlock)
        case routine(RoutineOccurrence)
        case task(TaskOccurrence)
    }

    public let kind: Kind
    /// 자정부터 센 시작 분.
    public let start: Int
    public let minutes: Int

    public var end: Int { start + minutes }

    public var title: String {
        switch kind {
        case .fixed(let block): block.title
        case .routine(let occurrence): occurrence.version.title
        case .task(let occurrence): occurrence.task.title
        }
    }

    func overlaps(start other: Int, minutes length: Int) -> Bool {
        start < other + length && other < end
    }
}

/// 캘린더의 하루: 시간표 블록, 시간을 안 정한 일, 담은 시간과 빈 시간.
public struct CalendarDay: Hashable, Sendable {
    public let day: LogicalDay
    public let blocks: [CalendarBlock]
    /// 그날 마감이지만 시각이 없는 일.
    public let unplaced: [TaskOccurrence]
    /// 그날 남은 할 일의 무게 합(무거움 1시간, 가벼움 30분). 끝낸 일은 빼고 센다.
    public let loadMinutes: Int
    /// 시간표(7~23시)에서 고정 일정과 습관 블록을 뺀 시간.
    public let freeMinutes: Int

    /// 담은 일이 빈 시간보다 많다.
    public var isOver: Bool { loadMinutes > freeMinutes }
}
