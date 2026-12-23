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
    @State private var viewing = Viewing.window
    @State private var showingSettings = false
    @State private var showingSound = false
    @State private var confirmingAbandon = false
    @AppStorage("flight.awake") private var awake = AwakeMode.auto
    @AppStorage("flight.scenery") private var scenery = Scenery.cloud
    @AppStorage("flight.sky") private var skyMode = SkyMode.journey
    @State private var showsTools = true
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl

    #if os(iOS)
    @Environment(\.verticalSizeClass) private var height
    /// 가로로 돌린 iPhone처럼 높이가 낮으면 시간을 작게 쓴다.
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
            case .map: "따라가기"
            }
        }

        var icon: String {
            switch self {
            case .window: "cloud.sun.fill"
            case .route: "point.bottomleft.forward.to.point.topright.scurvepath.fill"
            case .map: "location.north.line.fill"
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
        let elevation = FlightSky.elevation(of: flight, progress: progress, mode: skyMode, airports: model.airports, at: now)
        let isRight = FlightSky.isRightSide(flight.seat)
        return ZStack {
            Group {
                switch viewing {
                case .window where scenery == .cloud:
                    SkyView(elevation: elevation, azimuth: isRight ? FlightSky.sunSide : -FlightSky.sunSide, lift: -0.04, isMoving: progress.phase == .flying)
                    WingView(elevation: elevation, isMirrored: isRight)
                case .window:
                    SatelliteScene(flight: flight, airports: model.airports, progress: progress)
                case .route, .map:
                    FlightMap(flight: flight, airports: model.airports, progress: progress, color: model.color(of: flight.links), followsPlane: viewing == .map, isBackdrop: true)
                }
                SkyShade(elevation: viewing == .window && scenery == .cloud ? elevation : SkyRules.stops[0]).allowsHitTesting(false)
            }
            .ignoresSafeArea()
            // 지도는 손으로 옮길 수 있어야 하므로 하늘을 볼 때만 눌러서 버튼을 숨긴다.
            if viewing == .window {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation { showsTools.toggle() } }
                    .accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                readout(progress)
                Spacer(minLength: 0)
                VStack(spacing: isShort ? Theme.Space.s2 : Theme.Space.s5) {
                    RouteLine(flight: flight, progress: progress, now: now)
                    tools(progress)
                        .opacity(isShowingTools ? 1 : 0)
                        .allowsHitTesting(isShowingTools)
                }
                .frame(maxWidth: Theme.Size.widthForm)
            }
            .padding(.horizontal, Theme.Space.s5)
            .padding(.vertical, Theme.Space.s3)
        }
        .foregroundStyle(Theme.Sky.ink)
        .environment(\.colorScheme, .dark)
        #if os(iOS)
        .overlay(alignment: .topLeading) {
            if let onLeave {
                tool("chevron.down", "비행을 이어 두고 나가기", action: onLeave)
                    .padding(.horizontal, Theme.Space.s4)
                    .padding(.top, isShort ? Theme.Space.s2 : 0)
                    .opacity(isShowingTools ? 1 : 0)
                    .allowsHitTesting(isShowingTools)
                    .environment(\.colorScheme, .dark)
            }
        }
        .toolbarVisibility(.hidden, for: .tabBar, .navigationBar)
        .modifier(DarkScreen())
        #else
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
        // 하늘만 남도록 버튼은 잠시 뒤 숨는다. 누르면 다시 나온다.
        .task(id: [showsTools, canHideTools]) {
            guard canHideTools else {
                showsTools = true
                return
            }
            guard showsTools else { return }
            try? await Task.sleep(for: .seconds(Theme.Motion.hideTools))
            if !Task.isCancelled { withAnimation { showsTools = false } }
        }
        #if os(macOS)
        .onContinuousHover { _ in if !showsTools { withAnimation { showsTools = true } } }
        #endif
        .confirmationDialog("비행을 포기할까요?", isPresented: $confirmingAbandon, titleVisibility: .visible) {
            Button("포기", role: .destructive) { model.abandon() }
            Button("계속 비행", role: .cancel) {}
        } message: {
            Text("지금 있는 공항은 \(model.city(flight.origin)) 그대로입니다.")
        }
    }

    /// 지도를 보거나, 멈췄거나, 손쉬운 사용으로 조작할 때는 버튼을 숨기지 않는다.
    private var canHideTools: Bool {
        viewing == .window && !showingSettings && !showingSound && !voiceOver && !switchControl && flight.progress(at: now).phase == .flying
    }

    private var isShowingTools: Bool { showsTools || !canHideTools }

    private func readout(_ progress: FlightProgress) -> some View {
        let left = max(0, flight.distanceKm - progress.flownKm)
        let clock = RunText.clock(progress.remainingSeconds.rounded(.up))
        return VStack(spacing: 0) {
            Text(model.summary(of: flight.links))
                .font(Theme.font(.body, .semibold))
                .lineLimit(1)
                .padding(.horizontal, Theme.Size.touch)
                .frame(minHeight: Theme.Size.touch)
            Text(clock)
                .font(Theme.font(isShort ? .timer : .flight, .semibold))
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
                .animation(reduceMotion ? nil : .snappy, value: clock)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .accessibilityLabel("남은 시간")
                .accessibilityValue(FlightText.duration(progress.remainingSeconds))
                .accessibilityAddTraits(.updatesFrequently)
            Text(status(progress, left: left))
                .font(Theme.font(.rowTitle, .semibold))
                .lineLimit(1)
        }
        .shadow(color: Theme.Sky.shade.opacity(Theme.Sky.shadeTop), radius: Theme.Shadow.raisedRadius)
        .allowsHitTesting(false)
    }

    private func status(_ progress: FlightProgress, left: Double) -> String {
        if progress.phase == .paused { return "일시 정지했습니다" }
        let destination = model.city(flight.destination)
        if progress.fraction >= 1 { return "\(destination) 상공을 돌고 있습니다" }
        return "\(destination)까지 \(FlightText.km(left))"
    }

    private func tools(_ progress: FlightProgress) -> some View {
        let isPaused = progress.phase == .paused
        return GlassEffectContainer(spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s3) {
                Menu {
                    Picker("보기", selection: $viewing) {
                        ForEach(Viewing.allCases, id: \.self) { Label($0.title, systemImage: $0.icon).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    toolIcon(viewing.icon)
                }
                .menuIndicator(.hidden)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .fixedSize()
                .accessibilityLabel("보기: \(viewing.title)")
                tool(hasSound ? "speaker.wave.2.fill" : "speaker.slash.fill", "기내 소리") { showingSound = true }
                    .popover(isPresented: $showingSound) { SoundPanel(flight: flight, progress: progress).environment(\.colorScheme, systemScheme) }
                Button { isPaused ? model.resume() : model.pause() } label: {
                    Image(systemName: isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: Theme.Icon.topbar))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: Theme.Size.hold, height: Theme.Size.hold)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .keyboardShortcut(.space, modifiers: [])
                .accessibilityLabel(isPaused ? "다시 비행" : "일시 정지")
                #if os(iOS)
                tool("rotate.right.fill", "가로·세로 바꾸기") { Orientation.toggle() }
                #endif
                tool("ellipsis", "비행 설정") { showingSettings = true }
                    .popover(isPresented: $showingSettings) { settings.environment(\.colorScheme, systemScheme) }
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: isPaused)
    }

    private var hasSound: Bool {
        let choice = FlightSound.shared.choice
        return choice.selected.map { choice.isOn($0, flight: flight.id) } ?? false
    }

    private func tool(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { toolIcon(icon) }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(name)
    }

    private func toolIcon(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: Theme.Icon.row))
            .frame(width: Theme.Size.toolIcon, height: Theme.Size.toolIcon)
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
            if scenery == .cloud {
                Text("하늘의 시간").font(Theme.font(.body, .semibold))
                Picker("하늘의 시간", selection: $skyMode) {
                    ForEach(SkyMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(skyMode.note)
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
        .foregroundStyle(Theme.Colors.textPrimary)
        .presentationDetents([.medium, .large])
    }
}

/// 출발부터 도착까지의 선과 그 위를 가는 비행기.
private struct RouteLine: View {
    let flight: Flight
    let progress: FlightProgress
    let now: Date

    var body: some View {
        let part = progress.flownSeconds / max(1, progress.totalSeconds)
        VStack(spacing: 0) {
            GeometryReader { box in
                let x = box.size.width * part
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.Sky.ink.opacity(0.4)).frame(height: Theme.Line.focusRing)
                    Capsule().fill(Theme.Sky.ink).frame(width: x, height: Theme.Line.focusRing)
                    Image(systemName: "airplane")
                        .font(.system(size: Theme.Icon.sidebar))
                        .frame(width: Theme.Icon.button)
                        .offset(x: min(box.size.width - Theme.Icon.button, max(0, x - Theme.Icon.button / 2)))
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: Theme.Size.chip)
            HStack {
                Text("\(flight.origin) \(DayText.clock(flight.takeoffAt))")
                Spacer()
                // 멈춘 동안은 도착 시각이 계속 밀린다.
                Text("\(DayText.clock(now.addingTimeInterval(progress.remainingSeconds))) \(flight.destination)")
            }
            .font(Theme.font(.caption, .semibold))
            .monospacedDigit()
        }
        .shadow(color: Theme.Sky.shade.opacity(Theme.Sky.shadeTop), radius: Theme.Space.s2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("진행률")
        .accessibilityValue("\(Int(part * 100))%")
    }
}

/// 항로 전체를 보거나 비행기를 따라가는 지도. 손으로 옮기면 보기를 바꿀 때까지 따라가지 않는다.
struct FlightMap: View {
    let flight: Flight
    let airports: AirportDirectory
    let progress: FlightProgress
    let color: Int?
    let followsPlane: Bool
    /// 비행 화면의 배경이면 위성 사진을 쓰고, 위아래 글자를 비켜 항로를 맞춘다.
    var isBackdrop = false
    @State private var camera: MapCameraPosition = .automatic
    @State private var isFollowing = true

    var body: some View {
        if let origin = airports.airport(flight.origin), let destination = airports.airport(flight.destination) {
            let here = position(origin, destination, progress.fraction)
            GeometryReader { box in
            Map(position: $camera, interactionModes: [.pan, .zoom]) {
                MapPolyline(coordinates: [origin.coordinate, destination.coordinate], contourStyle: .geodesic)
                    .stroke(isBackdrop ? Theme.Sky.ink.opacity(0.6) : Theme.Colors.textTertiary, style: StrokeStyle(lineWidth: Theme.Line.focusRing, dash: [Theme.Space.s1, Theme.Space.s2]))
                if progress.fraction > 0 {
                    MapPolyline(coordinates: [origin.coordinate, here], contourStyle: .geodesic)
                        .stroke(isBackdrop && color == nil ? Theme.Sky.ink : Theme.Colors.label(color), lineWidth: Theme.Space.s1)
                }
                Annotation(origin.code, coordinate: origin.coordinate) { AirportDot(isOn: false) }
                Annotation(destination.code, coordinate: destination.coordinate) { AirportDot(isOn: true) }
                Annotation("", coordinate: here) {
                    Image(systemName: "airplane")
                        .font(.system(size: Theme.Size.plane))
                        .foregroundStyle(isBackdrop ? Theme.Sky.ink : Theme.Colors.textPrimary)
                        .shadow(color: isBackdrop ? Theme.Sky.shade : Theme.Colors.bgRaised, radius: Theme.Line.focusRing)
                        // 기호는 오른쪽(동쪽)을 본다.
                        .rotationEffect(.degrees(heading(origin, destination) - 90))
                        .accessibilityLabel("비행기")
                }
            }
            .mapStyle(isBackdrop ? .imagery(elevation: .realistic) : .standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .safeAreaPadding(.vertical, isBackdrop ? box.size.height * 0.24 : 0)
            .onAppear { fit(origin, destination, here) }
            .onChange(of: followsPlane) {
                isFollowing = true
                fit(origin, destination, here)
            }
            .onChange(of: progress.fraction) { if followsPlane, isFollowing { fit(origin, destination, here) } }
            .onChange(of: camera.positionedByUser) { _, byUser in if byUser { isFollowing = false } }
            }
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
        let span = followsPlane ? min(260, flight.distanceKm) : flight.distanceKm * (isBackdrop ? 1.2 : 2)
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
