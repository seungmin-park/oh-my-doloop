import DoloopCore
import Foundation
import Testing

private let seoul = TimeZone(identifier: "Asia/Seoul")!

/// 테스트에서 시각을 옮기는 시계.
private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ text: String) { current = Clock.instant(text) }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func set(_ text: String) {
        lock.lock()
        defer { lock.unlock() }
        current = Clock.instant(text)
    }

    /// `2026-11-23 17:40`을 서울 시각으로 읽는다.
    static func instant(_ text: String) -> Date {
        let parts = text.split(separator: " ")
        let date = parts[0].split(separator: "-").map { Int($0)! }
        let time = parts[1].split(separator: ":").map { Int($0)! }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        return calendar.date(from: DateComponents(year: date[0], month: date[1], day: date[2], hour: time[0], minute: time[1]))!
    }
}

@MainActor
private func makeModel(_ clock: Clock) throws -> TodayModel {
    let store = try DoloopStore(path: nil, deviceID: "test", timeZone: { seoul }, clock: { clock.now })
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = seoul
    return TodayModel(store: store, clock: { clock.now }, calendar: calendar)
}

private func day(_ text: String) -> LogicalDay { LogicalDay(text)! }

@MainActor
@Suite("오늘 화면")
struct TodayModelTests {
    @Test("새벽 4시를 넘기면 오늘로 넘어가고 새 날에 기록한다")
    func rollover() throws {
        let clock = Clock("2026-11-23 03:50")
        let model = try makeModel(clock)
        #expect(model.day == day("2026-11-22"))
        #expect(model.add("~스트레칭"))
        guard case .routine(let id) = model.selection else { Issue.record("습관이 골라지지 않음"); return }

        clock.set("2026-11-23 04:10")
        model.tick()
        #expect(model.day == day("2026-11-23"))
        #expect(model.isToday)

        model.toggle(.routine(id))
        #expect(try model.store.record(ofRoutine: id, on: day("2026-11-23"))?.status == .done)
        #expect(try model.store.record(ofRoutine: id, on: day("2026-11-22")) == nil)
    }

    @Test("지난날을 보던 중이면 날이 바뀌어도 그날을 계속 보여 준다")
    func rolloverWhileViewingPast() throws {
        let clock = Clock("2026-11-23 23:50")
        let model = try makeModel(clock)
        model.show(day: day("2026-11-21"))
        clock.set("2026-11-24 04:01")
        model.tick()
        #expect(model.day == day("2026-11-21"))
        #expect(model.today == day("2026-11-24"))
        #expect(!model.isToday)
    }

    @Test("물결표로 시작하면 습관, 아니면 오늘 할 일로 더한다")
    func add() throws {
        let model = try makeModel(Clock("2026-11-23 17:40"))
        #expect(model.add("  빨래 개기 "))
        #expect(model.add("~ 스트레칭"))
        #expect(!model.add("   "))
        #expect(!model.add("~"))
        let titles = model.items.map(\.title)
        #expect(titles.contains("빨래 개기"))
        #expect(titles.contains("스트레칭"))
        let task = model.tasks.values.first { $0.title == "빨래 개기" }
        #expect(task?.dueDay == day("2026-11-23"))
        #expect(model.routines.values.contains { $0.version.title == "스트레칭" })
    }

    @Test("알림 띠와 ⌘Z로 같은 동작을 두 번 되돌리지 않는다")
    func undoOnce() throws {
        let model = try makeModel(Clock("2026-11-23 17:40"))
        let manager = UndoManager()
        manager.groupsByEvent = false
        model.undoManager = manager
        manager.beginUndoGrouping()
        #expect(model.add("빨래 개기"))
        manager.endUndoGrouping()

        manager.undo()
        #expect(model.items.isEmpty)
        model.undo()
        #expect(model.errorMessage == nil)
        #expect(model.items.isEmpty)
    }

    @Test("알림 띠로 되돌리면 ⌘Z 기록에서도 빠진다")
    func toastUndoClearsManager() throws {
        let model = try makeModel(Clock("2026-11-23 17:40"))
        let manager = UndoManager()
        manager.groupsByEvent = false
        model.undoManager = manager
        manager.beginUndoGrouping()
        #expect(model.add("빨래 개기"))
        manager.endUndoGrouping()
        model.undo()
        #expect(model.items.isEmpty)
        #expect(!manager.canUndo)
    }

