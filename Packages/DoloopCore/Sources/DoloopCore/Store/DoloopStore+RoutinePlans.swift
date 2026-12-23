import Foundation
import GRDB

/// 루틴 묶음, 모드, 신호등, 연속 기록. 신호등과 연속 기록은 기록에서 계산하고 저장하지 않는다.
extension DoloopStore {
    // MARK: 묶음

    public func routineGroups() throws -> [RoutineGroup] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM routine_group WHERE deleted_at IS NULL AND title IS NOT NULL ORDER BY COALESCE(sort_order, 0), id
                """).map { RoutineGroup(id: $0["id"], title: $0["title"], sortOrder: $0["sort_order"] ?? 0, color: $0["color"]) }
        }
    }

    @discardableResult
    public func createRoutineGroup(title: String) throws -> RoutineGroup {
        let title = try cleanedTitle(title)
        let id = newID()
        return try write { db, log in
            let order = try Self.nextOrder(db, table: "routine_group")
            let color = try Self.nextColor(db, table: "routine_group")
            try log.apply(db, .routineGroup, id: id, fields: [
                "title": title.databaseValue, "sort_order": order.databaseValue, "color": color.databaseValue, "deleted_at": .null,
            ])
            return RoutineGroup(id: id, title: title, sortOrder: order, color: color)
        }
    }

    public func renameRoutineGroup(id: String, to title: String) throws {
        let title = try cleanedTitle(title)
        try write { db, log in
            try Self.requireActive(db, table: "routine_group", id: id)
            try log.apply(db, .routineGroup, id: id, fields: ["title": title.databaseValue])
        }
    }

    public func setRoutineGroupColor(id: String, to color: Int?) throws {
        try setColor(.routineGroup, id: id, to: color)
    }

    /// 묶음을 지워도 습관은 남는다. 지운 묶음을 가리키는 습관은 묶음 없이 보인다.
    public func deleteRoutineGroup(id: String) throws {
        try write { db, log in
            try Self.requireActive(db, table: "routine_group", id: id)
            try log.apply(db, .routineGroup, id: id, fields: ["deleted_at": log.now.databaseValue, "purged_at": .null])
        }
    }

    // MARK: 모드

    public func modes() throws -> [Mode] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM mode WHERE deleted_at IS NULL AND name IS NOT NULL ORDER BY COALESCE(sort_order, 0), id
                """).map { Mode(id: $0["id"], name: $0["name"], sortOrder: $0["sort_order"] ?? 0) }
        }
    }

    @discardableResult
    public func createMode(name: String) throws -> Mode {
        let name = try cleanedTitle(name)
        let id = newID()
        return try write { db, log in
            let order = try Self.nextOrder(db, table: "mode")
            try log.apply(db, .mode, id: id, fields: [
                "name": name.databaseValue, "sort_order": order.databaseValue, "finish_day": .null, "deleted_at": .null,
            ])
            return Mode(id: id, name: name, sortOrder: order)
        }
    }

    public func renameMode(id: String, to name: String) throws {
        let name = try cleanedTitle(name)
        try write { db, log in
            try Self.requireActive(db, table: "mode", id: id)
            try log.apply(db, .mode, id: id, fields: ["name": name.databaseValue])
        }
    }

    /// 오늘부터는 이 모드를 예약한 날도 기본 모드가 된다. 어제까지는 그대로 이 모드라서 지난 날의 예정 습관이 바뀌지 않는다.
    /// 30일 동안 휴지통에서 되살릴 수 있다.
    public func deleteMode(id: String) throws {
        let yesterday = today().adding(days: -1)
        try write { db, log in
            try Self.requireActive(db, table: "mode", id: id)
            try log.apply(db, .mode, id: id, fields: [
                "finish_day": yesterday.description.databaseValue,
                "deleted_at": log.now.databaseValue,
                "purged_at": .null,
            ])
        }
    }

    /// 이 모드를 지우면 나올 모드가 하나도 남지 않는 습관의 최신 버전. 지우기 전에 알린다.
    /// 다른 모드를 함께 골랐어도 그 모드들이 이미 지워졌으면 여기에 든다.
    public func routinesOnly(inMode id: String) throws -> [RoutineVersion] {
        let today = today()
        return try dbQueue.read { db in
            let active = Set(try String.fetchAll(db, sql: "SELECT id FROM mode WHERE deleted_at IS NULL AND name IS NOT NULL"))
                .subtracting([id])
                .union([Mode.defaultID])
            return try Row.fetchAll(db, sql: """
                SELECT id FROM routine
                WHERE \(Self.routineComplete) AND deleted_at IS NULL AND (finish_day IS NULL OR finish_day >= ?)
                """, arguments: [today.description])
                .compactMap { row in try Self.resolvedVersions(db, routineID: row["id"]).last }
                .filter { $0.modeIDs.contains(id) && $0.modeIDs.isDisjoint(with: active) }
                .sorted { $0.title < $1.title }
        }
    }

    /// 그날 적용되는 모드. 기본 모드면 `nil`.
    public func mode(on day: LogicalDay) throws -> Mode? {
        try dbQueue.read { db in
            guard let id = try Self.modeID(db, on: day),
                  let row = try Row.fetchOne(db, sql: "SELECT * FROM mode WHERE id = ?", arguments: [id])
            else { return nil }
            return Mode(id: id, name: row["name"], sortOrder: row["sort_order"] ?? 0)
        }
    }

    /// 날짜들의 모드를 정한다. `nil`이면 기본 모드로 돌린다. 지난 날은 바꿀 수 없다.
    /// 오늘만 바꾸려면 오늘 하루를, 예약하려면 앞으로의 날들을 넘긴다.
    public func setMode(_ modeID: String?, on days: [LogicalDay]) throws {
        let today = today()
        guard days.allSatisfy({ $0 >= today }) else { throw DoloopError.pastDay }
        try write { db, log in
            if let modeID { try Self.requireActive(db, table: "mode", id: modeID) }
            for day in Set(days) {
                try log.apply(db, .modeSchedule, id: day.description, fields: ["mode_id": (modeID ?? "").databaseValue])
            }
        }
    }

    /// 기간 안에서 기본 모드가 아닌 날.
    public func modeSchedule(from start: LogicalDay, through end: LogicalDay) throws -> [ModeSchedule] {
        try dbQueue.read { db in
            try Self.modeIDs(db, from: start, through: end)
                .map { ModeSchedule(day: $0.key, modeID: $0.value) }
                .sorted { $0.day < $1.day }
        }
    }

    static func modeID(_ db: Database, on day: LogicalDay) throws -> String? {
        try modeIDs(db, from: day, through: day)[day]
    }

    /// 날짜마다 적용되는 모드 id. 기본 모드인 날은 빠진다.
    /// 아직 다 도착하지 않은 모드와 지운 뒤의 날은 기본 모드로 본다.
    static func modeIDs(_ db: Database, from start: LogicalDay, through end: LogicalDay) throws -> [LogicalDay: String] {
        let rows = try Row.fetchAll(db, sql: """
            SELECT s.id AS day, s.mode_id, m.finish_day
            FROM mode_schedule s JOIN mode m ON m.id = s.mode_id
            WHERE s.id >= ? AND s.id <= ? AND m.name IS NOT NULL
            """, arguments: [start.description, end.description])
        var result: [LogicalDay: String] = [:]
        for row in rows {
            let day = try row.day("day")
            if let finish = try row.optionalDay("finish_day"), day > finish { continue }
            result[day] = row["mode_id"]
        }
        return result
    }

    /// 습관이 가리키는 묶음과 모드가 있는지 본다.
    /// 모드는 지운 것도 받는다. 폼이 이미 담고 있던 지운 모드 때문에 다른 수정까지 저장하지 못하면 안 된다.
    static func requireRoutineRefs(_ db: Database, groupID: String?, modeIDs: Set<String>) throws {
        if let groupID { try requireActive(db, table: "routine_group", id: groupID) }
        for id in modeIDs where id != Mode.defaultID {
            guard try Int.fetchOne(db, sql: "SELECT 1 FROM mode WHERE id = ?", arguments: [id]) != nil else {
                throw DoloopError.notFound
            }
        }
    }

    // MARK: 설정

    public static let defaultGreenThreshold = 60

    /// 신호등 초록 기준(%). 노랑 기준은 이 값의 1/3이다. 두 기기가 같은 값을 쓰도록 동기화한다.
    public func greenThreshold() throws -> Int {
        try dbQueue.read { db in try Self.greenThreshold(db) }
    }

    public func setGreenThreshold(_ percent: Int) throws {
        guard (1...100).contains(percent) else { throw DoloopError.invalidCount }
        try write { db, log in
            try log.apply(db, .setting, id: "green_threshold", fields: ["value": String(percent).databaseValue])
        }
    }

    private static func greenThreshold(_ db: Database) throws -> Int {
        let text = try String.fetchOne(db, sql: "SELECT value FROM setting WHERE id = 'green_threshold'")
        guard let text, let value = Int(text), (1...100).contains(value) else { return defaultGreenThreshold }
        return value
    }

    // MARK: 신호등

    /// 날짜마다 하루 요약. 아직 오지 않은 날은 색이 없다. 오늘은 마감하기 전까지 끝나지 않았으므로 빨강 대신 색을 비운다.
    public func daySummaries(from start: LogicalDay, through end: LogicalDay) throws -> [DaySummary] {
        let today = today()
        return try dbQueue.read { db in
            let threshold = try Self.greenThreshold(db)
            let isOpen = try !Self.closing(db, on: today).isClosed
            var result: [DaySummary] = []
            var day = start
            while day <= end {
                if day > today {
                    result.append(DaySummary(day: day, light: .empty, doneCount: 0, restCount: 0, totalCount: 0))
                } else {
                    result.append(Self.summary(day: day, occurrences: try Self.occurrences(db, on: day), threshold: threshold, isToday: day == today && isOpen))
                }
                day = day.adding(days: 1)
            }
            return result
        }
    }

    /// 하루 비율 = (달성 + 쉼 × 0.5) ÷ (예정 − 건너뜀).
    /// 주 n회 습관은 날마다 나오지만 그날 할 의무가 없으므로, 기록한 날만 센다.
    static func summary(day: LogicalDay, occurrences: [RoutineOccurrence], threshold: Int, isToday: Bool) -> DaySummary {
        var done = 0
        var rest = 0
        var total = 0
        for occurrence in occurrences {
            switch occurrence.status {
            case .done: done += 1; total += 1
            case .rest: rest += 1; total += 1
            case .skipped: break
            case .empty:
                if case .timesPerWeek = occurrence.version.repeatRule.cadence { continue }
                total += 1
            }
        }
        let summary = DaySummary(day: day, light: .empty, doneCount: done, restCount: rest, totalCount: total)
        guard let ratio = summary.ratio else { return summary }
        let percent = ratio * 100
        let light: TrafficLight
        if done == 0, rest == total {
            light = .rest
        } else if percent >= Double(threshold) {
            light = .green
        } else if percent >= Double(threshold) / 3 {
            light = .yellow
        } else {
            light = isToday ? .empty : .red
        }
        return DaySummary(day: day, light: light, doneCount: done, restCount: rest, totalCount: total)
    }

    // MARK: 연속 기록

    /// 습관이 시작한 날부터 오늘까지의 날짜별 표시와 연속 기록. 지운 습관도 지난 기록은 읽는다.
    ///
    /// - 달성은 연속을 1 늘리고, 연속이 3의 배수가 될 때마다 방패를 하나 얻는다(최대 2개).
    /// - 쉼과 건너뜀, 예정이 없는 날은 끊지도 늘리지도 않는다.
    /// - 예정된 날을 비운 채 지나가면 방패를 하나 써서 막고, 방패가 없으면 끊긴다. 오늘은 마감하기 전까지 지나가지 않은 날이다.
    /// - 주 n회는 한 주(월~일)가 다 지났는데 달성·쉼·건너뜀이 n번에 못 미치면 일요일에 한 번 빠진 것으로 본다.
    ///   모드 때문에 나오지 않은 날이 있으면 나온 날 수까지만 요구한다. 습관을 주 중간에 시작한 첫 주는 보지 않는다.
    public func routineHistory(id: String) throws -> RoutineHistory {
        let today = today()
        return try dbQueue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM routine WHERE id = ? AND \(Self.routineComplete)", arguments: [id]) else {
                throw DoloopError.notFound
            }
            return try Self.history(db, of: Self.decodeRoutine(row), today: today).history
        }
    }

    /// 지난 기록과, 그것을 계산한 버전과 날짜별 기록.
    static func history(_ db: Database, of routine: Routine, today: LogicalDay) throws -> (history: RoutineHistory, versions: [RoutineVersion], records: [LogicalDay: RoutineRecord]) {
        let end = min(today, routine.finishDay ?? today)
        let versions = try resolvedVersions(db, routineID: routine.id)
        var records: [LogicalDay: RoutineRecord] = [:]
        for record in try Row.fetchAll(db, sql: """
            SELECT * FROM routine_record WHERE routine_id = ? AND outcome IS NOT NULL
            """, arguments: [routine.id]).map(decodeRecord) {
            records[record.day] = record
        }
        let modes = routine.startDay <= end ? try modeIDs(db, from: routine.startDay, through: end) : [:]
        // 마감한 오늘은 지나간 날로 본다.
        let unfinished = try closing(db, on: today).isClosed ? today.adding(days: 1) : today
        return (history(routine: routine, through: end, today: unfinished, versions: versions, records: records, modes: modes), versions, records)
    }

    static func history(
        routine: Routine,
        through end: LogicalDay,
        /// 아직 지나가지 않은 첫 날. 보통 오늘이고, 오늘을 마감했으면 내일이다.
        today: LogicalDay,
        versions: [RoutineVersion],
        records: [LogicalDay: RoutineRecord],
        modes: [LogicalDay: String]
    ) -> RoutineHistory {
        var marks: [LogicalDay: RoutineDayMark] = [:]
        var count = 0
        var start: LogicalDay?
        var shields = 0
        var best = 0
        var brokenCount: Int?
        var brokenDay: LogicalDay?
        var milestones: [StreakMilestone] = []
        var missedDays: [LogicalDay] = []

        func doneDays(inWeekOf day: LogicalDay, excluding: LogicalDay?) -> Int {
            (0..<7).filter { offset in
                let other = day.weekStart.adding(days: offset)
                return other != excluding && records[other]?.status == .done
            }.count
        }

        /// 그날 이미 기록한 표시(주 n회의 일요일 쉼 등)는 덮지 않는다.
        func miss(_ day: LogicalDay) {
            missedDays.append(day)
            let keepMark = marks[day] != nil
            if shields > 0 {
                shields -= 1
                if !keepMark { marks[day] = .shielded }
            } else {
                if count > 0 {
                    brokenCount = count
                    brokenDay = day
                }
                count = 0
                start = nil
                if !keepMark { marks[day] = .missed }
            }
        }

        var day = routine.startDay
        while day <= end {
            let version = versions.last { $0.validAfter < day }
            if let record = records[day], record.status != .empty {
                switch record.status {
                case .done:
                    marks[day] = .done
                    count += 1
                    if start == nil { start = day }
                    best = max(best, count)
                    if StreakMilestone.targets.contains(count) { milestones.append(StreakMilestone(days: count, day: day)) }
                    if count % Streak.shieldEvery == 0 { shields = min(Streak.maxShields, shields + 1) }
                case .rest:
                    marks[day] = .rest
                case .skipped:
                    marks[day] = .skipped
                case .empty:
                    break
                }
            } else if let version, day < today, !routine.isPaused(day) {
                let rule = version.repeatRule
                let isWeekly: Bool
                if case .timesPerWeek = rule.cadence { isWeekly = true } else { isWeekly = false }
                if !isWeekly, version.appears(inMode: modes[day]),
                   rule.occurs(on: day, anchor: version.repeatAnchor, completedOtherDaysThisWeek: doneDays(inWeekOf: day, excluding: day)) {
                    miss(day)
                }
            }
            // 주 n회: 다 지난 주의 일요일에 그 주를 본다.
            if day.weekday == .sunday, day < today, day.weekStart >= routine.startDay,
               let version, case .timesPerWeek(let needed) = version.repeatRule.cadence {
                let week = (0..<7).map { day.weekStart.adding(days: $0) }
                let kept = week.filter { other in
                    guard let status = records[other]?.status else { return false }
                    return status != .empty
                }.count
                let available = week.filter { other in
                    records[other] != nil || (!routine.isPaused(other) && other >= routine.startDay
                        && (versions.last { $0.validAfter < other }?.appears(inMode: modes[other]) ?? false))
                }.count
                if kept < min(needed, available) { miss(day) }
            }
            day = day.adding(days: 1)
        }
        return RoutineHistory(
            routineID: routine.id,
            marks: marks,
            streak: Streak(count: count, startDay: start, shields: shields, best: best, brokenCount: brokenCount, brokenDay: brokenDay),
            milestones: milestones,
            missedDays: missedDays
        )
    }
}
