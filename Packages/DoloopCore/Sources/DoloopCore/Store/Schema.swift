import GRDB

/// 변경 기록으로 다시 만들 수 있는 표. 표 이름을 그대로 쓴다.
enum ChangeEntity: String, CaseIterable {
    case task
    case taskCompletion = "task_completion"
    case routine
    case routineVersion = "routine_version"
    case routineRecord = "routine_record"
    case listFolder = "list_folder"
    case taskList = "task_list"
    case tag
    case taskTag = "task_tag"
    case checklistItem = "checklist_item"
    case reminder
    case routineGroup = "routine_group"
    case mode
    case modeSchedule = "mode_schedule"
    case setting
    case timeBlock = "time_block"
    case flight
    case flightLink = "flight_link"
    case flightEvent = "flight_event"
    case dayNote = "day_note"
    case runStep = "run_step"
}

enum Schema {
    /// 기기끼리 기록이 순서 없이 도착해도 합칠 수 있도록 외래 키를 두지 않는다. 참조는 저장소 API가 확인한다.
    /// 같은 까닭으로 `ChangeEntity` 표는 id 밖의 열을 비워 둘 수 있다. 필드 일부만 도착한 행은 읽을 때 건너뛴다.
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.execute(sql: v1)
        }
        migrator.registerMigration("v2-sync") { db in
            try db.execute(sql: v2Sync)
        }
        migrator.registerMigration("v3-tasks") { db in
            try db.execute(sql: v3Tasks)
            // 예전 버전이 받았지만 표나 열이 없어 기록에만 남긴 값을 새 표와 열에 채운다.
            try replayLog(db)
        }
        migrator.registerMigration("v4-routines") { db in
            try db.execute(sql: v4Routines)
            try replayLog(db)
        }
        migrator.registerMigration("v5-trash") { db in
            try db.execute(sql: v5Trash)
            try replayLog(db)
        }
        migrator.registerMigration("v6-calendar") { db in
            try db.execute(sql: v6Calendar)
            try replayLog(db)
        }
        migrator.registerMigration("v7-flight") { db in
            try db.execute(sql: v7Flight)
            try replayLog(db)
        }
        migrator.registerMigration("v8-label-color") { db in
            try db.execute(sql: """
                ALTER TABLE task_list ADD COLUMN color INTEGER;
                ALTER TABLE routine_group ADD COLUMN color INTEGER;
                """)
            try replayLog(db)
        }
        migrator.registerMigration("v9-closing") { db in
            try db.execute(sql: v9Closing)
            try replayLog(db)
        }
        return migrator
    }

    /// 동기화 진행 상태. 이 기기에만 있고 다른 기기로 보내지 않는다.
    private static let v2Sync = """
    CREATE TABLE sync_state (
        key TEXT PRIMARY KEY,
        value ANY
    ) STRICT;
    CREATE TABLE sync_batch (
        name TEXT PRIMARY KEY,
        received_at INTEGER NOT NULL
    ) STRICT;
    """

    /// 변경 기록의 필드마다 가장 나중 값을 표에 다시 쓴다. 표가 기록과 같으면 아무것도 바뀌지 않는다.
    /// 이 앱이 읽지 못하는 값과 제약에 걸리는 값은 받을 때처럼 건너뛴다.
    static func replayLog(_ db: Database) throws {
        let entries = try Row.fetchAll(db, sql: "SELECT * FROM change_log ORDER BY seq").map(DoloopStore.decodeChange)
        let latest = FieldMerge.merge(entries)
        var columns: [String: Set<String>] = [:]
        for (key, entry) in latest.sorted(by: { ($0.key.entity, $0.key.entityID, $0.key.field) < ($1.key.entity, $1.key.entityID, $1.key.field) }) {
            guard key.field != "id", let entity = ChangeEntity(rawValue: key.entity) else { continue }
            let table = entity.rawValue
            if columns[table] == nil {
                // 새 버전의 기기에서 받은 기록은 이 단계에 아직 없는 표를 가리킬 수 있다. 그 표를 만드는 단계에서 다시 채운다.
                columns[table] = try db.tableExists(table) ? Set(db.columns(in: table).map(\.name)) : []
            }
            guard columns[table]?.contains(key.field) == true,
                  DoloopStore.isReadable(table: entity, field: key.field, value: entry.value)
            else { continue }
            do {
                try db.inSavepoint {
                    try db.execute(sql: """
                        INSERT INTO \(table) (id, \(key.field)) VALUES (?, ?)
                        ON CONFLICT(id) DO UPDATE SET \(key.field) = excluded.\(key.field)
                        """, arguments: [key.entityID, entry.value.databaseValue])
                    return .commit
                }
            } catch let error as DatabaseError where error.resultCode == .SQLITE_CONSTRAINT {
                continue
            }
        }
    }

    /// 목록·폴더·태그·체크 항목·알림을 동기화 대상으로 넣는다.
    /// v1의 이 표들은 쓰는 곳이 없어 비어 있으므로, 필드가 하나씩 도착해도 들어가도록 제약을 풀어 다시 만든다.
    private static let v3Tasks = """
    DROP TABLE task_list;
    DROP TABLE tag;
    DROP TABLE checklist_item;
    DROP TABLE reminder;

    CREATE TABLE list_folder (
        id TEXT PRIMARY KEY,
        name TEXT CHECK (name IS NULL OR length(name) > 0),
        sort_order REAL,
        deleted_at INTEGER
    ) STRICT;

    CREATE TABLE task_list (
        id TEXT PRIMARY KEY,
        name TEXT CHECK (name IS NULL OR length(name) > 0),
        folder_id TEXT,
        sort_order REAL,
        deleted_at INTEGER
    ) STRICT;

    CREATE TABLE tag (
        id TEXT PRIMARY KEY,
        name TEXT CHECK (name IS NULL OR length(name) > 0),
        deleted_at INTEGER
    ) STRICT;

    -- 두 기기가 같은 태그를 붙여도 한 줄로 합쳐지도록 id는 `할 일 id:태그 id`다. 떼면 removed_at을 남긴다.
    CREATE TABLE task_tag (
        id TEXT PRIMARY KEY,
        task_id TEXT,
        tag_id TEXT,
        removed_at INTEGER
    ) STRICT;
    CREATE INDEX task_tag_task ON task_tag (task_id);

    CREATE TABLE checklist_item (
        id TEXT PRIMARY KEY,
        task_id TEXT,
        title TEXT CHECK (title IS NULL OR length(title) > 0),
        done INTEGER CHECK (done IS NULL OR done IN (0, 1)),
        sort_order REAL,
        deleted_at INTEGER
    ) STRICT;
    CREATE INDEX checklist_item_task ON checklist_item (task_id);

    CREATE TABLE reminder (
        id TEXT PRIMARY KEY,
        owner_type TEXT CHECK (owner_type IS NULL OR owner_type IN ('task', 'routine')),
        owner_id TEXT,
        rule TEXT,
        deleted_at INTEGER
    ) STRICT;
    CREATE INDEX reminder_owner ON reminder (owner_id);

    -- 휴지통에서 영구 삭제한 일. 변경 기록은 추가만 하므로 행은 남기고 휴지통에서만 뺀다.
    ALTER TABLE task ADD COLUMN purged_at INTEGER;
    CREATE INDEX task_list_id ON task (list_id);
    CREATE INDEX task_parent_id ON task (parent_id);
    -- 끝낸 날 기준 반복을 끝낼 때 옮기기 전의 마감일. 완료를 되돌리면 이 날로 돌아간다.
    ALTER TABLE task_completion ADD COLUMN prior_due_day TEXT CHECK (prior_due_day IS NULL OR prior_due_day GLOB \(dayPattern));
    """

    /// 루틴 묶음·모드·날짜별 모드·설정을 동기화 대상으로 넣는다. v1의 이 표들은 쓰는 곳이 없어 비어 있다.
    private static let v4Routines = """
    DROP TABLE routine_group;
    DROP TABLE mode;
    DROP TABLE mode_schedule;

    CREATE TABLE routine_group (
        id TEXT PRIMARY KEY,
        title TEXT CHECK (title IS NULL OR length(title) > 0),
        sort_order REAL,
        deleted_at INTEGER
    ) STRICT;

    -- 지운 모드는 finish_day까지의 날에는 그대로 적용되어 지난 날의 예정 습관이 바뀌지 않는다.
    CREATE TABLE mode (
        id TEXT PRIMARY KEY,
        name TEXT CHECK (name IS NULL OR length(name) > 0),
        sort_order REAL,
        finish_day TEXT CHECK (finish_day IS NULL OR finish_day GLOB \(dayPattern)),
        deleted_at INTEGER
    ) STRICT;

    -- id는 날짜다. mode_id가 빈 문자열이면 그날은 기본 모드로 돌아간다.
    CREATE TABLE mode_schedule (
        id TEXT PRIMARY KEY CHECK (id GLOB \(dayPattern)),
        mode_id TEXT
    ) STRICT;

    -- 두 기기가 같이 쓰는 설정. id는 설정 이름이다.
    CREATE TABLE setting (
        id TEXT PRIMARY KEY,
        value TEXT
    ) STRICT;

    -- 습관이 나오는 모드. 쉼표로 이은 모드 id이고, 빈 문자열이면 모든 모드에 나온다.
    ALTER TABLE routine_version ADD COLUMN modes TEXT;
    """

    /// 캘린더의 고정 일정(회사, 약속 같은 시간 블록). 빈 시간을 셀 때 뺀다.
    private static let v6Calendar = """
    CREATE TABLE time_block (
        id TEXT PRIMARY KEY,
        title TEXT CHECK (title IS NULL OR length(title) > 0),
        -- 첫 날. 반복하면 반복의 기준일이다.
        day TEXT CHECK (day IS NULL OR day GLOB \(dayPattern)),
        -- 시작 시각 `HH:mm`.
        start TEXT,
        minutes INTEGER CHECK (minutes IS NULL OR (minutes >= 5 AND minutes <= 1440)),
        repeat_rule TEXT,
        deleted_at INTEGER,
        purged_at INTEGER
    ) STRICT;
    """

    /// 습관 시간, 순서대로 실행, 하루 마감. v1의 day_note는 쓰는 곳이 없어 비어 있다.
    private static let v9Closing = """
    DROP TABLE day_note;

    -- id는 날짜다. closed_at이 비면 마치지 않았거나 다시 연 날이다.
    CREATE TABLE day_note (
        id TEXT PRIMARY KEY CHECK (id GLOB \(dayPattern)),
        note TEXT,
        closed_at INTEGER
    ) STRICT;

    -- 순서대로 실행에서 습관을 끝낼 때마다 한 줄. 추가만 하고 고치지 않는다.
    CREATE TABLE run_step (
        id TEXT PRIMARY KEY,
        routine_id TEXT,
        day TEXT CHECK (day IS NULL OR day GLOB \(dayPattern)),
        seconds REAL CHECK (seconds IS NULL OR seconds >= 0),
        finished_at INTEGER
    ) STRICT;
    CREATE INDEX run_step_day ON run_step (day);

    ALTER TABLE routine_version ADD COLUMN minutes INTEGER CHECK (minutes IS NULL OR minutes >= 0);
    """

    /// 비행(집중 기록). v1의 focus_session은 쓰는 곳이 없어 비어 있다.
    private static let v7Flight = """
    DROP TABLE focus_session;

    -- 이륙할 때 정해지고 메모만 고친다. 공항 목록이 바뀌어도 지난 기록이 그대로이도록 거리를 함께 저장한다.
    CREATE TABLE flight (
        id TEXT PRIMARY KEY,
        origin TEXT CHECK (origin IS NULL OR length(origin) > 0),
        destination TEXT CHECK (destination IS NULL OR length(destination) > 0),
        distance_km REAL CHECK (distance_km IS NULL OR distance_km > 0),
        planned_minutes INTEGER CHECK (planned_minutes IS NULL OR planned_minutes > 0),
        -- 이륙한 논리일. 비행은 이 날에 센다.
        day TEXT CHECK (day IS NULL OR day GLOB \(dayPattern)),
        seat TEXT,
        note TEXT
    ) STRICT;

    -- 연결한 할 일·습관. id는 `비행 id:종류:항목 id`다.
    CREATE TABLE flight_link (
        id TEXT PRIMARY KEY,
        flight_id TEXT,
        owner_type TEXT CHECK (owner_type IS NULL OR owner_type IN ('task', 'routine')),
        owner_id TEXT,
        sort_order REAL
    ) STRICT;
    CREATE INDEX flight_link_flight ON flight_link (flight_id);

    -- 비행 사건. 추가만 하고 고치지 않는다. 경과 시간과 거리는 여기서 계산한다.
    CREATE TABLE flight_event (
        id TEXT PRIMARY KEY,
        flight_id TEXT,
        kind TEXT CHECK (kind IS NULL OR kind IN ('takeoff', 'pause', 'resume', 'extend', 'abandon', 'done', 'skipped')),
        at INTEGER,
        -- 연장한 분. 연장이 아니면 0이다.
        minutes INTEGER CHECK (minutes IS NULL OR minutes >= 0)
    ) STRICT;
    CREATE INDEX flight_event_flight ON flight_event (flight_id);
    """

    /// 휴지통. 습관·목록·폴더·태그·모드·루틴 묶음에 영구 삭제 표시를, 습관에 되살리기용 값을 더한다.
    private static let v5Trash = """
    -- 휴지통: 지운 것은 30일 동안 되살릴 수 있고, purged_at이 있거나 30일이 지나면 휴지통에서도 사라진다.
    ALTER TABLE routine ADD COLUMN purged_at INTEGER;
    ALTER TABLE task_list ADD COLUMN purged_at INTEGER;
    ALTER TABLE list_folder ADD COLUMN purged_at INTEGER;
    ALTER TABLE tag ADD COLUMN purged_at INTEGER;
    ALTER TABLE mode ADD COLUMN purged_at INTEGER;
    ALTER TABLE routine_group ADD COLUMN purged_at INTEGER;
    -- 습관을 지우기 전의 끝나는 날. 빈 문자열이면 끝나는 날이 없었다. 되살릴 때 쓴다.
    ALTER TABLE routine ADD COLUMN prior_finish_day TEXT CHECK (prior_finish_day IS NULL OR prior_finish_day = '' OR prior_finish_day GLOB \(dayPattern));
    -- 휴지통에 있던 날들. `시작~끝`을 쉼표로 잇는다. 이 날들은 예정에서 빠져 지난 신호등과 연속 기록이 바뀌지 않는다.
    ALTER TABLE routine ADD COLUMN paused TEXT;
    """

    private static let dayPattern = "'[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'"

    private static let v1 = """
    CREATE TABLE change_log (
        seq INTEGER PRIMARY KEY AUTOINCREMENT,
        change_id TEXT NOT NULL UNIQUE,
        device_id TEXT NOT NULL CHECK (length(device_id) > 0),
        timestamp INTEGER NOT NULL,
        entity TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        field TEXT NOT NULL,
        value ANY
    ) STRICT;
    CREATE INDEX change_log_field ON change_log (entity, entity_id, field, timestamp);
    CREATE INDEX change_log_timestamp ON change_log (timestamp);
    CREATE TRIGGER change_log_no_update BEFORE UPDATE ON change_log
    BEGIN SELECT RAISE(ABORT, 'change_log is append-only'); END;
    CREATE TRIGGER change_log_no_delete BEFORE DELETE ON change_log
    BEGIN SELECT RAISE(ABORT, 'change_log is append-only'); END;

    CREATE TABLE task_list (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        color TEXT,
        folder_id TEXT,
        view_mode TEXT NOT NULL DEFAULT 'list',
        sort_order REAL NOT NULL DEFAULT 0,
        deleted_at INTEGER
    ) STRICT;

    CREATE TABLE tag (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        color TEXT,
        parent_id TEXT,
        deleted_at INTEGER
    ) STRICT;

    CREATE TABLE task (
        id TEXT PRIMARY KEY,
        list_id TEXT,
        parent_id TEXT,
        title TEXT CHECK (title IS NULL OR length(title) > 0),
        note TEXT,
        schedule TEXT,
        due_day TEXT CHECK (due_day IS NULL OR due_day GLOB \(dayPattern)),
        weight TEXT CHECK (weight IS NULL OR weight IN ('heavy', 'light')),
        repeat_rule TEXT,
        completed_day TEXT CHECK (completed_day IS NULL OR completed_day GLOB \(dayPattern)),
        created_at INTEGER,
        deleted_at INTEGER
    ) STRICT;
    CREATE INDEX task_due_day ON task (due_day);

    CREATE TABLE task_completion (
        id TEXT PRIMARY KEY,
        task_id TEXT,
        day TEXT CHECK (day IS NULL OR day GLOB \(dayPattern)),
        completed_at INTEGER,
        UNIQUE (task_id, day)
    ) STRICT;

    CREATE TABLE checklist_item (
        id TEXT PRIMARY KEY,
        task_id TEXT NOT NULL,
        title TEXT NOT NULL,
        done INTEGER NOT NULL DEFAULT 0 CHECK (done IN (0, 1)),
        sort_order REAL NOT NULL DEFAULT 0,
        deleted_at INTEGER
    ) STRICT;

    CREATE TABLE reminder (
        id TEXT PRIMARY KEY,
        owner_type TEXT NOT NULL CHECK (owner_type IN ('task', 'routine')),
        owner_id TEXT NOT NULL,
        rule TEXT NOT NULL,
        deleted_at INTEGER
    ) STRICT;

    CREATE TABLE routine (
        id TEXT PRIMARY KEY,
        start_day TEXT CHECK (start_day IS NULL OR start_day GLOB \(dayPattern)),
        finish_day TEXT CHECK (finish_day IS NULL OR finish_day GLOB \(dayPattern)),
        archived_at INTEGER,
        created_at INTEGER,
        deleted_at INTEGER
    ) STRICT;

    CREATE TABLE routine_version (
        id TEXT PRIMARY KEY,
        routine_id TEXT,
        valid_after TEXT CHECK (valid_after IS NULL OR valid_after GLOB \(dayPattern)),
        -- 바꾼 필드만 저장한다. NULL은 앞 버전의 값을 그대로 쓴다는 뜻이다.
        title TEXT CHECK (title IS NULL OR length(title) > 0),
        cue TEXT,
        group_id TEXT,
        schedule TEXT,
        -- 반복 규칙과 기준일이 따로 합쳐져 어긋나지 않도록 `기준일|규칙`으로 묶는다.
        repeat_plan TEXT,
        max_count_per_day INTEGER CHECK (max_count_per_day IS NULL OR max_count_per_day >= 1),
        mini_title TEXT,
        max_title TEXT,
        UNIQUE (routine_id, valid_after)
    ) STRICT;

    CREATE TABLE routine_record (
        id TEXT PRIMARY KEY,
        routine_id TEXT,
        day TEXT CHECK (day IS NULL OR day GLOB \(dayPattern)),
        -- `상태:횟수|기록할 때의 습관 내용`. 나중에 버전이 도착해도 지난 기록이 바뀌지 않게 한 필드로 고정한다.
        outcome TEXT CHECK (
            outcome IS NULL OR outcome GLOB 'empty:[0-9]*' OR outcome GLOB 'done:[0-9]*'
            OR outcome GLOB 'rest:[0-9]*' OR outcome GLOB 'skipped:[0-9]*'
        ),
        memo TEXT,
        UNIQUE (routine_id, day)
    ) STRICT;
    CREATE INDEX routine_record_day ON routine_record (day);

    CREATE TABLE routine_group (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        cue TEXT,
        color TEXT,
        sort_order REAL NOT NULL DEFAULT 0,
        deleted_at INTEGER
    ) STRICT;

    CREATE TABLE mode (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        deleted_at INTEGER
    ) STRICT;

    CREATE TABLE mode_schedule (
        day TEXT PRIMARY KEY CHECK (day GLOB \(dayPattern)),
        mode_id TEXT NOT NULL
    ) STRICT;

    CREATE TABLE focus_session (
        id TEXT PRIMARY KEY,
        owner_type TEXT CHECK (owner_type IS NULL OR owner_type IN ('task', 'routine')),
        owner_id TEXT,
        start_at INTEGER NOT NULL,
        end_at INTEGER,
        paused_seconds INTEGER NOT NULL DEFAULT 0 CHECK (paused_seconds >= 0),
        note TEXT,
        deleted_at INTEGER
    ) STRICT;

    CREATE TABLE day_note (
        day TEXT PRIMARY KEY CHECK (day GLOB \(dayPattern)),
        text TEXT NOT NULL
    ) STRICT;

    CREATE TABLE sort_order (
        context TEXT NOT NULL,
        item_type TEXT NOT NULL,
        item_id TEXT NOT NULL,
        position REAL NOT NULL,
        PRIMARY KEY (context, item_type, item_id)
    ) STRICT;
    """
}
