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
        }
        guard !rule.excludedWeekdays.isEmpty else { return base }
        let skipped = rule.excludedWeekdays.sorted().compactMap { names[$0] }.joined(separator: "·")
        return "\(base), \(skipped) 빼고"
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

    private static func hasFinalConsonant(_ word: String) -> Bool {
        guard let scalar = word.unicodeScalars.last, (0xAC00...0xD7A3).contains(scalar.value) else { return false }
        return (scalar.value - 0xAC00) % 28 != 0
    }
}
