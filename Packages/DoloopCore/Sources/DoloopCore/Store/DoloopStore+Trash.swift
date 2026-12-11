import Foundation
import GRDB

/// 휴지통에 들어가는 것.
public enum TrashKind: String, CaseIterable, Hashable, Sendable {
    case task, routine, list, folder, tag, mode, routineGroup, timeBlock

    var table: String {
        switch self {
        case .task: "task"
        case .routine: "routine"
        case .list: "task_list"
        case .folder: "list_folder"
        case .tag: "tag"
        case .mode: "mode"
        case .routineGroup: "routine_group"
        case .timeBlock: "time_block"
        }
    }

    var entity: ChangeEntity {
        switch self {
        case .task: .task
        case .routine: .routine
        case .list: .taskList
        case .folder: .listFolder
        case .tag: .tag
        case .mode: .mode
        case .routineGroup: .routineGroup
        case .timeBlock: .timeBlock
        }
    }

    /// 이름이 든 열. 습관은 버전에서 읽는다.
    var nameColumn: String? {
        switch self {
        case .task, .routineGroup, .timeBlock: "title"
        case .routine: nil
        case .list, .folder, .tag, .mode: "name"
        }
    }
}

public struct TrashItem: Hashable, Identifiable, Sendable {
    public let kind: TrashKind
    public let entityID: String
    public let title: String
    public let deletedAt: Date

    public var id: String { "\(kind.rawValue):\(entityID)" }

    /// 이때가 지나면 휴지통에서도 사라진다(최종 삭제).
    public var expiresAt: Date { deletedAt.addingTimeInterval(Double(DoloopStore.trashRetentionDays) * 86_400) }
}

/// 휴지통. 지운 것은 30일 동안 되살릴 수 있고, 영구 삭제하거나 30일이 지나면 휴지통에서도 사라진다.
/// 30일은 읽을 때 지운 시각으로 판단한다. 따로 지우는 작업이 없어 두 기기가 같은 결과를 본다.
extension DoloopStore {
    public static let trashRetentionDays = 30

    /// 이 시각(밀리초)보다 먼저 지운 것은 최종 삭제로 본다.
    var trashCutoff: Int64 {
        Int64((clock().timeIntervalSince1970 * 1_000).rounded()) - Int64(Self.trashRetentionDays) * 86_400_000
    }

    /// 휴지통에 있는 것. 최근에 지운 것부터.
    public func trash() throws -> [TrashItem] {
        let cutoff = trashCutoff
        return try dbQueue.read { db in
            var items: [TrashItem] = []
            for kind in TrashKind.allCases {
                items += try Self.trashItems(db, kind: kind, cutoff: cutoff)
            }
            return items.sorted { ($0.deletedAt, $0.id) > ($1.deletedAt, $1.id) }
        }
    }

    private static func trashItems(_ db: Database, kind: TrashKind, cutoff: Int64) throws -> [TrashItem] {
        var sql = "SELECT * FROM \(kind.table) WHERE deleted_at IS NOT NULL AND deleted_at >= ? AND purged_at IS NULL"
        switch kind {
        case .task:
            // 함께 지운 하위 작업은 상위와 같이 오가므로 따로 보이지 않는다.
            sql += " AND \(taskComplete) AND NOT EXISTS (SELECT 1 FROM task p WHERE p.id = task.parent_id AND p.deleted_at IS NOT NULL)"
        case .routine:
            sql += " AND \(routineComplete)"
        default:
            sql += " AND \(kind.nameColumn!) IS NOT NULL"
        }
        return try Row.fetchAll(db, sql: sql, arguments: [cutoff]).map { row in
            let id: String = row["id"]
            let title: String
            if let column = kind.nameColumn {
                title = row[column]
            } else {
                title = try resolvedVersions(db, routineID: id).last?.title ?? "습관"
            }
            return TrashItem(kind: kind, entityID: id, title: title, deletedAt: row.date("deleted_at"))
        }
    }

