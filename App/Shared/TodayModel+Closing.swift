import DoloopCore
import Foundation

/// 하루 마감: 남은 일을 정리하고 회고 한 줄을 남긴다.
extension TodayModel {
    func loadClosing() throws {
        closing = try store.dayClosing(on: today)
        trackedSeconds = try store.trackedSeconds(on: today)
        runSeconds = try store.runSteps(on: today).reduce(into: [:]) { $0[$1.routineID, default: 0] += $1.seconds }
    }

    /// 마치기 전에 정해야 하는 일: 오늘까지였는데 남은 일. 날짜 없는 일은 그대로 두어도 되고, 반복하는 일은 날짜를 옮길 수 없다.
    var unsettledTasks: [DoloopTask] {
        guard isToday else { return [] }
        return items.compactMap { item in
            guard case .task(let id) = item.id, !item.isComplete, let task = tasks[id],
                  let due = task.dueDay, due <= today, task.repeatRule == nil else { return nil }
            return task
        }
    }

    var openHabits: [TodayItem] {
        guard isToday else { return [] }
        return items.filter { $0.kind == .routine(.empty) }
    }

    var finishedItems: [TodayItem] {
        guard isToday else { return [] }
        return items.filter { item in
            switch item.kind {
            case .routine(let status): status == .done
            case .task(let isDone, _, _): isDone
            }
        }
    }

    /// 남은 일을 내일로 넘긴다. 실행 취소하면 원래 마감일로 돌아간다.
    func deferToTomorrow(_ list: [DoloopTask]) {
        let before = Dictionary(uniqueKeysWithValues: list.compactMap { task in task.dueDay.map { (task.id, $0) } })
        guard !before.isEmpty else { return }
        let tomorrow = today.adding(days: 1)
        perform {
            try store.setDueDays(before.mapValues { _ in tomorrow })
        } toast: {
            let name = list.count == 1 ? Josa.eulReul(list[0].title) : "남은 일 \(before.count)개를"
            return Toast(message: "\(name) 내일로 넘겼습니다") { [store] in try store.setDueDays(before) }
        }
    }

    /// 화면에 보이던 날을 마친다. 남은 일을 정하지 않았거나 그 사이 새벽 4시를 넘겨 날이 바뀌었으면 마치지 않는다.
    @discardableResult
    func closeDay(_ day: LogicalDay, note: String) -> Bool {
        tick()
        guard day == today else {
            errorMessage = "새벽 4시가 지나 \(DayText.short(day))은 이미 끝났습니다"
            return false
        }
        guard unsettledTasks.isEmpty else { return false }
        guard change({ try store.closeDay(today, note: note) }) else { return false }
        // 마친 뒤에 앞선 동작을 되돌려 남은 일이 다시 생기지 않게 한다. 고치려면 다시 연다.
        if let toast { dismissToast(toast.id) }
        undoManager?.removeAllActions(withTarget: self)
        return true
    }

    func reopenDay() {
        change { try store.reopenDay(today) }
    }

    func saveDayNote(_ note: String, on day: LogicalDay) {
        change { try store.saveDayNote(note, on: day) }
    }

    @discardableResult
    private func change(_ body: () throws -> Void) -> Bool {
        defer { reload() }
        do {
            try body()
            onLocalChange?()
            return true
        } catch {
            errorMessage = Self.message(for: error)
            return false
        }
    }
}
