import Foundation
import GRDB

/// 캘린더: 고정 일정, 하루 시간표, 할 일 놓기, 과부하 계산.
extension DoloopStore {
    // MARK: 고정 일정

    @discardableResult
    public func createTimeBlock(_ draft: TimeBlockDraft) throws -> TimeBlock {
        let fields = try Self.timeBlockFields(draft)
        let id = newID()
        return try write { db, log in
            var row = fields
            row["deleted_at"] = .null
            try log.apply(db, .timeBlock, id: id, fields: row)
            return try Self.fetchTimeBlock(db, id: id)
        }
    }

    /// 바뀐 필드만 저장한다.
    @discardableResult
    public func updateTimeBlock(id: String, _ draft: TimeBlockDraft) throws -> TimeBlock {
        let fields = try Self.timeBlockFields(draft)
        return try write { db, log in
            try Self.requireActive(db, table: "time_block", id: id)
            try log.apply(db, .timeBlock, id: id, fields: fields)
            return try Self.fetchTimeBlock(db, id: id)
        }
    }

    /// 휴지통으로 옮긴다.
    public func deleteTimeBlock(id: String) throws {
        try write { db, log in
            try Self.requireActive(db, table: "time_block", id: id)
            try log.apply(db, .timeBlock, id: id, fields: ["deleted_at": log.now.databaseValue, "purged_at": .null])
        }
    }

    public func timeBlock(id: String) throws -> TimeBlock? {
        try dbQueue.read { db in try? Self.fetchTimeBlock(db, id: id) }
    }

    private static func timeBlockFields(_ draft: TimeBlockDraft) throws -> [String: DatabaseValue] {
        let title = try cleanedTitle(draft.title)
        guard (5...1_440).contains(draft.minutes) else { throw DoloopError.outsideCalendar }
        if let rule = draft.repeatRule {
            guard rule.isRoutineCompatible else { throw DoloopError.unsupportedRepeat }
            guard rule.nextOccurrence(onOrAfter: draft.day, anchor: draft.day) != nil else { throw DoloopError.repeatNeverOccurs }
        }
        return [
            "title": title.databaseValue,
            "day": draft.day.description.databaseValue,
            "start": draft.start.description.databaseValue,
            "minutes": draft.minutes.databaseValue,
            "repeat_rule": draft.repeatRule?.storageValue.databaseValue ?? .null,
        ]
    }

    private static let timeBlockComplete = "title IS NOT NULL AND day IS NOT NULL AND start IS NOT NULL AND minutes IS NOT NULL"

