import Foundation
import Testing
@testable import DoloopCore

@Suite("통계 기간")
struct StatPeriodTests {
    private let today = day("2026-11-23")

    @Test("년·월·주·일은 기준일이 든 기간 전체다")
    func ranges() {
        func range(_ unit: StatPeriod.Unit) -> ClosedRange<LogicalDay> { StatPeriod(unit, containing: today).range(first: nil, today: today) }
        #expect(range(.year) == day("2026-01-01")...day("2026-12-31"))
        #expect(range(.month) == day("2026-11-01")...day("2026-11-30"))
        #expect(range(.week) == day("2026-11-23")...day("2026-11-29"))
        #expect(range(.day) == today...today)
    }

    @Test("합계는 첫 비행부터 오늘까지다")
    func total() {
        let total = StatPeriod(.total, containing: today)
        #expect(total.range(first: day("2025-03-04"), today: today) == day("2025-03-04")...today)
        #expect(total.range(first: nil, today: today) == today...today)
        #expect(total.previous == nil && total.next == nil)
    }

    @Test("앞뒤 기간은 달 길이와 해를 넘어도 맞다")
    func moving() {
        #expect(StatPeriod(.month, containing: day("2026-03-31")).previous?.start == day("2026-02-01"))
        #expect(StatPeriod(.month, containing: day("2026-12-31")).next?.start == day("2027-01-01"))
        #expect(StatPeriod(.year, containing: today).previous?.start == day("2025-01-01"))
        #expect(StatPeriod(.week, containing: day("2027-01-01")).previous?.start == day("2026-12-21"))
        #expect(StatPeriod(.day, containing: day("2027-01-01")).previous?.start == day("2026-12-31"))
    }
}

@Suite("비행 통계")
struct FlightStatsTests {
    private let clock = TestClock("2026-11-16 10:00")

    /// 김포와 제주를 오가는 49분 비행. `abandonAfter`를 주면 그만큼 날고 포기한다.
    private func fly(_ store: DoloopStore, _ from: String, _ to: String, at time: String, until end: String, abandon: Bool = false) throws {
        clock.set(time)
        let flight = try store.takeOff(FlightPlan(origin: from, destination: to))
        clock.set(end)
        if abandon { try store.abandonFlight(id: flight.id) } else { try store.landFlight(id: flight.id, .done) }
    }

    private func stats(_ store: DoloopStore, _ unit: StatPeriod.Unit, _ text: String = "2026-11-23") throws -> FlightStats {
        try store.flightStats(in: StatPeriod(unit, containing: day(text)))
    }

    private func sample() throws -> DoloopStore {
        let store = try makeStore(clock: clock)
        try fly(store, "GMP", "CJU", at: "2026-11-16 10:00", until: "2026-11-16 11:00")
        try fly(store, "CJU", "GMP", at: "2026-11-22 10:00", until: "2026-11-22 11:00")
        // 새벽 4시 전은 전날(22일)에 센다.
        try fly(store, "GMP", "CJU", at: "2026-11-23 02:10", until: "2026-11-23 03:10")
        try fly(store, "CJU", "GMP", at: "2026-11-23 09:00", until: "2026-11-23 09:20", abandon: true)
        clock.set("2026-11-23 17:40")
        return store
    }

    @Test("난 시간은 기록한 비행을 모두, 편수와 거리는 착륙한 비행만 센다")
    func totals() throws {
        let all = try stats(sample(), .total)
        #expect(all.seconds == Double(49 * 3 + 20) * 60)
        #expect(all.landed.count == 3)
        #expect(abs(all.km - 3 * all.landed[0].distanceKm) < 0.001)
        #expect(all.first == day("2026-11-16"))
    }

    @Test("5분이 안 돼 포기한 비행은 빠진다")
    func shortAbandon() throws {
        let store = try makeStore(clock: clock)
        try fly(store, "GMP", "CJU", at: "2026-11-23 09:00", until: "2026-11-23 09:04", abandon: true)
        let day = try stats(store, .day)
        #expect(day.seconds == 0 && day.first == nil)
    }

    @Test("막대는 기간을 빠짐없이 나누고 합이 전체와 같다")
    func buckets() throws {
        let store = try sample()
        let month = try stats(store, .month)
        #expect(month.buckets.count == 30)
        #expect(month.buckets[21].seconds == Double(49 * 2) * 60)
        #expect(try stats(store, .year).buckets.map(\.start.month) == Array(1...12))
        #expect(try stats(store, .week).buckets.count == 7)
        for unit in StatPeriod.Unit.allCases {
            let shown = try stats(store, unit)
            #expect(shown.buckets.reduce(0) { $0 + $1.seconds } == shown.seconds)
        }
    }

