import Foundation
import GRDB

/// 습관을 만들 때 넘기는 값.
public struct RoutineDraft: Hashable, Sendable {
    public var title: String
    public var cue: String
    public var schedule: Schedule
    public var repeatRule: RepeatRule
    public var maxCountPerDay: Int
    public var miniTitle: String?
    public var maxTitle: String?
    public var groupID: String?
    /// 비어 있으면 모든 모드에 나온다.
    public var modeIDs: Set<String>
    /// 순서대로 실행할 때 쓰는 시간(분).
    public var minutes: Int?

    public init(
        title: String,
        cue: String = "",
        schedule: Schedule = .none,
        repeatRule: RepeatRule,
        maxCountPerDay: Int = 1,
        miniTitle: String? = nil,
        maxTitle: String? = nil,
        groupID: String? = nil,
        modeIDs: Set<String> = [],
        minutes: Int? = nil
    ) {
        self.title = title
        self.cue = cue
        self.schedule = schedule
        self.repeatRule = repeatRule
        self.maxCountPerDay = maxCountPerDay
        self.miniTitle = miniTitle
        self.maxTitle = maxTitle
        self.groupID = groupID
        self.modeIDs = modeIDs
        self.minutes = minutes
    }
}

/// 사용자가 바꾼 필드만 담는다. 같은 날 다른 기기가 고친 필드를 옛 값으로 되돌리지 않기 위해서다.
public struct RoutinePatch: Hashable, Sendable {
    public var title: String?
    public var cue: String?
    public var schedule: Schedule?
    public var repeatRule: RepeatRule?
    public var maxCountPerDay: Int?
    /// `.some(nil)`이면 지운다.
    public var miniTitle: String??
    /// `.some(nil)`이면 지운다.
    public var maxTitle: String??
    /// `.some(nil)`이면 묶음에서 뺀다.
    public var groupID: String??
    public var modeIDs: Set<String>?
    /// `.some(nil)`이면 지운다.
    public var minutes: Int??

    public init(
        title: String? = nil,
        cue: String? = nil,
        schedule: Schedule? = nil,
        repeatRule: RepeatRule? = nil,
        maxCountPerDay: Int? = nil,
        miniTitle: String?? = nil,
        maxTitle: String?? = nil,
        groupID: String?? = nil,
        modeIDs: Set<String>? = nil,
        minutes: Int?? = nil
    ) {
        self.title = title
        self.cue = cue
        self.schedule = schedule
        self.repeatRule = repeatRule
        self.maxCountPerDay = maxCountPerDay
        self.miniTitle = miniTitle
        self.maxTitle = maxTitle
        self.groupID = groupID
        self.modeIDs = modeIDs
        self.minutes = minutes
    }

    fileprivate func apply(to draft: inout RoutineDraft) -> Set<String> {
        var fields = Set<String>()
        if let title { draft.title = title; fields.insert("title") }
        if let cue { draft.cue = cue; fields.insert("cue") }
        if let schedule { draft.schedule = schedule; fields.insert("schedule") }
        if let repeatRule { draft.repeatRule = repeatRule; fields.insert("repeat_rule") }
        if let maxCountPerDay { draft.maxCountPerDay = maxCountPerDay; fields.insert("max_count_per_day") }
        if let miniTitle { draft.miniTitle = miniTitle; fields.insert("mini_title") }
        if let maxTitle { draft.maxTitle = maxTitle; fields.insert("max_title") }
        if let groupID { draft.groupID = groupID; fields.insert("group_id") }
        if let modeIDs { draft.modeIDs = modeIDs; fields.insert("modes") }
        if let minutes { draft.minutes = minutes; fields.insert("minutes") }
        return fields
    }
}

