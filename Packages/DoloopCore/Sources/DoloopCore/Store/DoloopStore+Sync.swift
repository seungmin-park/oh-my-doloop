import Foundation
import GRDB

/// 다른 기기로 보낼 이 기기의 기록 묶음.
public struct OutgoingChanges: Sendable {
    public let entries: [ChangeEntry]
    /// 이 묶음의 마지막 기록 번호. 보낸 뒤 `markSent(through:)`에 넘긴다.
    public let lastSeq: Int64
    public let firstSeq: Int64
}

extension DoloopStore {
    public var deviceIdentifier: String { deviceID }

    /// 아직 보내지 않은, 이 기기에서 생긴 기록.
    /// 다른 기기에서 받은 기록은 평소엔 다시 보내지 않지만, `resetSent()` 뒤에는 그때까지 받은 기록도 함께 보낸다.
    public func unsentChanges(limit: Int = 5_000) throws -> OutgoingChanges? {
        try dbQueue.read { db in
            let sent = try Int64.fetchOne(db, sql: "SELECT value FROM sync_state WHERE key = 'sent_seq'") ?? 0
            let resendThrough = try Int64.fetchOne(db, sql: "SELECT value FROM sync_state WHERE key = 'resend_through'") ?? 0
            let rows = try Row.fetchAll(db, sql: """
                SELECT * FROM change_log WHERE seq > ? AND (device_id = ? OR seq <= ?) ORDER BY seq LIMIT ?
                """, arguments: [sent, deviceID, resendThrough, limit])
            guard let first = rows.first, let last = rows.last else { return nil }
            return OutgoingChanges(entries: try rows.map(Self.decodeChange), lastSeq: last["seq"], firstSeq: first["seq"])
        }
    }

    /// 묶음을 보냈다고 표시한다. 같은 기록을 다시 보내지 않는다. 마지막 묶음 이름은 폴더가 바뀌었는지 알아보는 데 쓴다.
    public func markSent(through seq: Int64, batchName: String) throws {
        try dbQueue.write { db in
            try db.execute(sql: """
                INSERT INTO sync_state (key, value) VALUES ('sent_seq', ?)
                ON CONFLICT(key) DO UPDATE SET value = MAX(value, excluded.value)
                """, arguments: [seq])
            try db.execute(sql: """
                INSERT INTO sync_state (key, value) VALUES ('last_sent_name', ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value
                """, arguments: [batchName])
        }
    }

    /// 마지막으로 보낸 묶음 이름. 보낸 적이 없으면 `nil`.
    public func lastSentBatchName() throws -> String? {
        try dbQueue.read { db in
            try String.fetchOne(db, sql: "SELECT value FROM sync_state WHERE key = 'last_sent_name'")
        }
    }

