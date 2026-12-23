import DoloopCore
import Foundation

/// 루틴 갖추기: 하루 여러 번, 신호등, 연속 기록, 모드, 묶음.
extension TodayModel {
    func loadRoutinePlans(_ occurrences: [RoutineOccurrence]) throws {
        weekLights = Dictionary(
            uniqueKeysWithValues: try store.daySummaries(from: today.adding(days: -3), through: today.adding(days: 3)).map { ($0.day, $0.light) }
        )
        currentMode = try store.mode(on: day)
        modes = try store.modes()
        routineGroups = try store.routineGroups()
        greenThreshold = try store.greenThreshold()
        var loaded: [String: RoutineHistory] = [:]
        for occurrence in occurrences {
            loaded[occurrence.routine.id] = try store.routineHistory(id: occurrence.routine.id)
        }
        if case .routine(let id)? = selection, loaded[id] == nil, let history = try? store.routineHistory(id: id) {
            loaded[id] = history
        }
        histories = loaded
    }

    /// 상황 글 뒤에 작은 목표를 붙인다. 하기 싫은 날에도 이만큼은 한다는 표시다.
    static func habitContext(_ version: RoutineVersion) -> String {
        guard let mini = version.miniTitle else { return version.cue }
        return version.cue.isEmpty ? "작게: \(mini)" : "\(version.cue) · 작게: \(mini)"
    }

    // MARK: 하루 여러 번

    /// 한 번 더 했다고 센다. 하루 횟수를 채우면 달성이 된다.
    func addCount(_ routineID: String) {
        tick()
        guard let occurrence = routines[routineID] else { return }
        let before = occurrence.status
        let beforeCount = occurrence.record?.count ?? 0
        let maxCount = occurrence.version.maxCountPerDay
        let day = day
        selection = .routine(routineID)
        perform {
            try store.addRoutineCount(id: routineID, on: day)
        } toast: {
            let count = beforeCount + 1
            let message = count >= maxCount ? Self.statusDone(.done) : "\(maxCount)번 중 \(count)번 했습니다"
            return Toast(message: "\(occurrence.version.title): \(message)") { [store] in
                try store.setRoutineStatus(id: routineID, on: day, to: before, count: beforeCount)
            }
        }
    }

    // MARK: 신호등

    /// 한 달의 신호등. `month`는 그달 안의 아무 날이다.
    func monthLights(_ month: LogicalDay) -> [LogicalDay: TrafficLight] {
        let first = MonthMath.first(of: month)
        let last = MonthMath.last(of: month)
        do {
            return Dictionary(uniqueKeysWithValues: try store.daySummaries(from: first, through: last).map { ($0.day, $0.light) })
        } catch {
            errorMessage = "불러오지 못했습니다: \(error.localizedDescription)"
            return [:]
        }
    }

    func setGreenThreshold(_ percent: Int) {
        let before = greenThreshold
        perform {
            try store.setGreenThreshold(percent)
        } toast: {
            Toast(message: "초록 기준을 \(percent)%로 바꿨습니다") { [store] in try store.setGreenThreshold(before) }
        }
    }

    // MARK: 연속 기록

    func history(ofRoutine id: String) -> RoutineHistory? {
        histories[id] ?? (try? store.routineHistory(id: id))
    }

    // MARK: 모드

    /// 오늘의 모드만 바꾼다. `nil`이면 기본 모드.
    func setTodayMode(_ modeID: String?) {
        tick()
        let today = today
        let before = currentMode?.id
        guard before != modeID else { return }
        let name = modeID.flatMap { id in modes.first { $0.id == id }?.name } ?? "기본"
        perform {
            try store.setMode(modeID, on: [today])
        } toast: {
            Toast(message: "오늘은 \(name) 모드입니다") { [store] in try store.setMode(before, on: [today]) }
        }
    }

    /// 앞으로의 날들에 모드를 예약한다. `nil`이면 예약을 지운다.
    func scheduleMode(_ modeID: String?, from start: LogicalDay, through end: LogicalDay) {
        tick()
        guard start <= end else { return }
        let days = stride(from: 0, through: end.days(since: start), by: 1).map { start.adding(days: $0) }
        let previous = Dictionary(uniqueKeysWithValues: ((try? store.modeSchedule(from: start, through: end)) ?? []).map { ($0.day, $0.modeID) })
        perform {
            try store.setMode(modeID, on: days)
        } toast: {
            Toast(message: modeID == nil ? "예약을 지웠습니다" : "모드를 예약했습니다") { [store] in
                // 날마다 앞의 모드로 돌린다. 예약이 없던 날은 기본 모드로.
                for (mode, group) in Dictionary(grouping: days, by: { previous[$0] }) {
                    try store.setMode(mode, on: group)
                }
            }
        }
    }

