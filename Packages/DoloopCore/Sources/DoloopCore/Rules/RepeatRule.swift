import Foundation

public enum RepeatRuleError: Error, Equatable, Sendable {
    case invalidInterval
    case noWeekdays
    case invalidDayOfMonth
    case invalidCount
    case allDaysExcluded
    case invalidLimit
    /// 주 n회는 완료한 날 기준으로 셀 수 없다.
    case unsupportedBasis
}

/// 반복 규칙. 예외 요일에 걸린 날은 다른 날로 밀지 않고 건너뛴다.
public struct RepeatRule: Hashable, Codable, Sendable {
    /// 다음 날을 무엇에서 세는가.
    public enum Basis: String, Hashable, Sendable {
        /// 기준일(마감일)에서 센다. 끝내지 않은 날은 지나간다.
        case schedule
        /// 끝낸 날에서 센다. 끝낼 때마다 마감일이 다음 날로 옮겨 가서 한 번에 한 회차만 남는다.
        case completion
    }

    public enum Cadence: Hashable, Sendable {
        case everyDays(Int)
        case everyWeeks(Int, on: Set<Weekday>)
        /// 그달에 그 날짜가 없으면 말일에 온다.
        case everyMonths(Int, dayOfMonth: Int)
        /// 요일을 정하지 않고 한 주(월~일)에 n번 한다.
        case timesPerWeek(Int)
        /// 근무일(월~금)마다.
        case workdays
        /// 기억 곡선. 끝낸 날에서 1·1·2·3·8일 뒤, 그다음부터는 15일마다. 늘 끝낸 날 기준이다.
        case spaced
    }

    /// 기억 곡선의 간격. 이만큼 끝낸 뒤로는 마지막 간격을 되풀이한다.
    public static let spacedGaps = [1, 1, 2, 3, 8, 15]

    public let cadence: Cadence
    public let excludedWeekdays: Set<Weekday>
    public let basis: Basis
    /// 이만큼 하면 반복을 끝낸다. 기준일 기준이면 예정된 회차 수, 끝낸 날 기준과 주 n회는 끝낸 횟수다.
    public let limit: Int?

