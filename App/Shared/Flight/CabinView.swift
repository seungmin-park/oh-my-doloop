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

/// 비행기 창밖. 남은 시간 판이 가리지 않는 자리에 창을 둔다.
struct CabinView: View {
    let flight: Flight
    let airports: AirportDirectory
    let progress: FlightProgress
    let scenery: Scenery

    /// 창의 높이 ÷ 너비.
    private static let ratio: CGFloat = 1.4

    var body: some View {
        GeometryReader { box in
            // 넓으면 판이 왼쪽 위에, 좁으면 아래에 있다. 창은 나머지 자리의 가운데에 놓는다.
            let boardWidth = Theme.Size.widthPass + Theme.Size.widthTimeRuler + Theme.Space.s3 * 2
            let isWide = box.size.width >= boardWidth + Theme.Size.widthPopover
            let top = FlightMetrics.target + Theme.Space.s5
            let area = CGRect(
                x: isWide ? boardWidth : 0,
                y: top,
                width: box.size.width - (isWide ? boardWidth : 0),
                height: max(0, box.size.height - top - (isWide ? Theme.Space.s5 : Theme.Size.widthPopover + Theme.Space.s5))
            )
            let width = max(0, min(Theme.Size.window, area.width - Theme.Space.s5 * 2, area.height / Self.ratio))
            porthole(width: width)
                .position(x: area.midX, y: area.midY)
        }
        .background(Theme.Colors.cabin)
    }

    private func porthole(width: CGFloat) -> some View {
        let outer = RoundedRectangle(cornerRadius: width * 0.46, style: .continuous)
        let inner = RoundedRectangle(cornerRadius: width * 0.4, style: .continuous)
        return scene
            .clipShape(inner)
            .overlay(inner.strokeBorder(Theme.Colors.shadow, lineWidth: Theme.Line.focusRing))
            .padding(Theme.Size.widthWindowFrame)
            .background(Theme.Colors.windowFrame, in: outer)
            .frame(width: width, height: width * Self.ratio)
            .shadow(color: Theme.Colors.shadow, radius: Theme.Shadow.raisedRadius / 2)
    }

    @ViewBuilder private var scene: some View {
        if scenery == .satellite, let origin = airports.airport(flight.origin), let destination = airports.airport(flight.destination) {
            SatelliteScene(here: FlightRules.position(from: origin, to: destination, fraction: progress.fraction))
        } else {
            CloudScene(isMoving: progress.phase == .flying)
        }
    }
}

/// 흘러가는 구름. 정지 중이거나 동작 줄이기를 켰으면 멈춘 채로 보인다.
private struct CloudScene: View {
    let isMoving: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 구름 덩이: 세로 자리(0~1), 크기, 빠르기, 처음 가로 자리(0~1). 아래쪽일수록 크고 빨라 가까워 보인다.
    private static let clouds: [(y: Double, scale: Double, speed: Double, start: Double)] = [
        (0.30, 0.45, 0.7, 0.15), (0.42, 0.6, 0.85, 0.65), (0.54, 0.8, 1.0, 0.35),
        (0.66, 1.0, 1.25, 0.85), (0.78, 1.25, 1.5, 0.1), (0.92, 1.5, 1.8, 0.55),
    ]
    /// 한 덩이를 이루는 타원: 가로·세로 자리와 너비·높이. 구름 폭에 곱한다.
    private static let puffs: [CGRect] = [
        CGRect(x: 0, y: 0.18, width: 1, height: 0.22), CGRect(x: 0.14, y: 0.02, width: 0.36, height: 0.34),
        CGRect(x: 0.4, y: -0.04, width: 0.4, height: 0.4), CGRect(x: 0.66, y: 0.08, width: 0.26, height: 0.26),
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isMoving || reduceMotion)) { context in
            let time = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                canvas.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .linearGradient(Gradient(colors: [Theme.Colors.skyTop, Theme.Colors.skyBottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
                )
                canvas.addFilter(.blur(radius: Theme.Space.s2))
                for cloud in Self.clouds {
                    let width = Theme.Size.cloud * cloud.scale
                    // 오른쪽 밖에서 나타나 왼쪽 밖으로 사라진다.
                    let travel = size.width + width * 1.4
                    let passed = (time / Theme.Motion.cloud * cloud.speed + cloud.start).truncatingRemainder(dividingBy: 1)
                    let x = size.width + width * 0.2 - travel * passed
                    var shape = Path()
                    for puff in Self.puffs {
                        shape.addEllipse(in: CGRect(
                            x: x + puff.minX * width, y: size.height * cloud.y + puff.minY * width,
                            width: puff.width * width, height: puff.height * width
                        ))
                    }
                    canvas.fill(shape, with: .color(Theme.Colors.cloud))
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("창밖 구름")
    }
}

/// 지금 나는 곳의 위성 지도.
private struct SatelliteScene: View {
    let here: (latitude: Double, longitude: Double)
    @State private var camera: MapCameraPosition = .automatic
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 창으로 보이는 땅의 폭.
    private static let spanKm = 40.0

    var body: some View {
        Map(position: $camera, interactionModes: [])
            .mapStyle(.imagery(elevation: .flat))
            // 지도 상표와 법적 정보 링크가 둥근 모서리에 잘리지 않게 안쪽으로 들인다.
            .safeAreaPadding(Theme.Size.hold)
            .onAppear { camera = region }
            .onChange(of: here.latitude) { move() }
            .onChange(of: here.longitude) { move() }
            .accessibilityLabel("창밖 위성 지도")
    }

    private var region: MapCameraPosition {
        .region(.around(latitude: here.latitude, longitude: here.longitude, spanKm: Self.spanKm))
    }

    private func move() {
        // 위치는 1초마다 바뀐다. 그 사이를 이어 흐르게 한다.
        withAnimation(reduceMotion ? nil : .linear(duration: 1)) { camera = region }
    }
}
