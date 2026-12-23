import Foundation
import GRDB

/// 순서대로 실행에서 잰 시간과 하루 마감.
extension DoloopStore {
    // MARK: 순서대로 실행

    /// 실행하던 습관을 끝낸다. 한 번 한 것으로 기록하고 걸린 시간을 함께 남긴다.
    @discardableResult
    public func finishRunStep(routineID: String, on day: LogicalDay, seconds: Double) throws -> RoutineRecord? {
        guard day <= today() else { throw DoloopError.futureDay }
        return try write { db, log in
            let record = try addRoutineCount(db, log, id: routineID, day: day)
            try log.apply(db, .runStep, id: newID(), fields: [
                "routine_id": routineID.databaseValue,
                "day": day.description.databaseValue,
                "seconds": max(0, seconds).databaseValue,
                "finished_at": log.now.databaseValue,
            ])
            return record
        }
    }

    /// 그날 순서대로 실행에서 잰 시간. 끝낸 순서다.
    public func runSteps(on day: LogicalDay) throws -> [RunStep] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM run_step
                WHERE day = ? AND routine_id IS NOT NULL AND seconds IS NOT NULL AND finished_at IS NOT NULL
                ORDER BY finished_at, id
                """, arguments: [day.description]).map { row in
                RunStep(id: row["id"], routineID: row["routine_id"], day: try row.day("day"), seconds: row["seconds"], finishedAt: row.date("finished_at"))
            }
        }
    }

    /// 그날 실제로 잰 시간(초): 비행에서 난 시간과 순서대로 실행한 시간. 기록 목록에서 빠지는 짧은 비행은 세지 않는다.
    public func trackedSeconds(on day: LogicalDay) throws -> Double {
        let now = clock()
        let flown = try flightLog().filter { $0.day == day }.reduce(0) { $0 + $1.progress(at: now).flownSeconds }
        return try runSteps(on: day).reduce(flown) { $0 + $1.seconds }
    }

    // MARK: 하루 마감

    public func dayClosing(on day: LogicalDay) throws -> DayClosing {
        try dbQueue.read { db in try Self.closing(db, on: day) }
    }

    static func closing(_ db: Database, on day: LogicalDay) throws -> DayClosing {
        let row = try Row.fetchOne(db, sql: "SELECT * FROM day_note WHERE id = ?", arguments: [day.description])
        let note: String? = row?["note"]
        return DayClosing(day: day, note: note ?? "", closedAt: row?.optionalDate("closed_at"))
    }

    /// 회고 한 줄을 저장한다. 앞뒤 빈칸을 빼고 100자까지 남긴다. 쓰는 사이 날이 바뀌어도 쓰던 날에 남도록 지난 날도 받는다.
    public func saveDayNote(_ note: String, on day: LogicalDay) throws {
        guard day <= today() else { throw DoloopError.futureDay }
        try write { db, log in try log.apply(db, .dayNote, id: day.description, fields: Self.changedNote(db, note, on: day)) }
    }

    /// 오늘을 마친다. 비운 습관은 이때부터 미달로 센다.
    public func closeDay(_ day: LogicalDay, note: String) throws {
        guard day == today() else { throw DoloopError.pastDay }
        try write { db, log in
            var fields = try Self.changedNote(db, note, on: day)
            fields["closed_at"] = log.now.databaseValue
            try log.apply(db, .dayNote, id: day.description, fields: fields)
        }
    }

    public func reopenDay(_ day: LogicalDay) throws {
        guard day == today() else { throw DoloopError.pastDay }
        try write { db, log in try log.apply(db, .dayNote, id: day.description, fields: ["closed_at": .null]) }
    }

    /// 저장된 회고와 다를 때만 쓴다. 비운 채 마감한 기록이 다른 기기에서 먼저 쓴 회고를 덮지 않게 한다.
    private static func changedNote(_ db: Database, _ note: String, on day: LogicalDay) throws -> [String: DatabaseValue] {
        let cleaned = cleanedNote(note)
        return cleaned == (try closing(db, on: day).note) ? [:] : ["note": cleaned.databaseValue]
    }

    private static func cleanedNote(_ note: String) -> String {
        String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(DayClosing.noteLimit))
    }
}
