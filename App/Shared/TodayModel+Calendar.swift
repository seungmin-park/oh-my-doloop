import DoloopCore
import Foundation

/// 캘린더의 "시간 안 정한 일" 한 줄. 날짜가 있으면 그날을 함께 보여 준다.
struct CalendarPoolItem: Identifiable, Hashable {
    let task: DoloopTask
    var id: String { task.id }
}

/// 캘린더: 주·월 시간표, 할 일 놓기, 넘친 날 덜기, 고정 일정.
extension TodayModel {
    /// 보는 기간: 주 보기는 월~일, 월 보기는 그달 1일~말일.
    var calendarRange: ClosedRange<LogicalDay> {
        if calendarIsMonth { return MonthMath.first(of: calendarFocus)...MonthMath.last(of: calendarFocus) }
        let start = calendarFocus.weekStart
        return start...start.adding(days: 6)
    }

    func loadCalendar() throws {
        let range = calendarRange
        calendarDays = try store.calendarDays(from: range.lowerBound, through: range.upperBound)
        // 주 보기에서만 그 주의 시각 없는 일을 함께 넣는다. 날짜 없는 일은 늘 넣는다.
        let week = calendarFocus.weekStart...calendarFocus.weekStart.adding(days: 6)
        let dated = calendarIsMonth ? [] : calendarDays
            .filter { week.contains($0.day) }
            .flatMap(\.unplaced)
            .filter { !$0.isCompleted && $0.task.repeatRule == nil }
            .map(\.task)
        let undated = try store.undatedTasks().filter { $0.repeatRule == nil && $0.schedule.isUntimed }
        calendarPool = (dated + undated).map(CalendarPoolItem.init)
    }

    /// 넘친 날 중 가장 이른 날. 지난 날은 보지 않는다.
    var firstOverDay: CalendarDay? {
        calendarDays.first { $0.day >= today && $0.isOver }
    }

    func calendarDay(_ day: LogicalDay) -> CalendarDay? {
        calendarDays.first { $0.day == day }
    }

    func showCalendar(focus: LogicalDay? = nil, month: Bool? = nil) {
        if let focus { calendarFocus = focus }
        if let month { calendarIsMonth = month }
        reload()
    }

    // MARK: 할 일 놓기

    /// 할 일을 그날 그 시각에 놓는다. 실행 취소하면 놓기 전의 날짜와 시간으로 돌아간다.
    func place(taskID: String, on day: LogicalDay, at time: WallTime) {
        guard let task = try? store.task(id: taskID) else { return }
        var before: (dueDay: LogicalDay?, schedule: Schedule)?
        perform {
            before = try store.placeTask(id: taskID, on: day, at: time)
        } toast: {
            Toast(message: "\(Josa.eulReul(task.title)) \(DayText.short(day)) \(time)에 놓았습니다") { [store] in
                guard let before else { return }
                var patch = TaskPatch(schedule: before.schedule)
                if task.repeatRule == nil { patch.dueDay = .some(before.dueDay) }
                try store.updateTask(id: taskID, patch)
            }
        }
    }

    /// 시각을 지워 다시 "시간 안 정한 일"로 돌린다. 날짜는 그대로다.
    func unplace(taskID: String) {
        guard let task = try? store.task(id: taskID) else { return }
        let before = task.schedule
        perform {
            try store.updateTask(id: taskID, TaskPatch(schedule: Schedule.none))
        } toast: {
            Toast(message: "\(Josa.eulReul(task.title)) 시간 안 정한 일로 돌렸습니다") { [store] in
                try store.updateTask(id: taskID, TaskPatch(schedule: before))
            }
        }
    }

    /// 넘친 날의 시간 안 정한 일 중 가장 가벼운 일을 다음 날로 옮긴다.
    func relieve(_ day: LogicalDay) {
        var moved: DoloopTask?
        perform {
            moved = try store.moveLightestTask(from: day)
        } toast: {
            guard let moved else { return Toast(message: "옮길 수 있는 일이 없습니다", undo: nil) }
            return Toast(message: "\(Josa.eulReul(moved.title)) \(DayText.short(day.adding(days: 1)))로 옮겼습니다") { [store] in
                try store.updateTask(id: moved.id, TaskPatch(dueDay: .some(day)))
            }
        }
    }

    // MARK: 고정 일정

    func createTimeBlock(_ draft: TimeBlockDraft) {
        var created: TimeBlock?
        perform {
            created = try store.createTimeBlock(draft)
        } toast: {
            Toast(message: "\(Josa.eulReul(draft.title)) 넣었습니다") { [store] in
                if let created { try store.deleteTimeBlock(id: created.id) }
            }
        }
    }

    func updateTimeBlock(_ block: TimeBlock, _ draft: TimeBlockDraft) {
        let before = TimeBlockDraft(title: block.title, day: block.day, start: block.start, minutes: block.minutes, repeatRule: block.repeatRule)
        guard before != draft else { return }
        perform {
            try store.updateTimeBlock(id: block.id, draft)
        } toast: {
            Toast(message: "저장했습니다") { [store] in try store.updateTimeBlock(id: block.id, before) }
        }
    }

    func deleteTimeBlock(_ block: TimeBlock) {
        moveToTrash(.timeBlock, id: block.id, message: "\(Josa.eulReul(block.title)) 휴지통으로 옮겼습니다") {
            try $0.deleteTimeBlock(id: block.id)
        }
    }
}

extension Schedule {
    /// 정확한 시각이 없다(안 정했거나 시간대만 있다).
    var isUntimed: Bool {
        if case .time = self { false } else { true }
    }
}

enum DurationText {
    /// 90 → "1시간 30분", 0 → "없음".
    static func text(_ minutes: Int) -> String {
        guard minutes > 0 else { return "없음" }
        let hours = minutes / 60
        let rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return "\(rest)분"
        case (_, 0): return "\(hours)시간"
        default: return "\(hours)시간 \(rest)분"
        }
    }

    /// 시간 단위로 짧게: 90 → "1.5".
    static func hours(_ minutes: Int) -> String {
        minutes % 60 == 0 ? "\(minutes / 60)" : String(format: "%.1f", Double(minutes) / 60)
    }
}
