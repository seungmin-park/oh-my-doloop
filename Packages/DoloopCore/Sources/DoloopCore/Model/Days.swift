import Foundation

public enum TrafficLight: String, CaseIterable, Codable, Hashable, Sendable {
    case empty, green, yellow, red, rest
}

/// 하루 요약. 기록에서 계산하는 값이라 저장하거나 동기화하지 않는다.
public struct DaySummary: Hashable, Sendable {
    public let day: LogicalDay
    public let light: TrafficLight
    public let doneCount: Int
    public let restCount: Int
    /// 비율의 분모: 그날 예정된 습관에서 건너뛴 것을 뺀 수.
    public let totalCount: Int

    /// (달성 + 쉼 × 0.5) ÷ (예정 − 건너뜀). 분모가 0이면 `nil`.
    public var ratio: Double? {
        totalCount > 0 ? (Double(doneCount) + Double(restCount) * 0.5) / Double(totalCount) : nil
    }
}

/// 습관 하나의 하루 표시. 월 달력과 연속 기록 계산에 쓴다.
public enum RoutineDayMark: String, Hashable, Sendable {
    case done, rest, skipped
    /// 예정된 날을 비운 채 지나감.
    case missed
    /// 비운 채 지나갔지만 방패가 막아 연속이 이어짐.
    case shielded
}

/// 연속 기록. 기록에서 계산하는 값이라 저장하거나 동기화하지 않는다.
public struct Streak: Hashable, Sendable {
    public static let shieldEvery = 3
    public static let maxShields = 2

    /// 지금 이어지는 연속 달성 수. 쉼과 건너뜀은 끊지도 늘리지도 않는다.
    public let count: Int
    /// 지금 이어지는 연속의 첫 달성일.
    public let startDay: LogicalDay?
    /// 남은 방패. 연속 달성이 3의 배수가 될 때마다 하나씩 얻고 2개까지 모은다.
    public let shields: Int
    /// 가장 긴 연속.
    public let best: Int
    /// 마지막으로 끊긴 연속의 길이. 끊긴 적이 없으면 `nil`.
    public let brokenCount: Int?
    /// 마지막으로 연속이 끊긴 날.
    public let brokenDay: LogicalDay?
}

/// 습관 하나의 지난 기록: 날짜별 표시와 연속 기록.
public struct RoutineHistory: Hashable, Sendable {
    public let routineID: String
    public let marks: [LogicalDay: RoutineDayMark]
    public let streak: Streak
    /// 7·30·100일 연속에 닿은 날들. 날짜 순서다.
    public let milestones: [StreakMilestone]
    /// 빠진 날들. 방패로 막은 날과, 주 n회를 못 채운 주의 일요일을 넣는다. 그 일요일에 다른 기록이 있으면 `marks`에는 보이지 않는다.
    public let missedDays: [LogicalDay]
}

/// 하루 마감: 회고 한 줄과 마친 시각. 다시 열면 마친 시각이 사라진다.
public struct DayClosing: Hashable, Sendable {
    public static let noteLimit = 100

    public let day: LogicalDay
    public var note: String
    public var closedAt: Date?

    public init(day: LogicalDay, note: String = "", closedAt: Date? = nil) {
        self.day = day
        self.note = note
        self.closedAt = closedAt
    }

    public var isClosed: Bool { closedAt != nil }
}

/// 순서대로 실행에서 잰 습관 하나의 시간.
public struct RunStep: Hashable, Identifiable, Sendable {
    public let id: String
    public let routineID: String
    public let day: LogicalDay
    public let seconds: Double
    public let finishedAt: Date
}

/// 보기별 수동 정렬. 항목과 분리해서 저장한다.
public struct SortOrderEntry: Hashable, Sendable {
    public let context: String
    public let itemType: String
    public let itemID: String
    public var position: Double
}