    /// 보낸 표시를 지워 이 기기가 가진 기록을 처음부터 다시 보내게 한다. 동기화 폴더가 바뀌거나 비었을 때 쓴다.
    /// 다른 기기에서 받은 기록도 함께 보낸다. 그 기기가 새 폴더를 쓰지 않으면(다시 설치해 id가 바뀐 경우 등) 아무도 보내지 않기 때문이다.
    /// 받는 쪽은 기록 id로 중복을 거르므로 다시 보내도 결과가 같다.
    /// 다시 보내는 묶음은 회차를 붙인 새 이름을 써서, 폴더에 남아 있는 예전 묶음과 이름이 겹치지 않게 한다.
    public func resetSent() throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM sync_state WHERE key IN ('sent_seq', 'last_sent_name')")
            try db.execute(sql: """
                INSERT INTO sync_state (key, value) VALUES ('resend_through', (SELECT COALESCE(MAX(seq), 0) FROM change_log))
                ON CONFLICT(key) DO UPDATE SET value = excluded.value
                """)
            try db.execute(sql: """
                INSERT INTO sync_state (key, value) VALUES ('resend_round', 1)
                ON CONFLICT(key) DO UPDATE SET value = value + 1
                """)
        }
    }

    /// `resetSent()`를 부른 횟수. 다시 보내는 묶음 이름에 붙인다.
    public func resendRound() throws -> Int64 {
        try dbQueue.read { db in
            try Int64.fetchOne(db, sql: "SELECT value FROM sync_state WHERE key = 'resend_round'") ?? 0
        }
    }

    /// 마지막으로 받아 넣은 묶음 이름. 받은 적이 없으면 `nil`.
    public func lastReceivedBatchName() throws -> String? {
        try dbQueue.read { db in
            try String.fetchOne(db, sql: "SELECT name FROM sync_batch ORDER BY received_at DESC, rowid DESC LIMIT 1")
        }
    }

    /// 이미 받아 넣은 묶음 이름.
    public func receivedBatchNames() throws -> Set<String> {
        try dbQueue.read { db in
            Set(try String.fetchAll(db, sql: "SELECT name FROM sync_batch"))
        }
    }

    /// 다른 기기의 기록 묶음을 받아 넣는다. 기록은 그대로 덧붙이고, 필드마다 가장 나중 기록이면 표에도 반영한다.
    /// 같은 묶음이나 같은 기록을 다시 넣어도, 순서가 뒤바뀌어 와도 결과가 같다.
    /// - Returns: 새로 들어온 기록 수.
    @discardableResult
    public func importBatch(name: String, entries: [ChangeEntry]) throws -> Int {
        try dbQueue.write { db in
            if try Int64.fetchOne(db, sql: "SELECT 1 FROM sync_batch WHERE name = ?", arguments: [name]) != nil {
                return 0
            }
            var columns: [String: Set<String>] = [:]
            var added = 0
            for entry in entries where entry.deviceID != deviceID {
                if try Int64.fetchOne(db, sql: "SELECT 1 FROM change_log WHERE change_id = ?", arguments: [entry.id]) != nil {
                    continue
                }
                let latest = try Row.fetchOne(db, sql: """
                    SELECT * FROM change_log WHERE entity = ? AND entity_id = ? AND field = ?
                    ORDER BY timestamp DESC, device_id DESC, change_id DESC LIMIT 1
                    """, arguments: [entry.entity, entry.entityID, entry.field])
                let isNewest = try latest.map { FieldMerge.isLater(entry, than: try Self.decodeChange($0)) } ?? true
                let value = entry.value.databaseValue
                try db.execute(sql: """
                    INSERT INTO change_log (change_id, device_id, timestamp, entity, entity_id, field, value)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [entry.id, entry.deviceID, entry.timestamp, entry.entity, entry.entityID, entry.field, value])
                added += 1

                // 이 앱이 모르는 표나 열(새 버전에서 온 기록)은 기록만 남기고 표에는 쓰지 않는다.
                guard isNewest, entry.field != "id", let entity = ChangeEntity(rawValue: entry.entity) else { continue }
                let table = entity.rawValue
                if columns[table] == nil {
                    columns[table] = Set(try db.columns(in: table).map(\.name))
                }
                guard columns[table]?.contains(entry.field) == true,
                      Self.isReadable(table: entity, field: entry.field, value: entry.value)
                else { continue }
                // 이 앱의 제약에 맞지 않는 값(새 버전의 선택지 등)은 기록만 남기고 그 줄만 되돌린다. 묶음 전체를 막지 않는다.
                do {
                    try db.inSavepoint {
                        try db.execute(sql: """
                            INSERT INTO \(table) (id, \(entry.field)) VALUES (?, ?)
                            ON CONFLICT(id) DO UPDATE SET \(entry.field) = excluded.\(entry.field)
                            """, arguments: [entry.entityID, value])
                        return .commit
                    }
                } catch let error as DatabaseError where error.resultCode == .SQLITE_CONSTRAINT {
                    continue
                }
            }
            try db.execute(sql: "INSERT INTO sync_batch (name, received_at) VALUES (?, ?)", arguments: [name, Int64(Date().timeIntervalSince1970 * 1_000)])
            return added
        }
    }

    /// SQL 제약이 다 걸러 주지 못하는 형식 있는 열을 이 앱이 읽을 수 있는지 본다.
    /// 읽지 못할 값을 표에 쓰면 그 표를 읽는 화면 전체가 실패하므로, 그런 값은 기록에만 남긴다.
    static func isReadable(table: ChangeEntity, field: String, value: FieldValue) -> Bool {
        guard case .text(let text) = value else { return true }
        switch (table, field) {
        case (.task, "schedule"), (.routineVersion, "schedule"):
            return Schedule(storageValue: text) != nil
        case (.task, "repeat_rule"), (.timeBlock, "repeat_rule"):
            return RepeatRule(storageValue: text) != nil
        case (.routineVersion, "repeat_plan"):
            return (try? decodeRepeatPlan(text)) != nil
        case (.routineRecord, "outcome"):
            return isReadableOutcome(text)
        case (.reminder, "rule"):
            return ReminderRule(text) != nil
        case (.timeBlock, "start"):
            return WallTime(text) != nil
        case (.routine, "paused"):
            return Routine.decodePaused(text) != nil
        default:
            return true
        }
    }

    static func decodeChange(_ row: Row) throws -> ChangeEntry {
        let value: DatabaseValue = row["value"]
        return ChangeEntry(
            id: row["change_id"],
            deviceID: row["device_id"],
            timestamp: row["timestamp"],
            entity: row["entity"],
            entityID: row["entity_id"],
            field: row["field"],
            value: try FieldValue(value)
        )
    }
}

extension FieldValue {
    var databaseValue: DatabaseValue {
        switch self {
        case .null: .null
        case .integer(let number): number.databaseValue
        case .real(let number): number.databaseValue
        case .text(let text): text.databaseValue
        }
    }
}
