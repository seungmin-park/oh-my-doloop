import Foundation

/// 거리와 비행 시간. 비행 시간 = 고정 이착륙 시간 + 거리 ÷ 순항 속도.
public enum FlightRules {
    public static let fixedMinutes = 15.0
    public static let cruiseKmPerHour = 800.0
    public static let minimumMinutes = 20
    /// 정지를 뺀 시간이 이보다 짧은 채 포기한 비행은 기록 목록과 통계에서 뺀다.
    public static let minimumLoggedSeconds = 300.0

    static let earthRadiusKm = 6_371.0

    /// 대권 거리.
    public static func distanceKm(from: Airport, to: Airport) -> Double {
        distanceKm((from.latitude, from.longitude), (to.latitude, to.longitude))
    }

    static func distanceKm(_ from: (latitude: Double, longitude: Double), _ to: (latitude: Double, longitude: Double)) -> Double {
        let (lat1, lat2) = (from.latitude * .pi / 180, to.latitude * .pi / 180)
        let halfLat = sin((lat2 - lat1) / 2)
        let halfLon = sin((to.longitude - from.longitude) * .pi / 360)
        let h = halfLat * halfLat + cos(lat1) * cos(lat2) * halfLon * halfLon
        return 2 * earthRadiusKm * asin(min(1, h.squareRoot()))
    }

    /// 거리를 나는 데 걸리는 계획 시간. 아주 가까운 곳도 20분은 난다.
    public static func minutes(forKm distance: Double) -> Int {
        max(minimumMinutes, Int((fixedMinutes + distance / cruiseKmPerHour * 60).rounded()))
    }

    /// 계획 시간으로 닿는 반경.
    public static func radiusKm(forMinutes minutes: Int) -> Double {
        max(0, (Double(minutes) - fixedMinutes) / 60 * cruiseKmPerHour)
    }

    /// 지구본에 그리는 항로. 지구 반지름을 1로 본 자리이고 북극이 +y, 경도 0도가 +z다.
    /// `lifted`면 멀리 갈수록 높이 솟는 호로, 아니면 지표에 붙인 선으로 만든다.
    public static func globePath(from: Airport, to: Airport, lifted: Bool, steps: Int = 48) -> [SIMD3<Double>] {
        let height = lifted ? min(0.3, distanceKm(from: from, to: to) / 12_000) : 0
        return (0...max(1, steps)).map { step in
            let fraction = Double(step) / Double(max(1, steps))
            let point = position(from: from, to: to, fraction: fraction)
            let (lat, lon) = (point.latitude * .pi / 180, point.longitude * .pi / 180)
            return SIMD3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon)) * (1 + height * sin(fraction * .pi))
        }
    }

    /// 두 공항을 잇는 대권에서 `fraction`(0~1)만큼 간 곳.
    public static func position(from: Airport, to: Airport, fraction: Double) -> (latitude: Double, longitude: Double) {
        func vector(_ airport: Airport) -> [Double] {
            let (lat, lon) = (airport.latitude * .pi / 180, airport.longitude * .pi / 180)
            return [cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat)]
        }
        let angle = distanceKm(from: from, to: to) / earthRadiusKm
        // 거의 같은 곳이거나 정반대 쪽이면 대권을 하나로 정할 수 없다.
        guard sin(angle) > 1e-9 else {
            return fraction < 0.5 ? (from.latitude, from.longitude) : (to.latitude, to.longitude)
        }
        let t = min(1, max(0, fraction))
        let (a, b) = (sin((1 - t) * angle) / sin(angle), sin(t * angle) / sin(angle))
        let point = zip(vector(from), vector(to)).map { a * $0 + b * $1 }
        return (
            atan2(point[2], (point[0] * point[0] + point[1] * point[1]).squareRoot()) * 180 / .pi,
            atan2(point[1], point[0]) * 180 / .pi
        )
    }
}
