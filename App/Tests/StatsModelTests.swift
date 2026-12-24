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
        return calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: numbers[3], minute: numbers[4]))!
    }
}

private func day(_ text: String) -> LogicalDay { LogicalDay(text)! }

@MainActor
@Suite("통계 화면")
struct StatsModelTests {
    private let clock = Clock("2026-10-05 10:00")
    private let defaults = UserDefaults(suiteName: "doloop.test.\(UUID().uuidString)")!

    private func makeModel() throws -> TodayModel {
        let clock = clock
        let store = try DoloopStore(path: nil, deviceID: "test", timeZone: { seoul }, clock: { clock.now })
        return TodayModel(store: store, clock: { clock.now }, runDefaults: defaults)
    }

    private func fly(_ model: TodayModel, at start: String, until end: String) throws {
        clock.set(start)
        let from = try model.store.currentAirport() ?? "GMP"
        let flight = try model.store.takeOff(FlightPlan(origin: from, destination: from == "GMP" ? "CJU" : "GMP"))
        clock.set(end)
        try model.store.landFlight(id: flight.id, .done)
    }

    @Test("통계를 열 때 읽고, 다른 곳에서는 읽지 않는다")
    func loading() throws {
        let model = try makeModel()
        try fly(model, at: "2026-10-05 10:00", until: "2026-10-05 11:00")
        model.tick()
        model.reload()
        #expect(model.stats.flights == nil)
        model.show(place: .stats)
        #expect(model.stats.flights?.landed.count == 1)
    }

    @Test("첫 비행이 든 기간보다 앞이나 오늘보다 뒤로는 가지 않는다")
    func moving() throws {
        let model = try makeModel()
        try fly(model, at: "2026-10-05 10:00", until: "2026-10-05 11:00")
        clock.set("2026-11-23 10:00")
        model.tick()
        model.show(place: .stats)
        let stats = model.stats
        stats.setUnit(.month)
        #expect(!stats.canGoForward && stats.canGoBack)
        stats.goBack()
        #expect(stats.period.start == day("2026-10-01"))
        #expect(stats.flights?.landed.count == 1)
        #expect(stats.canGoForward && !stats.canGoBack)
        // 지난 기간을 보다가 단위를 바꾸면 그 기간 안에 머문다.
        stats.setUnit(.year)
        stats.setUnit(.total)
        #expect(!stats.canGoBack && !stats.canGoForward)
        // 합계는 오늘까지라서, 단위를 좁히면 예전에 보던 때가 아니라 오늘로 온다.
        stats.setUnit(.month)
        stats.goBack()
        stats.setUnit(.total)
        stats.setUnit(.day)
        #expect(stats.period.start == day("2026-11-23"))
    }

    @Test("지난 기간에서 단위를 좁혀도 첫 비행보다 앞으로 가지 않는다")
    func narrowing() throws {
        let model = try makeModel()
        try fly(model, at: "2026-10-15 10:00", until: "2026-10-15 11:00")
        clock.set("2027-02-10 10:00")
        model.tick()
        model.show(place: .stats)
        model.stats.setUnit(.year)
        model.stats.goBack()
        model.stats.setUnit(.month)
        #expect(model.stats.period.start == day("2026-10-01"))
        model.stats.setUnit(.day)
        #expect(model.stats.period.start == day("2026-10-15"))
    }

    @Test("지금 기간을 보고 있으면 날이 바뀔 때 새 기간으로 따라간다")
    func rollover() throws {
        let model = try makeModel()
        clock.set("2026-11-30 23:00")
        model.tick()
        model.show(place: .stats)
        model.stats.setUnit(.month)
        clock.set("2026-12-01 05:00")
        model.tick()
        #expect(model.stats.period.start == day("2026-12-01"))
        #expect(model.stats.month.start == day("2026-12-01"))
        model.stats.goBackMonth()
        #expect(model.stats.month.start == day("2026-11-01"))
        #expect(model.stats.canGoForwardMonth)
        model.stats.goForwardMonth()
        #expect(!model.stats.canGoForwardMonth)
    }

