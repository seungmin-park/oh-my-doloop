import Foundation
import GRDB
import Testing
@testable import DoloopCore

/// 시험용으로 직접 꾸민 백업. 앞쪽 설명 줄, 따옴표 안 줄바꿈, 하위 줄이 상위보다 먼저 오는 경우를 담는다.
private let sample = "\u{FEFF}" + #"""
"Date: 2026-12-08+0000"
"Version: 7.1"
"Status:
0 Normal
1 Completed
2 Archived"
"Folder Name","List Name","Title","Kind","Tags","Content","Is Check list","Start Date","Due Date","Reminder","Repeat","Priority","Status","Created Time","Completed Time","Order","Timezone","Is All Day","Is Floating","Column Name","Column Order","View Mode","taskId","parentId"
"개인","여행 준비","항공권 가격 확인","TEXT","","","N","","","","","0","0","2026-11-20T01:00:00+0000","","1","Asia/Seoul","","false","","","list","c1","p1"
"개인","여행 준비","숙소 고르기","CHECKLIST","급함, 여행","▪교통 좋은 곳
▫조식 포함","Y","","2026-11-24T15:00:00+0000","TRIGGER:-P1DT3H0M0S","","5","0","2026-11-20T01:00:00+0000","","2","Asia/Seoul","true","false","","","list","p1",""
"","Inbox","우유 사기","TEXT","","1리터 두 개","N","","2026-11-23T09:30:00+0000","TRIGGER:-PT15M","","0","0","2026-11-20T01:00:00+0000","","3","Asia/Seoul","false","false","","","list","t2",""
"","회사","주간 보고","TEXT","","","N","","2026-11-23T15:00:00+0000","","RRULE:FREQ=WEEKLY;INTERVAL=1;BYDAY=MO,FR","0","0","2026-11-20T01:00:00+0000","","4","Asia/Seoul","true","false","","","list","t3",""
"","회사","단어 외우기","TEXT","","","N","","2026-11-23T15:00:00+0000","","ERULE:NAME=FORGETTINGCURVE;CYCLE=0","0","0","2026-11-20T01:00:00+0000","","5","Asia/Seoul","true","false","","","list","t4",""
"","회사","둘째 일요일 정리","TEXT","","","N","","2026-11-23T15:00:00+0000","","RRULE:FREQ=MONTHLY;BYDAY=2SU","0","0","2026-11-20T01:00:00+0000","","6","Asia/Seoul","true","false","","","list","t5",""
"","회사","끝낸 일","TEXT","","","N","","2026-11-20T15:00:00+0000","","","0","2","2026-11-20T01:00:00+0000","2026-11-21T05:00:00+0000","7","Asia/Seoul","true","false","","","list","t6",""
"개인","여행 준비","가격 비교 사이트 고르기","TEXT","","","N","","","","","0","0","2026-11-20T01:00:00+0000","","8","Asia/Seoul","","false","","","list","g1","c1"
"","회사","끝낸 반복","TEXT","","","N","","2026-11-20T15:00:00+0000","","RRULE:FREQ=DAILY;INTERVAL=1","0","1","2026-11-20T01:00:00+0000","2026-11-22T05:00:00+0000","9","Asia/Seoul","true","false","","","list","t7",""
"","회사","회의","TEXT","","","N","2026-11-24T05:00:00+0000","2026-11-24T07:00:00+0000","TRIGGER:-PT10M","","0","0","2026-11-20T01:00:00+0000","","10","Asia/Seoul","false","false","","","list","t8",""
"""#

@Suite("할 일 백업 가져오기")
struct TaskBackupTests {
    @Test("설명 줄을 건너뛰고 따옴표 안 줄바꿈을 한 칸으로 읽는다")
    func parse() throws {
        let backup = try TaskBackup(text: sample)
        #expect(backup.rows.count == 10)
        let hotel = try #require(backup.rows.first { $0.taskID == "p1" })
        #expect(hotel.content == "▪교통 좋은 곳\n▫조식 포함")
        #expect(hotel.tags == ["급함", "여행"])
        #expect(hotel.isChecklist)
        #expect(backup.rows.first { $0.taskID == "c1" }?.parentID == "p1")
        #expect(throws: TaskBackup.ParseError.notBackup) { try TaskBackup(text: "a,b\n1,2") }
    }

    @Test("폴더·목록·태그·체크 항목·하위 작업·날짜·알림·반복·완료를 옮긴다")
    func importAll() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        let report = try store.importTaskBackup(TaskBackup(text: sample))
        #expect(report.addedTasks == 10)
        #expect(report.addedFolders == 1)
        #expect(report.addedLists == 2)
        #expect(report.unsupportedRepeats == ["둘째 일요일 정리"])

        let trip = try #require(try store.lists().first { $0.name == "여행 준비" })
        #expect(try store.folders().first?.id == trip.folderID)
        let hotel = try #require(try store.task(id: "imported-p1"))
        #expect(hotel.listID == trip.id)
        // 종일 일은 그 시간대의 날짜로 읽는다. 2026-11-24T15:00Z는 서울 11월 25일이다.
        #expect(hotel.dueDay == day("2026-11-25"))
        #expect(hotel.schedule == .none)
        #expect(try store.checklist(ofTask: hotel.id).map(\.title) == ["교통 좋은 곳", "조식 포함"])
        #expect(try store.checklist(ofTask: hotel.id).map(\.isDone) == [true, false])
        #expect(Set(try store.tagIDs(forTasks: [hotel.id])[hotel.id] ?? []).count == 2)
        // 종일 일의 그날 0시에서 27시간 앞이므로 이틀 전 21시다.
        #expect(try store.reminders(ofTask: hotel.id).map(\.rule) == [.onDay(daysBefore: 2, at: WallTime("21:00")!)])

        let milk = try #require(try store.task(id: "imported-t2"))
        #expect(milk.listID == nil)
        #expect(milk.note == "1리터 두 개")
        #expect(milk.schedule == .time(WallTime("18:30")!))
        #expect(try store.reminders(ofTask: milk.id).map(\.rule) == [.beforeStart(minutes: 15)])

        let weekly = try #require(try store.task(id: "imported-t3")?.repeatRule)
        #expect(weekly.cadence == .everyWeeks(1, on: [.monday, .friday]))
        #expect(try store.task(id: "imported-t4")?.repeatRule?.cadence == .spaced)
        #expect(try store.task(id: "imported-t5")?.repeatRule == nil)
        #expect(try store.task(id: "imported-t6")?.completedDay == day("2026-11-21"))
        // 여러 단계 하위 작업은 맨 위 할 일에 붙는다.
        #expect(Set(try store.subtasks(of: hotel.id).map(\.title)) == ["항공권 가격 확인", "가격 비교 사이트 고르기"])
        // 끝낸 반복은 반복 없이 끝낸 일로 들어온다.
        let finished = try #require(try store.dbQueue.read { db in try Row.fetchOne(db, sql: "SELECT * FROM task WHERE id = 'imported-t7'") })
        #expect((finished["repeat_rule"] as String?) == nil)
        #expect((finished["completed_day"] as String?) == "2026-11-22")
        // 시각이 있는 일은 시작 시각(서울 14시)을 쓰고, 알림도 거기서 센다.
        #expect(try store.task(id: "imported-t8")?.schedule == .time(WallTime("14:00")!))
    }

    @Test("id 열이 없는 백업은 내용으로 id를 만들어, 서로 다른 백업이 겹치지 않고 같은 백업은 다시 들어오지 않는다")
    func backupWithoutIDs() throws {
        let header = "\"List Name\",\"Title\",\"Content\",\"Status\"\n"
        let first = try TaskBackup(text: header + "\"집\",\"빨래\",\"\",\"0\"\n\"집\",\"빨래\",\"\",\"0\"\n")
        let second = try TaskBackup(text: header + "\"집\",\"설거지\",\"\",\"0\"\n")
        #expect(Set(first.rows.map(\.taskID)).count == 2)
        let store = try makeStore()
        #expect(try store.importTaskBackup(first).addedTasks == 2)
        #expect(try store.importTaskBackup(second).addedTasks == 1)
        #expect(try store.importTaskBackup(first).addedTasks == 0)
        #expect(try store.openTasks(inList: "imported-list:집").count == 3)
    }

    @Test("가져온 목록을 지우거나 이름을 바꾼 뒤 다시 가져와도 되살리거나 옛 이름으로 돌리지 않는다")
    func reimportKeepsListEdits() throws {
        let store = try makeStore()
        _ = try store.importTaskBackup(TaskBackup(text: sample))
        try store.renameList(id: "imported-list:여행 준비", to: "여행")
        try store.deleteList(id: "imported-list:회사")
        _ = try store.importTaskBackup(TaskBackup(text: sample))
        #expect(try store.lists().map(\.name) == ["여행"])
        // 지운 목록은 다시 만든 것으로 세지 않는다.
        #expect(try store.importTaskBackup(TaskBackup(text: sample)).addedLists == 0)
        let log = try store.changeLog().filter { $0.entityID == "imported-list:회사" && $0.field == "deleted_at" }
        #expect(log.count == 2)
        // 표와 기록의 최종값이 같다.
        try store.dbQueue.write { db in try Schema.replayLog(db) }
        #expect(try store.lists().map(\.name) == ["여행"])
    }

    @Test("두 기기에서 같은 백업을 가져와도 목록이 겹치지 않고, 한쪽에서 고친 내용이 이긴다")
    func twoDevices() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("doloop-import-\(UUID().uuidString)")
        let transport = FolderTransport(root: root)
        let macClock = TestClock("2026-11-23 10:00")
        let mac = try makeStore(device: "mac", clock: macClock)
        let phone = try makeStore(device: "iphone", clock: TestClock("2026-11-23 10:00"))
        _ = try mac.importTaskBackup(TaskBackup(text: sample))
        macClock.set("2026-11-23 11:00")
        try mac.completeTask(id: "imported-t2")
        try mac.updateTask(id: "imported-t3", TaskPatch(title: "고친 보고"))
        // 휴대폰은 Mac의 기록을 받기 전에 같은 백업을 가져온다.
        _ = try phone.importTaskBackup(TaskBackup(text: sample))
        for _ in 0..<2 {
            _ = try SyncEngine(store: mac, transport: transport).run()
            _ = try SyncEngine(store: phone, transport: transport).run()
        }
        for store in [mac, phone] {
            #expect(try store.lists().map(\.name).sorted() == ["여행 준비", "회사"])
            #expect(try store.tags().count == 2)
            #expect(try store.task(id: "imported-t2")?.completedDay == day("2026-11-23"))
            #expect(try store.task(id: "imported-t3")?.title == "고친 보고")
        }
    }

    @Test("같은 백업을 다시 가져오면 앞서 넣은 일은 그대로 둔다")
    func reimport() throws {
        let store = try makeStore()
        _ = try store.importTaskBackup(TaskBackup(text: sample))
        try store.updateTask(id: "imported-t2", TaskPatch(title: "고친 이름"))
        let again = try store.importTaskBackup(TaskBackup(text: sample))
        #expect(again.addedTasks == 0)
        #expect(again.skippedTasks == 10)
        #expect(again.addedLists == 0)
        #expect(try store.task(id: "imported-t2")?.title == "고친 이름")
    }

    @Test("반복과 알림 문자열을 이 앱의 규칙으로 바꾼다")
    func rules() throws {
        let anchor = day("2026-11-23")
        #expect(TaskBackup.repeatRule("RRULE:FREQ=DAILY;INTERVAL=3;COUNT=5", anchor: anchor) == (try RepeatRule(.everyDays(3), limit: 5)))
        #expect(TaskBackup.repeatRule("RRULE:FREQ=MONTHLY;BYMONTHDAY=31", anchor: anchor)?.cadence == .everyMonths(1, dayOfMonth: 31))
        #expect(TaskBackup.repeatRule("RRULE:FREQ=YEARLY;INTERVAL=1", anchor: anchor)?.cadence == .everyMonths(12, dayOfMonth: 23))
        #expect(TaskBackup.repeatRule("RRULE:FREQ=HOURLY", anchor: anchor) == nil)
        #expect(TaskBackup.reminderRule("TRIGGER:PT0S", isAllDay: false) == .beforeStart(minutes: 0))
        #expect(TaskBackup.reminderRule("TRIGGER:-PT1H", isAllDay: false) == .beforeStart(minutes: 60))
        #expect(TaskBackup.reminderRule("TRIGGER:P0DT9H0M0S", isAllDay: true) == .onDay(daysBefore: 0, at: WallTime("09:00")!))
        #expect(TaskBackup.reminderRule("TRIGGER:-P0DT15H0M0S", isAllDay: true) == .onDay(daysBefore: 1, at: WallTime("09:00")!))
    }
}
