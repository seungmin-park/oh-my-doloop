import DoloopCore
import SceneKit
import SwiftUI

/// 착륙한 비행을 모두 그린 지구본. 끌어서 돌리고 두 손가락으로 당겨 본다.
struct GlobeView: View {
    let model: FlightModel
    @State private var globe = GlobeScene()
    @State private var dragged = CGSize.zero
    @State private var zoomStart: Double?
    @AppStorage("globe.mono") private var isMono = false
    @AppStorage("globe.tint") private var isTinted = false
    @AppStorage("globe.flat") private var isFlat = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.self) private var environment

    private static let turn = 10.0

    var body: some View {
        GeometryReader { box in
            let isWide = box.size.width >= Theme.Size.widthForm + Theme.Size.widthPopover
            let layout = isWide ? AnyLayout(HStackLayout(spacing: Theme.Space.s5)) : AnyLayout(VStackLayout(spacing: Theme.Space.s4))
            layout {
                sphere
                ScrollView { controls }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: isWide ? Theme.Size.widthDetail : nil)
                    .frame(maxHeight: isWide ? .infinity : Theme.Size.widthDetail)
            }
            .padding(Theme.Space.s4)
        }
        .onAppear {
            if let last = model.flownRoutes.first.flatMap({ model.airports.airport($0.destination) }) ?? model.origin {
                globe.face(latitude: last.latitude, longitude: last.longitude)
            }
            draw()
        }
        .onChange(of: model.log) { draw() }
        .onChange(of: isMono) { draw() }
        .onChange(of: isTinted) { draw() }
        .onChange(of: isFlat) { draw() }
        .onChange(of: scheme) { draw() }
    }

    /// 3D 장면은 라이트·다크를 따라 바뀌지 않으므로 지금 모양의 색으로 정해 넘긴다.
    private func fixed(_ color: Color) -> CGColor { color.resolve(in: environment).cgColor }

    private func draw() {
        globe.draw(
            model.globeRoutes.compactMap { flight in
                guard let from = model.airports.airport(flight.origin), let to = model.airports.airport(flight.destination) else { return nil }
                return GlobeScene.Route(
                    points: FlightRules.globePath(from: from, to: to, lifted: !isFlat),
                    color: fixed(isTinted ? Theme.Colors.label(model.color(of: flight.links)) : Theme.Colors.globeRoute)
                )
            },
            // 색 항로는 바탕색으로, 흰 항로는 어두운 색으로 둘러 땅과 떼어 놓는다.
            casing: fixed(isTinted ? Theme.Colors.bgRaised : Theme.Colors.globeCasing),
            background: fixed(Theme.Colors.bgPane),
            isMono: isMono
        )
    }

    private var sphere: some View {
        SceneView(scene: globe.scene, pointOfView: globe.camera, options: [], antialiasingMode: .multisampling4X)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.globe * 0.8, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { drag in
                        globe.turn(by: drag.translation.width - dragged.width, tilt: drag.translation.height - dragged.height)
                        dragged = drag.translation
                    }
                    .onEnded { _ in dragged = .zero }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { pinch in
                        let start = zoomStart ?? globe.distance
                        zoomStart = start
                        globe.distance = start / pinch.magnification
                    }
                    .onEnded { _ in zoomStart = nil }
            )
            .focusable()
            .onKeyPress(.leftArrow) { globe.turn(by: Self.turn * 4, tilt: 0); return .handled }
            .onKeyPress(.rightArrow) { globe.turn(by: -Self.turn * 4, tilt: 0); return .handled }
            .onKeyPress(.upArrow) { globe.turn(by: 0, tilt: Self.turn * 4); return .handled }
            .onKeyPress(.downArrow) { globe.turn(by: 0, tilt: -Self.turn * 4); return .handled }
            .accessibilityElement()
            .accessibilityLabel("지구본")
            .accessibilityValue("착륙한 비행 \(model.flownRoutes.count)편")
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            FactGrid(facts: [("착륙한 비행", "\(model.flownRoutes.count)편"), ("누적 거리", FlightText.km(model.mileage.totalKm))])
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                Text("지구 모양")
                Picker("지구 모양", selection: $isMono) {
                    Text("사실").tag(false)
                    Text("무채색").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            toggle("목록·묶음 색으로 칠하기", $isTinted)
            if isTinted {
                RouteLegend(entries: model.routeLegend)
            }
            toggle("항로를 지표에 붙이기", $isFlat)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toggle(_ title: String, _ isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch)
        }
    }
}

/// 항로 색이 어느 목록·묶음인지 알려 주는 줄.
struct RouteLegend: View {
    let entries: [FlightModel.RouteLegendEntry]

