import DoloopCore
import Foundation
import Testing

private let seoul = TimeZone(identifier: "Asia/Seoul")!

private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(_ text: String) { current = Clock.instant(text) }
    var now: Date { lock.withLock { current } }
    func set(_ text: String) { lock.withLock { current = Clock.instant(text) } }

    static func instant(_ text: String) -> Date {
        let numbers = text.split { "- :".contains($0) }.map { Int($0)! }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        return calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: numbers[3], minute: numbers[4], second: numbers.count > 5 ? numbers[5] : 0))!
    }
}

private func day(_ text: String) -> LogicalDay { LogicalDay(text)! }

@MainActor
private struct Fixture {
    let clock: Clock
    let store: DoloopStore
    let defaults: UserDefaults
    let model: TodayModel

    init(_ time: String = "2026-11-23 08:00") throws {
        clock = Clock(time)
        let clock = clock
        store = try DoloopStore(path: nil, deviceID: "test", timeZone: { seoul }, clock: { clock.now })
        defaults = UserDefaults(suiteName: "doloop.test.\(UUID().uuidString)")!
        model = Fixture.model(store, clock, defaults)
    }

    static func model(_ store: DoloopStore, _ clock: Clock, _ defaults: UserDefaults) -> TodayModel {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        return TodayModel(store: store, clock: { clock.now }, calendar: calendar, runDefaults: defaults)
    }

    @discardableResult
    func habit(_ title: String, _ schedule: Schedule = .band(.morning), minutes: Int? = nil, group: String? = nil, count: Int = 1) throws -> String {
        let id = try store.createRoutine(RoutineDraft(title: title, schedule: schedule, repeatRule: try RepeatRule(.everyDays(1)), maxCountPerDay: count, groupID: group, minutes: minutes), startDay: day("2026-11-20")).id
        model.reload()
        return id
    }

    func status(_ id: String) throws -> RoutineStatus? { try store.record(ofRoutine: id, on: day("2026-11-23"))?.status }
}

@MainActor
@Suite("루틴 순서대로 실행")
struct RunModelTests {
    @Test("시간대와 묶음의 남은 습관만 모으고, 시간을 정하지 않은 습관은 1분이다")
    func sources() throws {
        let f = try Fixture()
        let group = try f.store.createRoutineGroup(title: "운동")
        let read = try f.habit("읽기", minutes: 20)
        try f.habit("비타민")
        try f.habit("달리기", .band(.evening), minutes: 30, group: group.id)
        f.model.setStatus(read, to: .rest)
        let sources = f.model.runs.sources
        #expect(sources.map(\.title) == ["아침 루틴", "저녁 루틴", "운동"])
        #expect(sources[0].steps.map(\.title) == ["비타민"])
        #expect(sources[0].minutes == 1)
        #expect(sources[0].settled == 1 && sources[0].total == 2)
    }

    @Test("초과 시간을 세고 스스로 끝나지 않으며, 정지한 시간은 빼고, 넘긴 습관은 빈칸으로 남는다")
    func fullRun() throws {
        let f = try Fixture("2026-11-23 07:59")
        let read = try f.habit("읽기", minutes: 2)
        f.clock.set("2026-11-23 08:00")
        let water = try f.habit("물")
        let runs = f.model.runs
        runs.start(runs.sources[0])
        #expect(runs.run?.plannedEnd == Clock.instant("2026-11-23 08:03"))
        f.clock.set("2026-11-23 08:01")
        runs.togglePause()
        f.clock.set("2026-11-23 08:30")
        #expect(runs.run?.remaining(at: f.clock.now) == 60)
        runs.togglePause()
        f.clock.set("2026-11-23 08:32")
        #expect(runs.run?.remaining(at: f.clock.now) == -60)
        #expect(runs.run?.current?.title == "읽기")
        runs.finishStep()
        #expect(try f.status(read) == .done)
        #expect(f.model.runSeconds[read] == 180)
        #expect(runs.run?.current?.title == "물")
        #expect(runs.run?.elapsed(at: f.clock.now) == 0)
        runs.passStep()
        #expect(runs.run?.isFinished == true)
        #expect(runs.run?.totalSeconds == 180)
        #expect(try f.status(water) == nil)
        runs.close()
        #expect(runs.run == nil)
        #expect(runs.sources[0].steps.map(\.title) == ["물"])
    }

    @Test("하루 여러 번 하는 습관은 한 번만 세고, 다 채워야 달성이다")
    func counted() throws {
        let f = try Fixture()
        let water = try f.habit("물", count: 2)
        let runs = f.model.runs
        runs.start(runs.sources[0])
        f.clock.set("2026-11-23 08:01")
        runs.finishStep()
        #expect(runs.run?.steps[0].result == .counted(60, count: 1, of: 2))
        #expect(runs.run?.doneCount == 0)
        #expect(runs.run?.totalSeconds == 60)
        runs.close()
        #expect(runs.sources[0].steps.map(\.title) == ["물"])
        runs.start(runs.sources[0])
        f.clock.set("2026-11-23 08:02")
        runs.finishStep()
        #expect(runs.run?.steps[0].result == .done(60))
        #expect(try f.status(water) == .done)
    }

