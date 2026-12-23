import DoloopCore
import Foundation
import Observation

/// 통계 화면의 상태. 숫자는 볼 때마다 기록에서 계산하고, 차트의 순서와 숨김만 이 기기에 저장한다.
@MainActor @Observable
final class StatsModel {
    enum Tab: CaseIterable, Hashable {
        case routines, flights

        var title: String {
            switch self {
            case .routines: "습관"
            case .flights: "비행"
            }
        }
    }

    enum Chart: String, CaseIterable, Identifiable {
        case streak, time, weekday, routes

        var id: Self { self }

        var title: String {
            switch self {
            case .streak: "연속 비행"
            case .time: "비행 시간"
            case .weekday: "요일별 평균"
            case .routes: "비행 지도"
            }
        }
    }

    static let orderKey = "stats.chartOrder"
    static let hiddenKey = "stats.hiddenCharts"

    @ObservationIgnored private unowned let today: TodayModel
    @ObservationIgnored private let defaults: UserDefaults

    var tab = Tab.routines
    private(set) var unit = StatPeriod.Unit.week
    /// 지난 기간을 볼 때 그 기간의 첫날. `nil`이면 오늘이 든 기간이라 날이 바뀌면 따라간다.
    private var pastDay: LogicalDay?
    private var pastMonth: LogicalDay?
    /// 이달의 습관별 통계.
    private(set) var routines: [RoutineMonth] = []
    /// 고른 기간의 비행 통계. 통계 화면을 열기 전에는 `nil`.
    private(set) var flights: FlightStats?
    /// 숨긴 것까지 모든 차트의 순서.
    private(set) var charts: [Chart]
    private(set) var hidden: Set<Chart>

    init(today: TodayModel, defaults: UserDefaults) {
        self.today = today
        self.defaults = defaults
        let saved = (defaults.stringArray(forKey: Self.orderKey) ?? []).compactMap(Chart.init(rawValue:))
        charts = saved + Chart.allCases.filter { !saved.contains($0) }
        hidden = Set((defaults.stringArray(forKey: Self.hiddenKey) ?? []).compactMap(Chart.init(rawValue:)))
    }

    // MARK: 읽기

    /// `TodayModel.reload()`가 부른다. 통계를 보고 있을 때만 계산한다.
    func reload() throws {
        guard today.place == .stats else { return }
        flights = try today.store.flightStats(in: period)
        routines = try today.store.routineMonths(in: month.start)
    }

    private func load() {
        do { try reload() } catch { today.errorMessage = "불러오지 못했습니다: \(error.localizedDescription)" }
    }

    var currentDay: LogicalDay { today.today }
    var flightModel: FlightModel { today.flights }

    // MARK: 습관

    var month: StatPeriod { StatPeriod(.month, containing: pastMonth ?? today.today) }
    var isCurrentMonth: Bool { pastMonth == nil }
    var canGoForwardMonth: Bool { !isCurrentMonth }

    func goBackMonth() { showMonth(month.previous) }
    func goForwardMonth() { showMonth(month.next) }

    private func showMonth(_ new: StatPeriod?) {
        guard let new else { return }
        pastMonth = past(new)
        load()
    }

    /// 셀 날이 있는 습관들의 평균 달성률.
    var averageRate: Double? {
        let rates = routines.compactMap(\.rate)
        return rates.isEmpty ? nil : rates.reduce(0, +) / Double(rates.count)
    }

    /// 지금 가장 오래 이어지는 습관. 이어지는 것이 없으면 `nil`.
    var longest: RoutineMonth? {
        routines.filter { $0.currentStreak > 0 }.max { $0.currentStreak < $1.currentStreak }
    }

    // MARK: 비행 기간

    var period: StatPeriod { StatPeriod(unit, containing: pastDay ?? today.today) }

    var canGoBack: Bool {
        guard unit != .total, let first = flights?.first else { return false }
        return period.start > first
    }

    var canGoForward: Bool { unit != .total && pastDay != nil }

