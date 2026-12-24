import Foundation

/// 쌓인 비행 거리로 여는 카드. 기준 거리가 짧은 순서다.
public enum MileageCard: Int, CaseIterable, Hashable, Identifiable, Sendable {
    case firstFlight, singapore, newYork, equator, threeLaps, moon, moonRoundTrip

    public var id: Int { rawValue }

    /// 카드가 열리는 누적 거리. 첫 카드는 한 번 착륙하면 열린다.
    /// 도시 카드는 서울과 그 도시의 공항 사이에서 가장 짧은 대권 거리(인천–창이, 김포–라과디아), 나머지는 적도 둘레(WGS 84)와 지구–달 평균 거리다.
    public var thresholdKm: Double {
        switch self {
        case .firstFlight: 0
        case .singapore: 4_627
        case .newYork: 11_054
        case .equator: 40_075
        case .threeLaps: 3 * 40_075
        case .moon: 384_400
        case .moonRoundTrip: 2 * 384_400
        }
    }
}

/// 누적 비행 거리와 카드 진행. 착륙한 비행만 더하고 포기한 비행은 뺀다.
public struct Mileage: Hashable, Sendable {
    public let totalKm: Double

    public init(totalKm: Double) {
        self.totalKm = totalKm
    }

    public var unlocked: [MileageCard] {
        totalKm > 0 ? MileageCard.allCases.filter { $0.thresholdKm <= totalKm } : []
    }

    /// 다음에 열릴 카드. 모두 열었으면 `nil`.
    public var next: MileageCard? {
        MileageCard.allCases.first { !unlocked.contains($0) }
    }

    /// 다음 카드까지 남은 거리.
    public var remainingKm: Double? {
        next.map { max(0, $0.thresholdKm - totalKm) }
    }

    /// 마지막으로 연 카드에서 다음 카드까지의 진행(0~1).
    public var progress: Double {
        guard let next else { return 1 }
        let start = unlocked.last?.thresholdKm ?? 0
        guard next.thresholdKm > start else { return 0 }
        return min(1, max(0, (totalKm - start) / (next.thresholdKm - start)))
    }
}
