import Foundation

/// 통계를 보는 기간.
public struct StatPeriod: Hashable, Sendable {
    public enum Unit: CaseIterable, Hashable, Sendable {
        case total, year, month, week, day
    }

    public let unit: Unit
    /// 기간의 첫날. 합계는 첫 비행부터라서 쓰지 않는다.
    public let start: LogicalDay

    public init(_ unit: Unit, containing day: LogicalDay) {
        self.unit = unit
        switch unit {
        case .total, .day: start = day
        case .week: start = day.weekStart
        case .month: start = day.monthStart
        case .year: start = LogicalDay(year: day.year, month: 1, day: 1) ?? day
        }
    }

    /// 다음 기간의 첫날. 합계는 `nil`.
    private var end: LogicalDay? {
        switch unit {
        case .total: nil
        case .day: start.adding(days: 1)
        case .week: start.adding(days: 7)
        case .month: start.nextMonthStart
        case .year: LogicalDay(year: start.year + 1, month: 1, day: 1)
        }
    }

    public var previous: StatPeriod? {
        unit == .total ? nil : StatPeriod(unit, containing: start.adding(days: -1))
    }

    public var next: StatPeriod? {
        end.map { StatPeriod(unit, containing: $0) }
    }

    /// 기간에 든 날. 합계는 첫 비행부터 오늘까지다.
    public func range(first: LogicalDay?, today: LogicalDay) -> ClosedRange<LogicalDay> {
        guard let end else { return min(first ?? today, today)...today }
        return start...end.adding(days: -1)
    }
}

extension LogicalDay {
    var monthStart: LogicalDay { adding(days: 1 - day) }
    var nextMonthStart: LogicalDay { monthStart.adding(days: lastDayOfMonth) }
}

/// 이어서 착륙한 날. 오늘 아직 날지 않았으면 어제까지 센다.
public struct FlightStreak: Hashable, Sendable {
    public let count: Int
    public let best: Int
    /// 착륙한 비행이 있는 날(이륙한 날로 센다).
    public let days: Set<LogicalDay>
}

/// 한 기간의 비행 통계. 비행 기록에서 계산하는 값이라 저장하거나 동기화하지 않는다.
public struct FlightStats: Hashable, Sendable {
    /// 차트의 막대 하나.
    public struct Bucket: Hashable, Identifiable, Sendable {
        public enum Span: Hashable, Sendable {
            case hour, day, month, year
        }

        public let span: Span
        /// 막대가 나타내는 날이나, 그 달·해의 첫날.
        public let start: LogicalDay
        /// 하루 보기에서만 쓴다. 4시부터 다음 날 3시까지다.
        public let hour: Int
        public var seconds: Double

        public var id: Int { span == .hour ? hour : start.serial }
    }

    public let period: StatPeriod
    /// 첫 비행을 한 날. 비행한 적이 없으면 `nil`.
    public let first: LogicalDay?
    /// 난 시간. 포기한 비행에서 난 시간도 넣는다.
    public let seconds: Double
    /// 착륙한 비행. 최근 이륙부터다.
    public let landed: [Flight]
    /// 착륙한 비행의 거리.
    public let km: Double
    public let buckets: [Bucket]
    /// 요일마다 하루에 난 평균 시간. 기간 안에 아직 지나가지 않은 요일은 빠진다.
    public let weekdayAverages: [Weekday: Double]
    /// 기간과 상관없이 전체 기록으로 센다.
    public let streak: FlightStreak