    /// 지난 기간을 보고 있었으면 그 기간의 첫날에 머물되, 첫 비행보다 앞으로는 가지 않는다.
    func setUnit(_ new: StatPeriod.Unit) {
        let day = pastDay.map { max($0, flights?.first ?? $0) } ?? today.today
        unit = new
        pastDay = new == .total ? nil : past(StatPeriod(new, containing: day))
        load()
    }

    func goBack() { show(period.previous) }
    func goForward() { show(period.next) }

    private func show(_ new: StatPeriod?) {
        guard let new else { return }
        pastDay = past(new)
        load()
    }

    /// 오늘이 든 기간이면 `nil`. 오지 않은 기간으로는 가지 않는다.
    private func past(_ period: StatPeriod) -> LogicalDay? {
        period.start < StatPeriod(period.unit, containing: today.today).start ? period.start : nil
    }

    // MARK: 차트

    /// 하루에는 요일이 하나뿐이라 요일별 평균을 뺀다.
    var shownCharts: [Chart] {
        charts.filter { !hidden.contains($0) && !($0 == .weekday && unit == .day) }
    }

    func setChart(_ chart: Chart, isShown: Bool) {
        if isShown { hidden.remove(chart) } else { hidden.insert(chart) }
        defaults.set(hidden.map(\.rawValue).sorted(), forKey: Self.hiddenKey)
    }

    /// `to`는 옮기기 전의 자리로 센다.
    func moveCharts(from: IndexSet, to: Int) {
        let moving = from.map { charts[$0] }
        var rest = charts.enumerated().filter { !from.contains($0.offset) }.map(\.element)
        rest.insert(contentsOf: moving, at: to - from.count { $0 < to })
        charts = rest
        defaults.set(charts.map(\.rawValue), forKey: Self.orderKey)
    }

    /// 한 칸 위(-1)나 아래(1)로 옮긴다.
    func nudge(_ chart: Chart, by step: Int) {
        guard let index = charts.firstIndex(of: chart), charts.indices.contains(index + step) else { return }
        moveCharts(from: [index], to: step > 0 ? index + 2 : index - 1)
    }
}

enum StatText {
    static func title(_ unit: StatPeriod.Unit) -> String {
        switch unit {
        case .total: "합계"
        case .year: "년"
        case .month: "월"
        case .week: "주"
        case .day: "일"
        }
    }

    static func title(_ period: StatPeriod, first: LogicalDay?, today: LogicalDay) -> String {
        let start = period.start
        switch period.unit {
        case .total: return first.map { "\(DayText.dated($0, now: today))부터" } ?? "합계"
        case .year: return "\(start.year)년"
        case .month: return "\(start.year)년 \(start.month)월"
        case .week: return "\(DayText.dated(start, now: today)) ~ \(DayText.short(start.adding(days: 6)))"
        case .day: return DayText.dated(start, now: today)
        }
    }

    /// 막대가 나타내는 때.
    static func title(_ bucket: FlightStats.Bucket) -> String {
        switch bucket.span {
        case .hour: "\(bucket.hour)시"
        case .day: DayText.short(bucket.start)
        case .month: "\(bucket.start.year)년 \(bucket.start.month)월"
        case .year: "\(bucket.start.year)년"
        }
    }

    static func duration(_ seconds: Double) -> String {
        seconds > 0 ? (seconds < 60 ? "1분 미만" : DurationText.text(Int(seconds / 60))) : "0분"
    }

    static func percent(_ rate: Double?) -> String {
        rate.map { "\(Int(($0 * 100).rounded()))%" } ?? "없음"
    }

    /// 세로축 눈금(분). 0부터 시작해 가장 큰 값을 덮는다.
    static func ticks(upTo minutes: Double) -> [Int] {
        let steps = [10, 15, 30, 60, 120, 180, 300, 600, 1_200, 3_000, 6_000]
        var step = steps.first { minutes <= Double($0 * 4) } ?? 12_000
        while minutes > Double(step * 4) { step *= 2 }
        let count = max(2, Int((minutes / Double(step)).rounded(.up)))
        return (0...count).map { $0 * step }
    }
}