    @Test("하루는 새벽 4시부터 이륙한 시각으로 나눈다")
    func hours() throws {
        let shown = try stats(sample(), .day, "2026-11-22")
        #expect(shown.buckets.count == 24)
        #expect(shown.buckets.map(\.hour).first == 4 && shown.buckets.map(\.hour).last == 3)
        #expect(shown.buckets.filter { $0.seconds > 0 }.map(\.hour) == [10, 2])
    }

    @Test("합계는 열두 달까지 달마다, 더 길면 해마다 나눈다")
    func totalBuckets() throws {
        let store = try makeStore(clock: clock)
        try fly(store, "GMP", "CJU", at: "2025-11-20 10:00", until: "2025-11-20 11:00")
        clock.set("2026-10-31 12:00")
        #expect(try stats(store, .total).buckets.count == 12)
        clock.set("2026-11-01 12:00")
        #expect(try stats(store, .total).buckets.map(\.start.year) == [2025, 2026])
    }

    @Test("요일별 평균은 첫 비행부터 오늘까지 지나간 그 요일의 수로 나눈다")
    func weekdays() throws {
        let average = try stats(sample(), .month).weekdayAverages
        // 월요일은 16일(49분)과 23일(20분), 일요일은 22일(98분) 하루다.
        #expect(average[.monday] == Double(49 + 20) * 60 / 2)
        #expect(average[.sunday] == Double(98) * 60)
        #expect(average[.tuesday] == 0)
        #expect(try stats(sample(), .week).weekdayAverages[.tuesday] == nil)
    }

    @Test("연속 비행은 착륙한 날을 세고, 오늘 아직 안 날았어도 어제까지 이어진다")
    func streak() throws {
        let store = try makeStore(clock: clock)
        #expect(try stats(store, .total).streak == FlightStreak(count: 0, best: 0, days: []))
        for date in ["2026-11-10", "2026-11-11", "2026-11-12", "2026-11-21", "2026-11-22"] {
            let from = try store.currentAirport() ?? "GMP"
            try fly(store, from, from == "GMP" ? "CJU" : "GMP", at: "\(date) 10:00", until: "\(date) 11:00")
        }
        clock.set("2026-11-23 09:00")
        // 기간을 바꿔도 연속은 전체 기록으로 센다.
        #expect(try stats(store, .day).streak.count == 2)
        #expect(try stats(store, .day).streak.best == 3)
        try fly(store, try store.currentAirport()!, "GMP" == (try store.currentAirport()!) ? "CJU" : "GMP", at: "2026-11-23 09:00", until: "2026-11-23 09:30", abandon: true)
        #expect(try stats(store, .day).streak.count == 2)
        clock.set("2026-11-24 09:00")
        #expect(try stats(store, .day).streak.count == 0)
    }
}

@Suite("습관 통계")
struct RoutineMonthTests {
    private let clock = TestClock("2026-11-23 17:40")

    @Test("달성률은 쉼·건너뜀을 빼고, 방패로 막은 날은 달성하지 못한 날로 센다")
    func rate() throws {
        let store = try makeStore(clock: clock)
        let id = try store.createRoutine(RoutineDraft(title: "독서", repeatRule: try daily()), startDay: day("2026-11-16")).id
        for date in ["2026-11-16", "2026-11-17", "2026-11-18"] { try store.setRoutineStatus(id: id, on: day(date), to: .done) }
        // 19일은 방패가 막고 22일은 빠진다. 오늘은 아직 세지 않는다.
        try store.setRoutineStatus(id: id, on: day("2026-11-20"), to: .rest)
        try store.setRoutineStatus(id: id, on: day("2026-11-21"), to: .skipped)
        let month = try #require(store.routineMonths(in: day("2026-11-23")).first)
        #expect(month.doneCount == 3 && month.restCount == 1)
        #expect(month.rate == 0.6)
        #expect(month.marks[day("2026-11-19")] == .shielded)
    }

    @Test("그달에 셀 날이 없으면 달성률이 없고, 시작하기 전 달에는 나오지 않는다")
    func empty() throws {
        let store = try makeStore(clock: clock)
        try store.createRoutine(RoutineDraft(title: "독서", repeatRule: try daily()))
        #expect(try store.routineMonths(in: day("2026-11-01")).map(\.rate) == [nil])
        #expect(try store.routineMonths(in: day("2026-10-01")).isEmpty)
    }

