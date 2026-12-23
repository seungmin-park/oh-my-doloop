import DoloopCore
import Foundation

/// 습관을 순서대로 실행하는 한 번. 앱을 껐다 켜도 이어지도록 통째로 저장한다.
/// 시간이 다 돼도 스스로 넘어가지 않고 초과 시간을 센다.
struct RoutineRun: Codable, Equatable {
    struct Step: Codable, Equatable, Identifiable {
        let routineID: String
        let title: String
        let cue: String
        let minutes: Int
        var result: Result?

        var id: String { routineID }
        var planned: Double { Double(minutes) * 60 }
    }

    enum Result: Codable, Equatable {
        /// 걸린 시간(초).
        case done(Double)
        /// 하루 여러 번 하는 습관을 한 번 했지만 아직 다 채우지 않았다.
        case counted(Double, count: Int, of: Int)
        /// 기록하지 않고 넘겼다.
        case passed
    }

    let title: String
    /// 시작한 논리일. 새벽 4시를 넘겨 끝내도 이 날의 기록이 된다.
    let day: LogicalDay
    /// 시작할 때 한 번 정하는 끝날 시각.
    let plannedEnd: Date
    private(set) var steps: [Step]
    private(set) var index = 0
    /// 지금 습관에서 정지하기 전까지 쌓인 시간.
    private var banked = 0.0
    private var runningSince: Date?

    init?(title: String, day: LogicalDay, steps: [Step], now: Date) {
        guard !steps.isEmpty else { return nil }
        self.title = title
        self.day = day
        self.steps = steps
        plannedEnd = now.addingTimeInterval(steps.reduce(0) { $0 + $1.planned })
        runningSince = now
    }

    var current: Step? { steps.indices.contains(index) ? steps[index] : nil }
    var next: Step? { steps.indices.contains(index + 1) ? steps[index + 1] : nil }
    var isFinished: Bool { current == nil }
    var isRunning: Bool { runningSince != nil && !isFinished }

    func elapsed(at now: Date) -> Double {
        banked + (runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    /// 남은 시간. 음수면 초과한 시간이다.
    func remaining(at now: Date) -> Double {
        (current?.planned ?? 0) - elapsed(at: now)
    }

    var totalSeconds: Double {
        steps.reduce(0) { sum, step in
            switch step.result {
            case .done(let seconds), .counted(let seconds, _, _): sum + seconds
            case .passed, nil: sum
            }
        }
    }

    var doneCount: Int { steps.filter { if case .done? = $0.result { true } else { false } }.count }

    mutating func pause(at now: Date) {
        banked = elapsed(at: now)
        runningSince = nil
    }

    mutating func resume(at now: Date) {
        guard runningSince == nil, !isFinished else { return }
        runningSince = now
    }

    /// 지금 습관을 끝내거나 넘기고 다음 습관을 바로 시작한다.
    mutating func advance(_ result: Result, at now: Date) {
        guard !isFinished else { return }
        steps[index].result = result
        index += 1
        banked = 0
        runningSince = isFinished ? nil : now
    }
}
