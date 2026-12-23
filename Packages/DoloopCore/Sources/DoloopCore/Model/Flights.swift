import Foundation

public enum FlightLinkOwner: String, CaseIterable, Codable, Hashable, Sendable {
    case task, routine
}

/// 비행에 연결한 할 일이나 습관.
public struct FlightLink: Hashable, Sendable {
    public let owner: FlightLinkOwner
    public let ownerID: String

    public init(_ owner: FlightLinkOwner, id: String) {
        self.owner = owner
        ownerID = id
    }
}

public enum FlightOutcome: String, CaseIterable, Codable, Hashable, Sendable {
    case done, skipped
}

/// 비행 사건. 추가만 하고 고치지 않는다.
public struct FlightEvent: Hashable, Identifiable, Sendable {
    public enum Kind: Hashable, Sendable {
        case takeoff, pause, resume
        case extend(minutes: Int)
        case abandon
        case land(FlightOutcome)

        /// 같은 시각에 일어난 사건의 순서. 두 기기에서 합쳐도 같게 한다.
        fileprivate var order: Int {
            switch self {
            case .takeoff: 0
            case .pause: 1
            case .resume: 2
            case .extend: 3
            case .land(.done): 4
            case .land(.skipped): 5
            case .abandon: 6
            }
        }
    }

    public let id: String
    public let kind: Kind
    public let at: Date
    /// 변경 기록의 순서용 시각. 기기 시계를 되돌려도 늘어나기만 해서 비행끼리의 순서를 정할 때 쓴다.
    let recordedAt: Int64

    static func isEarlier(_ lhs: FlightEvent, _ rhs: FlightEvent) -> Bool {
        (lhs.at, lhs.kind.order, lhs.id) < (rhs.at, rhs.kind.order, rhs.id)
    }
}

/// 비행 한 편. 집중 한 번이다.
public struct Flight: Hashable, Identifiable, Sendable {
    public let id: String
    /// 출발·도착 공항 코드.
    public let origin: String
    public let destination: String
    public let distanceKm: Double
    /// 처음 계획 시간. 연장은 사건으로 남는다.
    public let plannedMinutes: Int
    /// 이륙한 논리일. 비행은 이 날에 센다.
    public let day: LogicalDay
    public let seat: String?
    public var note: String
    public let links: [FlightLink]
    /// 시각 순서. 첫 사건은 이륙이다.
    public let events: [FlightEvent]

    public var takeoffAt: Date { events[0].at }
}

/// 어느 시각의 비행 상태. 사건에서 계산한다.
public struct FlightProgress: Hashable, Sendable {
    public enum Phase: Hashable, Sendable {
        case flying, paused
        /// 계획 시간을 다 날았고 달성·건너뛰기·연장을 기다린다.
        case arrived
        case landed(FlightOutcome)
        case abandoned
    }

    public let phase: Phase
    /// 정지와 도착 뒤 기다린 시간을 뺀, 실제로 난 시간.
    public let flownSeconds: Double
    public let pausedSeconds: Double
    /// 연장을 더한 전체 비행 시간.
    public let totalSeconds: Double
    /// 난 거리. 착륙했으면 전체 거리다. 연장한 동안은 도착지 위를 돌므로 늘지 않는다.
    public let flownKm: Double
    /// 전체 시간을 다 난 시각이나 포기한 시각. 아직 나는 중이면 `nil`.
    public let endedAt: Date?
    /// 처음 계획보다 늦게 끝난 시간. 끝나지 않았거나 포기했으면 `nil`.
    public let delaySeconds: Double?

    public var remainingSeconds: Double { max(0, totalSeconds - flownSeconds) }
    /// 항로를 얼마나 갔는지(0~1).
    public let fraction: Double

    public var isFinished: Bool {
        switch phase {
        case .landed, .abandoned: true
        case .flying, .paused, .arrived: false
        }
    }
}

extension Flight {
    /// 사건을 시각 순서로 따라가며 계산한다. 그 상태에서 있을 수 없는 사건(두 기기에서 겹친 정지 등)은 건너뛴다.
    /// 다른 기기의 시계가 조금 앞서도 화면이 멈추지 않도록, 이미 받은 사건은 `now`보다 나중이어도 반영한다.
    public func progress(at now: Date) -> FlightProgress {
        let planned = Double(plannedMinutes) * 60
        var total = planned
        var flown = 0.0
        var paused = 0.0
        var isPaused = false
        var last = takeoffAt
        var reachedAt: Date?
        var final: (phase: FlightProgress.Phase, at: Date)?

        /// `time`까지 시계를 돌린다. 전체 시간에 닿으면 멈추므로 도착 뒤 기다린 시간은 세지 않는다.
        func advance(to time: Date) {
            let span = max(0, time.timeIntervalSince(last))
            if isPaused {
                paused += span
            } else if reachedAt == nil {
                let left = total - flown
                if span >= left {
                    flown = total
                    reachedAt = last.addingTimeInterval(left)
                } else {
                    flown += span
                }
            }
            last = max(last, time)
        }

        for event in events.dropFirst() {
            advance(to: event.at)
            switch event.kind {
            case .takeoff: break
            case .pause: if reachedAt == nil { isPaused = true }
            case .resume: isPaused = false
            case .extend(let minutes):
                // 두 기기에서 겹쳐 연장하면 먼저 연장한 쪽만 반영한다.
                if reachedAt != nil {
                    total += Double(minutes) * 60
                    reachedAt = nil
                }
            case .abandon: final = (.abandoned, event.at)
            case .land(let outcome): final = (.landed(outcome), reachedAt ?? event.at)
            }
            if final != nil { break }
        }
        if final == nil { advance(to: now) }

        let phase = final?.phase ?? (isPaused ? .paused : reachedAt == nil ? .flying : .arrived)
        let endedAt = final?.at ?? reachedAt
        // 다른 기기의 정지가 뒤늦게 합쳐져도 착륙한 비행은 끝까지 간 것이다. 난 시간에서는 정지를 그대로 뺀다.
        let hasLanded = if case .landed = phase { true } else { false }
        let fraction = hasLanded ? 1 : min(1, flown / planned)
        return FlightProgress(
            phase: phase,
            flownSeconds: flown,
            pausedSeconds: paused,
            totalSeconds: total,
            flownKm: distanceKm * fraction,
            endedAt: endedAt,
            delaySeconds: phase == .abandoned ? nil : endedAt.map { max(0, $0.timeIntervalSince(takeoffAt) - planned) },
            fraction: fraction
        )
    }

    /// 착륙을 고른 사건의 기록 순서. 다음 출발 공항을 정할 때 쓴다. 착륙하지 않았으면 `nil`.
    var landingOrder: Int64? {
        for event in events {
            switch event.kind {
            case .land: return event.recordedAt
            case .abandon: return nil
            default: continue
            }
        }
        return nil
    }
}

/// 방문한 공항: 착륙한 곳과 첫 출발지.
public struct AirportVisit: Hashable, Identifiable, Sendable {
    public let code: String
    /// 처음 들른 날.
    public let firstDay: LogicalDay
    public let count: Int
    /// 착륙한 뒤 다음 비행으로 떠나기까지의 시간을 모두 더한 값. 지금 머무는 곳은 지금까지 센다.
    public let staySeconds: Double

    public var id: String { code }
}

public struct FlightPlan: Hashable, Sendable {
    public var origin: String
    public var destination: String
    public var seat: String?
    public var links: [FlightLink]

    public init(origin: String, destination: String, seat: String? = nil, links: [FlightLink] = []) {
        self.origin = origin
        self.destination = destination
        self.seat = seat
        self.links = links
    }
}
