import DoloopCore
import Foundation
import Observation

/// 루틴 순서대로 실행의 상태와 동작. 진행 중인 실행은 이 기기에만 저장하고, 끝낸 습관의 기록과 시간은 저장소에 남긴다.
@MainActor @Observable
final class RunModel {
    /// 실행할 수 있는 습관 모음: 시간대나 루틴 묶음.
    struct Source: Identifiable, Equatable {
        let id: String
        let title: String
        let steps: [RoutineRun.Step]
        /// 이미 달성·쉼·건너뜀으로 고른 수와 전체 수.
        let settled: Int
        let total: Int

        var minutes: Int { steps.reduce(0) { $0 + $1.minutes } }
    }

    private static let key = "routine.run"

    @ObservationIgnored private unowned let today: TodayModel
    @ObservationIgnored private let defaults: UserDefaults
    /// 진행 중이거나 막 끝나 결과를 보여 주는 실행.
    private(set) var run: RoutineRun? {
        didSet {
            guard run != oldValue else { return }
            defaults.set(run.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key)
        }
    }
    private(set) var sources: [Source] = []

    var store: DoloopStore { today.store }

    init(today: TodayModel, defaults: UserDefaults) {
        self.today = today
        self.defaults = defaults
        run = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(RoutineRun.self, from: $0) }
    }

    /// 오늘 습관으로 실행할 수 있는 모음을 다시 만든다. `TodayModel.reload()`가 부른다.
    func reload() {
        guard today.isToday else { return }
        let habits = today.items.filter { if case .routine = $0.id { true } else { false } }
        var made: [Source] = [Period.morning, .day, .evening].compactMap { period in
            source(id: "period:\(period)", title: "\(period.title) 루틴", habits.filter { Period($0.schedule) == period })
        }
        made += today.routineGroups.compactMap { group in
            source(id: "group:\(group.id)", title: group.title, habits.filter { item in
                guard case .routine(let id) = item.id else { return false }
                return today.routines[id]?.version.groupID == group.id
            })
        }
        sources = made
    }

    private func source(id: String, title: String, _ habits: [TodayItem]) -> Source? {
        guard !habits.isEmpty else { return nil }
        // 이미 고른 습관은 다시 묻지 않는다. 중간에 그만뒀어도 남은 습관부터 이어 한다.
        let steps = habits.filter { !$0.isComplete }.compactMap { item -> RoutineRun.Step? in
            guard case .routine(let id) = item.id else { return nil }
            // 시간은 계획일 뿐 기록이 아니므로, 내일부터 적용되는 수정도 바로 쓴다.
            let minutes = today.latestVersion(ofRoutine: id)?.minutes ?? RoutineVersion.defaultMinutes
            return RoutineRun.Step(routineID: id, title: item.title, cue: item.context, minutes: minutes)
        }
        return Source(id: id, title: title, steps: steps, settled: habits.count - steps.count, total: habits.count)
    }

    // MARK: 동작

    func start(_ source: Source) {
        run = RoutineRun(title: source.title, day: today.today, steps: source.steps, now: today.currentTime())
        today.onReload?()
    }

    func togglePause() {
        guard var changed = run else { return }
        if changed.isRunning { changed.pause(at: today.currentTime()) } else { changed.resume(at: today.currentTime()) }
        run = changed
        today.onReload?()
    }

    /// 지금 습관을 한 번 한 것으로 남기고 다음으로 간다. 저장하지 못하면 이유를 알리고, 지운 습관처럼 다시 해도 안 되는 것은 넘긴다.
    func finishStep() {
        guard var changed = run, let step = changed.current else { return }
        let now = today.currentTime()
        let seconds = changed.elapsed(at: now)
        do {
            let record = try today.store.finishRunStep(routineID: step.routineID, on: changed.day, seconds: seconds)
            if let record, record.status != .done {
                changed.advance(.counted(seconds, count: record.count, of: record.version.maxCountPerDay), at: now)
            } else {
                changed.advance(.done(seconds), at: now)
            }
            today.onLocalChange?()
        } catch let error as DoloopError {
            today.errorMessage = "\(step.title): \(TodayModel.message(for: error))"
            changed.advance(.passed, at: now)
        } catch {
            today.errorMessage = TodayModel.message(for: error)
            return
        }
        run = changed
        today.reload()
    }

    /// 기록하지 않고 다음으로 간다. 습관은 빈칸으로 남는다.
    func passStep() {
        guard var changed = run else { return }
        changed.advance(.passed, at: today.currentTime())
        run = changed
        today.reload()
    }

    /// 그만두거나 결과를 닫는다. 끝낸 습관의 기록은 남는다.
    func close() {
        run = nil
        today.reload()
    }
}
