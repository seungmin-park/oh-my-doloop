import DoloopCore
import MapKit
import SwiftUI

/// 비행 기록, 방문한 공항, 지구본, 거리 카드. 비행 기록은 넓으면 목록 옆에 상세를, 좁으면 시트로 상세를 보여 준다.
struct FlightLogView: View {
    @Bindable var model: FlightModel
    @State private var tab = Tab.flights
    @State private var picked: String?

    private enum Tab: CaseIterable {
        case flights, airports, globe, cards

        var title: String {
            switch self {
            case .flights: "비행"
            case .airports: "공항"
            case .globe: "지구본"
            case .cards: "카드"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            FlightHeader(title: "비행 기록", subtitle: "\(model.log.count)편", onBack: { model.closeLog() }) {
                if FlightMetrics.actionOnTop { tabs.fixedSize() }
            }
            if !FlightMetrics.actionOnTop {
                tabs.padding(.horizontal, Theme.Space.s4).padding(.bottom, Theme.Space.s3)
            }
            GeometryReader { box in
                let isWide = box.size.width >= Theme.Size.widthForm + Theme.Size.widthPopover
                switch tab {
                case .flights:
                    HStack(spacing: 0) {
                        flights(showsSelection: isWide)
                        if isWide {
                            Rectangle().fill(Theme.Colors.border).frame(width: Theme.Line.border)
                            detail(shown(isWide: true)).frame(width: Theme.Size.widthPass)
                        }
                    }
                    .sheet(item: Binding(get: { isWide ? nil : shown(isWide: false) }, set: { picked = $0?.id })) { flight in
                        VStack(spacing: 0) {
                            HStack {
                                Spacer()
                                Button("닫기") { picked = nil }
                                    .keyboardShortcut(.cancelAction)
                                    .buttonStyle(.plain)
                                    .foregroundStyle(Theme.Colors.accent)
                                    .frame(minHeight: FlightMetrics.target)
                            }
                            .padding(.horizontal, Theme.Space.s4)
                            .padding(.top, Theme.Space.s2)
                            detail(flight)
                        }
                        .font(Theme.font(.body))
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .background(Theme.Colors.bgPane)
                        .presentationDragIndicator(.visible)
                        #if os(macOS)
                        .frame(width: Theme.Size.widthForm, height: Theme.Size.heightWindowMin)
                        #endif
                    }
                case .airports:
                    AirportVisitsView(model: model)
                case .globe:
                    GlobeView(model: model)
                case .cards:
                    MileageCardsView(model: model)
                }
            }
        }
    }