    @Test("7·30·100일을 채운 날을 그달에만 보인다")
    func milestones() throws {
        let store = try makeStore(clock: clock)
        let id = try store.createRoutine(RoutineDraft(title: "독서", repeatRule: try daily()), startDay: day("2026-10-20")).id
        for offset in 0..<31 { try store.setRoutineStatus(id: id, on: day("2026-10-20").adding(days: offset), to: .done) }
        #expect(try store.routineMonths(in: day("2026-10-01"))[0].milestones == [StreakMilestone(days: 7, day: day("2026-10-26"))])
        #expect(try store.routineMonths(in: day("2026-11-01"))[0].milestones == [StreakMilestone(days: 30, day: day("2026-11-18"))])
    }

    @Test("지운 습관도 기록이 있는 지난달에는 남고, 기록 없이 지운 습관은 나오지 않는다")
    func deleted() throws {
        let store = try makeStore(clock: clock)
        let kept = try store.createRoutine(RoutineDraft(title: "독서", repeatRule: try daily()), startDay: day("2026-10-20")).id
        let mistake = try store.createRoutine(RoutineDraft(title: "잘못 만듦", repeatRule: try daily())).id
        try store.setRoutineStatus(id: kept, on: day("2026-10-20"), to: .done)
        let before = try store.routineMonths(in: day("2026-10-01"))
        try store.deleteRoutine(id: kept)
        try store.deleteRoutine(id: mistake)
        let after = try store.routineMonths(in: day("2026-10-01"))
        #expect(after.map(\.marks) == before.map(\.marks) && after.map(\.rate) == before.map(\.rate))
        #expect(after.count == 1)
        #expect(try store.routineMonths(in: day("2026-11-01")).map(\.version.title) == ["독서"])
        clock.set("2026-12-01 12:00")
        #expect(try store.routineMonths(in: day("2026-12-01")).isEmpty)
    }

    @Test("지우거나 끝난 습관은 지금 이어지는 연속이 없다")
    func endedStreak() throws {
        let store = try makeStore(clock: clock)
        let id = try store.createRoutine(RoutineDraft(title: "독서", repeatRule: try daily()), startDay: day("2026-11-20")).id
        for date in ["2026-11-20", "2026-11-21", "2026-11-22"] { try store.setRoutineStatus(id: id, on: day(date), to: .done) }
        #expect(try store.routineMonths(in: day("2026-11-01"))[0].currentStreak == 3)
        try store.deleteRoutine(id: id)
        #expect(try store.routineMonths(in: day("2026-11-01"))[0].currentStreak == 0)
    }

    @Test("주 n회를 못 채운 주는 어느 요일에 했든 똑같이 센다", arguments: ["2026-11-16", "2026-11-22"])
    func weeklyRate(done: String) throws {
        let store = try makeStore(clock: clock)
        let id = try store.createRoutine(RoutineDraft(title: "수영", repeatRule: try RepeatRule(.timesPerWeek(3))), startDay: day("2026-11-16")).id
        try store.setRoutineStatus(id: id, on: day(done), to: .done)
        #expect(try store.routineMonths(in: day("2026-11-01"))[0].rate == 0.5)
    }

    @Test("며칠 두었다가 기록 없이 지운 습관은 빠진 날만으로 나오지 않는다")
    func neverRecorded() throws {
        let store = try makeStore(clock: clock)
        let id = try store.createRoutine(RoutineDraft(title: "잘못 만듦", repeatRule: try daily()), startDay: day("2026-11-18")).id
        #expect(try store.routineMonths(in: day("2026-11-01")).count == 1)
        try store.deleteRoutine(id: id)
        #expect(try store.routineMonths(in: day("2026-11-01")).isEmpty)
    }

    @Test("이름을 고쳐도 지난달은 그때 이름으로 남는다")
    func pastTitle() throws {
        let store = try makeStore(clock: clock)
        let id = try store.createRoutine(RoutineDraft(title: "독서", repeatRule: try daily()), startDay: day("2026-10-20")).id
        try store.setRoutineStatus(id: id, on: day("2026-10-20"), to: .done)
        try store.updateRoutine(id: id, RoutinePatch(title: "책 읽기"))
        clock.set("2026-11-24 12:00")
        #expect(try store.routineMonths(in: day("2026-10-01")).map(\.version.title) == ["독서"])
        #expect(try store.routineMonths(in: day("2026-11-01")).map(\.version.title) == ["책 읽기"])
    }
}
