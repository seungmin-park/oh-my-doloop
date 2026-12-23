import DoloopCore
import SwiftUI

/// 비행 화면. 진행 중 비행이 있으면 비행을, 방금 끝냈으면 결과를, 아니면 탑승 준비를 보여 준다.
struct FlightView: View {
    @Bindable var model: FlightModel
    /// iPhone에서 비행을 이어 둔 채 다른 탭으로 나간다.
    var onLeave: (() -> Void)?

    var body: some View {
        Group {
            if let flight = model.active {
                InFlightView(model: model, flight: flight, onLeave: onLeave)
                    .id(flight.id)
            } else if let flight = model.finished {
                FlightResultView(model: model, flight: flight)
            } else if model.showingLog {
                FlightLogView(model: model)
            } else if model.origin == nil {
                OriginPicker(model: model)
            } else {
                switch model.stage {
                case .booking: BookingView(model: model)
                case .seat: SeatView(model: model)
                case .pass: BoardingView(model: model)
                case .takeoff: TakeoffView(model: model)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.bgPane)
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
    }
}

/// 제목, 한 단계 뒤로 가기, 넓은 화면에서는 주 버튼까지 담는 머리.
/// Mac 창은 아래쪽이 화면 밖으로 나가기 쉬워 주 버튼을 위에 둔다. iPhone은 시스템 막대에 제목과 버튼을 넘긴다.
struct FlightHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    var onBack: (() -> Void)?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        #if os(iOS)
        Color.clear
            .frame(height: 0)
            .navigationTitle(title)
            .navigationSubtitle(subtitle)
            .toolbar {
                if let onBack {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("뒤로", systemImage: "chevron.left", action: onBack).tint(Theme.Colors.textPrimary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { trailing().tint(Theme.Colors.textPrimary) }
            }
        #else
        bar
        #endif
    }

    private var bar: some View {
        HStack(spacing: Theme.Space.s2) {
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: Theme.Icon.row, weight: .semibold))
                        .frame(width: FlightMetrics.target, height: FlightMetrics.target)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .foregroundStyle(Theme.Colors.textSecondary)
                .accessibilityLabel("뒤로")
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(subtitle).foregroundStyle(Theme.Colors.textSecondary)
                Text(title)
                    .font(Theme.font(.screenTitle, .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            .lineLimit(1)
            Spacer(minLength: Theme.Space.s2)
            trailing()
        }
        .padding(.horizontal, Theme.Space.s4)
        .padding(.vertical, Theme.Space.s3)
    }
}

enum FlightMetrics {
    /// 누르는 곳의 기본 크기: iPhone 44, Mac 28.
    static var target: CGFloat {
        #if os(iOS)
        Theme.Size.touch
        #else
        Theme.Size.chip
        #endif
    }

    #if os(macOS)
    static let actionOnTop = true
    #else
    static let actionOnTop = false
    #endif
}

/// 화면마다 하나뿐인 주 버튼.
struct PrimaryButton: View {
    let title: String
    var isDefault = true
    /// 하늘 위에서는 강조색 대신 흰 버튼을 쓴다.
    var isOnSky = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(.body, .semibold))
                .lineLimit(1)
                .foregroundStyle(!isEnabled ? Theme.Colors.textTertiary : isOnSky ? Theme.Sky.paperInk : Theme.Colors.onAccent)
                .frame(maxWidth: FlightMetrics.actionOnTop ? nil : .infinity, minHeight: Theme.Size.buttonLabel)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .tint(isOnSky ? Theme.Sky.ink : Theme.Colors.accent)
        .keyboardShortcut(isDefault ? .defaultAction : nil)
    }
}

struct SecondaryButton: View {
    let title: String
    var tint = Theme.Colors.textPrimary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(.body))
                .lineLimit(1)
                .foregroundStyle(tint)
                .frame(maxWidth: FlightMetrics.actionOnTop ? nil : .infinity, minHeight: Theme.Size.buttonLabel)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
    }
}

/// 이름과 값을 두 칸씩 놓은 표.
struct FactGrid: View {
    let facts: [(name: String, value: String)]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: Theme.Space.s3) {
            ForEach(facts, id: \.name) { fact in
                VStack(alignment: .leading, spacing: 0) {
                    Text(fact.name)
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textTertiary)
                    Text(fact.value).font(Theme.font(.rowTitle, .semibold))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

enum FlightText {
    static func km(_ value: Double) -> String {
        "\(Int(value.rounded()).formatted()) km"
    }

    /// 남은 시간 `01:23:45`.
    static func clock(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%02d:%02d:%02d", total / 3_600, total / 60 % 60, total % 60)
    }

    /// 1분이 안 되면 "1분 미만".
    static func duration(_ seconds: Double) -> String {
        seconds < 60 ? "1분 미만" : DurationText.text(Int(seconds / 60))
    }
}

/// 첫 비행의 출발 공항 고르기.
struct OriginPicker: View {
    @Bindable var model: FlightModel
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlightHeader(title: "어디에서 출발할까요?", subtitle: "첫 비행") { EmptyView() }
            SearchBox(prompt: "도시나 공항 이름", text: $query)
                .padding(.horizontal, Theme.Space.s4)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(airports) { airport in
                        Button { model.depart(from: airport) } label: {
                            AirportRow(airport: airport, detail: "\(airport.name) 공항", trailing: "", isOn: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(Theme.Space.s2)
            }
            .overlay {
                if airports.isEmpty { Text("찾는 공항이 없습니다. 영어 이름으로도 찾아보세요.").foregroundStyle(Theme.Colors.textSecondary) }
            }
        }
    }

    /// 찾기 전에는 이 기기 지역의 공항을 보여 준다.
    private var airports: [Airport] {
        guard query.trimmingCharacters(in: .whitespaces).isEmpty else { return model.airports.search(query) }
        let country = Locale.current.region?.identifier ?? "KR"
        return model.airports.airports.filter { $0.country == country }.sorted { $0.city < $1.city }
    }
}

/// 화면 안의 찾기 칸.
struct SearchBox: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.Colors.textTertiary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, Theme.Space.s3)
        .frame(minHeight: FlightMetrics.target)
        .background(Theme.Colors.bgWindow, in: Capsule())
    }
}

struct AirportRow: View {
    let airport: Airport
    let detail: String
    let trailing: String
    let isOn: Bool

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Text(airport.code)
                .font(Theme.font(.popoverTitle, .semibold))
                .fixedSize()
                .frame(minWidth: Theme.Size.widthTimeRuler, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(airport.city).font(Theme.font(.rowTitle, isOn ? .semibold : .regular))
                Text(detail)
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: Theme.Space.s1)
            Text(trailing)
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(minHeight: Theme.Size.rowListTwoLine)
        .background(isOn ? Theme.Colors.accentSoft : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// 비행 중에 다른 탭을 볼 때 돌아갈 길. 탭 막대 위의 유리 띠 안에 놓인다.
struct FlyingBar: View {
    let model: FlightModel
    let flight: Flight
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: "airplane").accessibilityHidden(true)
                Text("\(model.city(flight.origin)) → \(model.city(flight.destination))").lineLimit(1)
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(status(flight.progress(at: context.date)))
                        .font(Theme.font(.body, .semibold))
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, Theme.Space.s4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("비행 화면으로 갑니다")
    }

    private func status(_ progress: FlightProgress) -> String {
        switch progress.phase {
        case .paused: "일시 정지"
        case .arrived: "도착"
        default: FlightText.clock(progress.remainingSeconds)
        }
    }
}