    var body: some View {
        FlowLayout(spacing: Theme.Space.s3) {
            ForEach(entries, id: \.self) { entry in
                HStack(spacing: Theme.Space.s2) {
                    Circle()
                        .fill(Theme.Colors.label(entry.color))
                        .frame(width: Theme.Size.nowDot, height: Theme.Size.nowDot)
                        .accessibilityHidden(true)
                    Text(entry.name)
                }
            }
        }
    }
}

/// 지구와 항로를 담은 3D 장면. 북극이 +y, 경도 0도가 +z를 본다.
@MainActor
final class GlobeScene {
    struct Route {
        let points: [SIMD3<Double>]
        let color: CGColor
    }

    let scene = SCNScene()
    let camera = SCNNode()
    private let earth = SCNNode(geometry: SCNSphere(radius: 1))
    private let routes = SCNNode()
    private var latitude = 30.0
    private var longitude = 127.0

    private static let nearest = 1.6
    private static let farthest = 4.5
    /// 화면에서 1만큼 끌 때 돌아가는 각도.
    private static let degreesPerPoint = 0.3
    private static let lineRadius = 0.006

    /// 지구 중심에서 카메라까지의 거리.
    var distance: Double = 3.2 {
        didSet {
            distance = min(Self.farthest, max(Self.nearest, distance))
            camera.position = SCNVector3(0, 0, distance)
        }
    }

    init() {
        (earth.geometry as? SCNSphere)?.segmentCount = 96
        earth.addChildNode(routes)
        scene.rootNode.addChildNode(earth)
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 40
        camera.camera?.zNear = 0.1
        camera.position = SCNVector3(0, 0, distance)
        scene.rootNode.addChildNode(camera)
        aim()
    }

    func face(latitude: Double, longitude: Double) {
        self.latitude = min(80, max(-80, latitude))
        self.longitude = longitude
        aim()
    }

    func turn(by x: Double, tilt y: Double) {
        let scale = Self.degreesPerPoint * distance / 3.2
        face(latitude: latitude + y * scale, longitude: (longitude - x * scale).truncatingRemainder(dividingBy: 360))
    }

    private func aim() {
        let turn = simd_quatd(angle: -longitude * .pi / 180, axis: SIMD3(0, 1, 0))
        let tilt = simd_quatd(angle: latitude * .pi / 180, axis: SIMD3(1, 0, 0))
        let total = tilt * turn
        earth.simdOrientation = simd_quatf(ix: Float(total.imag.x), iy: Float(total.imag.y), iz: Float(total.imag.z), r: Float(total.real))
    }

    func draw(_ list: [Route], casing: CGColor, background: CGColor, isMono: Bool) {
        scene.background.contents = background
        let skin = SCNMaterial()
        skin.lightingModel = .constant
        skin.diffuse.contents = Bundle.main.url(forResource: isMono ? "earth-mono" : "earth", withExtension: "jpg")
        skin.diffuse.mipFilter = .linear
        earth.geometry?.materials = [skin]
        routes.childNodes.forEach { $0.removeFromParentNode() }
        for route in list {
            routes.addChildNode(tube(route.points, radius: Self.lineRadius, color: route.color, isCasing: false))
            routes.addChildNode(tube(route.points, radius: Self.lineRadius * 1.8, color: casing, isCasing: true))
        }
    }

    /// 점을 잇는 관. 선은 굵기를 줄 수 없어 면으로 만든다. 테두리는 굵은 관의 먼 쪽 면만 그려 항로 뒤에 깔린다(면의 감는 방향이 안쪽이라 뒷면을 뺀다).
    private func tube(_ points: [SIMD3<Double>], radius: Double, color: CGColor, isCasing: Bool) -> SCNNode {
        let sides = 8
        var vertices: [SCNVector3] = []
        var indices: [Int32] = []
        for (index, point) in points.enumerated() {
            let ahead = simd_normalize(points[min(index + 1, points.count - 1)] - points[max(index - 1, 0)])
            let up = simd_normalize(point)
            let right = simd_normalize(simd_cross(ahead, up))
            let over = simd_cross(right, ahead)
            for side in 0..<sides {
                let angle = Double(side) / Double(sides) * 2 * .pi
                let spot = point + (right * cos(angle) + over * sin(angle)) * radius
                vertices.append(SCNVector3(spot.x, spot.y, spot.z))
            }
            guard index + 1 < points.count else { continue }
            for side in 0..<sides {
                let a = Int32(index * sides + side)
                let b = Int32(index * sides + (side + 1) % sides)
                indices += [a, b, a + Int32(sides), b, b + Int32(sides), a + Int32(sides)]
            }
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices)], elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = color
        if isCasing { material.cullMode = .back } else { material.isDoubleSided = true }
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }
}
