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

    @Test("iPhone에서 탭을 바꾸고 돌아와도 들어가 있던 목록에 할 일을 더한다")
    func phoneNavigation() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        let list = try #require(model.createList("집안일"))
        var navigation = PhoneNavigation()
        #expect(navigation.place == .today)

        func follow(_ change: (inout PhoneNavigation) -> Void) {
            change(&navigation)
            model.show(place: navigation.place)
        }
        follow { $0.tab = .lists }
        #expect(model.place == .inbox)
        follow { $0.listPath = [.list(list.id)] }
        #expect(model.place == .list(list.id))
        follow { $0.tab = .flight }
        #expect(model.place == .flight)
        follow { $0.tab = .lists }
        #expect(model.addTask("빨래"))
        #expect(model.listCounts[list.id] == 1)
        follow { $0.listPath = [] }
        #expect(model.addTask("우유 사기"))
        #expect(model.listCounts[""] == 1)

        follow { $0.tab = .today; $0.todayPath = [.run] }
        #expect(model.place == .run)
        follow { $0.tab = .calendar }
        #expect(model.place == .calendar)
        follow { $0.tab = .today }
        #expect(model.place == .run)
        follow { $0.todayPath = [] }
        #expect(model.place == .today)

        // 보고 있던 목록이 지워지면 목록 첫 화면으로 돌아온다.
        follow { $0.tab = .lists; $0.listPath = [.list(list.id)] }
        navigation.follow(model.place)
        #expect(navigation.listPath == [.list(list.id)])
        model.deleteList(list.id)
        navigation.follow(model.place)
        #expect(navigation.listPath.isEmpty)
        #expect(navigation.place == model.place)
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

@MainActor
@Suite("비행 화면")
struct FlightModelTests {
    /// 김포에서 제주로 갈 준비를 마친 모델.
    private func ready(_ clock: Clock) throws -> TodayModel {
        let model = try makeModel(clock)
        let flights = model.flights
        flights.depart(from: flights.airports.airport("GMP")!)
        flights.choose(flights.reachable.first { $0.id == "CJU" }!)
        flights.go(.seat)
        flights.pick(seat: "3A")
        return model
    }