    /// 앞으로 두 달 안의 모드 예약.
    func upcomingModes() -> [ModeSchedule] {
        (try? store.modeSchedule(from: today, through: today.adding(days: 62))) ?? []
    }

    func createMode(_ name: String) {
        var created: Mode?
        perform {
            created = try store.createMode(name: name)
        } toast: {
            Toast(message: "\(Josa.eulReul(name)) 만들었습니다") { [store] in
                if let created { try store.deleteMode(id: created.id) }
            }
        }
    }

    func renameMode(_ id: String, to name: String) {
        guard let mode = modes.first(where: { $0.id == id }) else { return }
        perform {
            try store.renameMode(id: id, to: name)
        } toast: {
            Toast(message: "이름을 바꿨습니다") { [store] in try store.renameMode(id: id, to: mode.name) }
        }
    }

    /// 이 모드에만 나오는 습관의 이름. 모드를 지우기 전에 알린다.
    func habitsOnly(inMode id: String) -> [String] {
        ((try? store.routinesOnly(inMode: id)) ?? []).map(\.title)
    }

    func deleteMode(_ id: String) {
        guard let mode = modes.first(where: { $0.id == id }) else { return }
        moveToTrash(.mode, id: id, message: "\(Josa.eulReul(mode.name)) 휴지통으로 옮겼습니다. 오늘부터 이 모드를 예약한 날은 기본 모드입니다") {
            try $0.deleteMode(id: id)
        }
    }

    // MARK: 묶음

    func createRoutineGroup(_ title: String) {
        var created: RoutineGroup?
        perform {
            created = try store.createRoutineGroup(title: title)
        } toast: {
            Toast(message: "\(Josa.eulReul(title)) 만들었습니다") { [store] in
                if let created { try store.deleteRoutineGroup(id: created.id) }
            }
        }
    }

    func renameRoutineGroup(_ id: String, to title: String) {
        guard let group = routineGroups.first(where: { $0.id == id }) else { return }
        perform {
            try store.renameRoutineGroup(id: id, to: title)
        } toast: {
            Toast(message: "이름을 바꿨습니다") { [store] in try store.renameRoutineGroup(id: id, to: group.title) }
        }
    }

    func setRoutineGroupColor(_ id: String, to color: Int?) {
        guard let group = routineGroups.first(where: { $0.id == id }), group.color != color else { return }
        perform {
            try store.setRoutineGroupColor(id: id, to: color)
        } toast: {
            Toast(message: "색을 바꿨습니다") { [store] in try store.setRoutineGroupColor(id: id, to: group.color) }
        }
    }

    func deleteRoutineGroup(_ id: String) {
        guard let group = routineGroups.first(where: { $0.id == id }) else { return }
        moveToTrash(.routineGroup, id: id, message: "\(Josa.eulReul(group.title)) 휴지통으로 옮겼습니다. 습관은 그대로 남습니다") {
            try $0.deleteRoutineGroup(id: id)
        }
    }

    func groupTitle(_ id: String?) -> String? {
        id.flatMap { id in routineGroups.first { $0.id == id }?.title }
    }

    /// 습관이 나오는 모드를 사람이 읽는 말로.
    func modesText(_ ids: Set<String>) -> String {
        guard !ids.isEmpty else { return "모든 모드" }
        var names = modes.filter { ids.contains($0.id) }.map(\.name)
        if ids.contains(Mode.defaultID) { names.insert("기본", at: 0) }
        return names.isEmpty ? "지운 모드" : names.joined(separator: ", ")
    }
}

/// 달 계산. `LogicalDay`의 연·월·일만 쓴다.
enum MonthMath {
    static func first(of day: LogicalDay) -> LogicalDay {
        day.adding(days: 1 - day.day)
    }

    static func last(of day: LogicalDay) -> LogicalDay {
        nextMonth(day).adding(days: -1)
    }

    static func nextMonth(_ day: LogicalDay) -> LogicalDay {
        first(of: first(of: day).adding(days: 32))
    }

    static func previousMonth(_ day: LogicalDay) -> LogicalDay {
        first(of: first(of: day).adding(days: -1))
    }
}