    @Test("지난날 화면에서는 습관을 지우지 않는다")
    func noRoutineDeleteInPast() throws {
        let clock = Clock("2026-11-23 17:40")
        let model = try makeModel(clock)
        model.add("~일기")
        guard case .routine(let id) = model.selection else { Issue.record("습관 없음"); return }
        clock.set("2026-11-24 09:00")
        model.tick()
        model.show(day: LogicalDay("2026-11-23")!)
        model.delete(.routine(id))
        #expect(model.errorMessage != nil)
        #expect(try model.store.routine(id: id) != nil)
    }

    @Test("새벽 4시 직후 체크는 tick을 기다리지 않고 새 날에 들어간다")
    func writeAfterBoundary() throws {
        let clock = Clock("2026-11-23 03:59")
        let model = try makeModel(clock)
        model.add("~물 마시기")
        guard case .routine(let id) = model.selection else { Issue.record("습관 없음"); return }
        clock.set("2026-11-23 04:00")
        model.toggle(.routine(id))
        #expect(try model.store.record(ofRoutine: id, on: LogicalDay("2026-11-23")!)?.status == .done)
    }

    @Test("지운 습관을 되돌리면 오늘 기록과 함께 돌아온다")
    func deleteUndo() throws {
        let model = try makeModel(Clock("2026-11-23 17:40"))
        model.add("~일기")
        guard case .routine(let id) = model.selection else { Issue.record("습관 없음"); return }
        model.setStatus(id, to: .rest)
        model.delete(.routine(id))
        #expect(model.routines[id] == nil)
        model.undo()
        #expect(model.routines[id]?.status == .rest)
    }

    @Test("상태를 바꾼 뒤 되돌리면 이전 상태로 돌아간다")
    func statusUndo() throws {
        let model = try makeModel(Clock("2026-11-23 17:40"))
        model.add("~달리기")
        guard case .routine(let id) = model.selection else { Issue.record("습관 없음"); return }
        model.setStatus(id, to: .skipped)
        model.setStatus(id, to: .done)
        model.undo()
        #expect(model.routines[id]?.status == .skipped)
    }

    @Test("지금 표시는 시각이나 시간대 시작이 지난 항목 아래에 온다")
    func nowPosition() throws {
        let model = try makeModel(Clock("2026-11-23 17:40"))
        let item = { (schedule: Schedule) in
            TodayItem(id: .task("x"), kind: .task(isDone: false, weight: .light, dueDay: nil), title: "x", context: "", schedule: schedule, createdAt: Date())
        }
        #expect(model.isBeforeNow(item(.band(.morning))))
        #expect(model.isBeforeNow(item(.band(.day))))
        #expect(!model.isBeforeNow(item(.band(.evening))))
        #expect(model.isBeforeNow(item(.time(WallTime(hour: 17, minute: 40)!))))
        #expect(!model.isBeforeNow(item(.time(WallTime(hour: 18, minute: 30)!))))
        #expect(!model.isBeforeNow(item(.none)))
    }

    @Test("새벽 1시의 지금은 저녁 시간대 끝이다")
    func nowAfterMidnight() throws {
        let model = try makeModel(Clock("2026-11-24 01:00"))
        #expect(model.minutesFromDayStart(Clock.instant("2026-11-24 01:00")) == 21 * 60)
        let late = TodayItem(id: .task("x"), kind: .task(isDone: false, weight: .light, dueDay: nil), title: "x", context: "", schedule: .time(WallTime(hour: 0, minute: 30)!), createdAt: Date())
        #expect(model.isBeforeNow(late))
    }

    @Test("할 일 폼은 바꾼 필드만 저장하고 그 필드만 되돌린다")
    func taskFormPatch() throws {
        let model = try makeModel(Clock("2026-11-23 17:40"))
        model.add("장보기")
        guard case .task(let id) = model.selection, let task = model.tasks[id] else { Issue.record("할 일 없음"); return }
        var form = TaskForm(task)
        form.weight = .heavy
        #expect(form.patch() == TaskPatch(weight: .heavy))
        #expect(form.revert() == TaskPatch(weight: .light))
        model.save(task: id, form)
        #expect(model.tasks[id]?.weight == .heavy)
        model.undo()
        #expect(model.tasks[id]?.weight == .light)
    }