    /// - Parameter log: 끝난 비행. 최근 이륙부터다.
    init(log: [Flight], period: StatPeriod, today: LogicalDay, now: Date, timeZone: TimeZone) {
        self.period = period
        let first = log.map(\.day).min()
        self.first = first
        let range = period.range(first: first, today: today)
        let flown = log.filter { range.contains($0.day) }.map { (flight: $0, seconds: $0.progress(at: now).flownSeconds) }
        seconds = flown.reduce(0) { $0 + $1.seconds }
        landed = flown.map(\.flight).filter { $0.landingOrder != nil }
        km = landed.reduce(0) { $0 + $1.distanceKm }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var buckets = Self.emptyBuckets(period: period, range: range)
        var positions: [Int: Int] = [:]
        for (index, bucket) in buckets.enumerated() { positions[bucket.id] = index }
        var byWeekday: [Weekday: Double] = [:]
        for (flight, seconds) in flown {
            let id = switch buckets.first?.span {
            case .hour: calendar.component(.hour, from: flight.takeoffAt)
            case .month: flight.day.monthStart.serial
            case .year: StatPeriod(.year, containing: flight.day).start.serial
            case .day, nil: flight.day.serial
            }
            if let index = positions[id] { buckets[index].seconds += seconds }
            byWeekday[flight.day.weekday, default: 0] += seconds
        }
        self.buckets = buckets

        var passed: [Weekday: Int] = [:]
        if let first {
            var day = max(first, range.lowerBound)
            while day <= min(today, range.upperBound) {
                passed[day.weekday, default: 0] += 1
                day = day.adding(days: 1)
            }
        }
        weekdayAverages = Dictionary(uniqueKeysWithValues: passed.map { ($0.key, (byWeekday[$0.key] ?? 0) / Double($0.value)) })
        streak = Self.streak(days: Set(log.filter { $0.landingOrder != nil }.map(\.day)), today: today)
    }

    private static func emptyBuckets(period: StatPeriod, range: ClosedRange<LogicalDay>) -> [Bucket] {
        func bucket(_ span: Bucket.Span, _ start: LogicalDay) -> Bucket { Bucket(span: span, start: start, hour: 0, seconds: 0) }
        func starts(_ unit: StatPeriod.Unit) -> [LogicalDay] {
            var result: [LogicalDay] = []
            var step: StatPeriod? = StatPeriod(unit, containing: range.lowerBound)
            while let current = step, current.start <= range.upperBound {
                result.append(current.start)
                step = current.next
            }
            return result
        }
        switch period.unit {
        case .day:
            return (0..<24).map { Bucket(span: .hour, start: period.start, hour: ($0 + DayBoundary.startHour) % 24, seconds: 0) }
        case .week, .month:
            return starts(.day).map { bucket(.day, $0) }
        case .year:
            return starts(.month).map { bucket(.month, $0) }
        case .total:
            let isShort = range.upperBound.monthIndex - range.lowerBound.monthIndex < 12
            return isShort ? starts(.month).map { bucket(.month, $0) } : starts(.year).map { bucket(.year, $0) }
        }
    }

    private static func streak(days: Set<LogicalDay>, today: LogicalDay) -> FlightStreak {
        var best = 0
        var run = 0
        var last: LogicalDay?
        for day in days.sorted() {
            run = last?.adding(days: 1) == day ? run + 1 : 1
            best = max(best, run)
            last = day
        }
        let isAlive = last.map { $0 >= today.adding(days: -1) } ?? false
        return FlightStreak(count: isAlive ? run : 0, best: best, days: days)
    }
}

/// 연속 달성이 7·30·100일에 닿은 날.
public struct StreakMilestone: Hashable, Sendable {
    public static let targets = [7, 30, 100]

    public let days: Int
    public let day: LogicalDay
}

/// 습관 하나의 한 달. 기록에서 계산하는 값이라 저장하거나 동기화하지 않는다.
public struct RoutineMonth: Hashable, Identifiable, Sendable {
    public let routineID: String
    /// 지난달은 그달에 기록한 내용을, 이번 달은 지금 내용을 쓴다.
    public let version: RoutineVersion
    /// 그달의 날짜별 표시.
    public let marks: [LogicalDay: RoutineDayMark]
    /// 지금 이어지는 연속. 지우거나 끝난 습관은 0이다.
    public let currentStreak: Int
    /// 그달에 빠진 횟수. 방패로 막은 날도 센다.
    public let missedCount: Int
    /// 그달에 채운 7·30·100일 연속.
    public let milestones: [StreakMilestone]

    public var id: String { routineID }
    public var doneCount: Int { count(.done) }
    public var restCount: Int { count(.rest) }

    /// 달성 ÷ (달성 + 빠짐). 쉼과 건너뜀은 뺀다. 셀 날이 없으면 `nil`.
    public var rate: Double? {
        let total = doneCount + missedCount
        return total > 0 ? Double(doneCount) / Double(total) : nil
    }

    private func count(_ mark: RoutineDayMark) -> Int { marks.values.count { $0 == mark } }
}