    @Test("앱을 껐다 켜도 이어지고 그동안의 시간도 센다")
    func restore() throws {
        let f = try Fixture()
        try f.habit("읽기", minutes: 10)
        f.model.runs.start(f.model.runs.sources[0])
        f.clock.set("2026-11-23 08:04")
        let reopened = Fixture.model(f.store, f.clock, f.defaults)
        #expect(reopened.runs.run?.remaining(at: f.clock.now) == 360)
        reopened.runs.close()
        #expect(Fixture.model(f.store, f.clock, f.defaults).runs.run == nil)
    }

    @Test("새벽 4시를 넘겨 끝내도 시작한 날의 기록이 되고, 실행 중 지운 습관은 넘긴다")
    func edges() throws {
        let f = try Fixture("2026-11-24 03:50")
        let read = try f.habit("읽기")
        let gone = try f.habit("지울 습관")
        let runs = f.model.runs
        runs.start(runs.sources[0])
        try f.store.deleteRoutine(id: gone)
        f.clock.set("2026-11-24 04:05")
        f.model.tick()
        runs.finishStep()
        #expect(try f.status(read) == .done)
        runs.finishStep()
        #expect(f.model.errorMessage?.contains("지울 습관") == true)
        #expect(runs.run?.steps.last?.result == .passed)
    }
}

@MainActor
@Suite("하루 마감")
struct ClosingModelTests {
    private let today = day("2026-11-23")

    @Test("남은 일을 정해야 마칠 수 있고, 날짜 없는 일과 반복하는 일은 막지 않는다")
    func unsettled() throws {
        let f = try Fixture("2026-11-23 22:00")
        let late = try f.store.createTask(TaskDraft(title: "밀린 일", dueDay: day("2026-11-21")))
        let due = try f.store.createTask(TaskDraft(title: "오늘 일", dueDay: today))
        _ = try f.store.createTask(TaskDraft(title: "언젠가"))
        _ = try f.store.createTask(TaskDraft(title: "매일", dueDay: today, repeatRule: try RepeatRule(.everyDays(1))))
        f.model.reload()
        #expect(Set(f.model.unsettledTasks.map(\.title)) == ["밀린 일", "오늘 일"])
        #expect(!f.model.closeDay(today, note: "메모"))
        #expect(!f.model.closing.isClosed)
        f.model.deferToTomorrow([late])
        #expect(try f.store.task(id: late.id)?.dueDay == day("2026-11-24"))
        f.model.undo()
        #expect(try f.store.task(id: late.id)?.dueDay == day("2026-11-21"))
        let undo = UndoManager()
        f.model.undoManager = undo
        f.model.deferToTomorrow(f.model.unsettledTasks)
        #expect(undo.canUndo)
        #expect(try f.store.task(id: due.id)?.dueDay == day("2026-11-24"))
        #expect(f.model.toast != nil)
        #expect(f.model.closeDay(today, note: "메모"))
        #expect(f.model.toast == nil)
        // 마친 뒤의 ⌘Z는 남은 일을 오늘로 되돌리지 않는다.
        undo.undo()
        #expect(try f.store.task(id: due.id)?.dueDay == day("2026-11-24"))
        #expect(f.model.unsettledTasks.isEmpty)
        #expect(f.model.closing.isClosed)
        #expect(f.model.closing.note == "메모")
    }

    @Test("새벽 4시를 넘긴 뒤에는 보이던 날도, 새 날도 마감하지 않는다")
    func rollover() throws {
        let f = try Fixture("2026-11-24 03:59")
        f.clock.set("2026-11-24 04:00")
        #expect(!f.model.closeDay(today, note: "어제 회고"))
        #expect(try !f.store.dayClosing(on: day("2026-11-24")).isClosed)
        #expect(f.model.errorMessage != nil)
    }

    @Test("저장소가 빈칸을 빼고 돌려줘도 쓰던 글이 바뀌지 않는다")
    func draftKeepsSpaces() {
        var draft = TextDraft("")
        draft.text = "오늘 "
        #expect(draft.commit() == "오늘 ")
        draft.update(saved: "오늘")
        #expect(draft.text == "오늘 ")
        #expect(draft.commit() == nil)
        // 빈칸만 다른 채로 두었으면 다른 기기의 수정을 따른다.
        draft.update(saved: "산책")
        #expect(draft.text == "산책")
    }

    @Test("지금 시각은 24시간제다")
    func clockText() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        #expect(DayText.clock(Clock.instant("2026-11-23 19:05"), calendar: calendar) == "19:05")
    }

    @Test("마치면 비운 습관이 미달이 되고, 다시 열면 풀린다. 다음 날은 열린 채로 시작한다")
    func closeAndReopen() throws {
        let f = try Fixture("2026-11-23 22:00")
        try f.habit("읽기")
        #expect(f.model.weekLights[today] == .empty)
        #expect(f.model.closeDay(today, note: ""))
        #expect(f.model.weekLights[today] == .red)
        f.model.reopenDay()
        #expect(f.model.weekLights[today] == .empty)
        #expect(f.model.closeDay(today, note: ""))
        f.clock.set("2026-11-24 09:00")
        f.model.tick()
        #expect(!f.model.closing.isClosed)
        #expect(f.model.closing.day == day("2026-11-24"))
    }
}
