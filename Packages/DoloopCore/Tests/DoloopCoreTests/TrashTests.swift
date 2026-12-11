import Foundation
import Testing
@testable import DoloopCore

@Suite("휴지통")
struct TrashTests {
    @Test("지운 것은 종류와 상관없이 휴지통에 들어가고 되살아난다")
    func allKinds() throws {
        let store = try makeStore()
        let folder = try store.createFolder(name: "회사")
        let list = try store.createList(name: "보고서", folderID: folder.id)
        let task = try store.createTask(TaskDraft(title: "초안", listID: list.id))
        let tag = try store.createTag(name: "급함")
        try store.setTags([tag.id], forTask: task.id)
        let mode = try store.createMode(name: "여행")
        let group = try store.createRoutineGroup(title: "아침")
        let routine = try store.createRoutine(RoutineDraft(title: "요가", repeatRule: try daily()))

        try store.deleteFolder(id: folder.id)
        try store.deleteList(id: list.id)
        try store.deleteTag(id: tag.id)
        try store.deleteMode(id: mode.id)
        try store.deleteRoutineGroup(id: group.id)
        try store.deleteRoutine(id: routine.id)
        let other = try store.createTask(TaskDraft(title: "버릴 일"))
        try store.deleteTask(id: other.id)
        let block = try store.createTimeBlock(TimeBlockDraft(title: "회의", day: day("2026-11-24"), start: WallTime("10:00")!, minutes: 60))
        try store.deleteTimeBlock(id: block.id)

        let trash = try store.trash()
        #expect(Set(trash.map(\.kind)) == Set(TrashKind.allCases))
        #expect(trash.first { $0.kind == .routine }?.title == "요가")
        #expect(try store.openTasks(inList: nil).map(\.id) == [task.id])

        for item in trash { try store.restore(item.kind, id: item.entityID) }
        #expect(try store.trash().isEmpty)
        #expect(try store.lists().first?.folderID == folder.id)
        #expect(try store.openTasks(inList: list.id).map(\.id) == [task.id])
        #expect(try store.tagIDs(forTasks: [task.id])[task.id] == [tag.id])
        #expect(try store.modes().map(\.id) == [mode.id])
        #expect(try store.routineGroups().map(\.id) == [group.id])
        #expect(try store.routines(on: day("2026-11-23")).map(\.routine.id) == [routine.id])
    }

    @Test("30일이 지나면 휴지통에서도 사라지고 되살릴 수 없다")
    func expires() throws {
        let clock = TestClock("2026-11-01 10:00")
        let store = try makeStore(clock: clock)
        let list = try store.createList(name: "옛 목록")
        let task = try store.createTask(TaskDraft(title: "옛 일"))
        try store.deleteList(id: list.id)
        try store.deleteTask(id: task.id)
        clock.set("2026-11-30 10:00")
        #expect(try store.trash().count == 2)
        clock.set("2026-12-01 10:01")
        #expect(try store.trash().isEmpty)
        #expect(try store.deletedTasks().isEmpty)
        #expect(throws: DoloopError.notFound) { try store.restore(.list, id: list.id) }
    }

    @Test("며칠 뒤 되살린 습관은 휴지통에 있던 날을 빠진 날로 세지 않는다")
    func routineGap() throws {
        let clock = TestClock("2026-11-20 10:00")
        let store = try makeStore(clock: clock)
        let routine = try store.createRoutine(RoutineDraft(title: "일기", repeatRule: try daily()), startDay: day("2026-11-17"))
        for value in 17...19 { try store.setRoutineStatus(id: routine.id, on: day("2026-11-\(value)"), to: .done) }
        try store.deleteRoutine(id: routine.id)
        clock.set("2026-11-23 17:40")
        let before = try store.daySummaries(from: day("2026-11-17"), through: day("2026-11-22"))
        try store.restore(.routine, id: routine.id)

        #expect(try store.daySummaries(from: day("2026-11-17"), through: day("2026-11-22")) == before)
        #expect(try store.routines(on: day("2026-11-21")).isEmpty)
        #expect(try store.routines(on: day("2026-11-23")).count == 1)
        #expect(throws: DoloopError.notScheduled) { try store.setRoutineStatus(id: routine.id, on: day("2026-11-21"), to: .done) }
        let history = try store.routineHistory(id: routine.id)
        #expect(history.streak.count == 3)
        #expect(history.marks[day("2026-11-21")] == nil)
    }

