import Foundation
import GRDB

/// 목록·폴더·태그·체크 항목·알림. 모두 변경 기록으로 다른 기기와 합친다.
extension DoloopStore {
    // MARK: 폴더

    public func folders() throws -> [ListFolder] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM list_folder WHERE deleted_at IS NULL AND name IS NOT NULL ORDER BY COALESCE(sort_order, 0), id
                """).map { row in
                ListFolder(id: row["id"], name: row["name"], sortOrder: row["sort_order"] ?? 0)
            }
        }
    }

    @discardableResult
    public func createFolder(name: String) throws -> ListFolder {
        let name = try cleanedTitle(name)
        let id = newID()
        return try write { db, log in
            let order = try Self.nextOrder(db, table: "list_folder")
            try log.apply(db, .listFolder, id: id, fields: [
                "name": name.databaseValue, "sort_order": order.databaseValue, "deleted_at": .null,
            ])
            return ListFolder(id: id, name: name, sortOrder: order)
        }
    }

    public func renameFolder(id: String, to name: String) throws {
        let name = try cleanedTitle(name)
        try write { db, log in
            try Self.requireActive(db, table: "list_folder", id: id)
            try log.apply(db, .listFolder, id: id, fields: ["name": name.databaseValue])
        }
    }

    /// 폴더를 지우면 안의 목록은 폴더 밖에 보인다. 목록은 폴더를 기억해서, 휴지통에서 폴더를 되살리면 다시 폴더 안으로 들어간다.
    public func deleteFolder(id: String) throws {
        try write { db, log in
            try Self.requireActive(db, table: "list_folder", id: id)
            try log.apply(db, .listFolder, id: id, fields: ["deleted_at": log.now.databaseValue, "purged_at": .null])
        }
    }

    // MARK: 목록

    public func lists() throws -> [TaskList] {
        try dbQueue.read { db in
            let lists = try Row.fetchAll(db, sql: """
                SELECT * FROM task_list WHERE deleted_at IS NULL AND name IS NOT NULL ORDER BY COALESCE(sort_order, 0), id
                """).map { row in
                TaskList(id: row["id"], name: row["name"], folderID: row["folder_id"], sortOrder: row["sort_order"] ?? 0, color: row["color"])
            }
            // 다른 기기가 지운 폴더로 옮긴 목록은 폴더 밖에 보인다.
            let folders = Set(try String.fetchAll(db, sql: "SELECT id FROM list_folder WHERE deleted_at IS NULL AND name IS NOT NULL"))
            return lists.map { list in
                var list = list
                if let folder = list.folderID, !folders.contains(folder) { list.folderID = nil }
                return list
            }
        }
    }

    @discardableResult
    public func createList(name: String, folderID: String? = nil) throws -> TaskList {
        let name = try cleanedTitle(name)
        let id = newID()
        return try write { db, log in
            if let folderID { try Self.requireActive(db, table: "list_folder", id: folderID) }
            let order = try Self.nextOrder(db, table: "task_list")
            let color = try Self.nextColor(db, table: "task_list")
            try log.apply(db, .taskList, id: id, fields: [
                "name": name.databaseValue,
                "folder_id": folderID.fieldValue,
                "sort_order": order.databaseValue,
                "color": color.databaseValue,
                "deleted_at": .null,
            ])
            return TaskList(id: id, name: name, folderID: folderID, sortOrder: order, color: color)
        }
    }

    public func renameList(id: String, to name: String) throws {
        let name = try cleanedTitle(name)
        try write { db, log in
            try Self.requireActive(db, table: "task_list", id: id)
            try log.apply(db, .taskList, id: id, fields: ["name": name.databaseValue])
        }
    }

    public func setListColor(id: String, to color: Int?) throws {
        try setColor(.taskList, id: id, to: color)
    }

    func setColor(_ entity: ChangeEntity, id: String, to color: Int?) throws {
        if let color, !(1...LabelColor.count).contains(color) { throw DoloopError.invalidCount }
        try write { db, log in
            try Self.requireActive(db, table: entity.rawValue, id: id)
            try log.apply(db, entity, id: id, fields: ["color": color.fieldValue])
        }
    }

    /// 새 목록·묶음의 색. 가장 적게 쓴 색 중 앞 번호다.
    static func nextColor(_ db: Database, table: String) throws -> Int {
        let used = try Int.fetchAll(db, sql: "SELECT color FROM \(table) WHERE deleted_at IS NULL AND color IS NOT NULL")
        return (1...LabelColor.count).min { a, b in
            (used.filter { $0 == a }.count, a) < (used.filter { $0 == b }.count, b)
        } ?? 1
    }

    /// 목록을 폴더에 넣거나(`nil`이면 꺼내거나) 순서를 바꾼다. `before`를 주면 그 목록 바로 앞에 놓는다.
    public func moveList(id: String, toFolder folderID: String?, before: String? = nil) throws {
        try write { db, log in
            try Self.requireActive(db, table: "task_list", id: id)
            if let folderID { try Self.requireActive(db, table: "list_folder", id: folderID) }
            var fields: [String: DatabaseValue] = ["folder_id": folderID.fieldValue]
            if let before, before != id {
                let orders = try Row.fetchAll(db, sql: """
                    SELECT id, COALESCE(sort_order, 0) AS sort_order FROM task_list WHERE deleted_at IS NULL ORDER BY sort_order, id
                    """).map { (id: $0["id"] as String, order: $0["sort_order"] as Double) }
                if let index = orders.firstIndex(where: { $0.id == before }) {
                    let after = orders[index].order
                    let previous = index > 0 ? orders[index - 1].order : after - 2
                    fields["sort_order"] = ((previous + after) / 2).databaseValue
                }
            }
            try log.apply(db, .taskList, id: id, fields: fields)
        }
    }

    /// 목록을 지우면 안의 할 일은 수집함에 보인다. 할 일은 목록을 기억해서, 휴지통에서 목록을 되살리면 다시 목록으로 돌아간다.
    public func deleteList(id: String) throws {
        try write { db, log in
            try Self.requireActive(db, table: "task_list", id: id)
            try log.apply(db, .taskList, id: id, fields: ["deleted_at": log.now.databaseValue, "purged_at": .null])
        }
    }

    // MARK: 태그

    public func tags() throws -> [Tag] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM tag WHERE deleted_at IS NULL AND name IS NOT NULL ORDER BY name, id
                """).map { Tag(id: $0["id"], name: $0["name"]) }
        }
    }

    /// 같은 이름의 태그가 있으면 그것을 돌려준다.
    @discardableResult
    public func createTag(name: String) throws -> Tag {
        let name = try cleanedTitle(name).replacingOccurrences(of: "#", with: "")
        guard !name.isEmpty else { throw DoloopError.emptyTitle }
        return try write { db, log in
            if let existing = try String.fetchOne(db, sql: "SELECT id FROM tag WHERE deleted_at IS NULL AND name = ?", arguments: [name]) {
                return Tag(id: existing, name: name)
            }
            let id = newID()
            try log.apply(db, .tag, id: id, fields: ["name": name.databaseValue, "deleted_at": .null])
            return Tag(id: id, name: name)
        }
    }

    public func renameTag(id: String, to name: String) throws {
        let name = try cleanedTitle(name)
        try write { db, log in
            try Self.requireActive(db, table: "tag", id: id)
            try log.apply(db, .tag, id: id, fields: ["name": name.databaseValue])
        }
    }

    public func deleteTag(id: String) throws {
        try write { db, log in
            try Self.requireActive(db, table: "tag", id: id)
            try log.apply(db, .tag, id: id, fields: ["deleted_at": log.now.databaseValue, "purged_at": .null])
        }
    }

    /// 할 일의 태그를 이 목록으로 맞춘다. 빠진 태그는 떼고 새 태그는 붙인다.
    public func setTags(_ tagIDs: Set<String>, forTask taskID: String) throws {
        try write { db, log in
            _ = try activeTask(db, id: taskID)
            let current = Set(try String.fetchAll(db, sql: """
                SELECT tag_id FROM task_tag WHERE task_id = ? AND removed_at IS NULL AND tag_id IS NOT NULL
                """, arguments: [taskID]))
            for tag in tagIDs.subtracting(current).sorted() {
                try Self.requireActive(db, table: "tag", id: tag)
                try log.apply(db, .taskTag, id: "\(taskID):\(tag)", fields: [
                    "task_id": taskID.databaseValue, "tag_id": tag.databaseValue, "removed_at": .null,
                ])
            }
            for tag in current.subtracting(tagIDs).sorted() {
                try log.apply(db, .taskTag, id: "\(taskID):\(tag)", fields: ["removed_at": log.now.databaseValue])
            }
        }
    }

    /// 할 일마다 붙은 태그 id. 지운 태그는 뺀다.
    public func tagIDs(forTasks taskIDs: [String]) throws -> [String: [String]] {
        guard !taskIDs.isEmpty else { return [:] }
        return try dbQueue.read { db in
            var result: [String: [String]] = [:]
            let marks = Array(repeating: "?", count: taskIDs.count).joined(separator: ", ")
            for row in try Row.fetchAll(db, sql: """
                SELECT task_tag.task_id, task_tag.tag_id FROM task_tag JOIN tag ON tag.id = task_tag.tag_id
                WHERE task_tag.removed_at IS NULL AND tag.deleted_at IS NULL AND tag.name IS NOT NULL
                  AND task_tag.task_id IN (\(marks))
                ORDER BY tag.name
                """, arguments: StatementArguments(taskIDs)) {
                result[row["task_id"], default: []].append(row["tag_id"])
            }
            return result
        }
    }

    // MARK: 체크 항목

    public func checklist(ofTask taskID: String) throws -> [ChecklistItem] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM checklist_item
                WHERE task_id = ? AND deleted_at IS NULL AND title IS NOT NULL AND done IS NOT NULL
                ORDER BY COALESCE(sort_order, 0), id
                """, arguments: [taskID]).map { row in
                ChecklistItem(id: row["id"], taskID: row["task_id"], title: row["title"], isDone: row["done"], sortOrder: row["sort_order"] ?? 0)
            }
        }
    }

    @discardableResult
    public func addChecklistItem(_ title: String, toTask taskID: String) throws -> ChecklistItem {
        let title = try cleanedTitle(title)
        let id = newID()
        return try write { db, log in
            _ = try activeTask(db, id: taskID)
            let order = (try Double.fetchOne(db, sql: """
                SELECT MAX(sort_order) FROM checklist_item WHERE task_id = ? AND deleted_at IS NULL
                """, arguments: [taskID]) ?? 0) + 1
            try log.apply(db, .checklistItem, id: id, fields: [
                "task_id": taskID.databaseValue,
                "title": title.databaseValue,
                "done": false.databaseValue,
                "sort_order": order.databaseValue,
                "deleted_at": .null,
            ])
            return ChecklistItem(id: id, taskID: taskID, title: title, isDone: false, sortOrder: order)
        }
    }

    public func updateChecklistItem(id: String, title: String? = nil, isDone: Bool? = nil) throws {
        var fields: [String: DatabaseValue] = [:]
        if let title { fields["title"] = try cleanedTitle(title).databaseValue }
        if let isDone { fields["done"] = isDone.databaseValue }
        try write { db, log in
            try Self.requireActive(db, table: "checklist_item", id: id)
            try log.apply(db, .checklistItem, id: id, fields: fields)
        }
    }

    public func deleteChecklistItem(id: String) throws {
        try write { db, log in
            try Self.requireActive(db, table: "checklist_item", id: id)
            try log.apply(db, .checklistItem, id: id, fields: ["deleted_at": log.now.databaseValue])
        }
    }

    /// 지운 체크 항목을 되살린다. 실행 취소에 쓴다.
    public func restoreChecklistItem(id: String) throws {
        try write { db, log in
            try log.apply(db, .checklistItem, id: id, fields: ["deleted_at": .null])
        }
    }

    // MARK: 알림

    public func reminders(ofTask taskID: String) throws -> [Reminder] {
        try dbQueue.read { db in
            try Self.reminders(db, ownerIDs: [taskID])[taskID] ?? []
        }
    }

    /// 할 일의 알림을 이 목록으로 맞춘다. 같은 규칙은 그대로 두고, 빠진 것은 지우고, 새것은 더한다.
    public func setReminders(_ rules: [ReminderRule], forTask taskID: String) throws {
        try write { db, log in
            _ = try activeTask(db, id: taskID)
            let current = try Self.reminders(db, ownerIDs: [taskID])[taskID] ?? []
            let wanted = Set(rules.map(\.description))
            for reminder in current where !wanted.contains(reminder.rule.description) {
                try log.apply(db, .reminder, id: reminder.id, fields: ["deleted_at": log.now.databaseValue])
            }
            let kept = Set(current.map(\.rule.description))
            for rule in rules where !kept.contains(rule.description) {
                try log.apply(db, .reminder, id: newID(), fields: [
                    "owner_type": ReminderOwner.task.rawValue.databaseValue,
                    "owner_id": taskID.databaseValue,
                    "rule": rule.description.databaseValue,
                    "deleted_at": .null,
                ])
            }
        }
    }

    /// 지금부터 `days`일 안에 울릴 할 일 알림. 끝낸 회차와 지운 일은 빼고, 가까운 것부터 `limit`개.
    public func upcomingReminders(days: Int = 7, limit: Int = 60) throws -> [ScheduledReminder] {
        let now = clock()
        let zone = timeZone()
        let start = today()
        return try dbQueue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT task.* FROM task WHERE deleted_at IS NULL AND \(Self.notDone) AND due_day IS NOT NULL
                  AND \(Self.taskComplete)
                  AND EXISTS (SELECT 1 FROM reminder r WHERE r.owner_id = task.id AND r.deleted_at IS NULL)
                """)
            let tasks = try rows.map(Self.decodeTask)
            let rules = try Self.reminders(db, ownerIDs: tasks.map(\.id))
            var result: [ScheduledReminder] = []
            for task in tasks {
                guard let reminders = rules[task.id], !reminders.isEmpty else { continue }
                // 알림이 며칠 앞서 울릴 수 있으므로 그만큼 뒤의 회차까지 본다.
                let lead = reminders.map { reminder -> Int in
                    if case .onDay(let before, _) = reminder.rule { return before }
                    return 1
                }.max() ?? 0
                for offset in 0...(days + lead) {
                    let day = start.adding(days: offset)
                    guard try Self.isDue(db, task: task, day: day), try !Self.isCompleted(db, task: task, day: day) else { continue }
                    for reminder in reminders {
                        guard let fire = reminder.rule.fireDate(due: day, schedule: task.schedule, timeZone: zone),
                              fire > now, fire <= now.addingTimeInterval(Double(days) * 86_400)
                        else { continue }
                        result.append(ScheduledReminder(id: "\(reminder.id):\(day)", taskID: task.id, title: task.title, day: day, fireDate: fire))
                    }
                }
            }
            return Array(result.sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }.prefix(limit))
        }
    }

    static func reminders(_ db: Database, ownerIDs: [String]) throws -> [String: [Reminder]] {
        guard !ownerIDs.isEmpty else { return [:] }
        let marks = Array(repeating: "?", count: ownerIDs.count).joined(separator: ", ")
        var result: [String: [Reminder]] = [:]
        for row in try Row.fetchAll(db, sql: """
            SELECT * FROM reminder WHERE deleted_at IS NULL AND owner_type IS NOT NULL AND rule IS NOT NULL
              AND owner_id IN (\(marks)) ORDER BY id
            """, arguments: StatementArguments(ownerIDs)) {
            // 이 앱이 모르는 규칙(새 버전에서 온 것)은 건너뛴다.
            guard let owner = ReminderOwner(rawValue: row["owner_type"]), let rule = ReminderRule(row["rule"]) else { continue }
            let reminder = Reminder(id: row["id"], ownerType: owner, ownerID: row["owner_id"], rule: rule)
            result[reminder.ownerID, default: []].append(reminder)
        }
        return result
    }

    // MARK: 공통

    static func requireActive(_ db: Database, table: String, id: String) throws {
        guard let row = try Row.fetchOne(db, sql: "SELECT deleted_at FROM \(table) WHERE id = ?", arguments: [id]) else {
            throw DoloopError.notFound
        }
        let deletedAt: Int64? = row["deleted_at"]
        guard deletedAt == nil else { throw DoloopError.deleted }
    }

    static func nextOrder(_ db: Database, table: String) throws -> Double {
        (try Double.fetchOne(db, sql: "SELECT MAX(sort_order) FROM \(table) WHERE deleted_at IS NULL") ?? 0) + 1
    }
}
