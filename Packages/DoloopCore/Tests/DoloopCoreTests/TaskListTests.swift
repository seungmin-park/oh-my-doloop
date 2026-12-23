import Foundation
import GRDB
import Testing
@testable import DoloopCore

@Suite("목록·태그·상세")
struct TaskListTests {
    @Test("목록에 넣은 일은 그 목록에, 목록 없는 일은 수집함에 있다")
    func listsAndInbox() throws {
        let store = try makeStore()
        let home = try store.createList(name: "집안일")
        let inList = try store.createTask(TaskDraft(title: "빨래", listID: home.id))
        let inbox = try store.createTask(TaskDraft(title: "메모"))
        #expect(try store.openTasks(inList: home.id).map(\.id) == [inList.id])
        #expect(try store.openTasks(inList: nil).map(\.id) == [inbox.id])
        #expect(try store.openTaskCounts() == [home.id: 1, "": 1])
        try store.updateTask(id: inbox.id, TaskPatch(listID: .some(home.id)))
        #expect(try store.openTasks(inList: home.id).count == 2)
        try store.completeTask(id: inList.id)
        #expect(try store.openTasks(inList: home.id).map(\.id) == [inbox.id])
    }

    @Test("목록을 지우면 할 일은 수집함에, 폴더를 지우면 목록은 폴더 밖에 보인다")
    func deleteKeepsTasks() throws {
        let store = try makeStore()
        let folder = try store.createFolder(name: "회사")
        let list = try store.createList(name: "보고서", folderID: folder.id)
        let task = try store.createTask(TaskDraft(title: "초안", listID: list.id))
        try store.deleteFolder(id: folder.id)
        #expect(try store.folders().isEmpty)
        #expect(try store.lists().first?.folderID == nil)
        try store.deleteList(id: list.id)
        #expect(try store.lists().isEmpty)
        #expect(try store.openTasks(inList: nil).map(\.id) == [task.id])
    }

    @Test("목록을 다른 목록 앞으로 옮기고 폴더에 넣는다")
    func moveList() throws {
        let store = try makeStore()
        let first = try store.createList(name: "가")
        let second = try store.createList(name: "나")
        let third = try store.createList(name: "다")
        let folder = try store.createFolder(name: "묶음")
        try store.moveList(id: third.id, toFolder: folder.id, before: first.id)
        #expect(try store.lists().map(\.id) == [third.id, first.id, second.id])
        #expect(try store.lists().first?.folderID == folder.id)
    }

    @Test("태그를 붙이고 떼고, 같은 이름은 한 태그다")
    func tags() throws {
        let store = try makeStore()
        let task = try store.createTask(TaskDraft(title: "일"))
        let urgent = try store.createTag(name: "#급함")
        #expect(urgent.name == "급함")
        #expect(try store.createTag(name: "급함").id == urgent.id)
        let later = try store.createTag(name: "나중")
        try store.setTags([urgent.id, later.id], forTask: task.id)
        #expect(Set(try store.tagIDs(forTasks: [task.id])[task.id] ?? []) == [urgent.id, later.id])
        try store.setTags([later.id], forTask: task.id)
        #expect(try store.tagIDs(forTasks: [task.id])[task.id] == [later.id])
        #expect(try store.openTasks(taggedWith: later.id).map(\.id) == [task.id])
        #expect(try store.openTasks(taggedWith: urgent.id).isEmpty)
        try store.deleteTag(id: later.id)
        #expect(try store.tagIDs(forTasks: [task.id])[task.id] == nil)
    }

    @Test("체크 항목을 더하고 체크하고 지운다")
    func checklist() throws {
        let store = try makeStore()
        let task = try store.createTask(TaskDraft(title: "여행 짐"))
        let first = try store.addChecklistItem("여권", toTask: task.id)
        let second = try store.addChecklistItem("충전기", toTask: task.id)
        try store.updateChecklistItem(id: first.id, isDone: true)
        #expect(try store.checklist(ofTask: task.id).map(\.isDone) == [true, false])
        try store.deleteChecklistItem(id: second.id)
        #expect(try store.checklist(ofTask: task.id).map(\.title) == ["여권"])
        try store.restoreChecklistItem(id: second.id)
        #expect(try store.checklist(ofTask: task.id).count == 2)
    }