    private var tabs: some View {
        Picker("비행 기록 보기", selection: $tab) {
            ForEach(Tab.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    /// 넓으면 고른 것이 없을 때 첫 비행을 보여 준다.
    private func shown(isWide: Bool) -> Flight? {
        model.shownLog.first { $0.id == picked } ?? (isWide ? model.shownLog.first : nil)
    }

    private func flights(showsSelection: Bool) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Space.s2) {
                HStack(spacing: Theme.Space.s1) {
                    ForEach(FlightModel.LogFilter.allCases, id: \.self) { filter in
                        Chip(title: filter.title, isOn: model.logFilter == filter) { model.logFilter = filter }
                    }
                    Spacer(minLength: Theme.Space.s1)
                    Menu(model.logOldestFirst ? "오래된순" : "최근순") {
                        Picker("정렬", selection: $model.logOldestFirst) {
                            Text("최근순").tag(false)
                            Text("오래된순").tag(true)
                        }
                        .pickerStyle(.inline)
                    }
                    .fixedSize()
                }
                .padding(.bottom, Theme.Space.s1)
                if model.shownLog.isEmpty {
                    ContentUnavailableView(model.log.isEmpty ? "아직 끝낸 비행이 없습니다" : "조건에 맞는 비행이 없습니다", systemImage: "airplane")
                        .padding(.top, Theme.Space.s5)
                }
                ForEach(model.shownLog) { flight in
                    Button { picked = flight.id } label: {
                        FlightTicket(model: model, flight: flight, isOn: showsSelection && flight.id == shown(isWide: true)?.id)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.Space.s4)
            .padding(.bottom, Theme.Space.s4)
        }
    }

    @ViewBuilder private func detail(_ flight: Flight?) -> some View {
        if let flight {
            FlightDetailView(model: model, flight: flight).id(flight.id)
        } else {
            Color.clear
        }
    }
}

enum FlightOutcomeText {
    static func name(_ phase: FlightProgress.Phase) -> String {
        switch phase {
        case .landed(.done): "달성"
        case .landed(.skipped): "건너뜀"
        case .abandoned: "포기"
        case .flying, .paused, .arrived: "비행 중"
        }
    }

    static func color(_ phase: FlightProgress.Phase) -> Color {
        switch phase {
        case .landed(.done): Theme.Colors.statusDone
        case .abandoned: Theme.Colors.statusMissed
        default: Theme.Colors.textSecondary
        }
    }
}

/// 탑승권 모양의 한 줄.
private struct FlightTicket: View {
    let model: FlightModel
    let flight: Flight
    let isOn: Bool

    var body: some View {
        let progress = flight.progress(at: .now)
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                HStack(spacing: Theme.Space.s2) {
                    Text(flight.origin)
                    Image(systemName: "airplane")
                        .font(.system(size: Theme.Icon.row))
                        .foregroundStyle(Theme.Colors.label(model.color(of: flight.links)))
                    Text(flight.destination)
                }
                .font(Theme.font(.popoverTitle, .semibold))
                Text(model.summary(of: flight.links))
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.s4)
            .padding(.vertical, Theme.Space.s3)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 0) {
                Text(DayText.dated(flight.day))
                Text(FlightText.duration(progress.flownSeconds))
                Text(FlightOutcomeText.name(progress.phase))
                    .font(Theme.font(.caption, .semibold))
                    .foregroundStyle(FlightOutcomeText.color(progress.phase))
            }
            .font(Theme.font(.caption))
            .foregroundStyle(Theme.Colors.textSecondary)
            .frame(width: Theme.Size.widthTimeRuler + Theme.Space.s2, alignment: .leading)
            .padding(.horizontal, Theme.Space.s3)
            .frame(maxHeight: .infinity)
            .overlay(alignment: .leading) {
                VerticalLine()
                    .stroke(Theme.Colors.borderStrong, style: StrokeStyle(lineWidth: Theme.Line.border, dash: [Theme.Space.s1, Theme.Space.s1]))
                    .frame(width: Theme.Line.border)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.Colors.bgRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.raised))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.raised).strokeBorder(isOn ? Theme.Colors.accent : Theme.Colors.border, lineWidth: Theme.Line.border))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(DayText.dated(flight.day)), \(model.city(flight.origin))에서 \(model.city(flight.destination)), \(FlightText.duration(progress.flownSeconds)), \(FlightOutcomeText.name(progress.phase)), \(model.summary(of: flight.links))")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

private struct VerticalLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
    }
}

/// 비행 한 편의 항로, 시각, 연결한 일, 메모.
private struct FlightDetailView: View {
    let model: FlightModel
    let flight: Flight
    @State private var note: TextDraft
    @FocusState private var isEditing: Bool
    @Environment(\.scenePhase) private var phase

    init(model: FlightModel, flight: Flight) {
        self.model = model
        self.flight = flight
        _note = State(initialValue: TextDraft(flight.note))
    }

