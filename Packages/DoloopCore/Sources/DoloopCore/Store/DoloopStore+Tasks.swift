import Foundation
import GRDB

/// 할 일을 만들 때 넘기는 값.
public struct TaskDraft: Hashable, Sendable {
    public var title: String
    public var note: String
    public var schedule: Schedule
    public var dueDay: LogicalDay?
    public var weight: TaskWeight
    public var repeatRule: RepeatRule?
    /// `nil`이면 수집함.
    public var listID: String?
    /// 하위 작업이면 상위 할 일의 id. 한 단계만 둔다.
    public var parentID: String?

    public init(
        title: String,
        note: String = "",
        schedule: Schedule = .none,
        dueDay: LogicalDay? = nil,
        weight: TaskWeight = .light,
        repeatRule: RepeatRule? = nil,
        listID: String? = nil,
        parentID: String? = nil
    ) {
        self.title = title
        self.note = note
        self.schedule = schedule
        self.dueDay = dueDay
        self.weight = weight
        self.repeatRule = repeatRule
        self.listID = listID
        self.parentID = parentID
    }
}

/// 사용자가 바꾼 필드만 담는다. 편집 중 다른 기기가 고친 필드를 옛 값으로 되돌리지 않기 위해서다.
public struct TaskPatch: Hashable, Sendable {
    public var title: String?
    public var note: String?
    public var schedule: Schedule?
    /// `.some(nil)`이면 마감을 지운다.
    public var dueDay: LogicalDay??
    public var weight: TaskWeight?
    /// `.some(nil)`이면 반복을 지운다.
    public var repeatRule: RepeatRule??
    /// `.some(nil)`이면 수집함으로 옮긴다.
    public var listID: String??

    public init(
        title: String? = nil,
        note: String? = nil,
        schedule: Schedule? = nil,
        dueDay: LogicalDay?? = nil,
        weight: TaskWeight? = nil,
        repeatRule: RepeatRule?? = nil,
        listID: String?? = nil
    ) {
        self.title = title
        self.note = note
        self.schedule = schedule
        self.dueDay = dueDay
        self.weight = weight
        self.repeatRule = repeatRule
        self.listID = listID
    }

    fileprivate func apply(to draft: inout TaskDraft) -> Set<String> {
        var fields = Set<String>()
        if let title { draft.title = title; fields.insert("title") }
        if let note { draft.note = note; fields.insert("note") }
        if let schedule { draft.schedule = schedule; fields.insert("schedule") }
        if let dueDay { draft.dueDay = dueDay; fields.insert("due_day") }
        if let weight { draft.weight = weight; fields.insert("weight") }
        if let repeatRule { draft.repeatRule = repeatRule; fields.insert("repeat_rule") }
        if let listID { draft.listID = listID; fields.insert("list_id") }
        return fields
    }
}

extension DoloopStore {
    @discardableResult
    public func createTask(_ draft: TaskDraft) throws -> DoloopTask {
        let fields = try taskFields(draft)
        let id = newID()
        return try write { db, log in
            var row = fields
            if let parentID = draft.parentID {
                let parent = try activeTask(db, id: parentID)
                // 하위 작업은 한 단계만 둔다. 하위 작업의 하위 작업은 그 상위 할 일에 붙인다.
                let root = parent.parentID ?? parent.id
                row["parent_id"] = root.databaseValue
                if draft.listID == nil {
                    row["list_id"] = (try fetchTask(db, id: root).listID).fieldValue
                }
            } else {
                row["parent_id"] = .null
            }
            row["created_at"] = log.now.databaseValue
            row["completed_day"] = .null
            row["deleted_at"] = .null
            try log.apply(db, .task, id: id, fields: row)
            return try fetchTask(db, id: id)
        }
    }

