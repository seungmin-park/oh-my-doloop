import Foundation
import Testing
@testable import DoloopCore

@Suite("순서대로 실행과 하루 마감")
struct ClosingTests {
    private let today = day("2026-11-23")

    private func habit(_ store: DoloopStore, _ title: String, from start: String = "2026-11-20", minutes: Int? = nil, count: Int = 1) throws -> String {
        try store.createRoutine(RoutineDraft(title: title, repeatRule: try daily(), maxCountPerDay: count, minutes: minutes), startDay: day(start)).id
    }

    @Test("습관 시간은 버전에 저장되고, 다른 것만 고치면 남고, 지울 수 있다")
    func minutes() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        let id = try habit(store, "읽기", minutes: 20)
        #expect(try store.versions(ofRoutine: id).last?.minutes == 20)
        try store.setRoutineStatus(id: id, to: .done)
        try store.updateRoutine(id: id, RoutinePatch(title: "책 읽기"))
        #expect(try store.versions(ofRoutine: id).last?.minutes == 20)
        try store.updateRoutine(id: id, RoutinePatch(minutes: .some(nil)))
        #expect(try store.versions(ofRoutine: id).last?.minutes == nil)
        // 지난 기록에 고정된 내용은 그대로다.
        #expect(try store.record(ofRoutine: id, on: today)?.version.minutes == 20)
        #expect(throws: DoloopError.invalidCount) { try store.updateRoutine(id: id, RoutinePatch(minutes: .some(0))) }
    }

    @Test("실행한 습관은 한 번 한 것으로 남고 걸린 시간이 쌓인다")
    func runSteps() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(device: "mac", clock: clock)
        let id = try habit(store, "물 마시기", count: 2)
        #expect(try store.finishRunStep(routineID: id, on: today, seconds: 95)?.count == 1)
        clock.set("2026-11-23 10:01")
        #expect(try store.finishRunStep(routineID: id, on: today, seconds: 30)?.status == .done)
        #expect(try store.runSteps(on: today).map(\.seconds) == [95, 30])
        // 비행 시간도 잰 시간에 든다. 잠깐 날다 포기한 비행은 빠진다.
        let short = try store.takeOff(FlightPlan(origin: "GMP", destination: "CJU")).id
        clock.set("2026-11-23 10:04")
        try store.abandonFlight(id: short)
        let long = try store.takeOff(FlightPlan(origin: "GMP", destination: "CJU")).id
        clock.set("2026-11-23 10:14")
        try store.abandonFlight(id: long)
        #expect(try store.trackedSeconds(on: today) == 125 + 600)

        let other = try makeStore(device: "iphone", clock: clock)
        try other.importBatch(name: "1", entries: try store.changeLog())
        #expect(try other.trackedSeconds(on: today) == 725)
    }

    @Test("실행하던 습관을 지웠으면 시간도 남기지 않는다")
    func deletedStep() throws {
        let store = try makeStore()
        let id = try habit(store, "읽기")
        try store.deleteRoutine(id: id)
        #expect(throws: DoloopError.deleted) { try store.finishRunStep(routineID: id, on: today, seconds: 60) }
        #expect(try store.runSteps(on: today).isEmpty)
    }

    @Test("마감하면 비운 습관이 미달이 되어 빨강이 켜지고 연속이 끊긴다. 다시 열면 돌아온다")
    func closeDay() throws {
        let clock = TestClock("2026-11-22 10:00")
        let store = try makeStore(clock: clock)
        let id = try habit(store, "읽기", from: "2026-11-21")
        try store.setRoutineStatus(id: id, on: day("2026-11-21"), to: .done)
        try store.setRoutineStatus(id: id, on: day("2026-11-22"), to: .done)
        clock.set("2026-11-23 22:00")
        func light() throws -> TrafficLight? { try store.daySummaries(from: today, through: today).first?.light }
        #expect(try light() == .empty)
        #expect(try store.routineHistory(id: id).streak.count == 2)
        try store.closeDay(today, note: "  피곤했다 \n")
        #expect(try store.dayClosing(on: today).note == "피곤했다")
        #expect(try store.dayClosing(on: today).isClosed)
        #expect(try light() == .red)
        #expect(try store.routineHistory(id: id).streak.count == 0)
        #expect(try store.routineHistory(id: id).marks[today] == .missed)
        try store.reopenDay(today)
        #expect(try light() == .empty)
        #expect(try store.routineHistory(id: id).streak.count == 2)
        #expect(try store.dayClosing(on: today).note == "피곤했다")
    }

    @Test("오늘만 마감하고, 회고는 100자까지 남긴다")
    func limits() throws {
        let store = try makeStore()
        #expect(throws: DoloopError.pastDay) { try store.closeDay(today.adding(days: -1), note: "") }
        #expect(throws: DoloopError.pastDay) { try store.reopenDay(today.adding(days: 1)) }
        try store.saveDayNote(String(repeating: "가", count: 150), on: today)
        #expect(try store.dayClosing(on: today).note.count == 100)
        #expect(try !store.dayClosing(on: today).isClosed)
    }

    @Test("회고를 비운 채 나중에 마감해도 다른 기기에서 먼저 쓴 회고가 남는다")
    func emptyClosing() throws {
        let (clockA, clockB) = (TestClock("2026-11-23 22:10"), TestClock("2026-11-23 22:05"))
        let a = try makeStore(device: "mac", clock: clockA)
        let b = try makeStore(device: "iphone", clock: clockB)
        try b.saveDayNote("산책했다", on: today)
        try a.closeDay(today, note: "")
        let (fromA, fromB) = (try a.changeLog(), try b.changeLog())
        try a.importBatch(name: "b", entries: fromB)
        try b.importBatch(name: "a", entries: fromA)
        for store in [a, b] {
            #expect(try store.dayClosing(on: today).note == "산책했다")
            #expect(try store.dayClosing(on: today).isClosed)
        }
        // 일부러 지운 회고는 지워진다.
        try a.saveDayNote("", on: today)
        #expect(try a.dayClosing(on: today).note.isEmpty)
    }

    @Test("한쪽에서 마감하고 다른 쪽에서 회고를 고쳐도 둘 다 남는다")
    func merge() throws {
        let (clockA, clockB) = (TestClock("2026-11-23 22:00"), TestClock("2026-11-23 22:05"))
        let a = try makeStore(device: "mac", clock: clockA)
        let b = try makeStore(device: "iphone", clock: clockB)
        try a.closeDay(today, note: "")
        try b.saveDayNote("산책했다", on: today)
        let (fromA, fromB) = (try a.changeLog(), try b.changeLog())
        try a.importBatch(name: "b", entries: fromB)
        try b.importBatch(name: "a", entries: fromA)
        #expect(try a.dayClosing(on: today) == b.dayClosing(on: today))
        #expect(try a.dayClosing(on: today).isClosed)
        #expect(try a.dayClosing(on: today).note == "산책했다")
    }
}