    @Test("되살린 모드는 휴지통에 있던 지난 날을 기본 모드로 두고 앞으로의 예약은 살린다")
    func modeGap() throws {
        let clock = TestClock("2026-11-20 10:00")
        let store = try makeStore(clock: clock)
        let travel = try store.createMode(name: "여행")
        try store.setMode(travel.id, on: [day("2026-11-21"), day("2026-11-25")])
        try store.deleteMode(id: travel.id)
        clock.set("2026-11-23 17:40")
        try store.restore(.mode, id: travel.id)
        #expect(try store.mode(on: day("2026-11-21")) == nil)
        #expect(try store.mode(on: day("2026-11-25"))?.id == travel.id)
    }

    @Test("휴지통이 생기기 전에 지운 습관도 원래 끝나는 날을 지킨다")
    func legacyRoutine() throws {
        let clock = TestClock("2026-11-20 10:00")
        let store = try makeStore(clock: clock)
        let ended = try store.createRoutine(RoutineDraft(title: "끝난 습관", repeatRule: try daily()), startDay: day("2026-11-01"))
        let open = try store.createRoutine(RoutineDraft(title: "계속 습관", repeatRule: try daily()), startDay: day("2026-11-01"))
        try store.deleteRoutine(id: ended.id)
        try store.deleteRoutine(id: open.id)
        // 예전 버전처럼 지우기 전의 끝나는 날이 없고, 끝난 습관은 11-10에 끝나 있었다.
        try store.dbQueue.write { db in
            try db.execute(sql: "UPDATE routine SET prior_finish_day = NULL")
            try db.execute(sql: "UPDATE routine SET finish_day = '2026-11-10' WHERE id = ?", arguments: [ended.id])
        }
        clock.set("2026-11-23 17:40")
        try store.restore(.routine, id: ended.id)
        try store.restore(.routine, id: open.id)
        #expect(try store.routine(id: ended.id)?.finishDay == day("2026-11-10"))
        #expect(try store.routine(id: open.id)?.finishDay == nil)
        #expect(try store.routines(on: day("2026-11-23")).map(\.routine.id) == [open.id])
        let prior = try store.dbQueue.read { db in try String.fetchOne(db, sql: "SELECT prior_finish_day FROM routine WHERE id = ?", arguments: [open.id]) }
        #expect(prior == nil)
    }

    @Test("같은 이름의 태그가 새로 생겼으면 옛 태그를 되살리지 않는다")
    func tagNameTaken() throws {
        let store = try makeStore()
        let old = try store.createTag(name: "급함")
        try store.deleteTag(id: old.id)
        _ = try store.createTag(name: "급함")
        #expect(throws: DoloopError.nameTaken) { try store.restore(.tag, id: old.id) }
        #expect(try store.tags().count == 1)
    }

    @Test("영구 삭제와 휴지통 비우기는 실행 취소로 휴지통에 돌아온다")
    func purgeAndUndo() throws {
        let store = try makeStore()
        let list = try store.createList(name: "목록")
        let parent = try store.createTask(TaskDraft(title: "상위"))
        let child = try store.createTask(TaskDraft(title: "하위", parentID: parent.id))
        try store.deleteList(id: list.id)
        try store.deleteTask(id: parent.id)

        try store.purge(.list, id: list.id)
        #expect(try store.trash().map(\.kind) == [.task])
        try store.unpurge(.list, id: list.id)
        #expect(try store.trash().count == 2)

        let emptied = try store.emptyTrash()
        #expect(emptied.count == 2)
        #expect(try store.trash().isEmpty)
        for item in emptied { try store.unpurge(item.kind, id: item.entityID) }
        #expect(try store.trash().count == 2)
        try store.restore(.task, id: parent.id)
        #expect(try store.task(id: child.id) != nil)
    }
}
