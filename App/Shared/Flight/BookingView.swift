import DoloopCore
import MapKit
import SwiftUI

/// 탑승 준비: 지도에 닿는 반경을 그리고, 시간·무작위·검색으로 목적지를 고른다.
struct BookingView: View {
    @Bindable var model: FlightModel

    var body: some View {
        VStack(spacing: 0) {
            if let origin = model.origin {
                FlightHeader(title: origin.city == origin.name ? origin.city : "\(origin.city) \(origin.name)", subtitle: "지금 있는 공항") {
                    Button("비행 기록") { model.openLog() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.Colors.accent)
                        .frame(minHeight: FlightMetrics.target)
                    if FlightMetrics.actionOnTop { next.padding(.leading, Theme.Space.s3) }
                }
                .background { if let card = model.homeCard { MileagePattern(card: card).opacity(0.12).clipped() } }
                GeometryReader { box in
                    // 기기가 아니라 남은 폭으로 정한다.
                    if box.size.width >= Theme.Size.widthForm {
                        HStack(spacing: 0) {
                            BookingMap(model: model, origin: origin)
                            panel
                                .padding(.top, Theme.Space.s3)
                                .frame(width: min(Theme.Size.widthPass + Theme.Size.widthTimeRuler, box.size.width / 2))
                        }
                    } else {
                        VStack(spacing: Theme.Space.s3) {
                            BookingMap(model: model, origin: origin)
                                .frame(height: min(Theme.Size.heightFlightMap, box.size.height * 0.45))
                            panel
                        }
                    }
                }
                if !FlightMetrics.actionOnTop {
                    next.padding(.horizontal, Theme.Space.s4).padding(.vertical, Theme.Space.s3)
                }
            }
        }
    }

    private var next: some View {
        PrimaryButton(title: model.destination.map { "\($0.airport.city)까지 \(DurationText.text($0.minutes)), 좌석 고르기" } ?? "목적지를 골라 주세요", isDefault: model.mode != .search) {
            model.go(.seat)
        }
        .disabled(model.destination == nil)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            Picker("목적지 고르는 방법", selection: Binding(get: { model.mode }, set: { model.setMode($0) })) {
                ForEach(FlightModel.BookingMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            switch model.mode {
            case .time:
                HStack(alignment: .top, spacing: Theme.Space.s3) {
                    TimeRuler(minutes: model.minutes, range: model.minimumMinutes...model.maximumMinutes) { model.setMinutes($0) }
                    list(model.nearby, empty: "이 시간에 닿는 공항이 없습니다. 시간을 바꿔 보세요.")
                }
            case .random:
                VStack(spacing: Theme.Space.s4) {
                    Stepper(
                        "\(DurationText.text(model.minutes))쯤",
                        value: Binding(get: { model.minutes }, set: { model.setMinutes($0) }),
                        in: model.minimumMinutes...model.maximumMinutes,
                        step: FlightModel.step
                    )
                    .font(Theme.font(.popoverTitle, .medium))
                    if let destination = model.destination { row(destination) }
                    SecondaryButton(title: "다른 곳 뽑기", tint: Theme.Colors.accent) { model.draw() }
                    Spacer(minLength: 0)
                }
            case .search:
                TextField("도시나 공항 이름", text: $model.query)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                list(model.found, empty: model.query.isEmpty ? "도시, 공항 이름, 코드로 찾습니다." : "찾는 공항이 없습니다. 영어 이름으로도 찾아보세요.")
            }
        }
        .padding(.horizontal, Theme.Space.s4)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private func list(_ destinations: [FlightDestination], empty: String) -> some View {
        if destinations.isEmpty {
            Text(empty)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) { ForEach(destinations) { row($0) } }
            }
        }
    }

    private func row(_ destination: FlightDestination) -> some View {
        Button { model.choose(destination) } label: {
            AirportRow(
                airport: destination.airport,
                detail: (destination.airport.name == destination.airport.city ? "" : "\(destination.airport.name), ") + FlightText.km(destination.distanceKm),
                trailing: DurationText.text(destination.minutes),
                isOn: destination.id == model.destination?.id
            )
        }
        .buttonStyle(.plain)
    }
}