    @Test("하위 작업은 한 단계만 두고, 상위를 지우면 함께 지웠다가 함께 되살린다")
    func subtasks() throws {
        let store = try makeStore()
        let list = try store.createList(name: "이사")
        let parent = try store.createTask(TaskDraft(title: "이사 준비", listID: list.id))
        let child = try store.createTask(TaskDraft(title: "업체 알아보기", parentID: parent.id))
        let grandchild = try store.createTask(TaskDraft(title: "견적 비교", parentID: child.id))
        #expect(child.listID == list.id)
        #expect(grandchild.parentID == parent.id)
        #expect(Set(try store.subtasks(of: parent.id).map(\.id)) == [child.id, grandchild.id])
        #expect(try store.openTasks(inList: list.id).map(\.id) == [parent.id])
        try store.deleteTask(id: grandchild.id)
        try store.deleteTask(id: parent.id)
        #expect(try store.task(id: child.id) == nil)
        try store.restoreTask(id: parent.id)
        #expect(try store.subtasks(of: parent.id).map(\.id) == [child.id])
    }

    @Test("휴지통: 지운 일이 보이고, 영구 삭제하거나 비우면 빠진다")
    func trash() throws {
        let store = try makeStore()
        let first = try store.createTask(TaskDraft(title: "하나"))
        let second = try store.createTask(TaskDraft(title: "둘"))
        try store.deleteTask(id: first.id)
        try store.deleteTask(id: second.id)
        #expect(Set(try store.deletedTasks().map(\.id)) == [first.id, second.id])
        try store.purgeTask(id: first.id)
        #expect(try store.deletedTasks().map(\.id) == [second.id])
        try store.emptyTrash()
        #expect(try store.deletedTasks().isEmpty)
        // 영구 삭제는 휴지통에서만 뺀다. 실행 취소로 되살리면 다시 보인다.
        try store.restoreTask(id: second.id)
        #expect(try store.task(id: second.id) != nil)
    }

    @Test("상위 할 일을 영구 삭제하면 하위 작업도 모두 영구 삭제된다")
    func purgeChildren() throws {
        let store = try makeStore()
        let parent = try store.createTask(TaskDraft(title: "상위"))
        let early = try store.createTask(TaskDraft(title: "먼저 지운 하위", parentID: parent.id))
        let late = try store.createTask(TaskDraft(title: "함께 지운 하위", parentID: parent.id))
        try store.deleteTask(id: early.id)
        try store.deleteTask(id: parent.id)
        try store.purgeTask(id: parent.id)
        #expect(try store.deletedTasks().isEmpty)
        let purged = try store.dbQueue.read { db in
            try String.fetchAll(db, sql: "SELECT id FROM task WHERE purged_at IS NOT NULL ORDER BY id")
        }
        #expect(Set(purged) == [parent.id, early.id, late.id])
    }

    @Test("상위를 지우는 동안 다른 기기가 붙인 하위 작업도 영구 삭제와 휴지통 비우기 모두에서 함께 지운다")
    func purgeLiveChildren() throws {
        for useEmpty in [false, true] {
            let store = try makeStore()
            let parent = try store.createTask(TaskDraft(title: "상위"))
            try store.deleteTask(id: parent.id)
            // 다른 기기가 상위를 지우기 전에 붙인 하위 작업이 늦게 도착한 상태.
            let live = ChangeEntry(id: "c\(useEmpty)", deviceID: "iphone", timestamp: 1, entity: "task", entityID: "late-child", field: "parent_id", value: .text(parent.id))
            let fields: [(String, FieldValue)] = [("title", .text("늦게 붙인 하위")), ("note", .text("")), ("schedule", .text("none")), ("weight", .text("light")), ("created_at", .integer(1))]
            try store.importBatch(name: "iphone/\(useEmpty)", entries: [live] + fields.enumerated().map { index, pair in
                ChangeEntry(id: "f\(useEmpty)\(index)", deviceID: "iphone", timestamp: 1, entity: "task", entityID: "late-child", field: pair.0, value: pair.1)
            })
            #expect(try store.openTasks(inList: nil).map(\.id) == ["late-child"])
            if useEmpty { try store.emptyTrash() } else { try store.purgeTask(id: parent.id) }
            #expect(try store.openTasks(inList: nil).isEmpty)
            #expect(try store.deletedTasks().isEmpty)
        }
    }