    private static let workdaySet: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]

    public init(
        _ cadence: Cadence,
        excluding excludedWeekdays: Set<Weekday> = [],
        basis: Basis = .schedule,
        limit: Int? = nil
    ) throws {
        guard excludedWeekdays.count < Weekday.allCases.count else { throw RepeatRuleError.allDaysExcluded }
        if let limit, !(1...999).contains(limit) { throw RepeatRuleError.invalidLimit }
        switch cadence {
        case .everyDays(let every):
            guard (1...365).contains(every) else { throw RepeatRuleError.invalidInterval }
        case .everyWeeks(let every, let weekdays):
            guard (1...52).contains(every) else { throw RepeatRuleError.invalidInterval }
            guard !weekdays.isEmpty else { throw RepeatRuleError.noWeekdays }
            guard !weekdays.isSubset(of: excludedWeekdays) else { throw RepeatRuleError.allDaysExcluded }
        case .everyMonths(let every, let dayOfMonth):
            guard (1...24).contains(every) else { throw RepeatRuleError.invalidInterval }
            guard (1...31).contains(dayOfMonth) else { throw RepeatRuleError.invalidDayOfMonth }
        case .timesPerWeek(let count):
            guard (1...7).contains(count), count <= 7 - excludedWeekdays.count else {
                throw RepeatRuleError.invalidCount
            }
            guard basis == .schedule else { throw RepeatRuleError.unsupportedBasis }
        case .workdays:
            guard !Self.workdaySet.isSubset(of: excludedWeekdays) else { throw RepeatRuleError.allDaysExcluded }
        case .spaced:
            break
        }
        self.cadence = cadence
        self.excludedWeekdays = excludedWeekdays
        self.basis = cadence == .spaced ? .completion : basis
        self.limit = limit
    }

    /// 끝낸 날 기준으로 세는가. 이런 반복은 마감일 하루에만 오고, 끝내면 마감일을 다음 날로 옮긴다.
    public var countsFromCompletion: Bool { basis == .completion }

    /// 습관에는 기준일에서 세는 규칙만 쓴다. 습관 기록에는 마감일을 옮길 곳이 없다.
    public var isRoutineCompatible: Bool { basis == .schedule && limit == nil }

    /// 주 n회는 `completedOtherDaysThisWeek`에 같은 주의 다른 날 끝낸 횟수를 넘긴다.
    /// 끝낸 날 기준이면 기준일(지금의 마감일) 하루에만 온다. 횟수 제한은 `isWithinLimit`로 따로 본다.
    public func occurs(on day: LogicalDay, anchor: LogicalDay, completedOtherDaysThisWeek: Int = 0) -> Bool {
        if countsFromCompletion { return day == anchor }
        return matchesCadence(day, anchor: anchor, completedOtherDaysThisWeek: completedOtherDaysThisWeek)
    }

    /// 기준일에서 센 주기에 맞는 날인가.
    private func matchesCadence(_ day: LogicalDay, anchor: LogicalDay, completedOtherDaysThisWeek: Int = 0) -> Bool {
        guard day >= anchor, !excludedWeekdays.contains(day.weekday) else { return false }
        switch cadence {
        case .everyDays(let every):
            return day.days(since: anchor) % every == 0
        case .everyWeeks(let every, let weekdays):
            let weeks = day.weekStart.days(since: anchor.weekStart) / 7
            return weekdays.contains(day.weekday) && weeks % every == 0
        case .everyMonths(let every, let dayOfMonth):
            let months = day.monthIndex - anchor.monthIndex
            return months % every == 0 && day.day == min(dayOfMonth, day.lastDayOfMonth)
        case .timesPerWeek(let count):
            return completedOtherDaysThisWeek < count
        case .workdays:
            return Self.workdaySet.contains(day.weekday)
        case .spaced:
            return day == anchor
        }
    }

    /// 횟수 제한 안의 회차인가. 기준일 기준이면 그날 전에 예정된 회차 수를, 아니면 끝낸 횟수(`completions`)를 센다.
    public func isWithinLimit(_ day: LogicalDay, anchor: LogicalDay, completions: Int) -> Bool {
        guard let limit else { return true }
        if countsFromCompletion { return completions < limit }
        if case .timesPerWeek = cadence { return completions < limit }
        var count = 0
        var cursor = anchor
        while cursor < day {
            if matchesCadence(cursor, anchor: anchor) {
                count += 1
                if count >= limit { return false }
            }
            cursor = cursor.adding(days: 1)
        }
        return true
    }

    /// 끝낸 날 기준 반복의 다음 마감일. `completions`는 이번을 포함해 끝낸 횟수다. 횟수를 다 채웠으면 `nil`.
    public func nextDue(afterCompleting day: LogicalDay, completions: Int) -> LogicalDay? {
        if let limit, completions >= limit { return nil }
        if cadence == .spaced {
            let gaps = Self.spacedGaps
            var next = day.adding(days: gaps[min(max(completions, 1), gaps.count) - 1])
            while excludedWeekdays.contains(next.weekday) { next = next.adding(days: 1) }
            return next
        }
        var cursor = day.adding(days: 1)
        for _ in 0..<(366 * 15) {
            if matchesCadence(cursor, anchor: day) { return cursor }
            cursor = cursor.adding(days: 1)
        }
        return nil
    }

    /// 규칙의 가장 긴 주기를 일곱 번 돌아도 안 오면 영원히 오지 않는 규칙이다.
    public func nextOccurrence(onOrAfter day: LogicalDay, anchor: LogicalDay) -> LogicalDay? {
        var candidate = max(day, anchor)
        for _ in 0..<(366 * 15) {
            if occurs(on: candidate, anchor: anchor) { return candidate }
            candidate = candidate.adding(days: 1)
        }
        return nil
    }

    private static let extendedSuffix = "+"

    private struct Payload: Codable {
        var kind: String
        var every: Int?
        var weekdays: [Int]?
        var dayOfMonth: Int?
        var count: Int?
        var except: [Int]?
        /// 끝낸 날 기준이면 `completion`. 없으면 기준일 기준이다.
        var from: String?
        var limit: Int?
    }

    public func encode(to encoder: Encoder) throws {
        var payload: Payload
        switch cadence {
        case .everyDays(let every):
            payload = Payload(kind: "days", every: every)
        case .everyWeeks(let every, let weekdays):
            payload = Payload(kind: "weeks", every: every, weekdays: weekdays.map(\.rawValue).sorted())
        case .everyMonths(let every, let dayOfMonth):
            payload = Payload(kind: "months", every: every, dayOfMonth: dayOfMonth)
        case .timesPerWeek(let count):
            payload = Payload(kind: "timesPerWeek", count: count)
        case .workdays:
            payload = Payload(kind: "workdays")
        case .spaced:
            payload = Payload(kind: "spaced")
        }
        if !excludedWeekdays.isEmpty {
            payload.except = excludedWeekdays.map(\.rawValue).sorted()
        }
        if basis == .completion, cadence != .spaced {
            payload.from = Basis.completion.rawValue
        }
        payload.limit = limit
        // 끝낸 날 기준이나 횟수 제한이 붙은 규칙은 종류 이름을 바꿔, 이를 모르는 예전 버전이 일부만 읽지 않고 통째로 건너뛰게 한다.
        if payload.from != nil || payload.limit != nil, !payload.kind.hasSuffix(Self.extendedSuffix) {
            payload.kind += Self.extendedSuffix
        }
        try payload.encode(to: encoder)
    }

    public init(from decoder: Decoder) throws {
        let payload = try Payload(from: decoder)
        func weekdays(_ raw: [Int]?) throws -> Set<Weekday> {
            try Set((raw ?? []).map { value in
                guard let weekday = Weekday(rawValue: value) else {
                    throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "잘못된 요일: \(value)"))
                }
                return weekday
            })
        }
        func required(_ value: Int?) throws -> Int {
            guard let value else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "반복 값이 없습니다"))
            }
            return value
        }
        let cadence: Cadence
        let kind = payload.kind.hasSuffix(Self.extendedSuffix) ? String(payload.kind.dropLast(Self.extendedSuffix.count)) : payload.kind
        switch kind {
        case "days": cadence = .everyDays(try required(payload.every))
        case "weeks": cadence = .everyWeeks(try required(payload.every), on: try weekdays(payload.weekdays))
        case "months": cadence = .everyMonths(try required(payload.every), dayOfMonth: try required(payload.dayOfMonth))
        case "timesPerWeek": cadence = .timesPerWeek(try required(payload.count))
        case "workdays": cadence = .workdays
        case "spaced": cadence = .spaced
        default:
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "잘못된 반복: \(payload.kind)"))
        }
        let basis: Basis
        switch payload.from {
        case nil: basis = .schedule
        case let value?:
            guard let known = Basis(rawValue: value) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "잘못된 기준: \(value)"))
            }
            basis = known
        }
        try self.init(cadence, excluding: try weekdays(payload.except), basis: basis, limit: payload.limit)
    }

    /// 같은 규칙은 항상 같은 문자열이 되어 변경 기록에 헛된 수정이 남지 않는다.
    var storageValue: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self), let text = String(data: data, encoding: .utf8) else {
            preconditionFailure("반복 규칙을 저장 형식으로 바꿀 수 없습니다")
        }
        return text
    }

    init?(storageValue: String) {
        guard let data = storageValue.data(using: .utf8),
              let rule = try? JSONDecoder().decode(RepeatRule.self, from: data)
        else { return nil }
        self = rule
    }
}