extension DoloopStore {
    @discardableResult
    public func createRoutine(_ draft: RoutineDraft, startDay: LogicalDay? = nil) throws -> Routine {
        let start = startDay ?? today()
        let fields = try versionFields(draft, anchor: start)
        let id = newID()
        return try write { db, log in
            try Self.requireRoutineRefs(db, groupID: draft.groupID, modeIDs: draft.modeIDs)
            try log.apply(db, .routine, id: id, fields: [
                "start_day": start.description.databaseValue,
                "finish_day": .null,
                "archived_at": .null,
                "created_at": log.now.databaseValue,
                "deleted_at": .null,
            ])
            try writeVersion(db, log, routineID: id, validAfter: start.adding(days: -1), fields: fields)
            return try fetchRoutine(db, id: id)
        }
    }

    /// 고친 내용은 내일부터 적용한다. 오늘까지의 버전과 기록은 건드리지 않는다.
    @discardableResult
    public func updateRoutine(id: String, _ patch: RoutinePatch) throws -> RoutineVersion {
        let today = today()
        return try write { db, log in
            _ = try activeRoutine(db, id: id)
            let versions = try Self.resolvedVersions(db, routineID: id)
            guard let latest = versions.last else { throw DoloopError.notFound }
            var draft = RoutineDraft(
                title: latest.title,
                cue: latest.cue,
                schedule: latest.schedule,
                repeatRule: latest.repeatRule,
                maxCountPerDay: latest.maxCountPerDay,
                miniTitle: latest.miniTitle,
                maxTitle: latest.maxTitle,
                groupID: latest.groupID,
                modeIDs: latest.modeIDs,
                minutes: latest.minutes
            )
            let touched = patch.apply(to: &draft)
            try Self.requireRoutineRefs(
                db,
                groupID: touched.contains("group_id") ? draft.groupID : nil,
                modeIDs: touched.contains("modes") ? draft.modeIDs : []
            )

            // 시간대를 옮겨 오늘이 앞당겨져도 이미 기록에 쓰인 날은 건드리지 않는다.
            let lastRecordDay = try String
                .fetchOne(db, sql: "SELECT MAX(day) FROM routine_record WHERE routine_id = ?", arguments: [id])
                .flatMap { LogicalDay($0) }
            let validAfter = max(today, latest.validAfter, lastRecordDay ?? latest.validAfter)
            let editsPending = validAfter == latest.validAfter

            // 기준일은 이 버전 직전의 규칙과 비교한다. 같은 날 되돌리면 원래 기준일로 돌아온다.
            let previous = editsPending ? versions.dropLast().last : latest
            let anchor: LogicalDay
            if let previous {
                anchor = draft.repeatRule == previous.repeatRule ? previous.repeatAnchor : validAfter.adding(days: 1)
            } else {
                anchor = latest.repeatAnchor
            }

            // 사용자가 바꾼 필드 중 실제로 달라진 것만 이 버전에 저장한다. 나머지는 앞 버전에서 읽는다.
            let current = Self.storedFields(of: latest)
            let changed = try versionFields(draft, anchor: anchor).filter { key, value in
                let isTouched = touched.contains(key == "repeat_plan" ? "repeat_rule" : key)
                return isTouched && current[key] != value
            }
            guard !changed.isEmpty else { return latest }
            return try writeVersion(db, log, routineID: id, validAfter: validAfter, fields: changed)
        }
    }

    /// 앞으로는 나오지 않게 하고, 어제까지의 기록은 지난 날짜 조회에 남긴다. 30일 동안 휴지통에서 되살릴 수 있다.
    /// - Returns: 지우기 전의 습관.
    @discardableResult
    public func deleteRoutine(id: String) throws -> Routine {
        let yesterday = today().adding(days: -1)
        return try write { db, log in
            let routine = try activeRoutine(db, id: id)
            let finish = min(routine.finishDay ?? yesterday, yesterday)
            try log.apply(db, .routine, id: id, fields: [
                "prior_finish_day": (routine.finishDay?.description ?? "").databaseValue,
                "finish_day": finish.description.databaseValue,
                "deleted_at": log.now.databaseValue,
                "purged_at": .null,
            ])
            return routine
        }
    }

