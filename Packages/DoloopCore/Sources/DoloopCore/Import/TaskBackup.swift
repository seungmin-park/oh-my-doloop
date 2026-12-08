import CryptoKit
import Foundation
import GRDB

/// 다른 할 일 앱에서 받은 백업 CSV를 읽는다.
/// 파일 앞에는 날짜·버전·상태 설명 같은 줄이 있고, `Title`과 `List Name`이 든 줄부터 표가 시작한다.
public struct TaskBackup: Sendable {
    public struct Row: Sendable, Hashable {
        public var taskID: String
        public var parentID: String?
        public var folder: String?
        public var list: String?
        public var title: String
        public var tags: [String]
        public var content: String
        public var isChecklist: Bool
        public var dueDate: Date?
        public var startDate: Date?
        public var isAllDay: Bool
        public var timeZone: TimeZone?
        public var reminders: [String]
        public var repeatRule: String?
        public var status: Int
        public var completedTime: Date?
        public var createdTime: Date?
    }

    public let rows: [Row]

    public enum ParseError: Error, Equatable, Sendable {
        /// 표 머리줄을 찾지 못했다. 읽을 수 있는 백업 파일이 아니다.
        case notBackup
    }

    public init(text: String) throws {
        let table = Self.csv(text)
        guard let headerIndex = table.firstIndex(where: { $0.contains("Title") && $0.contains("List Name") }) else {
            throw ParseError.notBackup
        }
        let header = table[headerIndex].map { $0.trimmingCharacters(in: .whitespaces) }
        func column(_ name: String) -> Int? { header.firstIndex(of: name) }
        let columns = (
            folder: column("Folder Name"), list: column("List Name"), title: column("Title"), tags: column("Tags"),
            content: column("Content"), checklist: column("Is Check list"), start: column("Start Date"), due: column("Due Date"),
            reminder: column("Reminder"), repeating: column("Repeat"), status: column("Status"), created: column("Created Time"),
            completed: column("Completed Time"), zone: column("Timezone"), allDay: column("Is All Day"),
            taskID: column("taskId"), parentID: column("parentId")
        )
        var rows: [Row] = []
        var contentIDs: [String: Int] = [:]
        for cells in table.dropFirst(headerIndex + 1) {
            func value(_ index: Int?) -> String {
                guard let index, index < cells.count else { return "" }
                return cells[index].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let title = value(columns.title)
            guard !title.isEmpty else { continue }
            let zone = TimeZone(identifier: value(columns.zone))
            var taskID = value(columns.taskID)
            if taskID.isEmpty {
                // id가 없는 옛 백업은 내용으로 id를 만든다. 줄 번호로 만들면 서로 다른 백업끼리 id가 겹친다.
                // 같은 파일에 똑같은 줄이 또 있으면 몇 번째인지 붙인다.
                let key = [value(columns.folder), value(columns.list), title, value(columns.created), value(columns.due), value(columns.content)]
                    .joined(separator: "\u{1F}")
                let digest = SHA256.hash(data: Data(key.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
                let seen = contentIDs[digest, default: 0]
                contentIDs[digest] = seen + 1
                taskID = seen == 0 ? "h\(digest)" : "h\(digest)-\(seen + 1)"
            }
            rows.append(Row(
                taskID: taskID,
                parentID: value(columns.parentID).nilIfEmpty,
                folder: value(columns.folder).nilIfEmpty,
                list: value(columns.list).nilIfEmpty,
                title: title,
                tags: value(columns.tags).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
                content: value(columns.content),
                isChecklist: ["Y", "y", "true", "TRUE"].contains(value(columns.checklist)),
                dueDate: Self.date(value(columns.due)),
                startDate: Self.date(value(columns.start)),
                isAllDay: value(columns.allDay).lowercased() != "false",
                timeZone: zone,
                reminders: value(columns.reminder).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
                repeatRule: value(columns.repeating).nilIfEmpty,
                status: Int(value(columns.status)) ?? 0,
                completedTime: Self.date(value(columns.completed)),
                createdTime: Self.date(value(columns.created))
            ))
        }
        self.rows = rows
    }

    // MARK: 값 읽기

    /// `2024-01-05T15:00:00+0000` 같은 시각.
    static func date(_ text: String) -> Date? {
        guard !text.isEmpty else { return nil }
        for format in ["yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd'T'HH:mm:ss.SSSZ", "yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    /// 따옴표 안의 쉼표·줄바꿈과 `""`를 처리하는 CSV 읽기.
    static func csv(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var iterator = text.unicodeScalars.makeIterator()
        var pending: Unicode.Scalar?
        func next() -> Unicode.Scalar? {
            if let scalar = pending { pending = nil; return scalar }
            return iterator.next()
        }
        while let scalar = next() {
            if quoted {
                if scalar == "\"" {
                    if let following = next() {
                        if following == "\"" { field.unicodeScalars.append("\"") } else { quoted = false; pending = following }
                    } else {
                        quoted = false
                    }
                } else {
                    field.unicodeScalars.append(scalar)
                }
                continue
            }
            switch scalar {
            case "\"": quoted = true
            case ",": row.append(field); field = ""
            case "\r": break
            case "\n": row.append(field); rows.append(row); row = []; field = ""
            case "\u{FEFF}": break
            default: field.unicodeScalars.append(scalar)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}

/// 가져오기 결과.
public struct TaskBackupReport: Equatable, Sendable {
    public var addedTasks = 0
    /// 앞서 가져와서 그대로 둔 할 일.
    public var skippedTasks = 0
    public var addedLists = 0
    public var addedFolders = 0
    /// 이 앱이 따르지 못해 반복 없이 넣은 할 일 제목.
    public var unsupportedRepeats: [String] = []

    public init() {}
}

extension TaskBackup {
    /// 반복 문자열을 이 앱의 규칙으로 바꾼다. 따르지 못하는 규칙은 `nil`.
    /// `RRULE:FREQ=WEEKLY;INTERVAL=1;BYDAY=MO,WE`, `ERULE:NAME=FORGETTINGCURVE;CYCLE=0`, `TT_WORKDAY=...` 따위.
    static func repeatRule(_ text: String, anchor: LogicalDay) -> RepeatRule? {
        var parts: [String: String] = [:]
        for piece in text.replacingOccurrences(of: "RRULE:", with: "").replacingOccurrences(of: "ERULE:", with: "").split(separator: ";") {
            let pair = piece.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 { parts[pair[0].uppercased()] = pair[1] }
        }
        if parts["NAME"]?.uppercased() == "FORGETTINGCURVE" { return try? RepeatRule(.spaced) }
        let interval = Int(parts["INTERVAL"] ?? "1") ?? 1
        let limit = parts["COUNT"].flatMap(Int.init)
        let basis: RepeatRule.Basis = (parts["TT_REPEAT_FROM"] ?? parts["REPEATFROM"]).map { $0.uppercased().contains("COMPLET") } == true ? .completion : .schedule
        let weekdays: [String: Weekday] = ["MO": .monday, "TU": .tuesday, "WE": .wednesday, "TH": .thursday, "FR": .friday, "SA": .saturday, "SU": .sunday]
        let byDay = Set((parts["BYDAY"] ?? "").split(separator: ",").compactMap { weekdays[String($0.suffix(2))] })
        let cadence: RepeatRule.Cadence
        if parts["TT_WORKDAY"] != nil {
            cadence = .workdays
        } else {
            switch parts["FREQ"]?.uppercased() {
            case "DAILY": cadence = .everyDays(interval)
            case "WEEKLY": cadence = .everyWeeks(interval, on: byDay.isEmpty ? [anchor.weekday] : byDay)
            case "MONTHLY":
                // `BYDAY=2SU`(둘째 일요일)처럼 요일로 정하는 달 반복은 따르지 못한다.
                guard parts["BYDAY"] == nil else { return nil }
                cadence = .everyMonths(interval, dayOfMonth: Int(parts["BYMONTHDAY"] ?? "") ?? anchor.day)
            case "YEARLY":
                // 해마다는 12달마다로 바꾼다. 이 앱의 달 반복은 24달까지다.
                guard parts["BYDAY"] == nil, interval <= 2 else { return nil }
                cadence = .everyMonths(12 * interval, dayOfMonth: Int(parts["BYMONTHDAY"] ?? "") ?? anchor.day)
            default: return nil
            }
        }
        return try? RepeatRule(cadence, basis: basis, limit: limit.map { min(max($0, 1), 999) })
    }

    /// `TRIGGER:-PT15M`, `TRIGGER:P0DT9H0M0S`(종일 일의 그날 9시), `TRIGGER:-P1DT15H0M0S`(전날 9시) 따위를 알림 규칙으로 바꾼다.
    static func reminderRule(_ text: String, isAllDay: Bool) -> ReminderRule? {
        var body = text.replacingOccurrences(of: "TRIGGER:", with: "")
        let negative = body.hasPrefix("-")
        body = body.trimmingCharacters(in: CharacterSet(charactersIn: "-+"))
        guard body.hasPrefix("P") else { return nil }
        var seconds = 0
        var number = ""
        var inTime = false
        for character in body.dropFirst() {
            if character.isNumber { number.append(character); continue }
            let value = Int(number) ?? 0
            number = ""
            switch character {
            case "T": inTime = true
            case "W": seconds += value * 7 * 86_400
            case "D": seconds += value * 86_400
            case "H" where inTime: seconds += value * 3_600
            case "M" where inTime: seconds += value * 60
            case "S" where inTime: seconds += value
            default: return nil
            }
        }
        let offset = negative ? -seconds : seconds
        if isAllDay {
            // 종일 일은 그날 0시에서 센다. 0시보다 앞이면 며칠 전의 그 시각이다.
            let daysBefore = offset >= 0 ? 0 : Int((Double(-offset) / 86_400).rounded(.up))
            let clock = offset + daysBefore * 86_400
            guard let time = WallTime(hour: clock / 3_600 % 24, minute: clock % 3_600 / 60) else { return nil }
            return .onDay(daysBefore: daysBefore, at: time)
        }
        guard offset <= 0 else { return nil }
        return .beforeStart(minutes: -offset / 60)
    }
}

extension DoloopStore {
    /// 할 일 백업을 넣는다. 폴더·목록·태그는 이름이 같은 것을 쓰고 없으면 만든다.
    /// 할 일 id는 백업의 id에서, 목록·폴더·태그 id는 이름에서 만들어 같은 백업을 다시 가져오거나 두 기기에서 가져와도 겹치지 않는다.
    /// 가져온 값은 아주 이른 병합 시각으로 적어서, 어느 기기에서 한 것이든 나중에 고친 내용이 늘 이긴다.
    public func importTaskBackup(_ backup: TaskBackup) throws -> TaskBackupReport {
        let zone = timeZone()
        return try write { db, current in
            let log = current.backdated(to: Self.importStamp)
            var report = TaskBackupReport()
            var folders = Dictionary(try Row.fetchAll(db, sql: "SELECT id, name FROM list_folder WHERE deleted_at IS NULL AND name IS NOT NULL")
                .map { ($0["name"] as String, $0["id"] as String) }, uniquingKeysWith: { first, _ in first })
            var lists = Dictionary(try Row.fetchAll(db, sql: "SELECT id, name FROM task_list WHERE deleted_at IS NULL AND name IS NOT NULL")
                .map { ($0["name"] as String, $0["id"] as String) }, uniquingKeysWith: { first, _ in first })
            var tags = Dictionary(try Row.fetchAll(db, sql: "SELECT id, name FROM tag WHERE deleted_at IS NULL AND name IS NOT NULL")
                .map { ($0["name"] as String, $0["id"] as String) }, uniquingKeysWith: { first, _ in first })
            var order = (try Double.fetchOne(db, sql: "SELECT MAX(sort_order) FROM task_list") ?? 0) + 1

            func folderID(_ name: String) throws -> String {
                if let id = folders[name] { return id }
                let id = "imported-folder:\(name)"
                // 앞서 가져왔다가 지운 폴더면 되살리지 않고(쓰기 경로가 막는다) 새로 만든 것으로 세지 않는다.
                if try !Self.rowExists(db, table: "list_folder", id: id) { report.addedFolders += 1 }
                try log.apply(db, .listFolder, id: id, fields: ["name": name.databaseValue, "sort_order": order.databaseValue, "deleted_at": .null])
                order += 1
                folders[name] = id
                return id
            }
            func listID(_ name: String?, folder: String?) throws -> String? {
                // 백업의 수집함은 이 앱의 수집함이다.
                guard let name, !["Inbox", "inbox", "수집함"].contains(name) else { return nil }
                if let id = lists[name] { return id }
                let id = "imported-list:\(name)"
                if try !Self.rowExists(db, table: "task_list", id: id) { report.addedLists += 1 }
                try log.apply(db, .taskList, id: id, fields: [
                    "name": name.databaseValue,
                    "folder_id": (try folder.map(folderID)).fieldValue,
                    "sort_order": order.databaseValue,
                    "deleted_at": .null,
                ])
                order += 1
                lists[name] = id
                return id
            }

            // 하위 작업은 한 단계만 둔다. 여러 단계면 사슬을 따라 올라가 맨 위 할 일에 붙인다.
            let parents = Dictionary(backup.rows.map { ($0.taskID, $0.parentID) }, uniquingKeysWith: { first, _ in first })
            func root(of id: String?) -> String? {
                guard var current = id, parents[current] != nil else { return nil }
                var seen: Set<String> = [current]
                while let next = parents[current] ?? nil, parents[next] != nil, seen.insert(next).inserted { current = next }
                return current
            }
            // 상위 할 일을 먼저 넣는다. 백업에서는 하위 줄이 상위보다 앞에 올 수 있다.
            let ordered = backup.rows.sorted { (root(of: $0.parentID) == nil ? 0 : 1) < (root(of: $1.parentID) == nil ? 0 : 1) }
            for row in ordered {
                let id = "imported-\(row.taskID)"
                if try Int64.fetchOne(db, sql: "SELECT 1 FROM task WHERE id = ?", arguments: [id]) != nil {
                    report.skippedTasks += 1
                    continue
                }
                let rowZone = row.timeZone ?? zone
                // 종일 일은 마감 날짜를, 시각이 있는 일은 시작 시각을 쓴다. 이 앱의 시각과 알림은 시작에서 센다.
                let moment = row.isAllDay ? (row.dueDate ?? row.startDate) : (row.startDate ?? row.dueDate)
                let due = moment.map { date -> (LogicalDay, Schedule) in
                    if row.isAllDay {
                        var calendar = Calendar(identifier: .gregorian)
                        calendar.timeZone = rowZone
                        let parts = calendar.dateComponents([.year, .month, .day], from: date)
                        return (LogicalDay(year: parts.year!, month: parts.month!, day: parts.day!)!, .none)
                    }
                    var calendar = Calendar(identifier: .gregorian)
                    calendar.timeZone = zone
                    let parts = calendar.dateComponents([.hour, .minute], from: date)
                    return (LogicalDay(date: date, timeZone: zone), .time(WallTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0)!))
                }
                // 끝내거나 보관한 반복은 반복 없이 끝낸 일로 넣는다.
                let finished = row.status != 0
                var rule = finished ? nil : row.repeatRule.flatMap { text in due.flatMap { TaskBackup.repeatRule(text, anchor: $0.0) } }
                if !finished, row.repeatRule != nil, rule == nil { report.unsupportedRepeats.append(row.title) }
                if rule != nil, due == nil { rule = nil }

                let checklist = row.isChecklist ? Self.checklistLines(row.content) : []
                let note = row.isChecklist ? "" : row.content
                let parent = root(of: row.parentID).map { "imported-\($0)" }
                let done = finished
                let completedDay = done ? LogicalDay(date: row.completedTime ?? row.createdTime ?? clock(), timeZone: zone) : nil
                try log.apply(db, .task, id: id, fields: [
                    "title": row.title.databaseValue,
                    "note": note.databaseValue,
                    "schedule": (due?.1 ?? .none).storageValue.databaseValue,
                    "due_day": (due?.0.description).fieldValue,
                    "weight": TaskWeight.light.rawValue.databaseValue,
                    "repeat_rule": (rule?.storageValue).fieldValue,
                    "list_id": (try listID(row.list, folder: row.folder)).fieldValue,
                    "parent_id": parent.fieldValue,
                    "completed_day": (completedDay?.description).fieldValue,
                    "created_at": Int64(((row.createdTime ?? clock()).timeIntervalSince1970 * 1_000).rounded()).databaseValue,
                    "deleted_at": .null,
                ])
                for (index, item) in checklist.enumerated() {
                    try log.apply(db, .checklistItem, id: "\(id)-c\(index)", fields: [
                        "task_id": id.databaseValue,
                        "title": item.title.databaseValue,
                        "done": item.done.databaseValue,
                        "sort_order": Double(index + 1).databaseValue,
                        "deleted_at": .null,
                    ])
                }
                for name in row.tags {
                    let tag: String
                    if let existing = tags[name] {
                        tag = existing
                    } else {
                        tag = "imported-tag:\(name)"
                        try log.apply(db, .tag, id: tag, fields: ["name": name.databaseValue, "deleted_at": .null])
                        tags[name] = tag
                    }
                    try log.apply(db, .taskTag, id: "\(id):\(tag)", fields: [
                        "task_id": id.databaseValue, "tag_id": tag.databaseValue, "removed_at": .null,
                    ])
                }
                if due != nil {
                    let rules = row.reminders.compactMap { TaskBackup.reminderRule($0, isAllDay: row.isAllDay) }
                    for (index, reminder) in Set(rules.map(\.description)).sorted().enumerated() {
                        try log.apply(db, .reminder, id: "\(id)-r\(index)", fields: [
                            "owner_type": ReminderOwner.task.rawValue.databaseValue,
                            "owner_id": id.databaseValue,
                            "rule": reminder.databaseValue,
                            "deleted_at": .null,
                        ])
                    }
                }
                report.addedTasks += 1
            }
            return report
        }
    }

    private static func rowExists(_ db: Database, table: String, id: String) throws -> Bool {
        try Int64.fetchOne(db, sql: "SELECT 1 FROM \(table) WHERE id = ?", arguments: [id]) != nil
    }

    /// 가져온 기록의 병합 시각. 사람이 고친 기록은 늘 이보다 나중이다.
    static let importStamp: Int64 = 1

    /// 체크 목록 내용의 줄마다 `▫`(안 함)이나 `▪`(함)이 붙는다. 표시가 없는 줄도 안 한 항목으로 넣는다.
    static func checklistLines(_ content: String) -> [(title: String, done: Bool)] {
        content.split(whereSeparator: \.isNewline).compactMap { line in
            var text = line.trimmingCharacters(in: .whitespaces)
            var done = false
            if text.hasPrefix("▪") || text.hasPrefix("✓") || text.hasPrefix("☑") {
                done = true
                text = String(text.dropFirst())
            } else if text.hasPrefix("▫") || text.hasPrefix("☐") {
                text = String(text.dropFirst())
            }
            text = text.trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : (text, done)
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