    @Test("폼을 연 뒤 다른 곳에서 고친 필드는 저장할 때 덮지 않는다")
    func formKeepsOtherEdits() throws {
        let model = try makeModel(Clock("2026-11-23 17:40"))
        model.add("장보기")
        guard case .task(let id) = model.selection, let task = model.tasks[id] else { Issue.record("할 일 없음"); return }
        var form = TaskForm(task)
        try model.store.updateTask(id: id, TaskPatch(note: "다른 창에서 쓴 메모"))
        model.reload()
        form.title = "장보기 목록"
        model.save(task: id, form)
        #expect(model.tasks[id]?.title == "장보기 목록")
        #expect(model.tasks[id]?.note == "다른 창에서 쓴 메모")
    }

    @Test("어제 끝내지 못한 일은 오늘 화면에 남는다")
    func overdueStays() throws {
        let clock = Clock("2026-11-23 17:40")
        let model = try makeModel(clock)
        model.add("세금 자료")
        clock.set("2026-11-24 09:00")
        model.tick()
        #expect(model.items.map(\.title) == ["세금 자료"])
        model.show(day: LogicalDay("2026-11-23")!)
        #expect(model.items.map(\.title) == ["세금 자료"])
    }

    @Test("받침에 맞춰 을·를을 붙인다")
    func josa() {
        #expect(Josa.eulReul("빨래 개기") == "빨래 개기를")
        #expect(Josa.eulReul("스트레칭") == "스트레칭을")
        #expect(Josa.eulReul("Run") == "Run를")
    }
}

@MainActor
@Suite("목록 화면")
struct TaskPlacesTests {
    @Test("지난 일은 하루 줄기에서 빠져 따로 모이고, 모두 오늘로 옮긴 뒤 되돌릴 수 있다")
    func overdueSection() throws {
        let clock = Clock("2026-11-23 17:40")
        let model = try makeModel(clock)
        model.add("세금 자료")
        clock.set("2026-11-24 09:00")
        model.tick()
        #expect(model.overdueItems.map(\.title) == ["세금 자료"])
        #expect(model.items(in: .anytime).isEmpty)
        model.moveOverdueToToday()
        #expect(model.overdueItems.isEmpty)
        #expect(model.items(in: .anytime).map(\.title) == ["세금 자료"])
        model.undo()
        #expect(model.overdueItems.map(\.title) == ["세금 자료"])
    }

    @Test("목록을 고르면 그 목록에 할 일을 더하고, 무게로 묶어 본다")
    func addInList() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        let list = try #require(model.createList("집안일"))
        #expect(model.place == .list(list.id))
        #expect(model.addTask("빨래"))
        #expect(model.addTask("대청소"))
        guard case .task(let id) = model.selection else { Issue.record("고른 일 없음"); return }
        model.update(task: id, TaskPatch(weight: .heavy))
        #expect(model.placeTasks.count == 2)
        #expect(model.listCounts[list.id] == 2)
        model.groupByWeight = true
        #expect(model.placeSections.map(\.title) == ["무거운 일, 1시간 이상", "가벼운 일, 30분 이내"])
        model.undo()
        #expect(model.tasks[id]?.weight == .light)
    }

    @Test("태그 화면에서 더한 일에는 그 태그가 붙고, 지운 일은 휴지통에 보인다")
    func tagAndTrash() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        let tag = try model.store.createTag(name: "급함")
        model.show(place: .tag(tag.id))
        #expect(model.addTask("전화하기"))
        guard case .task(let id) = model.selection else { Issue.record("고른 일 없음"); return }
        #expect(model.tagNames(of: id) == ["급함"])
        model.deleteTask(id)
        model.show(place: .trash)
        #expect(model.trashTasks.map(\.title) == ["전화하기"])
        model.restoreFromTrash(id)
        #expect(model.trashTasks.isEmpty)
    }

    @Test("상세 칸에서 체크 항목과 하위 작업을 더하고 체크한다")
    func detail() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        model.show(place: .inbox)
        model.addTask("여행 준비")
        guard case .task(let id) = model.selection else { Issue.record("고른 일 없음"); return }
        model.addChecklistItem("여권", to: id)
        model.addSubtask("숙소 예약", to: id)
        let detail = try #require(model.detail(of: id))
        #expect(detail.checklist.map(\.title) == ["여권"])
        #expect(detail.subtasks.map(\.task.title) == ["숙소 예약"])
        model.toggleChecklistItem(detail.checklist[0])
        #expect(model.detail(of: id)?.checklist.first?.isDone == true)
        model.toggleTask(detail.subtasks[0].task.id)
        #expect(model.detail(of: id)?.subtasks.first?.isDone == true)
    }
}