    @Test("차트 순서와 숨김을 기기에 저장하고, 모르는 값은 건너뛰고 빠진 차트는 뒤에 붙인다")
    func charts() throws {
        let model = try makeModel()
        #expect(model.stats.shownCharts == [.streak, .time, .weekday, .routes])
        model.stats.moveCharts(from: [3], to: 0)
        model.stats.setChart(.time, isShown: false)
        #expect(try makeModel().stats.shownCharts == [.routes, .streak, .weekday])

        defaults.set(["old", "weekday"], forKey: StatsModel.orderKey)
        #expect(try makeModel().stats.charts == [.weekday, .streak, .time, .routes])
    }

    @Test("하루 보기에서는 요일별 평균을 빼고 보인다")
    func dayCharts() throws {
        let model = try makeModel()
        model.show(place: .stats)
        model.stats.setUnit(.day)
        #expect(!model.stats.shownCharts.contains(.weekday))
        #expect(model.stats.charts.contains(.weekday))
    }

    @Test("평균 달성률은 셀 날이 있는 습관만 넣는다")
    func average() throws {
        let model = try makeModel()
        clock.set("2026-10-10 10:00")
        for (title, done) in [("독서", 4), ("달리기", 2)] {
            let id = try model.store.createRoutine(RoutineDraft(title: title, repeatRule: try RepeatRule(.everyDays(1))), startDay: day("2026-10-06")).id
            for offset in 0..<done { try model.store.setRoutineStatus(id: id, on: day("2026-10-06").adding(days: offset), to: .done) }
        }
        try model.store.createRoutine(RoutineDraft(title: "새 습관", repeatRule: try RepeatRule(.everyDays(1))))
        model.tick()
        #expect(model.stats.averageRate == nil)
        model.show(place: .stats)
        #expect(model.stats.routines.count == 3)
        #expect(model.stats.averageRate == 0.75)
        #expect(model.stats.longest?.version.title == "독서")
    }

    @Test("기간 이름")
    func titles() {
        let today = day("2026-11-23")
        func title(_ unit: StatPeriod.Unit, _ text: String) -> String { StatText.title(StatPeriod(unit, containing: day(text)), first: day("2026-10-05"), today: today) }
        #expect(title(.total, "2026-11-23") == "10월 5일부터")
        #expect(title(.year, "2026-11-23") == "2026년")
        #expect(title(.month, "2025-11-23") == "2025년 11월")
        #expect(title(.week, "2026-12-01") == "11월 30일 ~ 12월 6일")
        #expect(title(.day, "2025-11-23") == "2025년 11월 23일")
    }

    @Test("세로축 눈금은 가장 큰 값을 덮고 다섯 줄을 넘지 않는다")
    func ticks() {
        #expect(StatText.ticks(upTo: 0) == [0, 10, 20])
        #expect(StatText.ticks(upTo: 49) == [0, 15, 30, 45, 60])
        #expect(StatText.ticks(upTo: 60) == [0, 15, 30, 45, 60])
        #expect(StatText.ticks(upTo: 61) == [0, 30, 60, 90])
        for value in [7.0, 130, 999, 20_000, 700_000] {
            let ticks = StatText.ticks(upTo: value)
            #expect(Double(ticks.last!) >= value && ticks.count <= 5)
        }
    }
}

@MainActor
@Suite("거리 카드 배경")
struct HomeCardTests {
    @Test("열리지 않은 카드는 골라 두었어도 배경으로 쓰지 않고, 다시 열리면 돌아온다")
    func lockedCard() throws {
        let clock = Clock("2026-11-23 10:00")
        let store = try DoloopStore(path: nil, deviceID: "test", timeZone: { seoul }, clock: { clock.now })
        try store.setHomeCard(.firstFlight)
        let model = TodayModel(store: store, clock: { clock.now })
        #expect(model.flights.homeCard == nil)
        let flight = try store.takeOff(FlightPlan(origin: "GMP", destination: "CJU"))
        clock.set("2026-11-23 11:00")
        try store.landFlight(id: flight.id, .done)
        model.reload()
        #expect(model.flights.homeCard == .firstFlight)
    }
}