    @Test("완료 목록에는 한 번 하는 일과 반복 회차가 최근 순으로 나온다")
    func completed() throws {
        let clock = TestClock("2026-11-24 10:00")
        let store = try makeStore(clock: clock)
        let once = try store.createTask(TaskDraft(title: "한 번", dueDay: day("2026-11-24")))
        let daily = try store.createTask(TaskDraft(title: "매일", dueDay: day("2026-11-23"), repeatRule: try RepeatRule(.everyDays(1))))
        try store.completeTask(id: daily.id, on: day("2026-11-23"))
        try store.completeTask(id: once.id)
        try store.completeTask(id: daily.id)
        let done = try store.completedTasks()
        #expect(Set(done.prefix(2).map(\.task.title)) == ["한 번", "매일"])
        #expect(done.last?.task.title == "매일")
        #expect(done.map(\.day) == [day("2026-11-24"), day("2026-11-24"), day("2026-11-23")])
    }

    @Test("지난 일을 모두 오늘로 옮기고 되돌린다")
    func moveOverdue() throws {
        let store = try makeStore()
        let late = try store.createTask(TaskDraft(title: "어제 일", dueDay: day("2026-11-21")))
        _ = try store.createTask(TaskDraft(title: "매일", dueDay: day("2026-11-20"), repeatRule: try RepeatRule(.everyDays(1))))
        let previous = try store.moveOverdue(to: day("2026-11-23"))
        #expect(previous == [late.id: day("2026-11-21")])
        #expect(try store.overdueTasks(before: day("2026-11-23")).isEmpty)
        try store.setDueDays(previous)
        #expect(try store.task(id: late.id)?.dueDay == day("2026-11-21"))
    }

    @Test("끝낸 날 기준 반복: 늦게 끝내도 되고, 마감일이 끝낸 날에서 옮겨 가며, 되돌리면 돌아온다")
    func completionBasisTask() throws {
        let clock = TestClock("2026-11-25 10:00")
        let store = try makeStore(clock: clock)
        let task = try store.createTask(TaskDraft(title: "화분 물", dueDay: day("2026-11-23"), repeatRule: try RepeatRule(.everyDays(3), basis: .completion)))
        #expect(try store.overdueTasks(before: day("2026-11-25")).map(\.id) == [task.id])
        try store.completeTask(id: task.id)
        #expect(try store.task(id: task.id)?.dueDay == day("2026-11-28"))
        #expect(try store.overdueTasks(before: day("2026-11-25")).isEmpty)
        #expect(try store.tasks(on: day("2026-11-25")).first?.isCompleted == true)
        #expect(try store.tasks(on: day("2026-11-28")).map(\.task.id) == [task.id])
        try store.reopenTask(id: task.id)
        #expect(try store.task(id: task.id)?.dueDay == day("2026-11-23"))
    }

    @Test("끝낸 날 기준 반복의 지난 회차를 되돌려도 그 뒤에 끝낸 회차에서 센 마감일은 그대로다")
    func reopenOlderCompletion() throws {
        let clock = TestClock("2026-11-25 10:00")
        let store = try makeStore(clock: clock)
        let task = try store.createTask(TaskDraft(title: "화분 물", dueDay: day("2026-11-23"), repeatRule: try RepeatRule(.everyDays(3), basis: .completion)))
        try store.completeTask(id: task.id)
        clock.set("2026-11-28 10:00")
        try store.completeTask(id: task.id)
        #expect(try store.task(id: task.id)?.dueDay == day("2026-12-01"))
        try store.reopenTask(id: task.id, on: day("2026-11-25"))
        #expect(try store.task(id: task.id)?.dueDay == day("2026-12-01"))
        #expect(try store.overdueTasks(before: day("2026-11-28")).isEmpty)
    }