    @discardableResult
    public func updateTask(id: String, _ patch: TaskPatch) throws -> DoloopTask {
        try write { db, log in
            let current = try activeTask(db, id: id)
            var draft = TaskDraft(
                title: current.title,
                note: current.note,
                schedule: current.schedule,
                dueDay: current.dueDay,
                weight: current.weight,
                repeatRule: current.repeatRule,
                listID: current.listID
            )
            let touched = patch.apply(to: &draft)
            let fields = try taskFields(draft).filter { touched.contains($0.key) }
            try log.apply(db, .task, id: id, fields: fields)
            return try fetchTask(db, id: id)
        }
    }

    /// 지운 표시만 남긴다. 다른 기기와 합칠 수 있도록 행을 없애지 않는다. 하위 작업도 같은 시각으로 함께 지운다.
    public func deleteTask(id: String) throws {
        try write { db, log in
            _ = try activeTask(db, id: id)
            let stamp = log.now.databaseValue
            try log.apply(db, .task, id: id, fields: ["deleted_at": stamp])
            for child in try String.fetchAll(db, sql: "SELECT id FROM task WHERE parent_id = ? AND deleted_at IS NULL", arguments: [id]) {
                try log.apply(db, .task, id: child, fields: ["deleted_at": stamp])
            }
        }
    }

    /// 지운 일을 되살린다. 실행 취소에 쓴다. 지운 표시도 필드 하나라서 다른 기기와 합칠 때 나중 것이 이긴다.
    public func restoreTask(id: String) throws {
        try write { db, log in
            guard let row = try Row.fetchOne(db, sql: "SELECT deleted_at FROM task WHERE id = ? AND \(Self.taskComplete)", arguments: [id]) else {
                throw DoloopError.notFound
            }
            let deletedAt: Int64? = row["deleted_at"]
            guard deletedAt != nil else { return }
            // 함께 지운 하위 작업만 되살린다. 같은 쓰기에서 지운 기록은 변경 기록 시각이 같다. 따로 먼저 지운 하위 작업은 그대로 둔다.
            let stamp = try Self.deletionStamp(db, id: id)
            try log.apply(db, .task, id: id, fields: ["deleted_at": .null, "purged_at": .null])
            for child in try String.fetchAll(db, sql: "SELECT id FROM task WHERE parent_id = ? AND deleted_at IS NOT NULL", arguments: [id])
            where try Self.deletionStamp(db, id: child) == stamp {
                try log.apply(db, .task, id: child, fields: ["deleted_at": .null, "purged_at": .null])
            }
        }
    }

    /// 휴지통에서 뺀다. 되살릴 수 없게 화면에서만 없애고, 변경 기록은 남는다. 하위 작업도 모두 함께 뺀다.
    public func purgeTask(id: String) throws {
        try write { db, log in
            // 휴지통에 있는 일만 뺀다.
            guard try Int64.fetchOne(db, sql: "SELECT deleted_at FROM task WHERE id = ?", arguments: [id]) != nil else { return }
            try Self.purge(db, log, id: id)
        }
    }

    /// 영구 삭제 표시를 남긴다. 상위 할 일이면 하위 작업도 모두 영구 삭제한다.
    /// 다른 기기가 상위를 지우는 동안 붙여 목록에 보이던 하위 작업도 함께 지운다(영구 삭제와 휴지통 비우기가 같은 규칙).
    private static func purge(_ db: Database, _ log: ChangeWriter, id: String) throws {
        let stamp = log.now.databaseValue
        try log.apply(db, .task, id: id, fields: ["purged_at": stamp])
        for child in try String.fetchAll(db, sql: "SELECT id FROM task WHERE parent_id = ? AND purged_at IS NULL", arguments: [id]) {
            try log.apply(db, .task, id: child, fields: ["deleted_at": stamp, "purged_at": stamp])
        }
    }

    /// 휴지통을 비운다.
    public func emptyTrash() throws {
        try write { db, log in
            for id in try String.fetchAll(db, sql: "SELECT id FROM task WHERE deleted_at IS NOT NULL AND purged_at IS NULL") {
                try Self.purge(db, log, id: id)
            }
        }
    }

