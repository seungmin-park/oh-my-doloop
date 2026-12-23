import DoloopCore
import Foundation

/// 반복 규칙과 시간을 사람이 읽는 말로 바꾼다.
enum RepeatText {
    private static let names: [Weekday: String] = [
        .monday: "월", .tuesday: "화", .wednesday: "수", .thursday: "목", .friday: "금", .saturday: "토", .sunday: "일",
    ]

    static func describe(_ rule: RepeatRule) -> String {
        let base: String
        switch rule.cadence {
        case .everyDays(1): base = "매일"
        case .everyDays(let n): base = "\(n)일마다"
        case .everyWeeks(let n, let days):
            let list = days.sorted().compactMap { names[$0] }.joined(separator: "·")
            base = n == 1 ? "매주 \(list)" : "\(n)주마다 \(list)"
        case .everyMonths(let n, let day): base = n == 1 ? "매달 \(day)일" : "\(n)달마다 \(day)일"
        case .timesPerWeek(let n): base = "주 \(n)회"
        case .workdays: base = "근무일마다"
        case .spaced: base = "기억 곡선"
        }
        var parts = [base]
        if rule.basis == .completion, rule.cadence != .spaced { parts.append("끝낸 날부터") }
        if !rule.excludedWeekdays.isEmpty {
            parts.append(rule.excludedWeekdays.sorted().compactMap { names[$0] }.joined(separator: "·") + " 빼고")
        }
        if let limit = rule.limit { parts.append("\(limit)회 뒤 끝") }
        return parts.joined(separator: ", ")
    }

    static func describe(_ rule: ReminderRule) -> String {
        switch rule {
        case .beforeStart(0): "시작할 때"
        case .beforeStart(let minutes) where minutes % 60 == 0: "\(minutes / 60)시간 전"
        case .beforeStart(let minutes): "\(minutes)분 전"
        case .onDay(0, let time): "당일 \(time)"
        case .onDay(1, let time): "전날 \(time)"
        case .onDay(let days, let time): "\(days)일 전 \(time)"
        }
    }
}

enum ScheduleText {
    static func describe(_ schedule: Schedule) -> String {
        switch schedule {
        case .none: "안 정함"
        case .band(let band): Period(.band(band)).title
        case .time(let time): "\(Period(.time(time)).title) \(time)"
        }
    }
}

/// 받침에 맞춰 조사를 붙인다. 한글이 아닌 글자로 끝나면 받침 없음으로 본다.
enum Josa {
    static func eulReul(_ word: String) -> String {
        word + (hasFinalConsonant(word) ? "을" : "를")
    }

    /// 받침이 없거나 ㄹ이면 "로", 아니면 "으로".
    static func euro(_ word: String) -> String {
        guard let scalar = word.unicodeScalars.last, (0xAC00...0xD7A3).contains(scalar.value) else { return word + "로" }
        let final = (scalar.value - 0xAC00) % 28
        return word + (final == 0 || final == 8 ? "로" : "으로")
    }

    private static func hasFinalConsonant(_ word: String) -> Bool {
        guard let scalar = word.unicodeScalars.last, (0xAC00...0xD7A3).contains(scalar.value) else { return false }
        return (scalar.value - 0xAC00) % 28 != 0
    }
}

enum DayText {
    private static let weekdays = ["월", "화", "수", "목", "금", "토", "일"]

    static func weekday(_ day: LogicalDay) -> String {
        weekdays[day.weekday.rawValue - 1]
    }

    /// 11월 23일 월요일
    static func long(_ day: LogicalDay) -> String {
        "\(day.month)월 \(day.day)일 \(weekday(day))요일"
    }

    static func short(_ day: LogicalDay) -> String {
        "\(day.month)월 \(day.day)일"
    }

    /// 24시간제 시각 `19:12`. 일정과 습관의 시각 표기와 같다.
    static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// 오래 쌓이는 기록의 날짜. 올해가 아니면 연도를 붙인다.
    static func dated(_ day: LogicalDay, now: LogicalDay = LogicalDay(date: .now, timeZone: .current)) -> String {
        day.year == now.year ? short(day) : "\(day.year)년 \(short(day))"
    }
}