    @Test("예전 버전 기기가 반복을 한 번 하는 일로 보고 끝내도 반복은 목록과 지난 일에 남는다")
    func oldDeviceCompletesRepeat() throws {
        let clock = TestClock("2026-11-25 10:00")
        let store = try makeStore(clock: clock)
        let task = try store.createTask(TaskDraft(title: "화분 물", dueDay: day("2026-11-23"), repeatRule: try RepeatRule(.everyDays(3), basis: .completion)))
        let old = ChangeEntry(id: "old", deviceID: "old-iphone", timestamp: Int64.max / 2, entity: "task", entityID: task.id, field: "completed_day", value: .text("2026-11-24"))
        try store.importBatch(name: "old-iphone/1", entries: [old])
        #expect(try store.openTasks(inList: nil).map(\.id) == [task.id])
        #expect(try store.overdueTasks(before: day("2026-11-25")).map(\.id) == [task.id])
        #expect(try store.openTaskCounts()[""] == 1)
    }

    @Test("예전 버전 기기가 끝낸 날 기준 반복을 마감 당일에 끝내도 지난 일에 남고, 이 기기에서 끝내면 다음 마감일로 넘어간다")
    func oldDeviceCompletesRepeatOnDueDay() throws {
        let clock = TestClock("2026-11-25 10:00")
        let store = try makeStore(clock: clock)
        let task = try store.createTask(TaskDraft(title: "화분 물", dueDay: day("2026-11-23"), repeatRule: try RepeatRule(.everyDays(3), basis: .completion)))
        let old = ChangeEntry(id: "old", deviceID: "old-iphone", timestamp: Int64.max / 2, entity: "task", entityID: task.id, field: "completed_day", value: .text("2026-11-23"))
        try store.importBatch(name: "old-iphone/1", entries: [old])
        #expect(try store.overdueTasks(before: day("2026-11-25")).map(\.id) == [task.id])
        try store.completeTask(id: task.id)
        #expect(try store.task(id: task.id)?.dueDay == day("2026-11-28"))
    }

    @Test("상위와 함께 지운 하위 작업은 휴지통에 따로 나오지 않는다")
    func trashHidesChildren() throws {
        let store = try makeStore()
        let parent = try store.createTask(TaskDraft(title: "상위"))
        _ = try store.createTask(TaskDraft(title: "하위", parentID: parent.id))
        try store.deleteTask(id: parent.id)
        #expect(try store.deletedTasks().map(\.title) == ["상위"])
    }

    @Test("기억 곡선 할 일은 끝낼 때마다 간격이 늘어난다")
    func spacedTask() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        let task = try store.createTask(TaskDraft(title: "단어 복습", dueDay: day("2026-11-23"), repeatRule: try RepeatRule(.spaced)))
        var dues: [String] = []
        for _ in 0..<4 {
            let due = try #require(try store.task(id: task.id)?.dueDay)
            clock.set("\(due) 10:00")
            try store.completeTask(id: task.id)
            dues.append(try #require(try store.task(id: task.id)?.dueDay).description)
        }
        #expect(dues == ["2026-11-24", "2026-11-25", "2026-11-27", "2026-11-30"])
    }

    @Test("n회 뒤 끝내기: 기준일 기준 반복은 그 회차 뒤로 나오지 않는다")
    func limitedTask() throws {
        let store = try makeStore()
        let task = try store.createTask(TaskDraft(title: "약", dueDay: day("2026-11-23"), repeatRule: try RepeatRule(.everyDays(1), limit: 2)))
        #expect(try store.tasks(on: day("2026-11-24")).map(\.task.id) == [task.id])
        #expect(try store.tasks(on: day("2026-11-25")).isEmpty)
    }