    @Test("시간을 바꾸면 그 시간대의 목적지로 옮기고, 검색으로 고르면 시간이 따라온다")
    func booking() throws {
        let model = try makeModel(Clock("2026-11-23 10:00"))
        let flights = model.flights
        #expect(flights.origin == nil)
        flights.go(.seat)
        #expect(flights.stage == .booking)
        flights.depart(from: flights.airports.airport("GMP")!)
        #expect(flights.minimumMinutes == 20)
        #expect(flights.nearby.allSatisfy { abs($0.minutes - 50) <= 10 })
        #expect(flights.destination != nil)
        flights.setMinutes(0)
        #expect(flights.minutes == 20)
        flights.query = "하네다"
        flights.choose(try #require(flights.found.first))
        #expect(flights.destination?.id == "HND")
        #expect(flights.minutes == 105)
        flights.setMode(.time)
        #expect(flights.destination?.id == "HND")
        flights.draw()
        #expect(flights.destination?.id != "HND")
    }

    @Test("이륙부터 착륙까지: 습관은 달성, 고른 할 일만 끝내고 도착지에서 다시 출발한다")
    func fullFlight() throws {
        let clock = Clock("2026-11-23 10:00")
        let model = try ready(clock)
        #expect(model.add("~읽기"))
        #expect(model.add("보고서"))
        #expect(model.add("장보기"))
        let flights = model.flights
        for choice in flights.choices { flights.toggle(choice.link) }
        #expect(flights.links.count == 3)
        flights.go(.pass)
        flights.takeOff()
        #expect(flights.progress?.phase == .flying)
        #expect(flights.stage == .booking)
        clock.set("2026-11-23 11:00")
        #expect(flights.progress?.phase == .arrived)
        let links = try #require(flights.active?.links)
        let done = Set(links.filter { flights.choice($0).title != "장보기" })
        flights.land(.done, done: done)
        #expect(flights.active == nil)
        #expect(flights.finished?.destination == "CJU")
        #expect(Set(model.items.filter(\.isComplete).map(\.title)) == ["읽기", "보고서"])
        flights.prepareNext()
        #expect(flights.origin?.code == "CJU")
        #expect(flights.finished == nil)
        #expect(flights.links.isEmpty)
    }

    @Test("건너뛰면 빈 습관만 건너뜀이 되고, 이미 고른 습관은 그대로다")
    func skipped() throws {
        let clock = Clock("2026-11-23 10:00")
        let model = try ready(clock)
        #expect(model.add("~읽기"))
        #expect(model.add("~달리기"))
        let flights = model.flights
        for choice in flights.choices { flights.toggle(choice.link) }
        flights.takeOff()
        let run = try #require(model.items.first { $0.title == "달리기" })
        guard case .routine(let id) = run.id else { return }
        model.setStatus(id, to: .rest)
        clock.set("2026-11-23 11:00")
        flights.land(.skipped, done: [])
        #expect(model.items.first { $0.title == "읽기" }?.kind == .routine(.skipped))
        #expect(model.items.first { $0.title == "달리기" }?.kind == .routine(.rest))
    }

    @Test("새벽 4시를 넘겨 착륙해도 습관은 이륙한 날에 남는다")
    func overnight() throws {
        let clock = Clock("2026-11-24 03:30")
        let model = try ready(clock)
        #expect(model.add("~읽기"))
        let flights = model.flights
        let link = try #require(flights.choices.first?.link)
        flights.toggle(link)
        flights.takeOff()
        clock.set("2026-11-24 04:30")
        model.tick()
        flights.land(.done, done: [link])
        #expect(try model.store.record(ofRoutine: link.ownerID, on: day("2026-11-23"))?.status == .done)
        #expect(try model.store.record(ofRoutine: link.ownerID, on: day("2026-11-24")) == nil)
    }

    @Test("비행 중에 지운 할 일이 있어도 착륙한다")
    func deletedLink() throws {
        let clock = Clock("2026-11-23 10:00")
        let model = try ready(clock)
        #expect(model.add("보고서"))
        let flights = model.flights
        let link = try #require(flights.choices.first?.link)
        flights.toggle(link)
        flights.takeOff()
        model.delete(.task(link.ownerID))
        #expect(flights.summary(of: [link]) == "지운 일")
        clock.set("2026-11-23 11:00")
        flights.land(.done, done: [link])
        #expect(flights.active == nil)
        #expect(flights.missed == [link])
        #expect(model.errorMessage == nil)
    }

    @Test("지난 날을 보다가 비행으로 돌아오면 오늘 할 일을 연결한다")
    func backToToday() throws {
        let model = try ready(Clock("2026-11-23 10:00"))
        #expect(model.add("보고서"))
        model.show(place: .today)
        model.show(day: day("2026-11-22"))
        #expect(model.flights.stage == .seat)
        model.show(place: .flight)
        #expect(model.isToday)
        #expect(model.flights.choices.map(\.title) == ["보고서"])
    }

    @Test("고치지 않은 메모 칸은 다른 기기에서 고친 메모를 따르고 저장하지 않는다")
    func untouchedNote() {
        var draft = TextDraft("옛 메모")
        draft.update(saved: "다른 기기 메모")
        #expect(draft.text == "다른 기기 메모")
        #expect(draft.commit() == nil)
        draft.text = "내가 고친 메모"
        draft.update(saved: "또 바뀐 메모")
        #expect(draft.commit() == "내가 고친 메모")
        #expect(draft.commit() == nil)
    }

    @Test("올해가 아닌 날짜에는 연도를 붙인다")
    func datedText() {
        #expect(DayText.dated(day("2026-11-23"), now: day("2026-12-31")) == "11월 23일")
        #expect(DayText.dated(day("2026-11-23"), now: day("2027-01-01")) == "2026년 11월 23일")
    }

    @Test("비행 기록을 보고 와도 고르던 좌석이 남고, 다음 비행 준비는 탑승 준비로 간다")
    func logKeepsPlan() throws {
        let clock = Clock("2026-11-23 10:00")
        let model = try ready(clock)
        let flights = model.flights
        flights.go(.booking)
        flights.openLog()
        flights.closeLog()
        #expect(flights.seat == "3A")
        flights.openLog()
        flights.takeOff()
        clock.set("2026-11-23 11:00")
        flights.land(.done, done: [])
        flights.prepareNext()
        #expect(!flights.showingLog)
    }

    @Test("지구본은 왕복을 최근 비행의 색으로 한 번만 그리고, 이름이 같아도 색이 다르면 범례에 따로 보인다")
    func globeRoutes() throws {
        let clock = Clock("2026-11-23 10:00")
        let model = try makeModel(clock)
        let flights = model.flights
        let list = try model.store.createList(name: "운동")
        try model.store.setListColor(id: list.id, to: 1)
        let task = try model.store.createTask(TaskDraft(title: "스트레칭", dueDay: day("2026-11-23"), listID: list.id))
        let group = try model.store.createRoutineGroup(title: "운동")
        try model.store.setRoutineGroupColor(id: group.id, to: 3)
        let routine = try model.store.createRoutine(RoutineDraft(title: "달리기", repeatRule: try RepeatRule(.everyDays(1)), groupID: group.id))
        func fly(_ from: String, _ to: String, _ link: FlightLink, _ hour: Int) throws {
            clock.set("2026-11-23 \(hour):00")
            let id = try model.store.takeOff(FlightPlan(origin: from, destination: to, links: [link])).id
            clock.set("2026-11-23 \(hour + 1):00")
            try model.store.landFlight(id: id, .done)
        }
        try fly("GMP", "CJU", FlightLink(.task, id: task.id), 10)
        try fly("CJU", "GMP", FlightLink(.routine, id: routine.id), 12)
        try fly("GMP", "PUS", FlightLink(.task, id: task.id), 14)
        model.reload()
        flights.openLog()
        #expect(flights.flownRoutes.count == 3)
        #expect(flights.globeRoutes.map { [$0.origin, $0.destination] } == [["GMP", "PUS"], ["CJU", "GMP"]])
        #expect(flights.routeLegend.map(\.name) == ["운동", "운동"])
        #expect(flights.routeLegend.map(\.color) == [1, 3])
    }

    @Test("비행 기록을 거르고 정렬하고 메모를 고친다")
    func log() throws {
        let clock = Clock("2026-11-23 10:00")
        let model = try ready(clock)
        let flights = model.flights
        flights.takeOff()
        clock.set("2026-11-23 10:30")
        flights.abandon()
        flights.prepareNext()
        flights.choose(try #require(flights.reachable.first { $0.id == "CJU" }))
        flights.takeOff()
        clock.set("2026-11-23 12:00")
        flights.land(.done, done: [])
        #expect(flights.newCards == [.firstFlight])
        flights.setHomeCard(.firstFlight)
        #expect(flights.homeCard == .firstFlight)
        flights.openLog()
        #expect(flights.showingLog)
        #expect(flights.flownRoutes.count == 1)
        #expect(flights.finished == nil)
        #expect(flights.log.count == 2)
        #expect(flights.visits.map(\.code) == ["CJU", "GMP"])
        flights.logOldestFirst = true
        #expect(flights.shownLog.first?.progress(at: clock.now).phase == .abandoned)
        flights.logFilter = .done
        let done = try #require(flights.shownLog.first)
        #expect(flights.shownLog.count == 1)
        flights.saveNote("조용했다", for: done.id)
        #expect(flights.shownLog.first?.note == "조용했다")
        flights.closeLog()
        #expect(flights.stage == .booking)
    }

    @Test("도시 이름 뒤의 조사")
    func josa() {
        #expect(["제주", "서울", "홍콩", "Paris"].map(Josa.euro) == ["제주로", "서울로", "홍콩으로", "Paris로"])
    }

    @Test("포기하면 출발 공항에 남고, 할 일은 목록 색을 따른다")
    func abandonAndColor() throws {
        let clock = Clock("2026-11-23 10:00")
        let model = try ready(clock)
        let list = try model.store.createList(name: "집")
        _ = try model.store.createTask(TaskDraft(title: "청소", dueDay: day("2026-11-23"), listID: list.id))
        model.reload()
        let flights = model.flights
        #expect(flights.choices.first?.color == list.color)
        model.setListColor(list.id, to: 4)
        #expect(flights.choices.first?.color == 4)
        flights.takeOff()
        clock.set("2026-11-23 10:10")
        flights.abandon()
        #expect(flights.finished?.progress(at: clock.now).phase == .abandoned)
        #expect(flights.origin?.code == "GMP")
    }
}
