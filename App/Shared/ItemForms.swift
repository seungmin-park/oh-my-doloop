import DoloopCore
import Foundation

/// 할 일 편집 폼의 값. 저장할 때는 폼을 열 때의 값(`base`)과 달라진 필드만 보낸다.
struct TaskForm: Equatable {
    /// 폼을 열 때 읽은 할 일. 저장 시점의 값과 비교하면 그 사이 다른 곳에서 고친 필드를 옛 값으로 덮게 된다.
    let base: DoloopTask
    var title: String
    var note: String
    var weight: TaskWeight
    var schedule: Schedule
    var dueDay: LogicalDay?

    init(_ task: DoloopTask) {
        base = task
        title = task.title
        note = task.note
        weight = task.weight
        schedule = task.schedule
        dueDay = task.dueDay
    }

    /// 폼에서 바꾼 필드만 담는다.
    func patch() -> TaskPatch {
        let current = base
        var patch = TaskPatch()
        if title != current.title { patch.title = title }
        if note != current.note { patch.note = note }
        if weight != current.weight { patch.weight = weight }
        if schedule != current.schedule { patch.schedule = schedule }
        if dueDay != current.dueDay { patch.dueDay = .some(dueDay) }
        return patch
    }

    /// `patch()`가 바꾸는 필드를 폼을 열 때의 값으로 되돌린다.
    func revert() -> TaskPatch {
        let current = base
        var patch = TaskPatch()
        if title != current.title { patch.title = current.title }
        if note != current.note { patch.note = current.note }
        if weight != current.weight { patch.weight = current.weight }
        if schedule != current.schedule { patch.schedule = current.schedule }
        if dueDay != current.dueDay { patch.dueDay = .some(current.dueDay) }
        return patch
    }
}

/// 습관 편집 폼의 값. 고친 내용은 내일부터 적용된다.
struct RoutineForm: Equatable {
    /// 폼을 열 때 읽은 최신 버전. 저장할 때 이것과 비교한다.
    let base: RoutineVersion

    enum Repeat: Hashable {
        case daily
        case weekdays(Set<Weekday>)
        case timesPerWeek(Int)
        /// 폼이 다루지 않는 규칙(격주, 매달 등)은 그대로 둔다.
        case keep(RepeatRule)
    }

    var title: String
    var cue: String
    var miniTitle: String
    var maxTitle: String
    var maxCountPerDay: Int
    var repeatKind: Repeat
    var schedule: Schedule
    var groupID: String?
    /// 비어 있으면 모든 모드에 나온다.
    var modeIDs: Set<String>
    /// 순서대로 실행할 때 쓰는 시간(분).
    var minutes: Int?

    init(_ version: RoutineVersion) {
        base = version
        title = version.title
        cue = version.cue
        miniTitle = version.miniTitle ?? ""
        maxTitle = version.maxTitle ?? ""
        maxCountPerDay = version.maxCountPerDay
        schedule = version.schedule
        groupID = version.groupID
        modeIDs = version.modeIDs
        minutes = version.minutes
        let rule = version.repeatRule
        switch rule.cadence {
        case .everyDays(1) where rule.excludedWeekdays.isEmpty:
            repeatKind = .daily
        case .everyWeeks(1, let days) where rule.excludedWeekdays.isEmpty:
            repeatKind = .weekdays(days)
        case .timesPerWeek(let count) where rule.excludedWeekdays.isEmpty:
            repeatKind = .timesPerWeek(count)
        default:
            repeatKind = .keep(rule)
        }
    }

    func repeatRule() throws -> RepeatRule {
        switch repeatKind {
        case .daily: try RepeatRule(.everyDays(1))
        case .weekdays(let days): try RepeatRule(.everyWeeks(1, on: days))
        case .timesPerWeek(let count): try RepeatRule(.timesPerWeek(count))
        case .keep(let rule): rule
        }
    }

    func patch() throws -> RoutinePatch {
        let latest = base
        var patch = RoutinePatch()
        if title != latest.title { patch.title = title }
        if cue != latest.cue { patch.cue = cue }
        if schedule != latest.schedule { patch.schedule = schedule }
        if maxCountPerDay != latest.maxCountPerDay { patch.maxCountPerDay = maxCountPerDay }
        let mini = Self.optional(miniTitle)
        if mini != latest.miniTitle { patch.miniTitle = .some(mini) }
        let max = Self.optional(maxTitle)
        if max != latest.maxTitle { patch.maxTitle = .some(max) }
        let rule = try repeatRule()
        if rule != latest.repeatRule { patch.repeatRule = rule }
        if groupID != latest.groupID { patch.groupID = .some(groupID) }
        if modeIDs != latest.modeIDs { patch.modeIDs = modeIDs }
        if minutes != latest.minutes { patch.minutes = .some(minutes) }
        return patch
    }

    private static func optional(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