    @Test("습관에는 끝낸 날 기준 반복과 횟수 제한을 쓰지 않는다")
    func routineRejectsTaskRules() throws {
        let store = try makeStore()
        #expect(throws: DoloopError.unsupportedRepeat) {
            try store.createRoutine(RoutineDraft(title: "습관", repeatRule: try RepeatRule(.spaced)), startDay: day("2026-11-23"))
        }
        _ = try store.createRoutine(RoutineDraft(title: "평일 습관", repeatRule: try RepeatRule(.workdays)), startDay: day("2026-11-23"))
    }

    @Test("알림: 시각 몇 분 전, 전날 정한 시각, 새벽 시각은 다음 달력 날로 울린다")
    func reminders() throws {
        let clock = TestClock("2026-11-23 08:00")
        let store = try makeStore(clock: clock)
        let meeting = try store.createTask(TaskDraft(title: "회의", schedule: .time(WallTime("10:00")!), dueDay: day("2026-11-23")))
        let night = try store.createTask(TaskDraft(title: "밤 일", schedule: .time(WallTime("01:30")!), dueDay: day("2026-11-23")))
        let band = try store.createTask(TaskDraft(title: "저녁 일", schedule: .band(.evening), dueDay: day("2026-11-24")))
        try store.setReminders([.beforeStart(minutes: 15)], forTask: meeting.id)
        try store.setReminders([.beforeStart(minutes: 0)], forTask: night.id)
        try store.setReminders([.onDay(daysBefore: 1, at: WallTime("21:00")!), .beforeStart(minutes: 30)], forTask: band.id)
        let upcoming = try store.upcomingReminders()
        #expect(upcoming.map(\.fireDate) == [
            instant("2026-11-23 09:45"), instant("2026-11-23 21:00"), instant("2026-11-24 01:30"), instant("2026-11-24 17:30"),
        ])
        // 같은 규칙은 그대로 두고 빠진 것만 지운다.
        try store.setReminders([.beforeStart(minutes: 30)], forTask: band.id)
        #expect(try store.reminders(ofTask: band.id).map(\.rule) == [.beforeStart(minutes: 30)])
        try store.completeTask(id: meeting.id)
        #expect(try store.upcomingReminders().map(\.taskID).contains(meeting.id) == false)
    }

    @Test("반복하는 일의 알림은 다가오는 회차마다 따로 울린다")
    func repeatingReminders() throws {
        let clock = TestClock("2026-11-23 08:00")
        let store = try makeStore(clock: clock)
        let task = try store.createTask(TaskDraft(title: "물 마시기", schedule: .time(WallTime("09:00")!), dueDay: day("2026-11-23"), repeatRule: try RepeatRule(.everyDays(1))))
        try store.setReminders([.beforeStart(minutes: 0)], forTask: task.id)
        let upcoming = try store.upcomingReminders(days: 3)
        #expect(upcoming.map(\.day) == [day("2026-11-23"), day("2026-11-24"), day("2026-11-25")])
        #expect(Set(upcoming.map(\.id)).count == 3)
    }

    @Test("알림 규칙 문자열을 읽고 쓴다")
    func reminderRuleText() {
        #expect(ReminderRule("before:15") == .beforeStart(minutes: 15))
        #expect(ReminderRule("day:1@20:00") == .onDay(daysBefore: 1, at: WallTime("20:00")!))
        #expect(ReminderRule("day:1@25:00") == nil)
        #expect(ReminderRule("soon") == nil)
        #expect(ReminderRule.onDay(daysBefore: 0, at: WallTime("07:05")!).description == "day:0@07:05")
    }
}