    private static func fetchTimeBlock(_ db: Database, id: String) throws -> TimeBlock {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM time_block WHERE id = ? AND \(timeBlockComplete)", arguments: [id]) else {
            throw DoloopError.notFound
        }
        return try decodeTimeBlock(row)
    }

    private static func decodeTimeBlock(_ row: Row) throws -> TimeBlock {
        let start: String = row["start"]
        guard let time = WallTime(start) else { throw DoloopError.corruptValue("start: \(start)") }
        return TimeBlock(
            id: row["id"],
            title: row["title"],
            day: try row.day("day"),
            start: time,
            minutes: row["minutes"],
            repeatRule: try row.repeatRule()
        )
    }

    // MARK: 하루 시간표

    /// 날짜마다 시간표와 담은 시간, 빈 시간.
    public func calendarDays(from start: LogicalDay, through end: LogicalDay) throws -> [CalendarDay] {
        var result: [CalendarDay] = []
        var day = start
        while day <= end {
            result.append(try calendarDay(day))
            day = day.adding(days: 1)
        }
        return result
    }

    public func calendarDay(_ day: LogicalDay) throws -> CalendarDay {
        let tasks = try self.tasks(on: day).filter { $0.task.parentID == nil }
        let routines = try self.routines(on: day)
        let fixed = try dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM time_block WHERE deleted_at IS NULL AND \(Self.timeBlockComplete)")
                .compactMap { try? Self.decodeTimeBlock($0) }
                .filter { $0.occurs(on: day) }
        }
        return Self.makeDay(day, fixed: fixed, routines: routines, tasks: tasks)
    }

    static func makeDay(_ day: LogicalDay, fixed: [TimeBlock], routines: [RoutineOccurrence], tasks: [TaskOccurrence]) -> CalendarDay {
        var blocks: [CalendarBlock] = fixed.map { CalendarBlock(kind: .fixed($0), start: $0.start.minuteOfDay, minutes: $0.minutes) }
        for occurrence in routines {
            guard case .time(let time) = occurrence.version.schedule else { continue }
            blocks.append(CalendarBlock(kind: .routine(occurrence), start: time.minuteOfDay, minutes: CalendarWindow.routineMinutes))
        }
        var unplaced: [TaskOccurrence] = []
        for occurrence in tasks {
            if case .time(let time) = occurrence.task.schedule {
                blocks.append(CalendarBlock(kind: .task(occurrence), start: time.minuteOfDay, minutes: CalendarWindow.minutes(for: occurrence.task.weight)))
            } else {
                unplaced.append(occurrence)
            }
        }
        // 끝낸 일은 더 할 시간이 필요 없으므로 담은 시간에서 뺀다.
        let load = tasks.filter { !$0.isCompleted }.reduce(0) { $0 + CalendarWindow.minutes(for: $1.task.weight) }
        // 고정 일정과 습관이 겹치면 한 번만 뺀다.
        let busy = blocks.filter { if case .task = $0.kind { false } else { true } }
        var taken = Array(repeating: false, count: CalendarWindow.totalMinutes)
        for block in busy {
            let from = max(block.start, CalendarWindow.startMinute) - CalendarWindow.startMinute
            let to = min(block.end, CalendarWindow.endMinute) - CalendarWindow.startMinute
            if from < to { for minute in from..<to { taken[minute] = true } }
        }
        let free = taken.filter { !$0 }.count
        return CalendarDay(
            day: day,
            blocks: blocks.sorted { ($0.start, $0.title) < ($1.start, $1.title) },
            unplaced: unplaced,
            loadMinutes: load,
            freeMinutes: free
        )
    }

    // MARK: 할 일 놓기

    /// 할 일을 그날 그 시각에 놓는다. 다른 블록과 겹치거나 시간표 밖이면 놓지 않는다.
    /// 반복하는 일은 날짜를 옮기지 않고, 예정된 날 안에서 시각만 정한다. 시각은 모든 회차에 적용되므로 앞으로 8주의 회차를 함께 본다.
    /// - Returns: 놓기 전의 마감일과 시간. 실행 취소에 쓴다.
    @discardableResult
    public func placeTask(id: String, on day: LogicalDay, at time: WallTime) throws -> (dueDay: LogicalDay?, schedule: Schedule) {
        guard let task = try self.task(id: id) else { throw DoloopError.notFound }
        let length = CalendarWindow.minutes(for: task.weight)
        guard time.minuteOfDay >= CalendarWindow.startMinute, time.minuteOfDay + length <= CalendarWindow.endMinute else {
            throw DoloopError.outsideCalendar
        }
        if task.repeatRule != nil, try !self.tasks(on: day).contains(where: { $0.task.id == id }) {
            throw DoloopError.notScheduled
        }
        var checked = [day]
        if task.repeatRule != nil {
            for offset in 1..<(7 * 8) {
                let other = day.adding(days: offset)
                if try self.tasks(on: other).contains(where: { $0.task.id == id }) { checked.append(other) }
            }
        }
        for other in checked {
            let blocks = try calendarDay(other).blocks.filter { block in
                if case .task(let occurrence) = block.kind { return occurrence.task.id != id }
                return true
            }
            guard !blocks.contains(where: { $0.overlaps(start: time.minuteOfDay, minutes: length) }) else {
                throw DoloopError.slotTaken
            }
        }
        var patch = TaskPatch(schedule: .time(time))
        if task.repeatRule == nil { patch.dueDay = .some(day) }
        try updateTask(id: id, patch)
        return (task.dueDay, task.schedule)
    }

    /// 넘친 날에서 시간을 안 정한 가장 가벼운 일을 다음 날로 옮긴다. 반복하는 일과 끝낸 일은 옮기지 않는다.
    /// - Returns: 옮긴 일. 옮길 것이 없으면 `nil`.
    @discardableResult
    public func moveLightestTask(from day: LogicalDay) throws -> DoloopTask? {
        let calendar = try calendarDay(day)
        let candidate = calendar.unplaced
            .filter { !$0.isCompleted && $0.task.repeatRule == nil }
            .min { (CalendarWindow.minutes(for: $0.task.weight), $0.task.createdAt) < (CalendarWindow.minutes(for: $1.task.weight), $1.task.createdAt) }
        guard let candidate else { return nil }
        return try updateTask(id: candidate.task.id, TaskPatch(dueDay: .some(day.adding(days: 1))))
    }
}
