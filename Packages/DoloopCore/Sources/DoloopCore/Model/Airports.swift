import Foundation

public struct Airport: Hashable, Identifiable, Sendable {
    /// IATA 세 글자 코드.
    public let code: String
    public let name: String
    public let city: String
    /// 두 글자 나라 코드.
    public let country: String
    public let latitude: Double
    public let longitude: Double
    /// 찾기에만 쓰는 원래 이름. 한국어 이름이 있는 공항도 영어로 찾을 수 있다.
    let searchText: String

    public var id: String { code }
}

/// 출발지에서 갈 수 있는 공항 하나.
public struct FlightDestination: Hashable, Identifiable, Sendable {
    public let airport: Airport
    public let distanceKm: Double
    public let minutes: Int

    public var id: String { airport.code }
}

/// 앱에 든 공항 목록. `scripts/update-airports.py`로 만든다.
public struct AirportDirectory: Sendable {
    public static let shared: AirportDirectory = {
        guard let url = Bundle.module.url(forResource: "airports", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { preconditionFailure("공항 목록 파일이 앱에 없습니다") }
        return AirportDirectory(tsv: text)
    }()

    public let airports: [Airport]
    private let byCode: [String: Airport]

    init(tsv: String) {
        airports = tsv.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 8, let latitude = Double(parts[4]), let longitude = Double(parts[5]) else { return nil }
            return Airport(
                code: parts[0],
                name: parts[6].isEmpty ? parts[1] : parts[6],
                city: parts[7].isEmpty ? parts[2] : parts[7],
                country: parts[3],
                latitude: latitude,
                longitude: longitude,
                searchText: [parts[0], parts[1], parts[2], parts[6], parts[7]].joined(separator: " ")
            )
        }
        byCode = Dictionary(airports.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func airport(_ code: String) -> Airport? {
        byCode[code]
    }

    /// 그 자리에서 `km` 안의 가장 가까운 공항.
    public func nearest(latitude: Double, longitude: Double, within km: Double) -> Airport? {
        airports
            .map { (airport: $0, km: FlightRules.distanceKm((latitude, longitude), ($0.latitude, $0.longitude))) }
            .filter { $0.km <= km }
            .min { ($0.km, $0.airport.code) < ($1.km, $1.airport.code) }?.airport
    }

    /// 도시·공항 이름·코드로 찾는다. 코드가 맞는 공항이 먼저 나온다. 한국어 이름이 없는 공항은 영어로만 찾는다.
    public func search(_ query: String, limit: Int = 50) -> [Airport] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let found = airports.filter { airport in
            words.allSatisfy { airport.searchText.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        let code = query.trimmingCharacters(in: .whitespaces).uppercased()
        return Array((found.filter { $0.code == code } + found.filter { $0.code != code }).prefix(limit))
    }

    /// 계획 시간 안에 닿는 공항. 비행 시간이 짧은 순서다.
    public func destinations(from origin: Airport, within minutes: Int = .max) -> [FlightDestination] {
        airports.compactMap { airport in
            guard airport.code != origin.code else { return nil }
            let distance = FlightRules.distanceKm(from: origin, to: airport)
            // 좌표가 같은 공항으로는 날 거리가 없다.
            guard distance > 0 else { return nil }
            let time = FlightRules.minutes(forKm: distance)
            return time <= minutes ? FlightDestination(airport: airport, distanceKm: distance, minutes: time) : nil
        }
        .sorted { ($0.minutes, $0.distanceKm, $0.id) < ($1.minutes, $1.distanceKm, $1.id) }
    }

    /// 고를 수 있는 가장 짧은 계획 시간. 20분이거나, 그 안에 공항이 없으면 가장 가까운 공항까지의 시간이다.
    public func minimumMinutes(from origin: Airport) -> Int {
        destinations(from: origin).first?.minutes ?? FlightRules.minimumMinutes
    }

    /// 계획 시간에 가까운 목적지를 무작위로 고른다. 앞뒤 `tolerance`분 안에 없으면 시간이 가장 가까운 곳이다.
    public func randomDestination(
        from origin: Airport,
        near minutes: Int,
        tolerance: Int = 10,
        excluding code: String? = nil,
        using generator: inout some RandomNumberGenerator
    ) -> FlightDestination? {
        let all = destinations(from: origin).filter { $0.id != code }
        let near = all.filter { abs($0.minutes - minutes) <= tolerance }
        return near.randomElement(using: &generator) ?? all.min { abs($0.minutes - minutes) < abs($1.minutes - minutes) }
    }
}