@Suite("목록·태그 동기화")
struct TaskListSyncTests {
    @Test("목록, 폴더, 태그, 체크 항목, 알림이 다른 기기에 나타난다")
    func roundTrip() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("doloop-lists-\(UUID().uuidString)")
        let transport = FolderTransport(root: root)
        let mac = try makeStore(device: "mac")
        let phone = try makeStore(device: "iphone")
        let folder = try mac.createFolder(name: "회사")
        let list = try mac.createList(name: "보고서", folderID: folder.id)
        let task = try mac.createTask(TaskDraft(title: "초안", dueDay: day("2026-11-24"), listID: list.id))
        let tag = try mac.createTag(name: "급함")
        try mac.setTags([tag.id], forTask: task.id)
        try mac.addChecklistItem("자료 찾기", toTask: task.id)
        try mac.setReminders([.beforeStart(minutes: 10)], forTask: task.id)
        _ = try SyncEngine(store: mac, transport: transport).run()
        _ = try SyncEngine(store: phone, transport: transport).run()
        #expect(try phone.folders().map(\.name) == ["회사"])
        #expect(try phone.lists().map(\.folderID) == [folder.id])
        #expect(try phone.openTasks(inList: list.id).map(\.id) == [task.id])
        #expect(try phone.tagIDs(forTasks: [task.id])[task.id] == [tag.id])
        #expect(try phone.checklist(ofTask: task.id).map(\.title) == ["자료 찾기"])
        #expect(try phone.reminders(ofTask: task.id).map(\.rule) == [.beforeStart(minutes: 10)])
    }

    @Test("두 기기가 따로 붙인 태그는 둘 다 남고, 한쪽에서 뗀 태그는 양쪽에서 빠진다")
    func tagMerge() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("doloop-tags-\(UUID().uuidString)")
        let transport = FolderTransport(root: root)
        let macClock = TestClock("2026-11-23 10:00")
        let phoneClock = TestClock("2026-11-23 10:00")
        let mac = try makeStore(device: "mac", clock: macClock)
        let phone = try makeStore(device: "iphone", clock: phoneClock)
        let task = try mac.createTask(TaskDraft(title: "일"))
        let red = try mac.createTag(name: "빨강")
        _ = try SyncEngine(store: mac, transport: transport).run()
        _ = try SyncEngine(store: phone, transport: transport).run()
        let blue = try phone.createTag(name: "파랑")
        macClock.set("2026-11-23 10:01")
        try mac.setTags([red.id], forTask: task.id)
        phoneClock.set("2026-11-23 10:02")
        try phone.setTags([blue.id], forTask: task.id)
        for _ in 0..<2 {
            _ = try SyncEngine(store: mac, transport: transport).run()
            _ = try SyncEngine(store: phone, transport: transport).run()
        }
        #expect(Set(try mac.tagIDs(forTasks: [task.id])[task.id] ?? []) == [red.id, blue.id])
        #expect(Set(try phone.tagIDs(forTasks: [task.id])[task.id] ?? []) == [red.id, blue.id])
        macClock.set("2026-11-23 10:05")
        try mac.setTags([blue.id], forTask: task.id)
        _ = try SyncEngine(store: mac, transport: transport).run()
        _ = try SyncEngine(store: phone, transport: transport).run()
        #expect(try phone.tagIDs(forTasks: [task.id])[task.id] == [blue.id])
    }

    @Test("목록·상위 할 일·폴더를 지우는 동안 다른 기기가 거기에 넣은 것은 수집함·상위 없음·폴더 밖으로 보인다")
    func deleteWhileAdding() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("doloop-orphans-\(UUID().uuidString)")
        let transport = FolderTransport(root: root)
        let macClock = TestClock("2026-11-23 10:00")
        let phoneClock = TestClock("2026-11-23 10:00")
        let mac = try makeStore(device: "mac", clock: macClock)
        let phone = try makeStore(device: "iphone", clock: phoneClock)
        let folder = try mac.createFolder(name: "폴더")
        let list = try mac.createList(name: "목록")
        let parent = try mac.createTask(TaskDraft(title: "상위"))
        _ = try SyncEngine(store: mac, transport: transport).run()
        _ = try SyncEngine(store: phone, transport: transport).run()

        macClock.set("2026-11-23 10:01")
        try mac.deleteList(id: list.id)
        try mac.deleteTask(id: parent.id)
        try mac.deleteFolder(id: folder.id)
        phoneClock.set("2026-11-23 10:02")
        let late = try phone.createTask(TaskDraft(title: "늦게 넣은 일", listID: list.id))
        let child = try phone.createTask(TaskDraft(title: "늦게 붙인 하위", parentID: parent.id))
        let moved = try phone.createList(name: "옮긴 목록")
        try phone.moveList(id: moved.id, toFolder: folder.id)
        for _ in 0..<2 {
            _ = try SyncEngine(store: mac, transport: transport).run()
            _ = try SyncEngine(store: phone, transport: transport).run()
        }
        for store in [mac, phone] {
            let inbox = Set(try store.openTasks(inList: nil).map(\.id))
            #expect(inbox.contains(late.id))
            #expect(inbox.contains(child.id))
            #expect(try store.openTaskCounts()[""] == 2)
            #expect(try store.lists().first { $0.id == moved.id }?.folderID == nil)
        }
    }
}

