import DoloopCore
import MapKit
import SwiftUI

enum Scenery: String, CaseIterable {
    case cloud, satellite

    var title: String {
        switch self {
        case .cloud: "구름"
        case .satellite: "위성"
        }
    }
}

enum SkyMode: String, CaseIterable {
    case journey, real

    var title: String {
        switch self {
        case .journey: "여정"
        case .real: "실제 하늘"
        }
    }

    var note: String {
        switch self {
        case .journey: "이륙할 때의 하늘에서 시작해 도착할 때 다음 빛으로 바뀝니다."
        case .real: "비행기가 있는 곳의 지금 하늘을 그대로 보여 줍니다."
        }
    }
}

/// 비행 화면이 같이 쓰는 하늘의 값.
enum FlightSky {
    /// 창 가운데에서 해가 있는 쪽까지의 각도.
    static let sunSide = 8.0

    static func isRightSide(_ seat: String?) -> Bool {
        seat.map { $0.hasSuffix("D") || $0.hasSuffix("F") } ?? false
    }

    static func elevation(of flight: Flight, progress: FlightProgress, mode: SkyMode, airports: AirportDirectory, at now: Date) -> Double {
        guard let origin = airports.airport(flight.origin) else { return SkyRules.stops[2] }
        switch mode {
        case .journey:
            return SkyRules.journeyElevation(takeoffAt: flight.takeoffAt, latitude: origin.latitude, longitude: origin.longitude, fraction: progress.fraction)
        case .real:
            let here: (latitude: Double, longitude: Double) = airports.airport(flight.destination).map { FlightRules.position(from: origin, to: $0, fraction: progress.fraction) } ?? (origin.latitude, origin.longitude)
            return SkyRules.sunElevation(at: now, latitude: here.latitude, longitude: here.longitude)
        }
    }

    /// 탑승 전, 출발 공항의 지금 하늘.
    static func elevation(at airport: Airport?, now: Date = .now) -> Double {
        guard let airport else { return SkyRules.stops[2] }
        return SkyRules.sunElevation(at: now, latitude: airport.latitude, longitude: airport.longitude)
    }
}

/// 지금 나는 곳의 위성 지도.
struct SatelliteScene: View {
    let flight: Flight
    let airports: AirportDirectory
    let progress: FlightProgress
    @State private var camera: MapCameraPosition = .automatic
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var here: (latitude: Double, longitude: Double)? {
        guard let origin = airports.airport(flight.origin), let destination = airports.airport(flight.destination) else { return nil }
        return FlightRules.position(from: origin, to: destination, fraction: progress.fraction)
    }

    /// 창으로 보이는 땅의 폭.
    private static let spanKm = 40.0

    var body: some View {
        Map(position: $camera, interactionModes: [])
            .mapStyle(.imagery(elevation: .flat))
            .onAppear { camera = region }
            .onChange(of: here?.latitude) { move() }
            .onChange(of: here?.longitude) { move() }
            .accessibilityLabel("창밖 위성 지도")
    }

    private var region: MapCameraPosition {
        guard let here else { return .automatic }
        return .region(.around(latitude: here.latitude, longitude: here.longitude, spanKm: Self.spanKm))
    }

    private func move() {
        // 위치는 1초마다 바뀐다. 그 사이를 이어 흐르게 한다.
        withAnimation(reduceMotion ? nil : .linear(duration: 1)) { camera = region }
    }
}