@MainActor
@Suite("루틴 갖추기")
struct RoutinePlanModelTests {
    @Test("하루 여러 번 하는 습관은 누를 때마다 세고, 실행 취소하면 앞 횟수로 돌아간다")
    func counts() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        let routine = try model.store.createRoutine(RoutineDraft(title: "물 한 잔", repeatRule: try RepeatRule(.everyDays(1)), maxCountPerDay: 2))
        model.reload()
        model.toggle(.routine(routine.id))
        #expect(model.items.first?.habit?.count == 1)
        #expect(model.routines[routine.id]?.status == .empty)
        model.toggle(.routine(routine.id))
        #expect(model.routines[routine.id]?.status == .done)
        model.undo()
        #expect(model.routines[routine.id]?.status == .empty)
        #expect(model.routines[routine.id]?.record?.count == 1)
    }

    @Test("행에 연속 기록을, 주간 띠에 신호등을 보여 준다")
    func streakAndLights() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        let routine = try model.store.createRoutine(RoutineDraft(title: "일기", repeatRule: try RepeatRule(.everyDays(1))), startDay: day("2026-11-21"))
        try model.store.setRoutineStatus(id: routine.id, on: day("2026-11-21"), to: .done)
        try model.store.setRoutineStatus(id: routine.id, on: day("2026-11-22"), to: .done)
        model.reload()
        #expect(model.items.first?.habit?.streak == 2)
        #expect(model.weekLights[day("2026-11-22")] == .green)
        #expect(model.weekLights[day("2026-11-20")] == .empty)
        #expect(model.monthLights(day("2026-11-05"))[day("2026-11-21")] == .green)
    }

    @Test("오늘의 모드를 바꾸면 그 모드의 습관만 나온다")
    func todayMode() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        let travel = try model.store.createMode(name: "여행")
        _ = try model.store.createRoutine(RoutineDraft(title: "요가", repeatRule: try RepeatRule(.everyDays(1)), modeIDs: [Mode.defaultID]))
        _ = try model.store.createRoutine(RoutineDraft(title: "여행 일기", repeatRule: try RepeatRule(.everyDays(1)), modeIDs: [travel.id]))
        model.reload()
        #expect(model.items.map(\.title) == ["요가"])
        model.setTodayMode(travel.id)
        #expect(model.currentMode?.name == "여행")
        #expect(model.items.map(\.title) == ["여행 일기"])
        model.undo()
        #expect(model.currentMode == nil)
    }

    @Test("습관 폼에서 묶음과 모드를 고르면 내일부터 적용된다")
    func formGroupAndModes() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        let group = try model.store.createRoutineGroup(title: "아침")
        let travel = try model.store.createMode(name: "여행")
        let routine = try model.store.createRoutine(RoutineDraft(title: "요가", repeatRule: try RepeatRule(.everyDays(1))))
        model.reload()
        var form = RoutineForm(try #require(model.latestVersion(ofRoutine: routine.id)))
        form.groupID = group.id
        form.modeIDs = [travel.id]
        model.save(routine: routine.id, form)
        let latest = try #require(model.latestVersion(ofRoutine: routine.id))
        #expect(latest.groupID == group.id)
        #expect(latest.modeIDs == [travel.id])
        #expect(model.items.count == 1)
    }
}

@MainActor
@Suite("휴지통과 실행 취소")
struct TrashModelTests {
    @Test("목록·태그·모드·묶음을 지우면 실행 취소로 되돌릴 수 있다")
    func deleteUndo() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        let list = try #require(model.createList("회사"))
        model.addTask("보고서")
        let tag = try model.store.createTag(name: "급함")
        model.createMode("여행")
        model.createRoutineGroup("아침")
        model.reload()

        model.deleteList(list.id)
        #expect(model.lists.isEmpty)
        model.undo()
        #expect(model.lists.map(\.id) == [list.id])
        #expect(try model.store.openTasks(inList: list.id).map(\.title) == ["보고서"])

        model.deleteTag(tag.id)
        model.undo()
        #expect(model.tags.map(\.id) == [tag.id])

        let mode = try #require(model.modes.first)
        model.deleteMode(mode.id)
        #expect(model.modes.isEmpty)
        model.undo()
        #expect(model.modes.map(\.id) == [mode.id])