@Suite("v3 옮기기")
struct MigrationTests {
    @Test("예전 버전이 기록에만 남긴 목록·폴더 값은 업데이트하면 표에 채워진다")
    func replayOnUpgrade() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("doloop-v2-\(UUID().uuidString).sqlite").path
        do {
            let queue = try DatabaseQueue(path: path)
            try Schema.migrator.migrate(queue, upTo: "v2-sync")
            try queue.write { db in
                for (index, (field, value)) in [("name", "받은 폴더"), ("sort_order", "1")].enumerated() {
                    try db.execute(sql: """
                        INSERT INTO change_log (change_id, device_id, timestamp, entity, entity_id, field, value)
                        VALUES (?, 'mac', 1, 'list_folder', 'f1', ?, ?)
                        """, arguments: ["c\(index)", field, value])
                }
            }
        }
        let store = try DoloopStore(path: path, deviceID: "iphone")
        #expect(try store.folders().map(\.name) == ["받은 폴더"])
    }

    @Test("어느 예전 버전에 머물다 업데이트해도 그동안 받은 비행, 색, 습관 시간, 마감이 채워진다", arguments: [
        "v2-sync", "v3-tasks", "v4-routines", "v5-trash", "v6-calendar", "v7-flight", "v8-label-color",
    ])
    func replayNewerTables(version: String) throws {
        let clock = TestClock("2026-11-23 10:00")
        let newer = try makeStore(device: "mac", clock: clock)
        let list = try newer.createList(name: "집")
        try newer.setListColor(id: list.id, to: 4)
        let flight = try newer.takeOff(FlightPlan(origin: "GMP", destination: "CJU"))
        let today = day("2026-11-23")
        let habit = try newer.createRoutine(RoutineDraft(title: "읽기", repeatRule: try daily(), minutes: 20), startDay: today).id
        try newer.finishRunStep(routineID: habit, on: today, seconds: 90)
        try newer.closeDay(today, note: "산책했다")

        let path = FileManager.default.temporaryDirectory.appendingPathComponent("doloop-old-\(UUID().uuidString).sqlite").path
        do {
            let queue = try DatabaseQueue(path: path)
            try Schema.migrator.migrate(queue, upTo: version)
            try queue.write { db in
                for entry in try newer.changeLog() {
                    try db.execute(sql: """
                        INSERT INTO change_log (change_id, device_id, timestamp, entity, entity_id, field, value) VALUES (?, ?, ?, ?, ?, ?, ?)
                        """, arguments: [entry.id, entry.deviceID, entry.timestamp, entry.entity, entry.entityID, entry.field, entry.value.databaseValue])
                }
            }
        }
        let store = try makeStore(device: "iphone", clock: clock, path: path)
        #expect(try store.lists().first?.color == 4)
        #expect(try store.activeFlight() == flight)
        #expect(try store.versions(ofRoutine: habit).last?.minutes == 20)
        #expect(try store.runSteps(on: today) == newer.runSteps(on: today))
        #expect(try store.dayClosing(on: today) == newer.dayClosing(on: today))
    }

    @Test("끝낸 날 기준이나 횟수 제한이 붙은 반복은 예전 버전이 모르는 종류 이름으로 저장한다")
    func extendedKind() throws {
        let plain = try RepeatRule(.everyDays(2)).storageValue
        let extended = try RepeatRule(.everyDays(2), basis: .completion).storageValue
        let limited = try RepeatRule(.everyWeeks(1, on: [.monday]), limit: 3).storageValue
        #expect(plain.contains(#""kind":"days""#))
        #expect(extended.contains(#""kind":"days+""#))
        #expect(limited.contains(#""kind":"weeks+""#))
        #expect(RepeatRule(storageValue: extended)?.basis == .completion)
    }
}