    /// 휴지통에서 되살린다. 30일이 지났거나 영구 삭제한 것은 되살리지 않는다.
    public func restore(_ kind: TrashKind, id: String) throws {
        let cutoff = trashCutoff
        let isRestorable = try dbQueue.read { db in
            try Int.fetchOne(db, sql: """
                SELECT 1 FROM \(kind.table) WHERE id = ? AND deleted_at IS NOT NULL AND deleted_at >= ? AND purged_at IS NULL
                """, arguments: [id, cutoff]) != nil
        }
        guard isRestorable else { throw DoloopError.notFound }
        switch kind {
        case .task: try restoreTask(id: id)
        case .routine: try restoreRoutine(id: id)
        case .mode: try restoreMode(id: id)
        case .list, .folder, .tag, .routineGroup, .timeBlock:
            try write { db, log in
                // 지운 사이 같은 이름의 태그를 만들었으면 둘로 갈라지지 않게 되살리지 않는다.
                if kind == .tag, try Int.fetchOne(db, sql: """
                    SELECT 1 FROM tag WHERE deleted_at IS NULL AND id <> ? AND name = (SELECT name FROM tag WHERE id = ?)
                    """, arguments: [id, id]) != nil {
                    throw DoloopError.nameTaken
                }
                try log.apply(db, kind.entity, id: id, fields: ["deleted_at": .null, "purged_at": .null])
            }
        }
    }

    /// 지운 모드를 되살린다. 오늘부터 이 모드를 예약한 날은 다시 이 모드가 된다.
    /// 휴지통에 있던 지난 날들은 기본 모드였으므로 그 예약을 지워 지난 날의 예정 습관을 바꾸지 않는다.
    func restoreMode(id: String) throws {
        let today = today()
        try write { db, log in
            guard let row = try Row.fetchOne(db, sql: "SELECT finish_day, deleted_at FROM mode WHERE id = ?", arguments: [id]) else {
                throw DoloopError.notFound
            }
            let deletedAt: Int64? = row["deleted_at"]
            guard deletedAt != nil else { return }
            if let finish = try row.optionalDay("finish_day"), finish.adding(days: 1) <= today.adding(days: -1) {
                for day in try String.fetchAll(db, sql: """
                    SELECT id FROM mode_schedule WHERE mode_id = ? AND id > ? AND id < ?
                    """, arguments: [id, finish.description, today.description]) {
                    try log.apply(db, .modeSchedule, id: day, fields: ["mode_id": "".databaseValue])
                }
            }
            try log.apply(db, .mode, id: id, fields: ["finish_day": .null, "deleted_at": .null, "purged_at": .null])
        }
    }

    /// 영구 삭제. 휴지통에서도 빼고, 변경 기록은 남긴다. 실행 취소는 `unpurge`로 한다.
    public func purge(_ kind: TrashKind, id: String) throws {
        try write { db, log in try Self.purge(db, log, kind: kind, id: id) }
    }

    private static func purge(_ db: Database, _ log: ChangeWriter, kind: TrashKind, id: String) throws {
        guard try Int64.fetchOne(db, sql: "SELECT deleted_at FROM \(kind.table) WHERE id = ?", arguments: [id]) != nil else { return }
        if kind == .task { return try purgeTask(db, log, id: id) }
        try log.apply(db, kind.entity, id: id, fields: ["purged_at": log.now.databaseValue])
    }

    /// 영구 삭제를 되돌려 휴지통으로 돌려놓는다. 실행 취소에 쓴다.
    public func unpurge(_ kind: TrashKind, id: String) throws {
        try write { db, log in
            let stamp = try Int64.fetchOne(db, sql: "SELECT purged_at FROM \(kind.table) WHERE id = ?", arguments: [id])
            guard let stamp else { return }
            try log.apply(db, kind.entity, id: id, fields: ["purged_at": .null])
            if kind == .task {
                // 함께 영구 삭제한 하위 작업도 휴지통으로 돌린다.
                for child in try String.fetchAll(db, sql: "SELECT id FROM task WHERE parent_id = ? AND purged_at = ?", arguments: [id, stamp]) {
                    try log.apply(db, .task, id: child, fields: ["purged_at": .null])
                }
            }
        }
    }

    /// 휴지통을 비운다. 한 번에 모두 비우거나 하나도 비우지 않는다. 실행 취소할 수 있도록 비운 것을 돌려준다.
    @discardableResult
    public func emptyTrash() throws -> [TrashItem] {
        let cutoff = trashCutoff
        return try write { db, log in
            var items: [TrashItem] = []
            for kind in TrashKind.allCases { items += try Self.trashItems(db, kind: kind, cutoff: cutoff) }
            for item in items { try Self.purge(db, log, kind: item.kind, id: item.entityID) }
            return items
        }
    }
}