        let group = try #require(model.routineGroups.first)
        model.deleteRoutineGroup(group.id)
        model.undo()
        #expect(model.routineGroups.map(\.id) == [group.id])
    }

    @Test("모드 예약을 실행 취소하면 날마다 앞의 모드로 돌아간다")
    func scheduleUndo() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        let travel = try model.store.createMode(name: "여행")
        let home = try model.store.createMode(name: "집")
        try model.store.setMode(travel.id, on: [day("2026-11-25")])
        model.reload()
        let before = try model.store.modeSchedule(from: day("2026-11-24"), through: day("2026-11-26"))
        model.scheduleMode(home.id, from: day("2026-11-24"), through: day("2026-11-26"))
        #expect(try model.store.modeSchedule(from: day("2026-11-24"), through: day("2026-11-26")).map(\.modeID) == [home.id, home.id, home.id])
        model.undo()
        #expect(try model.store.modeSchedule(from: day("2026-11-24"), through: day("2026-11-26")) == before)
    }

    @Test("휴지통에서 되살리고, 영구 삭제와 비우기도 실행 취소한다")
    func trashScreen() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        let list = try #require(model.createList("옛 목록"))
        model.deleteList(list.id)
        model.add("~요가")
        guard case .routine(let routineID) = model.selection else { Issue.record("습관 없음"); return }
        model.delete(.routine(routineID))
        model.show(place: .trash)
        #expect(Set(model.trashItems.map(\.kind)) == [.list, .routine])

        let routineItem = try #require(model.trashItems.first { $0.kind == .routine })
        model.purge(routineItem)
        #expect(model.trashItems.map(\.kind) == [.list])
        model.undo()
        #expect(model.trashItems.count == 2)

        model.emptyTrash()
        #expect(model.trashItems.isEmpty)
        model.undo()
        #expect(model.trashItems.count == 2)

        let listItem = try #require(model.trashItems.first { $0.kind == .list })
        model.restoreFromTrash(listItem)
        #expect(model.lists.map(\.id) == [list.id])
        #expect(model.trashItems.map(\.kind) == [.routine])
    }
}

@MainActor
@Suite("캘린더")
struct CalendarModelTests {
    @Test("시간 안 정한 일을 놓고, 실행 취소하면 날짜 없는 일로 돌아간다")
    func placeAndUndo() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        let task = try model.store.createTask(TaskDraft(title: "기획서", weight: .heavy))
        model.show(place: .calendar)
        #expect(model.calendarPool.map(\.id) == [task.id])
        model.place(taskID: task.id, on: day("2026-11-25"), at: WallTime("14:00")!)
        #expect(model.calendarPool.isEmpty)
        #expect(model.calendarDay(day("2026-11-25"))?.blocks.map(\.title) == ["기획서"])
        model.undo()
        #expect(try model.store.task(id: task.id)?.dueDay == nil)
        #expect(model.calendarPool.map(\.id) == [task.id])

        try model.store.createTimeBlock(TimeBlockDraft(title: "회의", day: day("2026-11-25"), start: WallTime("14:00")!, minutes: 60))
        model.place(taskID: task.id, on: day("2026-11-25"), at: WallTime("14:00")!)
        #expect(model.errorMessage == "그 시간에 다른 일정이 있습니다")
    }

    @Test("넘친 날을 알리고 가장 가벼운 일을 다음 날로 옮긴다")
    func relieve() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        try model.store.createTimeBlock(TimeBlockDraft(title: "행사", day: day("2026-11-24"), start: WallTime("07:00")!, minutes: 930))
        try model.store.createTask(TaskDraft(title: "보고서", dueDay: day("2026-11-24"), weight: .heavy))
        model.show(place: .calendar)
        #expect(model.firstOverDay?.day == day("2026-11-24"))
        model.relieve(day("2026-11-24"))
        #expect(model.firstOverDay == nil)
        #expect(model.calendarDay(day("2026-11-25"))?.unplaced.map(\.task.title) == ["보고서"])
        model.undo()
        #expect(model.firstOverDay?.day == day("2026-11-24"))
    }

    @Test("월 보기는 그달 하루하루를 보여 준다")
    func month() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        model.show(place: .calendar)
        model.showCalendar(month: true)
        #expect(model.calendarDays.count == 30)
        #expect(model.calendarDays.first?.day == day("2026-11-01"))
    }
}