    /// 지운 습관을 되살린다. 오늘부터 다시 나오고, 지우기 전의 끝나는 날도 돌아온다.
    /// 휴지통에 있던 지난 날들은 쉬어 간 기간으로 남겨, 그날들이 빠진 날로 바뀌지 않게 한다.
    public func restoreRoutine(id: String) throws {
        let today = today()
        try write { db, log in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM routine WHERE id = ? AND \(Self.routineComplete)", arguments: [id]) else {
                throw DoloopError.notFound
            }
            let deletedAt: Int64? = row["deleted_at"]
            guard deletedAt != nil else { return }
            let routine = try Self.decodeRoutine(row)
            let priorText: String? = row["prior_finish_day"]
            let prior: LogicalDay?
            if let priorText {
                prior = LogicalDay(priorText)
            } else {
                // 휴지통이 생기기 전에 지운 습관이라 지우기 전의 끝나는 날을 모른다.
                // 끝나는 날이 지운 전날보다 앞이면 원래 끝나는 날로 보고, 아니면 끝나는 날이 없었던 것으로 본다.
                let deletedDay = LogicalDay(date: row.date("deleted_at"), timeZone: timeZone())
                prior = routine.finishDay.flatMap { $0 < deletedDay.adding(days: -1) ? $0 : nil }
            }
            var paused = routine.paused
            if let finish = routine.finishDay, prior.map({ $0 > finish }) ?? true {
                let gapEnd = min(today.adding(days: -1), prior ?? today)
                if finish.adding(days: 1) <= gapEnd { paused.append(finish.adding(days: 1)...gapEnd) }
            }
            var fields: [String: DatabaseValue] = [
                "finish_day": prior.map(\.description).fieldValue,
                // 다 쓴 값은 비운다. 다음 삭제가 이 값을 다시 쓰지 않게 한다(예전 버전이 지워도 모름으로 읽는다).
                "prior_finish_day": .null,
                "deleted_at": .null,
                "purged_at": .null,
            ]
            if paused != routine.paused { fields["paused"] = Routine.encodePaused(paused).databaseValue }
            try log.apply(db, .routine, id: id, fields: fields)
        }
    }

    /// 실행 취소용. `restoreRoutine(id:)`와 같다.
    public func restoreRoutine(_ previous: Routine) throws {
        try restoreRoutine(id: previous.id)
    }

    public func routine(id: String) throws -> Routine? {
        try dbQueue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM routine WHERE id = ? AND deleted_at IS NULL AND \(Self.routineComplete)", arguments: [id]) else {
                return nil
            }
            return try Self.decodeRoutine(row)
        }
    }

    public func versions(ofRoutine id: String) throws -> [RoutineVersion] {
        try dbQueue.read { db in
            try Self.resolvedVersions(db, routineID: id)
        }
    }

    public func record(ofRoutine id: String, on day: LogicalDay) throws -> RoutineRecord? {
        try dbQueue.read { db in try Self.fetchRecord(db, routineID: id, day: day) }
    }

    /// 그날 할 습관. 이미 기록이 있으면 기록할 때의 버전으로 보여 준다. 지운 습관은 기록이 있는 지난날에만 나온다.
    /// 그날의 모드에 나오지 않는 습관은 기록이 없으면 빠진다.
    public func routines(on day: LogicalDay) throws -> [RoutineOccurrence] {
        try dbQueue.read { db in try Self.occurrences(db, on: day) }
    }

    static func occurrences(_ db: Database, on day: LogicalDay) throws -> [RoutineOccurrence] {
        let rows = try Row.fetchAll(db, sql: """
            SELECT * FROM routine
            WHERE \(routineComplete) AND start_day <= ? AND (finish_day IS NULL OR finish_day >= ?)
            """, arguments: [day.description, day.description])
        return try rows.compactMap { row -> RoutineOccurrence? in
            let routine = try decodeRoutine(row)
            // 하루 여러 번 하는 습관을 몇 번 한 날도 기록한 날이다.
            if let record = try fetchRecord(db, routineID: routine.id, day: day), record.status != .empty || record.count > 0 {
                return RoutineOccurrence(routine: routine, version: record.version, day: day, record: record)
            }
            let deletedAt: Int64? = row["deleted_at"]
            guard deletedAt == nil, !routine.isPaused(day),
                  let version = try effectiveVersion(db, routineID: routine.id, day: day),
                  try isDue(db, version: version, day: day)
            else { return nil }
            let record = try fetchRecord(db, routineID: routine.id, day: day)
            return RoutineOccurrence(routine: routine, version: version, day: day, record: record)
        }
        .sorted {
            ($0.version.schedule.sortPosition, $0.routine.createdAt, $0.routine.id)
                < ($1.version.schedule.sortPosition, $1.routine.createdAt, $1.routine.id)
        }
    }

    /// 하루 기록을 정한다. 처음 기록할 때의 버전을 계속 유지한다.
    /// - Parameter count: 빈칸으로 둘 때 남길 횟수(하루 여러 번 하는 습관의 되돌리기용). 달성이면 하루 횟수를 채운다.
    @discardableResult
    public func setRoutineStatus(id: String, on day: LogicalDay? = nil, to status: RoutineStatus, count: Int? = nil) throws -> RoutineRecord? {
        let target = day ?? today()
        guard target <= today() else { throw DoloopError.futureDay }
        return try write { db, log in try setRoutineStatus(db, log, id: id, day: target, to: status, count: count) }
    }

    func setRoutineStatus(_ db: Database, _ log: ChangeWriter, id: String, day target: LogicalDay, to status: RoutineStatus, count: Int? = nil) throws -> RoutineRecord? {
        let (existing, version) = try recordContext(db, id: id, day: target, creating: status != .empty || (count ?? 0) > 0)
        guard let version else { return nil }
        // 쉼을 달성으로 바꾸는 경로도 주 n회 목표를 넘지 못한다.
        if status == .done, existing?.status != .done, try !Self.isDue(db, version: version, day: target, checkMode: existing == nil) {
            throw DoloopError.notScheduled
        }
        let kept = status == .done ? version.maxCountPerDay : status == .empty ? min(max(count ?? 0, 0), version.maxCountPerDay - 1) : 0
        return try writeRecord(db, log, id: id, day: target, status: status, count: kept, version: version, memo: existing?.memo)
    }

    /// 하루 여러 번 하는 습관을 한 번 더 했다고 기록한다. 하루 횟수를 채우면 달성이 된다. 이미 달성했으면 그대로 둔다.
    @discardableResult
    public func addRoutineCount(id: String, on day: LogicalDay? = nil) throws -> RoutineRecord? {
        let target = day ?? today()
        guard target <= today() else { throw DoloopError.futureDay }
        return try write { db, log in try addRoutineCount(db, log, id: id, day: target) }
    }

    func addRoutineCount(_ db: Database, _ log: ChangeWriter, id: String, day target: LogicalDay) throws -> RoutineRecord? {
        let (existing, version) = try recordContext(db, id: id, day: target, creating: true)
        guard let version else { return nil }
        if let existing, existing.status == .done { return existing }
        let count = (existing?.status == .empty ? existing?.count ?? 0 : 0) + 1
        let status: RoutineStatus = count >= version.maxCountPerDay ? .done : .empty
        if status == .done, try !Self.isDue(db, version: version, day: target, checkMode: existing == nil) {
            throw DoloopError.notScheduled
        }
        return try writeRecord(db, log, id: id, day: target, status: status, count: status == .done ? version.maxCountPerDay : count, version: version, memo: existing?.memo)
    }

    /// 기록할 수 있는 날인지 보고, 그날의 기록과 기록에 고정할 버전을 돌려준다.
    /// 기록이 없고 `creating`이 거짓이면 버전은 `nil`이다(쓸 것이 없다).
    private func recordContext(_ db: Database, id: String, day: LogicalDay, creating: Bool) throws -> (RoutineRecord?, RoutineVersion?) {
        let routine = try activeRoutine(db, id: id)
        guard day >= routine.startDay else { throw DoloopError.beforeStart }
        if let finish = routine.finishDay, day > finish { throw DoloopError.afterFinish }
        let existing = try Self.fetchRecord(db, routineID: id, day: day)
        if let existing { return (existing, existing.version) }
        guard creating else { return (nil, nil) }
        guard !routine.isPaused(day) else { throw DoloopError.notScheduled }
        guard let effective = try Self.effectiveVersion(db, routineID: id, day: day),
              try Self.isDue(db, version: effective, day: day)
        else { throw DoloopError.notScheduled }
        return (nil, effective)
    }

    private func writeRecord(
        _ db: Database,
        _ log: ChangeWriter,
        id: String,
        day: LogicalDay,
        status: RoutineStatus,
        count: Int,
        version: RoutineVersion,
        memo: String?
    ) throws -> RoutineRecord? {
        try log.apply(db, .routineRecord, id: "\(id):\(day)", fields: [
            "routine_id": id.databaseValue,
            "day": day.description.databaseValue,
            // 상태, 횟수, 기록할 때의 습관 내용이 따로 합쳐져 모순되지 않도록 한 필드로 묶는다.
            "outcome": "\(status.rawValue):\(count)|\(Self.encodeSnapshot(version))".databaseValue,
            "memo": memo.fieldValue,
        ])
        return try Self.fetchRecord(db, routineID: id, day: day)
    }

    private func versionFields(_ draft: RoutineDraft, anchor: LogicalDay) throws -> [String: DatabaseValue] {
        let title = try cleanedTitle(draft.title)
        guard draft.maxCountPerDay >= 1 else { throw DoloopError.invalidCount }
        if let minutes = draft.minutes, !RoutineVersion.minuteRange.contains(minutes) { throw DoloopError.invalidCount }
        guard draft.repeatRule.isRoutineCompatible else { throw DoloopError.unsupportedRepeat }
        guard draft.repeatRule.nextOccurrence(onOrAfter: anchor, anchor: anchor) != nil else {
            throw DoloopError.repeatNeverOccurs
        }
        return [
            "title": title.databaseValue,
            "cue": draft.cue.databaseValue,
            "schedule": draft.schedule.storageValue.databaseValue,
            "repeat_plan": Self.repeatPlan(rule: draft.repeatRule, anchor: anchor).databaseValue,
            "max_count_per_day": draft.maxCountPerDay.databaseValue,
            "mini_title": (draft.miniTitle ?? "").databaseValue,
            "max_title": (draft.maxTitle ?? "").databaseValue,
            "group_id": (draft.groupID ?? "").databaseValue,
            "modes": Self.modesValue(draft.modeIDs).databaseValue,
            // 0은 시간을 지웠다는 뜻이다. 비어 있으면 앞 버전의 값을 쓴다.
            "minutes": (draft.minutes ?? 0).databaseValue,
        ]
    }

    private static func storedFields(of version: RoutineVersion) -> [String: DatabaseValue] {
        [
            "title": version.title.databaseValue,
            "cue": version.cue.databaseValue,
            "schedule": version.schedule.storageValue.databaseValue,
            "repeat_plan": repeatPlan(rule: version.repeatRule, anchor: version.repeatAnchor).databaseValue,
            "max_count_per_day": version.maxCountPerDay.databaseValue,
            "mini_title": (version.miniTitle ?? "").databaseValue,
            "max_title": (version.maxTitle ?? "").databaseValue,
            "group_id": (version.groupID ?? "").databaseValue,
            "modes": modesValue(version.modeIDs).databaseValue,
            "minutes": (version.minutes ?? 0).databaseValue,
        ]
    }

    /// 같은 모드 모음은 항상 같은 문자열이 되도록 정렬해서 잇는다.
    static func modesValue(_ ids: Set<String>) -> String {
        ids.sorted().joined(separator: ",")
    }

    static func decodeModes(_ text: String) -> Set<String> {
        Set(text.split(separator: ",").map(String.init))
    }

    private static func repeatPlan(rule: RepeatRule, anchor: LogicalDay) -> String {
        "\(anchor)|\(rule.storageValue)"
    }

    static func decodeRepeatPlan(_ text: String) throws -> (rule: RepeatRule, anchor: LogicalDay) {
        let parts = text.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2,
              let anchor = LogicalDay(String(parts[0])),
              let rule = RepeatRule(storageValue: String(parts[1]))
        else { throw DoloopError.corruptValue("repeat_plan: \(text)") }
        return (rule, anchor)
    }

    /// 두 기기가 같은 날 고쳐도 한 버전으로 합쳐지도록 id를 내용에서 만든다.
    @discardableResult
    private func writeVersion(
        _ db: Database,
        _ log: ChangeWriter,
        routineID: String,
        validAfter: LogicalDay,
        fields: [String: DatabaseValue]
    ) throws -> RoutineVersion {
        let id = "\(routineID):\(validAfter)"
        var row = fields
        row["routine_id"] = routineID.databaseValue
        row["valid_after"] = validAfter.description.databaseValue
        try log.apply(db, .routineVersion, id: id, fields: row)
        return try Self.fetchVersion(db, id: id)
    }

    private func activeRoutine(_ db: Database, id: String) throws -> Routine {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM routine WHERE id = ? AND \(Self.routineComplete)", arguments: [id]) else {
            throw DoloopError.notFound
        }
        let deletedAt: Int64? = row["deleted_at"]
        guard deletedAt == nil else { throw DoloopError.deleted }
        return try Self.decodeRoutine(row)
    }

    private func fetchRoutine(_ db: Database, id: String) throws -> Routine {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM routine WHERE id = ? AND \(Self.routineComplete)", arguments: [id]) else {
            throw DoloopError.notFound
        }
        return try Self.decodeRoutine(row)
    }

    /// 다른 기기의 기록이 필드 일부만 도착한 행은 다 올 때까지 없는 것으로 본다.
    static let routineComplete = "start_day IS NOT NULL AND created_at IS NOT NULL"

    private static func fetchVersion(_ db: Database, id: String) throws -> RoutineVersion {
        guard let routineID = try String.fetchOne(db, sql: "SELECT routine_id FROM routine_version WHERE id = ?", arguments: [id]),
              let version = try resolvedVersions(db, routineID: routineID).first(where: { $0.id == id })
        else { throw DoloopError.notFound }
        return version
    }

    /// 그날에 유효한 버전: `validAfter`가 그날보다 앞선 것 중 가장 나중 것.
    static func effectiveVersion(_ db: Database, routineID: String, day: LogicalDay) throws -> RoutineVersion? {
        try resolvedVersions(db, routineID: routineID).last { $0.validAfter < day }
    }

    /// 버전을 날짜순으로 접어서 비어 있는 필드를 앞 버전의 값으로 채운다.
    /// 값이 빈 문자열인 선택 필드는 지웠다는 뜻이다. 필수 값이 아직 도착하지 않은 버전은 건너뛴다.
    static func resolvedVersions(_ db: Database, routineID: String) throws -> [RoutineVersion] {
        let rows = try Row.fetchAll(db, sql: "SELECT * FROM routine_version WHERE routine_id = ? AND valid_after IS NOT NULL ORDER BY valid_after", arguments: [routineID])
        var title: String?
        var cue: String?
        var groupID: String?
        var schedule: Schedule?
        var plan: (rule: RepeatRule, anchor: LogicalDay)?
        var maxCount: Int?
        var miniTitle: String?
        var maxTitle: String?
        var modes: Set<String> = []
        var minutes: Int?
        var result: [RoutineVersion] = []
        for row in rows {
            let rowTitle: String? = row["title"]
            let rowCue: String? = row["cue"]
            let rowGroup: String? = row["group_id"]
            let rowPlan: String? = row["repeat_plan"]
            let rowMaxCount: Int? = row["max_count_per_day"]
            let rowMini: String? = row["mini_title"]
            let rowMax: String? = row["max_title"]
            let rowSchedule: String? = row["schedule"]
            let rowModes: String? = row["modes"]
            if let rowModes { modes = decodeModes(rowModes) }
            let rowMinutes: Int? = row["minutes"]
            if let rowMinutes { minutes = rowMinutes > 0 ? rowMinutes : nil }
            title = rowTitle ?? title
            cue = rowCue ?? cue
            maxCount = rowMaxCount ?? maxCount
            if let rowGroup { groupID = rowGroup.isEmpty ? nil : rowGroup }
            if let rowMini { miniTitle = rowMini.isEmpty ? nil : rowMini }
            if let rowMax { maxTitle = rowMax.isEmpty ? nil : rowMax }
            if rowSchedule != nil { schedule = try row.schedule() }
            if let rowPlan { plan = try decodeRepeatPlan(rowPlan) }
            guard let resolvedTitle = title, let resolvedCue = cue, let resolvedSchedule = schedule,
                  let resolvedPlan = plan, let resolvedMaxCount = maxCount
            else { continue }
            result.append(RoutineVersion(
                id: row["id"],
                routineID: row["routine_id"],
                validAfter: try row.day("valid_after"),
                title: resolvedTitle,
                cue: resolvedCue,
                groupID: groupID,
                schedule: resolvedSchedule,
                repeatRule: resolvedPlan.rule,
                repeatAnchor: resolvedPlan.anchor,
                maxCountPerDay: resolvedMaxCount,
                miniTitle: miniTitle,
                maxTitle: maxTitle,
                modeIDs: modes,
                minutes: minutes
            ))
        }
        return result
    }

    static func fetchRecord(_ db: Database, routineID: String, day: LogicalDay) throws -> RoutineRecord? {
        try Row.fetchOne(db, sql: "SELECT * FROM routine_record WHERE routine_id = ? AND day = ? AND outcome IS NOT NULL", arguments: [routineID, day.description])
            .map(decodeRecord)
    }

    /// 그날 할 차례인가: 그날의 모드에 나오고 반복 규칙에 맞는 날.
    /// 이미 기록이 있는 날은 나중에 모드를 바꿔도 이어서 기록하도록 `checkMode`를 끈다.
    static func isDue(_ db: Database, version: RoutineVersion, day: LogicalDay, checkMode: Bool = true) throws -> Bool {
        if checkMode, !version.appears(inMode: try modeID(db, on: day)) { return false }
        let others = try Int.fetchOne(db, sql: """
            SELECT COUNT(*) FROM routine_record
            WHERE routine_id = ? AND outcome LIKE 'done:%' AND day >= ? AND day <= ? AND day <> ?
            """, arguments: [version.routineID, day.weekStart.description, day.weekStart.adding(days: 6).description, day.description]) ?? 0
        return version.repeatRule.occurs(on: day, anchor: version.repeatAnchor, completedOtherDaysThisWeek: others)
    }

    static func decodeRoutine(_ row: Row) throws -> Routine {
        Routine(
            id: row["id"],
            startDay: try row.day("start_day"),
            finishDay: try row.optionalDay("finish_day"),
            archivedAt: row.optionalDate("archived_at"),
            createdAt: row.date("created_at"),
            paused: (row["paused"] as String?).flatMap(Routine.decodePaused) ?? []
        )
    }

    private struct VersionSnapshot: Codable {
        let id: String
        let routineID: String
        let validAfter: LogicalDay
        let title: String
        let cue: String
        let groupID: String?
        let schedule: String
        let repeatPlan: String
        let maxCountPerDay: Int
        let miniTitle: String?
        let maxTitle: String?
        /// 모드가 생기기 전의 기록에는 없다.
        let modes: [String]?
        /// 시간이 생기기 전의 기록에는 없다.
        let minutes: Int?
    }

    private static func encodeSnapshot(_ version: RoutineVersion) -> String {
        let snapshot = VersionSnapshot(
            id: version.id,
            routineID: version.routineID,
            validAfter: version.validAfter,
            title: version.title,
            cue: version.cue,
            groupID: version.groupID,
            schedule: version.schedule.storageValue,
            repeatPlan: repeatPlan(rule: version.repeatRule, anchor: version.repeatAnchor),
            maxCountPerDay: version.maxCountPerDay,
            miniTitle: version.miniTitle,
            maxTitle: version.maxTitle,
            modes: version.modeIDs.isEmpty ? nil : version.modeIDs.sorted(),
            minutes: version.minutes
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(snapshot), let text = String(data: data, encoding: .utf8) else {
            preconditionFailure("습관 내용을 저장 형식으로 바꿀 수 없습니다")
        }
        return text
    }

    /// 하루 기록의 `outcome`(`상태:횟수|습관 내용`)을 이 앱이 읽을 수 있는가.
    static func isReadableOutcome(_ outcome: String) -> Bool {
        let sections = outcome.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let parts = sections[0].split(separator: ":", omittingEmptySubsequences: false)
        guard sections.count == 2, parts.count == 2,
              RoutineStatus(rawValue: String(parts[0])) != nil,
              let count = Int(parts[1]), count >= 0
        else { return false }
        return (try? decodeSnapshot(String(sections[1]))) != nil
    }

    private static func decodeSnapshot(_ text: String) throws -> RoutineVersion {
        guard let data = text.data(using: .utf8),
              let snapshot = try? JSONDecoder().decode(VersionSnapshot.self, from: data),
              let schedule = Schedule(storageValue: snapshot.schedule)
        else { throw DoloopError.corruptValue("outcome snapshot") }
        let plan = try decodeRepeatPlan(snapshot.repeatPlan)
        return RoutineVersion(
            id: snapshot.id,
            routineID: snapshot.routineID,
            validAfter: snapshot.validAfter,
            title: snapshot.title,
            cue: snapshot.cue,
            groupID: snapshot.groupID,
            schedule: schedule,
            repeatRule: plan.rule,
            repeatAnchor: plan.anchor,
            maxCountPerDay: snapshot.maxCountPerDay,
            miniTitle: snapshot.miniTitle,
            maxTitle: snapshot.maxTitle,
            modeIDs: Set(snapshot.modes ?? []),
            minutes: snapshot.minutes
        )
    }

    static func decodeRecord(_ row: Row) throws -> RoutineRecord {
        let outcome: String = row["outcome"]
        let sections = outcome.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let parts = sections[0].split(separator: ":", omittingEmptySubsequences: false)
        guard sections.count == 2, parts.count == 2,
              let status = RoutineStatus(rawValue: String(parts[0])),
              let count = Int(parts[1]), count >= 0
        else {
            throw DoloopError.corruptValue("outcome: \(outcome)")
        }
        let version = try decodeSnapshot(String(sections[1]))
        return RoutineRecord(
            id: row["id"],
            routineID: row["routine_id"],
            version: version,
            day: try row.day("day"),
            status: status,
            count: count,
            memo: row["memo"]
        )
    }
}
