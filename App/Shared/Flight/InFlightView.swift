import DoloopCore
import MapKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// 비행 중. 남은 시간은 저장된 사건과 지금 시각으로 1초마다 다시 계산한다. 도착하면 착륙 화면이 된다.
struct InFlightView: View {
    let model: FlightModel
    let flight: Flight
    var onLeave: (() -> Void)?
    @State private var now = Date()
    @State private var viewing = Viewing.route
    @State private var showingSettings = false
    @State private var showingSound = false
    @State private var confirmingAbandon = false
    @AppStorage("flight.awake") private var awake = AwakeMode.auto
    @AppStorage("flight.scenery") private var scenery = Scenery.cloud

    #if os(iOS)
    @Environment(\.verticalSizeClass) private var height
    /// 가로로 돌린 iPhone처럼 높이가 낮으면 정보판을 왼쪽에 둔다.
    private var isShort: Bool { height == .compact }
    #else
    private let isShort = false
    #endif

    private enum Viewing: CaseIterable {
        case window, route, map

        var title: String {
            switch self {
            case .window: "창밖"
            case .route: "항로"
            case .map: "지도"
            }
        }
    }

    var body: some View {
        let progress = flight.progress(at: now)
        Group {
            if progress.phase == .arrived {
                LandingView(model: model, flight: flight)
            } else {
                flying(progress)
            }
        }
        .task {
            while !Task.isCancelled {
                now = Date()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        // 정지·연장은 다음 1초를 기다리지 않고 바로 보인다.
        .onChange(of: flight) { now = Date() }
        .modifier(KeepAwake(mode: awake, isFlying: progress.phase == .flying))
    }

    private func flying(_ progress: FlightProgress) -> some View {
        Group {
            if viewing == .window {
                CabinView(flight: flight, airports: model.airports, progress: progress, scenery: scenery)
            } else {
                FlightMap(flight: flight, airports: model.airports, progress: progress, color: model.color(of: flight.links), followsPlane: viewing == .map)
            }
        }
        .ignoresSafeArea(edges: .bottom)
        #if os(iOS)
        .toolbarVisibility(.hidden, for: .tabBar, .navigationBar)
        #endif
        .overlay(alignment: .top) { controls(progress) }
        .overlay(alignment: FlightMetrics.actionOnTop ? .topLeading : isShort ? .bottomLeading : .bottom) {
            board(progress)
                .frame(maxWidth: Theme.Size.widthPass + Theme.Size.widthTimeRuler)
                .padding(Theme.Space.s3)
                .padding(.top, FlightMetrics.actionOnTop ? FlightMetrics.target + Theme.Space.s4 : 0)
        }
        .confirmationDialog("비행을 포기할까요?", isPresented: $confirmingAbandon, titleVisibility: .visible) {
            Button("포기", role: .destructive) { model.abandon() }
            Button("계속 비행", role: .cancel) {}
        } message: {
            Text("지금 있는 공항은 \(model.city(flight.origin)) 그대로입니다.")
        }
    }

    private func controls(_ progress: FlightProgress) -> some View {
        HStack(spacing: Theme.Space.s2) {
            if let onLeave { tool("chevron.down", "비행을 이어 두고 나가기", action: onLeave) }
            Picker("보기", selection: $viewing) {
                ForEach(Viewing.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .background(Theme.Colors.bgRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            Spacer()
            #if os(iOS)
            tool("rotate.right", "가로·세로 바꾸기") { Orientation.toggle() }
            #endif
            tool(hasSound ? "speaker.wave.2" : "speaker.slash", "기내 소리") { showingSound = true }
                .popover(isPresented: $showingSound) { SoundPanel(flight: flight, progress: progress) }
            tool("ellipsis", "비행 설정") { showingSettings = true }
                .popover(isPresented: $showingSettings) { settings }
        }
        .shadow(color: Theme.Colors.shadow, radius: Theme.Shadow.raisedRadius, y: Theme.Shadow.raisedY)
        .padding(Theme.Space.s3)
    }

    private var hasSound: Bool {
        let choice = FlightSound.shared.choice
        return choice.selected.map { choice.isOn($0, flight: flight.id) } ?? false
    }

    private func tool(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .frame(width: FlightMetrics.target, height: FlightMetrics.target)
                .background(Theme.Colors.bgRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            Text("화면 항상 켜기").font(Theme.font(.body, .semibold))
            Picker("화면 항상 켜기", selection: $awake) {
                ForEach(AwakeMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text("자동은 저전력 모드에서 화면을 끕니다.")
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textSecondary)
            Text("창밖 풍경").font(Theme.font(.body, .semibold))
            Picker("창밖 풍경", selection: $scenery) {
                ForEach(Scenery.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Button("비행 포기", role: .destructive) {
                showingSettings = false
                confirmingAbandon = true
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.Colors.statusMissed)
            .frame(minHeight: FlightMetrics.target)
        }
        .font(Theme.font(.body))
        .padding(Theme.Space.s4)
        .frame(minWidth: Theme.Size.widthDetail)
        .presentationDetents([.medium])
    }

    private func board(_ progress: FlightProgress) -> some View {
        let isPaused = progress.phase == .paused
        return VStack(spacing: Theme.Space.s3) {
            HStack {
                Text(isPaused ? "일시 정지했습니다" : place(progress))
                Spacer()
                Text(model.summary(of: flight.links)).foregroundStyle(Theme.Colors.textSecondary)
            }
            .lineLimit(1)
            HStack(alignment: .bottom, spacing: Theme.Space.s2) {
                number("남은 시간", alignment: .leading) {
                    Text(FlightText.clock(progress.remainingSeconds)).font(Theme.lcd(.lcdLarge))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("남은 시간")
                .accessibilityValue(FlightText.duration(progress.remainingSeconds))
                Spacer(minLength: 0)
                number("남은 거리", alignment: .trailing) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                        Text(Int((flight.distanceKm - progress.flownKm).rounded()).formatted()).font(Theme.lcd())
                        Text("km")
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            ProgressView(value: progress.flownSeconds, total: progress.totalSeconds)
                .tint(Theme.Colors.label(model.color(of: flight.links)))
                .accessibilityLabel("진행률")
            HStack(spacing: Theme.Space.s3) {
                HoldButton(title: "길게 눌러 포기", onHold: { model.abandon() }, onAlternative: { confirmingAbandon = true })
                Button { isPaused ? model.resume() : model.pause() } label: {
                    Text(isPaused ? "다시 비행" : "일시 정지")
                        .font(Theme.font(.body, .semibold))
                        .frame(maxWidth: .infinity, minHeight: Theme.Size.touch)
                        .foregroundStyle(Theme.Colors.onAccent)
                        .background(Theme.Colors.accent, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.space, modifiers: [])
            }
        }
        .padding(Theme.Space.s4)
        .background(Theme.Colors.bgRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.raised))
        .shadow(color: Theme.Colors.shadow, radius: Theme.Shadow.raisedRadius, y: Theme.Shadow.raisedY)
    }

    private func number(_ name: String, alignment: HorizontalAlignment, @ViewBuilder _ value: () -> some View) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(name).font(Theme.font(.caption)).foregroundStyle(Theme.Colors.textTertiary)
            value()
        }
    }

    /// 가까운 도시 이름. 바다나 사막처럼 가까운 공항이 없으면 순항 중이다.
    private func place(_ progress: FlightProgress) -> String {
        let destination = model.city(flight.destination)
        if progress.fraction >= 1 { return "\(destination) 상공을 돌고 있습니다" }
        guard let origin = model.airports.airport(flight.origin), let end = model.airports.airport(flight.destination) else { return "순항 중" }
        let here = FlightRules.position(from: origin, to: end, fraction: progress.fraction)
        return model.airports.nearest(latitude: here.latitude, longitude: here.longitude, within: 200).map { "\($0.city) 부근" } ?? "순항 중"
    }
}

/// 누르고 있는 동안 채워지고 다 차면 실행한다. 길게 누르기 어려운 사람은 손쉬운 사용 동작으로 확인 창을 연다.
private struct HoldButton: View {
    let title: String
    let onHold: () -> Void
    let onAlternative: () -> Void
    @State private var isPressing = false

    var body: some View {
        Text(title)
            .foregroundStyle(isPressing ? Theme.Colors.textPrimary : Theme.Colors.statusMissed)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.touch)
            .background(alignment: .leading) {
                Rectangle()
                    .fill(Theme.Colors.statusMissed.opacity(0.4))
                    .scaleEffect(x: isPressing ? 1 : 0, anchor: .leading)
                    .animation(isPressing ? .linear(duration: Theme.Motion.hold) : .easeOut(duration: Theme.Motion.fast), value: isPressing)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.row))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.row).strokeBorder(Theme.Colors.borderStrong, lineWidth: Theme.Line.border))
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: Theme.Motion.hold, perform: onHold) { isPressing = $0 }
            .accessibilityElement()
            .accessibilityLabel("비행 포기")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onAlternative() }
    }
}

/// 항로 전체를 보거나 비행기를 따라가는 지도. 손으로 옮기면 보기를 바꿀 때까지 따라가지 않는다.
struct FlightMap: View {
    let flight: Flight
    let airports: AirportDirectory
    let progress: FlightProgress
    let color: Int?
    let followsPlane: Bool
    @State private var camera: MapCameraPosition = .automatic
    @State private var isFollowing = true

    var body: some View {
        if let origin = airports.airport(flight.origin), let destination = airports.airport(flight.destination) {
            let here = position(origin, destination, progress.fraction)
            Map(position: $camera, interactionModes: [.pan, .zoom]) {
                MapPolyline(coordinates: [origin.coordinate, destination.coordinate], contourStyle: .geodesic)
                    .stroke(Theme.Colors.textTertiary, style: StrokeStyle(lineWidth: Theme.Line.focusRing, dash: [Theme.Space.s1, Theme.Space.s2]))
                if progress.fraction > 0 {
                    MapPolyline(coordinates: [origin.coordinate, here], contourStyle: .geodesic)
                        .stroke(Theme.Colors.label(color), lineWidth: Theme.Space.s1)
                }
                Annotation(origin.code, coordinate: origin.coordinate) { AirportDot(isOn: false) }
                Annotation(destination.code, coordinate: destination.coordinate) { AirportDot(isOn: true) }
                Annotation("", coordinate: here) {
                    Image(systemName: "airplane")
                        .font(.system(size: Theme.Size.plane))
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .shadow(color: Theme.Colors.bgRaised, radius: Theme.Line.focusRing)
                        // 기호는 오른쪽(동쪽)을 본다.
                        .rotationEffect(.degrees(heading(origin, destination) - 90))
                        .accessibilityLabel("비행기")
                }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .onAppear { fit(origin, destination, here) }
            .onChange(of: followsPlane) {
                isFollowing = true
                fit(origin, destination, here)
            }
            .onChange(of: progress.fraction) { if followsPlane, isFollowing { fit(origin, destination, here) } }
            .onChange(of: camera.positionedByUser) { _, byUser in if byUser { isFollowing = false } }
        } else {
            // 이 기기의 공항 목록에 없는 공항이다. 시간과 거리는 저장된 값으로 계속 센다.
            Theme.Colors.mapSea
        }
    }

    private func position(_ origin: Airport, _ destination: Airport, _ fraction: Double) -> CLLocationCoordinate2D {
        let point = FlightRules.position(from: origin, to: destination, fraction: fraction)
        return CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
    }

    private func fit(_ origin: Airport, _ destination: Airport, _ here: CLLocationCoordinate2D) {
        let center = followsPlane ? here : position(origin, destination, 0.5)
        let span = followsPlane ? min(260, flight.distanceKm) : flight.distanceKm * 2
        camera = .region(.around(latitude: center.latitude, longitude: center.longitude, spanKm: max(80, span)))
    }

    /// 지도 위 진행 방향. 북쪽이 0도다.
    private func heading(_ origin: Airport, _ destination: Airport) -> Double {
        let start = min(progress.fraction, 0.99)
        let (a, b) = (position(origin, destination, start), position(origin, destination, start + 0.01))
        var turn = b.longitude - a.longitude
        if turn > 180 { turn -= 360 }
        if turn < -180 { turn += 360 }
        return atan2(turn * cos(a.latitude * .pi / 180), b.latitude - a.latitude) * 180 / .pi
    }
}

enum AwakeMode: String, CaseIterable {
    case on, off, auto

    var title: String {
        switch self {
        case .on: "켬"
        case .off: "끔"
        case .auto: "자동"
        }
    }
}

/// 나는 동안 화면이 꺼지지 않게 한다. 자동은 저전력 모드에서 쉰다.
struct KeepAwake: ViewModifier {
    let mode: AwakeMode
    let isFlying: Bool
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var id = UUID()

    private var isOn: Bool {
        isFlying && (mode == .on || (mode == .auto && !isLowPower))
    }

    func body(content: Content) -> some View {
        content
            .onAppear { ScreenAwake.set(isOn, for: id) }
            .onChange(of: isOn) { _, on in ScreenAwake.set(on, for: id) }
            .onDisappear { ScreenAwake.set(false, for: id) }
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
                isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
    }
}

/// 화면을 켜 두려는 곳을 모두 기억한다. 탭을 바꾸면 새 화면이 나타난 뒤 옛 화면이 사라지므로, 마지막 하나가 사라질 때만 끈다.
@MainActor
enum ScreenAwake {
    private static var holders: Set<UUID> = []
    #if os(macOS)
    private static var activity: (any NSObjectProtocol)?
    #endif

    static func set(_ on: Bool, for id: UUID) {
        if on { holders.insert(id) } else { holders.remove(id) }
        let isOn = !holders.isEmpty
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = isOn
        #else
        if isOn, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated], reason: "비행 중")
        } else if !isOn, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
        #endif
    }
}