    /// 휴지통에 있는 일. 최근에 지운 것부터.
    public func deletedTasks() throws -> [DoloopTask] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM task WHERE deleted_at IS NOT NULL AND purged_at IS NULL AND \(Self.taskComplete)
                  AND NOT EXISTS (SELECT 1 FROM task p WHERE p.id = task.parent_id AND p.deleted_at IS NOT NULL)
                ORDER BY deleted_at DESC, id
                """).map(Self.decodeTask)
        }
    }

    public func task(id: String) throws -> DoloopTask? {
        try dbQueue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM task WHERE id = ? AND deleted_at IS NULL AND \(Self.taskComplete)", arguments: [id]) else {
                return nil
            }
            return try Self.decodeTask(row)
        }
    }

    /// 남은 일은 마감일에, 끝낸 일은 실제로 끝낸 날에 나온다.
    public func tasks(on day: LogicalDay) throws -> [TaskOccurrence] {
        try dbQueue.read { db in
            let key = day.description
            let rows = try Row.fetchAll(db, sql: """
                SELECT * FROM task
                WHERE deleted_at IS NULL AND \(Self.taskComplete) AND (
                  completed_day = :day
                  OR (completed_day IS NULL AND repeat_rule IS NULL AND due_day = :day)
                  OR (repeat_rule IS NOT NULL AND due_day IS NOT NULL AND due_day <= :day)
                  OR EXISTS (
                    SELECT 1 FROM task_completion c
                    WHERE c.task_id = task.id AND c.day = :day AND c.completed_at IS NOT NULL
                  )
                )
                """, arguments: ["day": key])
            return try rows.compactMap { row -> TaskOccurrence? in
                let task = try Self.decodeTask(row)
                let completed = try Self.isCompleted(db, task: task, day: day)
                guard try completed || Self.isDue(db, task: task, day: day) else { return nil }
                return TaskOccurrence(task: task, day: day, isCompleted: completed)
            }
            .sorted(by: Self.taskOrder)
        }
    }

    /// 마감이 그날보다 앞서고 아직 끝내지 않은 일. 한 번 하는 일과 끝낸 날 기준 반복이 해당한다.
    /// 기준일에서 세는 반복은 놓친 회차가 지나가므로 넣지 않는다.
    public func overdueTasks(before day: LogicalDay) throws -> [DoloopTask] {
        try dbQueue.read { db in
            try Self.overdue(db, before: day)
        }
    }

    /// 지난 일을 모두 그날로 옮긴다. 되돌리기에 쓰도록 옮기기 전 마감일을 돌려준다.
    @discardableResult
    public func moveOverdue(to day: LogicalDay) throws -> [String: LogicalDay] {
        try write { db, log in
            var previous: [String: LogicalDay] = [:]
            for task in try Self.overdue(db, before: day) {
                previous[task.id] = task.dueDay
                try log.apply(db, .task, id: task.id, fields: ["due_day": day.description.databaseValue])
            }
            return previous
        }
    }

    /// 여러 일의 마감일을 한 번에 바꾼다. `moveOverdue`를 되돌릴 때 쓴다.
    public func setDueDays(_ days: [String: LogicalDay]) throws {
        try write { db, log in
            for (id, day) in days.sorted(by: { $0.key < $1.key }) {
                _ = try activeTask(db, id: id)
                try log.apply(db, .task, id: id, fields: ["due_day": day.description.databaseValue])
            }
        }
    }

    private static func overdue(_ db: Database, before day: LogicalDay) throws -> [DoloopTask] {
        let rows = try Row.fetchAll(db, sql: """
            SELECT * FROM task
            WHERE deleted_at IS NULL AND \(Self.notDone)
              AND due_day IS NOT NULL AND due_day < ? AND \(Self.taskComplete)
            """, arguments: [day.description])
        return try rows.map(Self.decodeTask)
            .filter { task in
                guard let rule = task.repeatRule else { return true }
                guard rule.countsFromCompletion, let due = task.dueDay else { return false }
                // 완료 행만 본다. 예전 버전 기기가 반복을 한 번 하는 일로 보고 적은 `completed_day`는 마감일을 옮기지 않으므로,
                // 그것을 완료로 치면 이 반복이 다시는 나오지 않는다. 지난 일에 남겨 이 기기에서 끝내면 다음 마감일로 넘어간다.
                return try !hasCompletionRow(db, taskID: task.id, day: due)
                    && rule.isWithinLimit(due, anchor: due, completions: completionCount(db, taskID: task.id))
            }
            .sorted {
                ($0.dueDay!, $0.schedule.sortPosition, $0.createdAt, $0.id) < ($1.dueDay!, $1.schedule.sortPosition, $1.createdAt, $1.id)
            }
    }

    /// 날짜가 없고 아직 끝내지 않은 일.
    public func undatedTasks() throws -> [DoloopTask] {
        try dbQueue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT * FROM task
                WHERE deleted_at IS NULL AND due_day IS NULL AND \(Self.notDone) AND \(Self.topLevel) AND \(Self.taskComplete)
                """)
            return try rows.map(Self.decodeTask).sorted {
                ($0.schedule.sortPosition, $0.createdAt, $0.id) < ($1.schedule.sortPosition, $1.createdAt, $1.id)
            }
        }
    }

    /// 목록 안의 남은 상위 할 일. `listID`가 `nil`이면 수집함이다. 반복하는 일은 늘 남은 일이다.
    public func openTasks(inList listID: String?) throws -> [DoloopTask] {
        try dbQueue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT * FROM task
                WHERE deleted_at IS NULL AND \(Self.notDone) AND \(Self.topLevel)
                  AND \(listID == nil ? Self.inInbox : "list_id = ?") AND \(Self.taskComplete)
                """, arguments: listID.map { [$0] } ?? [])
            return try rows.map(Self.decodeTask).sorted(by: Self.listOrder)
        }
    }

    /// 태그가 붙은 남은 할 일.
    public func openTasks(taggedWith tagID: String) throws -> [DoloopTask] {
        try dbQueue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT task.* FROM task JOIN task_tag ON task_tag.task_id = task.id
                WHERE task_tag.tag_id = ? AND task_tag.removed_at IS NULL
                  AND task.deleted_at IS NULL AND \(Self.notDone) AND \(Self.taskComplete)
                """, arguments: [tagID])
            return try rows.map(Self.decodeTask).sorted(by: Self.listOrder)
        }
    }

    /// 하위 작업. 끝낸 것도 함께 만든 순서로.
    public func subtasks(of parentID: String) throws -> [DoloopTask] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM task WHERE parent_id = ? AND deleted_at IS NULL AND \(Self.taskComplete)
                """, arguments: [parentID]).map(Self.decodeTask).sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        }
    }

    /// 끝낸 일. 한 번 하는 일은 끝낸 날로, 반복하는 일은 회차마다 한 줄씩. 최근 것부터.
    public func completedTasks(limit: Int = 200) throws -> [TaskOccurrence] {
        try dbQueue.read { db in
            let single = try Row.fetchAll(db, sql: """
                SELECT * FROM task WHERE deleted_at IS NULL AND completed_day IS NOT NULL AND repeat_rule IS NULL AND \(Self.taskComplete)
                ORDER BY completed_day DESC LIMIT ?
                """, arguments: [limit]).map { row in
                let task = try Self.decodeTask(row)
                return TaskOccurrence(task: task, day: task.completedDay!, isCompleted: true)
            }
            let repeated = try Row.fetchAll(db, sql: """
                SELECT task.*, task_completion.day AS done_day FROM task_completion
                JOIN task ON task.id = task_completion.task_id
                WHERE task_completion.completed_at IS NOT NULL AND task.deleted_at IS NULL AND \(Self.taskComplete)
                ORDER BY task_completion.day DESC LIMIT ?
                """, arguments: [limit]).map { row in
                TaskOccurrence(task: try Self.decodeTask(row), day: try row.day("done_day"), isCompleted: true)
            }
            return Array((single + repeated).sorted { ($0.day, $0.task.id) > ($1.day, $1.task.id) }.prefix(limit))
        }
    }

    /// 목록마다 남은 상위 할 일 수. 수집함은 `""` 열쇠로 센다.
    public func openTaskCounts() throws -> [String: Int] {
        try dbQueue.read { db in
            var counts: [String: Int] = [:]
            for row in try Row.fetchAll(db, sql: """
                SELECT CASE WHEN \(Self.inInbox) THEN '' ELSE list_id END AS list, COUNT(*) AS count FROM task
                WHERE deleted_at IS NULL AND \(Self.notDone) AND \(Self.topLevel) AND \(Self.taskComplete)
                GROUP BY 1
                """) {
                counts[row["list"]] = row["count"]
            }
            return counts
        }
    }

    /// 한 번 하는 일은 마감 전이어도 끝낼 수 있고, 끝낸 날로 기록한다. 반복하는 일은 그날 예정된 것만 끝낸다.
    public func completeTask(id: String, on day: LogicalDay? = nil) throws {
        let target = day ?? today()
        guard target <= today() else { throw DoloopError.futureDay }
        try write { db, log in
            let task = try activeTask(db, id: id)
            guard task.repeatRule != nil else {
                guard task.completedDay == nil else { return }
                try log.apply(db, .task, id: id, fields: ["completed_day": target.description.databaseValue])
                return
            }
            guard try !Self.isCompleted(db, task: task, day: target) else { return }
            if let rule = task.repeatRule, rule.countsFromCompletion, let due = task.dueDay {
                // 끝낸 날 기준 반복은 남은 한 회차를 늦게 끝내도 되고, 끝낸 날에서 다음 마감일을 센다.
                guard due <= target,
                      rule.isWithinLimit(due, anchor: due, completions: try Self.completionCount(db, taskID: id))
                else { throw DoloopError.notScheduled }
                try log.apply(db, .taskCompletion, id: Self.completionID(taskID: id, day: target), fields: [
                    "task_id": id.databaseValue,
                    "day": target.description.databaseValue,
                    "completed_at": log.now.databaseValue,
                    "prior_due_day": due.description.databaseValue,
                ])
                let done = try Self.completionCount(db, taskID: id)
                if let next = rule.nextDue(afterCompleting: target, completions: done) {
                    try log.apply(db, .task, id: id, fields: ["due_day": next.description.databaseValue])
                } else {
                    // 횟수를 다 채웠다. 마감일을 끝낸 날에 두어 더는 남은 회차가 없게 한다.
                    try log.apply(db, .task, id: id, fields: ["due_day": target.description.databaseValue])
                }
                return
            }
            guard try Self.isDue(db, task: task, day: target) else { throw DoloopError.notScheduled }
            try log.apply(db, .taskCompletion, id: Self.completionID(taskID: id, day: target), fields: [
                "task_id": id.databaseValue,
                "day": target.description.databaseValue,
                "completed_at": log.now.databaseValue,
            ])
        }
    }

    /// 한 번 하는 일은 끝낸 날과 상관없이 되돌린다. 반복하는 일은 그날의 완료만 되돌린다.
    public func reopenTask(id: String, on day: LogicalDay? = nil) throws {
        let target = day ?? today()
        try write { db, log in
            let task = try activeTask(db, id: id)
            if task.repeatRule == nil || task.completedDay == target {
                try log.apply(db, .task, id: id, fields: ["completed_day": .null])
            }
            guard try Self.hasCompletionRow(db, taskID: id, day: target) else { return }
            let completionID = Self.completionID(taskID: id, day: target)
            try log.apply(db, .taskCompletion, id: completionID, fields: [
                "completed_at": .null,
            ])
            // 끝낸 날 기준 반복은 가장 최근 회차를 되돌릴 때만 옮기기 전 마감일로 돌아간다.
            // 그 뒤에 끝낸 회차가 있으면 마감일은 그 회차에서 센 날 그대로 둔다.
            if task.repeatRule?.countsFromCompletion == true,
               let prior = try String.fetchOne(db, sql: "SELECT prior_due_day FROM task_completion WHERE id = ?", arguments: [completionID]),
               try Int.fetchOne(db, sql: """
                   SELECT COUNT(*) FROM task_completion WHERE task_id = ? AND completed_at IS NOT NULL AND day > ?
                   """, arguments: [id, target.description]) == 0 {
                try log.apply(db, .task, id: id, fields: ["due_day": prior.databaseValue])
            }
        }
    }

    private func taskFields(_ draft: TaskDraft) throws -> [String: DatabaseValue] {
        let title = try cleanedTitle(draft.title)
        if let rule = draft.repeatRule {
            guard let anchor = draft.dueDay else { throw DoloopError.repeatNeedsDueDay }
            guard rule.nextOccurrence(onOrAfter: anchor, anchor: anchor) != nil else {
                throw DoloopError.repeatNeverOccurs
            }
        }
        return [
            "title": title.databaseValue,
            "note": draft.note.databaseValue,
            "schedule": draft.schedule.storageValue.databaseValue,
            "due_day": (draft.dueDay?.description).fieldValue,
            "weight": draft.weight.rawValue.databaseValue,
            "repeat_rule": (draft.repeatRule?.storageValue).fieldValue,
            "list_id": draft.listID.fieldValue,
        ]
    }

    func activeTask(_ db: Database, id: String) throws -> DoloopTask {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM task WHERE id = ? AND \(Self.taskComplete)", arguments: [id]) else {
            throw DoloopError.notFound
        }
        let deletedAt: Int64? = row["deleted_at"]
        guard deletedAt == nil else { throw DoloopError.deleted }
        return try Self.decodeTask(row)
    }

    private func fetchTask(_ db: Database, id: String) throws -> DoloopTask {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM task WHERE id = ? AND \(Self.taskComplete)", arguments: [id]) else {
            throw DoloopError.notFound
        }
        return try Self.decodeTask(row)
    }

    /// 다른 기기의 기록이 필드 일부만 도착한 행은 다 올 때까지 없는 것으로 본다.
    /// 상위 할 일이 없거나 지워진 일. 다른 기기가 상위를 지우는 동안 붙인 하위 작업도 잃지 않고 보이게 한다.
    static let topLevel = """
        (task.parent_id IS NULL OR NOT EXISTS (SELECT 1 FROM task p WHERE p.id = task.parent_id AND p.deleted_at IS NULL))
        """

    /// 목록이 없거나 지워진(아직 도착하지 않은) 목록을 가리키는 일. 다른 기기가 목록을 지우는 동안 넣은 일도 수집함에 보인다.
    static let inInbox = """
        (task.list_id IS NULL OR NOT EXISTS (SELECT 1 FROM task_list l WHERE l.id = task.list_id AND l.deleted_at IS NULL AND l.name IS NOT NULL))
        """

    /// 남은 일. 반복하는 일에 붙은 `completed_day`는 무시한다.
    /// 새 반복을 읽지 못한 예전 버전 기기는 반복을 한 번 하는 일로 보고 끝낸 날을 적을 수 있는데, 그 때문에 반복이 사라지면 안 된다.
    static let notDone = "(task.completed_day IS NULL OR task.repeat_rule IS NOT NULL)"

    static let taskComplete =
        "title IS NOT NULL AND note IS NOT NULL AND schedule IS NOT NULL AND weight IS NOT NULL AND created_at IS NOT NULL"

    /// 두 기기가 같은 날 완료해도 한 줄로 합쳐지도록 id를 내용에서 만든다.
    private static func completionID(taskID: String, day: LogicalDay) -> String {
        "\(taskID):\(day)"
    }

    private static func hasCompletionRow(_ db: Database, taskID: String, day: LogicalDay) throws -> Bool {
        try Bool.fetchOne(db, sql: """
            SELECT EXISTS (SELECT 1 FROM task_completion WHERE task_id = ? AND day = ? AND completed_at IS NOT NULL)
            """, arguments: [taskID, day.description]) ?? false
    }

    /// 지운 표시를 남긴 변경의 병합 시각과 기기. 같은 쓰기에서 지운 항목끼리 같다.
    private static func deletionStamp(_ db: Database, id: String) throws -> String? {
        try Row.fetchOne(db, sql: """
            SELECT timestamp, device_id FROM change_log WHERE entity = 'task' AND entity_id = ? AND field = 'deleted_at'
            ORDER BY timestamp DESC, device_id DESC, change_id DESC LIMIT 1
            """, arguments: [id]).map { "\($0["timestamp"] as Int64)/\($0["device_id"] as String)" }
    }

    static func completionCount(_ db: Database, taskID: String) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM task_completion WHERE task_id = ? AND completed_at IS NOT NULL", arguments: [taskID]) ?? 0
    }

    static func isCompleted(_ db: Database, task: DoloopTask, day: LogicalDay) throws -> Bool {
        if task.repeatRule == nil, task.completedDay != nil { return true }
        if task.completedDay == day { return true }
        return try hasCompletionRow(db, taskID: task.id, day: day)
    }

    static func isDue(_ db: Database, task: DoloopTask, day: LogicalDay) throws -> Bool {
        guard let due = task.dueDay else { return false }
        guard let rule = task.repeatRule else { return due == day }
        let others = try Int.fetchOne(db, sql: """
            SELECT COUNT(*) FROM task_completion
            WHERE task_id = ? AND completed_at IS NOT NULL AND day >= ? AND day <= ? AND day <> ?
            """, arguments: [task.id, day.weekStart.description, day.weekStart.adding(days: 6).description, day.description]) ?? 0
        guard rule.occurs(on: day, anchor: due, completedOtherDaysThisWeek: others) else { return false }
        guard rule.limit != nil else { return true }
        let before = try Int.fetchOne(db, sql: """
            SELECT COUNT(*) FROM task_completion WHERE task_id = ? AND completed_at IS NOT NULL AND day < ?
            """, arguments: [task.id, day.description]) ?? 0
        return rule.isWithinLimit(day, anchor: due, completions: before)
    }

    private static func listOrder(_ lhs: DoloopTask, _ rhs: DoloopTask) -> Bool {
        let left = (lhs.dueDay?.description ?? "9999", lhs.schedule.sortPosition, lhs.createdAt, lhs.id)
        let right = (rhs.dueDay?.description ?? "9999", rhs.schedule.sortPosition, rhs.createdAt, rhs.id)
        return left < right
    }

    private static func taskOrder(_ lhs: TaskOccurrence, _ rhs: TaskOccurrence) -> Bool {
        (lhs.task.schedule.sortPosition, lhs.task.createdAt, lhs.task.id)
            < (rhs.task.schedule.sortPosition, rhs.task.createdAt, rhs.task.id)
    }

    static func decodeTask(_ row: Row) throws -> DoloopTask {
        let weightText: String = row["weight"]
        guard let weight = TaskWeight(rawValue: weightText) else {
            throw DoloopError.corruptValue("weight: \(weightText)")
        }
        let dueDay = try row.optionalDay("due_day")
        return DoloopTask(
            id: row["id"],
            listID: row["list_id"],
            parentID: row["parent_id"],
            title: row["title"],
            note: row["note"],
            schedule: try row.schedule(),
            dueDay: dueDay,
            weight: weight,
            // 병합으로 기준일이 사라진 반복은 기준일이 다시 생길 때까지 쉬게 둔다.
            repeatRule: dueDay == nil ? nil : try row.repeatRule(),
            completedDay: try row.optionalDay("completed_day"),
            createdAt: row.date("created_at")
        )
    }
}
