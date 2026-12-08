import Foundation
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
"""#

@Suite("TickTick 가져오기")
struct TickTickImportTests {
    @Test("설명 줄을 건너뛰고 따옴표 안 줄바꿈을 한 칸으로 읽는다")
    func parse() throws {
        let backup = try TickTickBackup(text: sample)
        #expect(backup.rows.count == 7)
        let hotel = try #require(backup.rows.first { $0.taskID == "p1" })
        #expect(hotel.content == "▪교통 좋은 곳\n▫조식 포함")
        #expect(hotel.tags == ["급함", "여행"])
        #expect(hotel.isChecklist)
        #expect(backup.rows.first { $0.taskID == "c1" }?.parentID == "p1")
        #expect(throws: TickTickBackup.ParseError.notBackup) { try TickTickBackup(text: "a,b\n1,2") }
    }

    @Test("폴더·목록·태그·체크 항목·하위 작업·날짜·알림·반복·완료를 옮긴다")
    func importAll() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        let report = try store.importTickTick(TickTickBackup(text: sample))
        #expect(report.addedTasks == 7)
        #expect(report.addedFolders == 1)
        #expect(report.addedLists == 2)
        #expect(report.unsupportedRepeats == ["둘째 일요일 정리"])

        let trip = try #require(try store.lists().first { $0.name == "여행 준비" })
        #expect(try store.folders().first?.id == trip.folderID)
        let hotel = try #require(try store.task(id: "ticktick-p1"))
        #expect(hotel.listID == trip.id)
        // 종일 일은 그 시간대의 날짜로 읽는다. 2026-11-24T15:00Z는 서울 11월 25일이다.
        #expect(hotel.dueDay == day("2026-11-25"))
        #expect(hotel.schedule == .none)
        #expect(try store.checklist(ofTask: hotel.id).map(\.title) == ["교통 좋은 곳", "조식 포함"])
        #expect(try store.checklist(ofTask: hotel.id).map(\.isDone) == [true, false])
        #expect(Set(try store.tagIDs(forTasks: [hotel.id])[hotel.id] ?? []).count == 2)
        // 종일 일의 그날 0시에서 27시간 앞이므로 이틀 전 21시다.
        #expect(try store.reminders(ofTask: hotel.id).map(\.rule) == [.onDay(daysBefore: 2, at: WallTime("21:00")!)])
        #expect(try store.subtasks(of: hotel.id).map(\.title) == ["항공권 가격 확인"])

        let milk = try #require(try store.task(id: "ticktick-t2"))
        #expect(milk.listID == nil)
        #expect(milk.note == "1리터 두 개")
        #expect(milk.schedule == .time(WallTime("18:30")!))
        #expect(try store.reminders(ofTask: milk.id).map(\.rule) == [.beforeStart(minutes: 15)])

        let weekly = try #require(try store.task(id: "ticktick-t3")?.repeatRule)
        #expect(weekly.cadence == .everyWeeks(1, on: [.monday, .friday]))
        #expect(try store.task(id: "ticktick-t4")?.repeatRule?.cadence == .spaced)
        #expect(try store.task(id: "ticktick-t5")?.repeatRule == nil)
        #expect(try store.task(id: "ticktick-t6")?.completedDay == day("2026-11-21"))
    }

    @Test("같은 백업을 다시 가져오면 앞서 넣은 일은 그대로 둔다")
    func reimport() throws {
        let store = try makeStore()
        _ = try store.importTickTick(TickTickBackup(text: sample))
        try store.updateTask(id: "ticktick-t2", TaskPatch(title: "고친 이름"))
        let again = try store.importTickTick(TickTickBackup(text: sample))
        #expect(again.addedTasks == 0)
        #expect(again.skippedTasks == 7)
        #expect(again.addedLists == 0)
        #expect(try store.task(id: "ticktick-t2")?.title == "고친 이름")
    }

    @Test("반복과 알림 문자열을 이 앱의 규칙으로 바꾼다")
    func rules() throws {
        let anchor = day("2026-11-23")
        #expect(TickTickBackup.repeatRule("RRULE:FREQ=DAILY;INTERVAL=3;COUNT=5", anchor: anchor) == (try RepeatRule(.everyDays(3), limit: 5)))
        #expect(TickTickBackup.repeatRule("RRULE:FREQ=MONTHLY;BYMONTHDAY=31", anchor: anchor)?.cadence == .everyMonths(1, dayOfMonth: 31))
        #expect(TickTickBackup.repeatRule("RRULE:FREQ=YEARLY;INTERVAL=1", anchor: anchor)?.cadence == .everyMonths(12, dayOfMonth: 23))
        #expect(TickTickBackup.repeatRule("RRULE:FREQ=HOURLY", anchor: anchor) == nil)
        #expect(TickTickBackup.reminderRule("TRIGGER:PT0S", isAllDay: false) == .beforeStart(minutes: 0))
        #expect(TickTickBackup.reminderRule("TRIGGER:-PT1H", isAllDay: false) == .beforeStart(minutes: 60))
        #expect(TickTickBackup.reminderRule("TRIGGER:P0DT9H0M0S", isAllDay: true) == .onDay(daysBefore: 0, at: WallTime("09:00")!))
        #expect(TickTickBackup.reminderRule("TRIGGER:-P0DT15H0M0S", isAllDay: true) == .onDay(daysBefore: 1, at: WallTime("09:00")!))
    }
}
