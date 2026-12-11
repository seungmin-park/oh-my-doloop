import Foundation
import Testing
@testable import DoloopCore

/// 오늘은 2026-11-23 월요일 17:40이다.
@Suite("캘린더")
struct CalendarTests {
    private func time(_ text: String) -> WallTime { WallTime(text)! }

    @Test("빈 시간은 7~23시에서 고정 일정과 시각 있는 습관을 뺀 시간이고, 겹치면 한 번만 뺀다")
    func freeTime() throws {
        let store = try makeStore()
        try store.createTimeBlock(TimeBlockDraft(title: "회사", day: day("2026-11-23"), start: time("09:00"), minutes: 540, repeatRule: try RepeatRule(.workdays)))
        try store.createTimeBlock(TimeBlockDraft(title: "점심 약속", day: day("2026-11-23"), start: time("12:00"), minutes: 60))
        _ = try store.createRoutine(RoutineDraft(title: "요가", schedule: .time(time("07:30")), repeatRule: try daily()))
        _ = try store.createRoutine(RoutineDraft(title: "일기", schedule: .band(.evening), repeatRule: try daily()))
        let monday = try store.calendarDay(day("2026-11-23"))
        #expect(monday.freeMinutes == 960 - 540 - 30)
        #expect(monday.blocks.map(\.title) == ["요가", "회사", "점심 약속"])
        let saturday = try store.calendarDay(day("2026-11-28"))
        #expect(saturday.freeMinutes == 960 - 30)
    }

    @Test("담은 시간이 빈 시간을 넘으면 넘친 날이다")
    func overload() throws {
        let store = try makeStore()
        try store.createTimeBlock(TimeBlockDraft(title: "종일 행사", day: day("2026-11-24"), start: time("07:00"), minutes: 900))
        try store.createTask(TaskDraft(title: "보고서", dueDay: day("2026-11-24"), weight: .heavy))
        var tuesday = try store.calendarDay(day("2026-11-24"))
        #expect(tuesday.loadMinutes == 60)
        #expect(tuesday.freeMinutes == 60)
        #expect(!tuesday.isOver)
        let light = try store.createTask(TaskDraft(title: "메일", dueDay: day("2026-11-24"), weight: .light))
        tuesday = try store.calendarDay(day("2026-11-24"))
        #expect(tuesday.isOver)

        let moved = try store.moveLightestTask(from: day("2026-11-24"))
        #expect(moved?.id == light.id)
        #expect(moved?.dueDay == day("2026-11-25"))
        #expect(!(try store.calendarDay(day("2026-11-24")).isOver))

        // 끝낸 일은 담은 시간에서 빠진다.
        let done = try store.createTask(TaskDraft(title: "끝낸 일", dueDay: day("2026-11-23"), weight: .heavy))
        try store.completeTask(id: done.id)
        #expect(try store.calendarDay(day("2026-11-23")).loadMinutes == 0)
    }

    @Test("할 일을 빈 칸에 놓으면 그날 그 시각이 되고, 겹치거나 시간표 밖이면 놓지 않는다")
    func place() throws {
        let store = try makeStore()
        try store.createTimeBlock(TimeBlockDraft(title: "회의", day: day("2026-11-25"), start: time("10:00"), minutes: 60))
        let task = try store.createTask(TaskDraft(title: "기획서", weight: .heavy))
        #expect(throws: DoloopError.slotTaken) { try store.placeTask(id: task.id, on: day("2026-11-25"), at: time("09:30")) }
        #expect(throws: DoloopError.outsideCalendar) { try store.placeTask(id: task.id, on: day("2026-11-25"), at: time("22:30")) }
        let before = try store.placeTask(id: task.id, on: day("2026-11-25"), at: time("11:00"))
        #expect(before.dueDay == nil)
        #expect(before.schedule == .none)
        let wednesday = try store.calendarDay(day("2026-11-25"))
        #expect(wednesday.blocks.map(\.title) == ["회의", "기획서"])
        #expect(wednesday.unplaced.isEmpty)
        // 자기 자리와 겹치는 곳으로 옮기는 것은 된다.
        try store.placeTask(id: task.id, on: day("2026-11-25"), at: time("11:30"))
        #expect(try store.task(id: task.id)?.schedule == .time(time("11:30")))
    }

    @Test("반복하는 일은 예정된 날 안에서만 시각을 정한다")
    func repeating() throws {
        let store = try makeStore()
        let task = try store.createTask(TaskDraft(title: "운동", dueDay: day("2026-11-23"), repeatRule: try RepeatRule(.everyWeeks(1, on: [.monday]))))
        #expect(throws: DoloopError.notScheduled) { try store.placeTask(id: task.id, on: day("2026-11-24"), at: time("19:00")) }
        // 다음 회차(12-07)에 고정 일정이 있으면 그 시각에는 놓지 않는다.
        try store.createTimeBlock(TimeBlockDraft(title: "회식", day: day("2026-12-07"), start: time("18:30"), minutes: 120))
        #expect(throws: DoloopError.slotTaken) { try store.placeTask(id: task.id, on: day("2026-11-30"), at: time("19:30")) }
        try store.placeTask(id: task.id, on: day("2026-11-30"), at: time("21:00"))
        let updated = try #require(try store.task(id: task.id))
        #expect(updated.dueDay == day("2026-11-23"))
        #expect(updated.schedule == .time(time("21:00")))
    }

    @Test("고정 일정은 고치고 휴지통으로 지웠다 되살린다")
    func timeBlockLifecycle() throws {
        let store = try makeStore()
        let block = try store.createTimeBlock(TimeBlockDraft(title: "필라테스", day: day("2026-11-24"), start: time("19:00"), minutes: 60))
        try store.updateTimeBlock(id: block.id, TimeBlockDraft(title: "필라테스", day: day("2026-11-24"), start: time("20:00"), minutes: 50))
        #expect(try store.timeBlock(id: block.id)?.start == time("20:00"))
        try store.deleteTimeBlock(id: block.id)
        #expect(try store.calendarDay(day("2026-11-24")).blocks.isEmpty)
        #expect(try store.trash().map(\.kind) == [.timeBlock])
        try store.restore(.timeBlock, id: block.id)
        #expect(try store.calendarDay(day("2026-11-24")).blocks.map(\.minutes) == [50])
        #expect(throws: DoloopError.outsideCalendar) {
            try store.createTimeBlock(TimeBlockDraft(title: "x", day: day("2026-11-24"), start: time("10:00"), minutes: 0))
        }
    }

    @Test("고정 일정이 다른 기기로 합쳐진다")
    func sync() throws {
        let mac = try makeStore(device: "mac")
        let phone = try makeStore(device: "iphone")
        try mac.createTimeBlock(TimeBlockDraft(title: "회사", day: day("2026-11-23"), start: time("09:00"), minutes: 540, repeatRule: try RepeatRule(.workdays)))
        try phone.importBatch(name: "mac/1", entries: try mac.changeLog())
        #expect(try phone.calendarDay(day("2026-11-27")).blocks.map(\.title) == ["회사"])
    }
}