/// 세로 시간 눈금자. 끌거나 눈금을 누르거나 화살표 키로 5분씩 바꾼다.
struct TimeRuler: View {
    let minutes: Int
    let range: ClosedRange<Int>
    let onChange: (Int) -> Void
    @State private var dragStart: Int?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(-3...3, id: \.self) { offset in
                let value = minutes + offset * FlightModel.step
                HStack(spacing: Theme.Space.s2) {
                    Spacer(minLength: 0)
                    if range.contains(value) {
                        Text("\(value)분")
                            .font(Theme.font(offset == 0 ? .popoverTitle : .body, offset == 0 ? .medium : .regular))
                            .foregroundStyle(offset == 0 ? Theme.Colors.textPrimary : Theme.Colors.textTertiary)
                            .monospacedDigit()
                            .fixedSize()
                    }
                    Rectangle()
                        .fill(offset == 0 ? Theme.Colors.accent : Theme.Colors.borderStrong)
                        .frame(width: offset == 0 ? Theme.Space.s4 : Theme.Space.s2, height: offset == 0 ? Theme.Size.widthSpine : Theme.Line.border)
                }
                .frame(height: Theme.Size.wheelRow)
                .contentShape(Rectangle())
                .onTapGesture { if range.contains(value) { onChange(value) } }
            }
        }
        .frame(width: Theme.Size.widthTimeRuler + Theme.Space.s3)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: Theme.Space.s1)
                .onChanged { drag in
                    let start = dragStart ?? minutes
                    dragStart = start
                    let steps = Int((-drag.translation.height / Theme.Size.wheelRow).rounded())
                    onChange(start + steps * FlightModel.step)
                }
                .onEnded { _ in dragStart = nil }
        )
        .focusable()
        .onKeyPress(.upArrow) { onChange(minutes - FlightModel.step); return .handled }
        .onKeyPress(.downArrow) { onChange(minutes + FlightModel.step); return .handled }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("집중 시간")
        .accessibilityValue(DurationText.text(minutes))
        .accessibilityAdjustableAction { direction in
            onChange(minutes + (direction == .increment ? FlightModel.step : -FlightModel.step))
        }
    }
}

/// 출발지와 닿는 반경, 고를 수 있는 공항, 고른 항로.
private struct BookingMap: View {
    let model: FlightModel
    let origin: Airport
    @State private var camera: MapCameraPosition = .automatic

    /// 점이 많으면 고르기 어려워 이만큼만 그린다.
    private static let maxPins = 60

    private var radiusKm: Double {
        if model.mode == .search, let destination = model.destination { return destination.distanceKm }
        return FlightRules.radiusKm(forMinutes: model.minutes)
    }

    private var pins: [FlightDestination] {
        let all = model.mode == .search ? model.found : model.nearby
        let shown = Array(all.prefix(Self.maxPins))
        guard let destination = model.destination, !shown.contains(destination) else { return shown }
        return shown + [destination]
    }

    var body: some View {
        Map(position: $camera, interactionModes: [.pan, .zoom]) {
            // 반경이 지구 반 바퀴에 가까우면 원이 뒤집혀 보인다.
            if radiusKm > 0, radiusKm < 6_000 {
                MapCircle(center: origin.coordinate, radius: radiusKm * 1_000)
                    .foregroundStyle(Theme.Colors.accent.opacity(0.08))
                    .stroke(Theme.Colors.accent, lineWidth: Theme.Line.border)
            }
            if let destination = model.destination {
                MapPolyline(coordinates: [origin.coordinate, destination.airport.coordinate], contourStyle: .geodesic)
                    .stroke(Theme.Colors.accent, style: StrokeStyle(lineWidth: Theme.Line.focusRing, dash: [Theme.Space.s1, Theme.Space.s1]))
            }
            Annotation(origin.code, coordinate: origin.coordinate) { AirportDot(isOn: true) }
            ForEach(pins) { pin in
                let isOn = pin.id == model.destination?.id
                Annotation(isOn ? pin.id : "", coordinate: pin.airport.coordinate) {
                    Button { model.choose(pin) } label: {
                        AirportDot(isOn: isOn)
                            .frame(width: Theme.Size.chip, height: Theme.Size.chip)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(pin.airport.city), \(DurationText.text(pin.minutes))")
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .onAppear { fit() }
        .onChange(of: origin) { fit() }
        .onChange(of: Int(radiusKm)) { fit() }
    }

    private func fit() {
        camera = .region(.around(latitude: origin.latitude, longitude: origin.longitude, spanKm: max(400, radiusKm * 2.6)))
    }
}

struct AirportDot: View {
    let isOn: Bool

    var body: some View {
        Circle()
            .fill(isOn ? Theme.Colors.accent : Theme.Colors.textSecondary)
            .overlay(Circle().strokeBorder(Theme.Colors.bgRaised, lineWidth: Theme.Line.border))
            .frame(width: isOn ? Theme.Size.nowDot : Theme.Size.dot + Theme.Line.focusRing, height: isOn ? Theme.Size.nowDot : Theme.Size.dot + Theme.Line.focusRing)
    }
}

extension Airport {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

extension MKCoordinateRegion {
    /// 가로세로 `spanKm`가 보이는 영역. 지도가 받지 못하는 크기는 자른다.
    static func around(latitude: Double, longitude: Double, spanKm: Double) -> MKCoordinateRegion {
        let latitudeSpan = min(140, spanKm / 111)
        let longitudeSpan = min(300, spanKm / (111 * max(0.1, cos(latitude * .pi / 180))))
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            span: MKCoordinateSpan(latitudeDelta: latitudeSpan, longitudeDelta: longitudeSpan)
        )
    }
}
