import Foundation

/// 하늘빛의 규칙. 빛은 해의 고도(지평선 위 도) 하나로 정해진다.
public enum SkyRules {
    /// 그 자리, 그 시각의 해 고도(NOAA 식). 단위는 도이고 지평선 아래는 음수다.
    public static func sunElevation(at date: Date, latitude: Double, longitude: Double) -> Double {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let day = Double(utc.ordinality(of: .day, in: .year, for: date) ?? 1)
        let days = Double(utc.range(of: .day, in: .year, for: date)?.count ?? 365)
        let hours = date.timeIntervalSince(utc.startOfDay(for: date)) / 3_600
        let g = 2 * .pi / days * (day - 1 + (hours - 12) / 24)
        let equation = 229.18 * (0.000075 + 0.001868 * cos(g) - 0.032077 * sin(g) - 0.014615 * cos(2 * g) - 0.040849 * sin(2 * g))
        let declination = 0.006918 - 0.399912 * cos(g) + 0.070257 * sin(g)
            - 0.006758 * cos(2 * g) + 0.000907 * sin(2 * g) - 0.002697 * cos(3 * g) + 0.00148 * sin(3 * g)
        let hourAngle = ((hours * 60 + equation + 4 * longitude) / 4 - 180) * .pi / 180
        let lat = latitude * .pi / 180
        return asin(sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(hourAngle)) * 180 / .pi
    }

    /// 해가 뜨는 쪽으로 가는 중인지.
    public static func isRising(at date: Date, latitude: Double, longitude: Double) -> Bool {
        sunElevation(at: date.addingTimeInterval(300), latitude: latitude, longitude: longitude)
            > sunElevation(at: date, latitude: latitude, longitude: longitude)
    }

    /// 색을 정해 둔 해 고도: 한밤, 박명, 해 질 녘, 노을, 낮은 해, 한낮.
    public static let stops: [Double] = [-18, -7, -1, 4, 14, 45]

    /// 고도가 `stops`에서 차지하는 자리(0~5). 정수 사이는 고르게 나눈다.
    public static func position(of elevation: Double) -> Double {
        guard elevation > stops[0] else { return 0 }
        for index in 1..<stops.count where elevation < stops[index] {
            return Double(index - 1) + (elevation - stops[index - 1]) / (stops[index] - stops[index - 1])
        }
        return Double(stops.count - 1)
    }

    /// `position(of:)`의 반대.
    public static func elevation(at position: Double) -> Double {
        let clamped = min(Double(stops.count - 1), max(0, position))
        let index = min(stops.count - 2, Int(clamped))
        return stops[index] + (stops[index + 1] - stops[index]) * (clamped - Double(index))
    }

    /// 비행 중 하늘의 해 고도. 이륙한 곳의 실제 하늘에서 시작해 도착할 때까지 빛이 한 단계 넘어간다.
    /// 낮→노을, 해 질 녘→밤, 밤→동틀 녘, 동틀 녘→아침. 색이 고르게 변하도록 `stops`의 자리를 따라 움직인다.
    public static func journeyElevation(takeoffAt: Date, latitude: Double, longitude: Double, fraction: Double) -> Double {
        let start = sunElevation(at: takeoffAt, latitude: latitude, longitude: longitude)
        let end: Double
        if start > 6 {
            end = -4
        } else if start >= -8 {
            end = isRising(at: takeoffAt, latitude: latitude, longitude: longitude) ? 22 : -18
        } else {
            end = 1
        }
        let (from, to) = (position(of: start), position(of: end))
        return elevation(at: from + (to - from) * min(1, max(0, fraction)))
    }

    /// 위치를 묻지 않고 짐작한 이 기기의 자리. 기기 지역의 공항 가운데 시간대가 맞는 곳의 평균이고, 없으면 시간대의 가운데 경도를 쓴다.
    public static func homePlace(region: String?, timeZone: TimeZone, at date: Date, airports: [Airport]) -> (latitude: Double, longitude: Double) {
        // 서머타임은 해의 자리와 상관없으므로 뺀다.
        let hoursFromGMT = (Double(timeZone.secondsFromGMT(for: date)) - timeZone.daylightSavingTimeOffset(for: date)) / 3_600
        let here = airports.filter { $0.country == region && abs($0.longitude / 15 - hoursFromGMT) < 2 }
        guard !here.isEmpty else { return (37, hoursFromGMT * 15) }
        return (here.map(\.latitude).reduce(0, +) / Double(here.count), here.map(\.longitude).reduce(0, +) / Double(here.count))
    }
}