    var body: some View {
        let progress = flight.progress(at: .now)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.s4) {
                Text("\(model.city(flight.origin)) → \(model.city(flight.destination))")
                    .font(Theme.font(.screenTitle, .semibold))
                    .accessibilityAddTraits(.isHeader)
                FlightMap(flight: flight, airports: model.airports, progress: progress, color: model.color(of: flight.links), followsPlane: false)
                    .frame(height: Theme.Size.heightFlightMap * 2 / 3)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.raised))
                LinkTags(choices: flight.links.map(model.choice))
                FactGrid(facts: facts(progress))
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    Text("메모")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textTertiary)
                    TextField("이 비행에서 남길 말", text: $note.text, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(3...8)
                        .focused($isEditing)
                        .padding(Theme.Space.s2)
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(isEditing ? Theme.Colors.accent : Theme.Colors.borderStrong, lineWidth: Theme.Line.border))
                }
            }
            .padding(Theme.Space.s4)
        }
        .onChange(of: isEditing) { _, editing in if !editing { save() } }
        // 다른 비행을 고르거나 시트를 닫거나 앱을 나가도 쓰던 메모를 남긴다.
        .onDisappear { save() }
        .onChange(of: phase) { _, now in if now != .active { save() } }
        // 쓰는 동안 앱이 끝나도 남도록, 입력이 잠시 멈추면 저장한다.
        .task(id: note.text) {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { save() }
        }
        .onChange(of: flight.note) { _, new in note.update(saved: new) }
    }

    private func save() {
        if let text = note.commit() { model.saveNote(text, for: flight.id) }
    }

    private func facts(_ progress: FlightProgress) -> [(name: String, value: String)] {
        let end = progress.endedAt ?? flight.takeoffAt
        let isAbandoned = progress.phase == .abandoned
        var list = [
            (name: "결과", value: FlightOutcomeText.name(progress.phase)),
            (name: "날짜", value: DayText.dated(flight.day)),
            (name: "좌석", value: flight.seat ?? "없음"),
            (name: "거리", value: FlightText.km(progress.flownKm)),
            (name: "출발", value: Self.time(flight.takeoffAt)),
            (name: isAbandoned ? "종료" : "도착", value: Self.time(end)),
            (name: "예상", value: DurationText.text(flight.plannedMinutes)),
            (name: "실제", value: FlightText.duration(end.timeIntervalSince(flight.takeoffAt))),
        ]
        if let delay = progress.delaySeconds {
            list.append((name: "지연", value: delay < 60 ? "정시" : FlightText.duration(delay)))
        }
        list.append((name: "진행률", value: "\(Int((progress.fraction * 100).rounded(.down)))%"))
        return list
    }

    private static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}

/// 방문한 공항: 지도 핀과 첫 방문일, 횟수, 머문 시간.
private struct AirportVisitsView: View {
    let model: FlightModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                if model.visits.isEmpty {
                    Text("아직 방문한 공항이 없습니다. 착륙하면 여기에 쌓입니다.").foregroundStyle(Theme.Colors.textSecondary)
                } else {
                    Map(initialPosition: position, interactionModes: [.pan, .zoom]) {
                        ForEach(model.visits) { visit in
                            if let airport = model.airports.airport(visit.code) {
                                Annotation(visit.code, coordinate: airport.coordinate) {
                                    AirportDot(isOn: true).accessibilityLabel(airport.city)
                                }
                            }
                        }
                    }
                    .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
                    .frame(height: Theme.Size.heightFlightMap)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.raised))
                    Text("공항 \(model.visits.count)곳")
                        .font(Theme.font(.rowTitle, .semibold))
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) { ForEach(model.visits) { row($0) } }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.s4)
            .padding(.bottom, Theme.Space.s4)
        }
    }

    private func row(_ visit: AirportVisit) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Text(visit.code)
                .font(Theme.font(.popoverTitle, .semibold))
                .frame(width: Theme.Size.widthTimeRuler, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(model.city(visit.code)).font(Theme.font(.rowTitle))
                Text("\(DayText.dated(visit.firstDay))에 처음, \(visit.count)번 방문")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer(minLength: Theme.Space.s1)
            Text("\(Self.stay(visit.staySeconds)) 머묾")
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .lineLimit(1)
        .frame(minHeight: Theme.Size.rowListTwoLine)
        .accessibilityElement(children: .combine)
    }

    /// 하루가 넘으면 날과 시간으로 줄인다.
    private static func stay(_ seconds: Double) -> String {
        if seconds < 60 { return "0분" }
        let hours = Int(seconds / 3_600)
        guard hours >= 24 else { return FlightText.duration(seconds) }
        return hours % 24 == 0 ? "\(hours / 24)일" : "\(hours / 24)일 \(hours % 24)시간"
    }

    /// 공항이 하나면 자동 맞춤이 너무 가까이 당겨서 폭을 정한다.
    private var position: MapCameraPosition {
        guard model.visits.count == 1, let only = model.visits.first.flatMap({ model.airports.airport($0.code) }) else { return .automatic }
        return .region(.around(latitude: only.latitude, longitude: only.longitude, spanKm: 600))
    }
}
