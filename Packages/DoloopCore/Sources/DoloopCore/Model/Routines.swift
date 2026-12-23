import Foundation

/// 습관의 수명. 제목과 반복 같은 정의는 `RoutineVersion`에 있다.
public struct Routine: Hashable, Identifiable, Sendable {
    public let id: String
    public var startDay: LogicalDay
    public var finishDay: LogicalDay?
    public var archivedAt: Date?
    public let createdAt: Date
    /// 휴지통에 있던 기간. 이 날들은 예정에서 빠진다.
    public var paused: [ClosedRange<LogicalDay>] = []

    public func isPaused(_ day: LogicalDay) -> Bool {
        paused.contains { $0.contains(day) }
    }

    /// `시작~끝`을 쉼표로 이은 저장 형식.
    static func encodePaused(_ ranges: [ClosedRange<LogicalDay>]) -> String {
        ranges.map { "\($0.lowerBound)~\($0.upperBound)" }.joined(separator: ",")
    }

    static func decodePaused(_ text: String) -> [ClosedRange<LogicalDay>]? {
        var result: [ClosedRange<LogicalDay>] = []
        for part in text.split(separator: ",") {
            let ends = part.split(separator: "~")
            guard ends.count == 2, let start = LogicalDay(String(ends[0])), let end = LogicalDay(String(ends[1])), start <= end else { return nil }
            result.append(start...end)
        }
        return result
    }
}

/// `validAfter` 다음 날부터 유효한 습관의 정의. 저장은 바꾼 필드만 하고, 읽을 때 앞 버전에서 채운 값이다.
public struct RoutineVersion: Hashable, Identifiable, Sendable {
    public let id: String
    public let routineID: String
    public let validAfter: LogicalDay
    public var title: String
    public var cue: String
    public var groupID: String?
    public var schedule: Schedule
    public var repeatRule: RepeatRule
    public var repeatAnchor: LogicalDay
    public var maxCountPerDay: Int
    public var miniTitle: String?
    public var maxTitle: String?
    /// 이 습관이 나오는 모드. 비어 있으면 모든 모드에 나온다. 기본 모드는 `Mode.defaultID`다.
    public var modeIDs: Set<String>
    /// 순서대로 실행할 때 쓰는 시간(분). 정하지 않았으면 `defaultMinutes`다.
    public var minutes: Int?

    public static let defaultMinutes = 1
    public static let minuteRange = 1...300

    /// 그날의 모드(`nil`이면 기본 모드)에 나오는가.
    public func appears(inMode modeID: String?) -> Bool {
        modeIDs.isEmpty || modeIDs.contains(modeID ?? Mode.defaultID)
    }
}

public enum RoutineStatus: String, CaseIterable, Codable, Hashable, Sendable {
    case empty, done, rest, skipped
}

/// 습관의 하루 기록. 기록할 때의 습관 내용을 함께 고정해서 나중에 습관을 고치거나 다른 기기의 수정이 도착해도 과거가 바뀌지 않는다.
public struct RoutineRecord: Hashable, Identifiable, Sendable {
    public let id: String
    public let routineID: String
    public let version: RoutineVersion
    public let day: LogicalDay
    public var status: RoutineStatus
    public var count: Int
    public var memo: String?

    public var versionID: String { version.id }
}

/// 루틴 묶음. 습관은 버전의 `groupID`로 묶음에 든다.
public struct RoutineGroup: Hashable, Identifiable, Sendable {
    public let id: String
    public var title: String
    public var sortOrder: Double
    /// 색 번호(1~`LabelColor.count`). 묶음의 습관이 이 색을 따른다.
    public var color: Int?
}

/// 모드. 날짜마다 하나의 모드가 적용되고, 습관은 자기가 나오는 모드를 고른다.
public struct Mode: Hashable, Identifiable, Sendable {
    /// 모드를 정하지 않은 날의 모드. 습관의 `modeIDs`에서 기본 모드를 가리킨다.
    public static let defaultID = "default"

    public let id: String
    public var name: String
    public var sortOrder: Double
}

/// 날짜에 예약한 모드.
public struct ModeSchedule: Hashable, Sendable {
    public let day: LogicalDay
    public var modeID: String
}

/// 날짜별 조회 결과. 기록이 있으면 기록할 때의 버전을 보여 준다.
public struct RoutineOccurrence: Hashable, Sendable {
    public let routine: Routine
    public let version: RoutineVersion
    public let day: LogicalDay
    public let record: RoutineRecord?

    public var status: RoutineStatus { record?.status ?? .empty }
}
