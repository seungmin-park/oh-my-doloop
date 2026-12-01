import DoloopCore
import Foundation

/// 할 일 편집 폼의 값. 저장할 때는 처음 값과 달라진 필드만 보낸다.
struct TaskForm: Equatable {
    var title: String
    var note: String
    var weight: TaskWeight
    var schedule: Schedule
    var dueDay: LogicalDay?

    init(_ task: DoloopTask) {
        title = task.title
        note = task.note
        weight = task.weight
        schedule = task.schedule
        dueDay = task.dueDay
    }

    /// 폼에서 바꾼 필드만 담는다.
    func patch(from current: DoloopTask) -> TaskPatch {
        var patch = TaskPatch()
        if title != current.title { patch.title = title }
        if note != current.note { patch.note = note }
        if weight != current.weight { patch.weight = weight }
        if schedule != current.schedule { patch.schedule = schedule }
        if dueDay != current.dueDay { patch.dueDay = .some(dueDay) }
        return patch
    }

    /// `patch(from:)`가 바꾸는 필드를 원래 값으로 되돌린다.
    func revert(to current: DoloopTask) -> TaskPatch {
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

    init(_ version: RoutineVersion) {
        title = version.title
        cue = version.cue
        miniTitle = version.miniTitle ?? ""
        maxTitle = version.maxTitle ?? ""
        maxCountPerDay = version.maxCountPerDay
        schedule = version.schedule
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

    func patch(from latest: RoutineVersion) throws -> RoutinePatch {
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
        return patch
    }

    private static func optional(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
