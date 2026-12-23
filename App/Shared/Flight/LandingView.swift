import DoloopCore
import SwiftUI

/// 도착한 뒤 달성·건너뛰기·연장을 고른다. 습관은 한 것으로, 할 일은 아직 안 끝난 것으로 시작한다.
struct LandingView: View {
    let model: FlightModel
    let flight: Flight
    @State private var done: Set<FlightLink>

    init(model: FlightModel, flight: Flight) {
        self.model = model
        self.flight = flight
        _done = State(initialValue: Set(flight.links.filter { $0.owner == .routine }))
    }

    var body: some View {
        ArrivalPage(model: model, flight: flight) {
            if !flight.links.isEmpty { items }
            VStack(spacing: Theme.Space.s2) {
                PrimaryButton(title: "달성") { model.land(.done, done: done) }
                SecondaryButton(title: "건너뛰기") { model.land(.skipped, done: []) }
            }
            VStack(spacing: Theme.Space.s2) {
                Text("더 하고 싶다면").foregroundStyle(Theme.Colors.textSecondary)
                HStack(spacing: Theme.Space.s2) {
                    ForEach([5, 10, 15], id: \.self) { minutes in
                        Chip(title: "\(minutes)분 연장", isOn: false) { model.extend(by: minutes) }
                    }
                }
            }
        }
        #if os(iOS)
        .toolbarVisibility(.hidden, for: .tabBar, .navigationBar)
        #endif
    }

    private var items: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("이번 비행에서 한 일")
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textTertiary)
            ForEach(flight.links, id: \.self) { link in
                let isDone = done.contains(link)
                Button {
                    if isDone { done.remove(link) } else { done.insert(link) }
                } label: {
                    HStack(spacing: Theme.Space.s3) {
                        if link.owner == .routine { StatusMark(status: isDone ? .done : .empty) } else { CheckMark(isDone: isDone) }
                        Text(model.choice(link).title).font(Theme.font(.rowTitle)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: Theme.Size.touch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(isDone ? "했음" : "안 했음")
            }
        }
    }
}

/// 비행을 끝낸 뒤의 결과. 착륙했거나 포기했다.
struct FlightResultView: View {
    let model: FlightModel
    let flight: Flight

    var body: some View {
        let progress = flight.progress(at: .now)
        ArrivalPage(model: model, flight: flight) {
            if case .landed(let outcome) = progress.phase {
                Text("\(outcome == .done ? "달성" : "건너뜀")으로 기록했습니다. 다음 비행은 \(model.city(flight.destination))에서 출발합니다.")
                    .foregroundStyle(Theme.Colors.textSecondary)
                if !model.missed.isEmpty {
                    Text("기록하지 못했습니다: \(model.missed.map { model.choice($0).title }.joined(separator: ", ")). 비행 중에 지웠거나 그날 할 일이 아닙니다.")
                        .foregroundStyle(Theme.Colors.statusMissed)
                }
                if let card = model.newCards.last {
                    MileageCardFace(card: card)
                    Text("새 카드가 열렸습니다: \(card.title)").font(Theme.font(.rowTitle, .semibold))
                }
                VStack(spacing: Theme.Space.s2) {
                    PrimaryButton(title: "다음 비행 준비") { model.prepareNext() }
                    SecondaryButton(title: "비행 기록 보기") { model.openLog() }
                }
            } else {
                Text(progress.flownSeconds < FlightRules.minimumLoggedSeconds ? "5분이 안 돼 비행 기록에는 나오지 않습니다." : "비행 기록에 포기로 남습니다.")
                    .foregroundStyle(Theme.Colors.textSecondary)
                PrimaryButton(title: "다시 탑승 준비") { model.prepareNext() }
            }
        }
        #if os(iOS)
        .toolbarVisibility(.hidden, for: .navigationBar)
        #endif
    }
}

/// 위쪽은 비행이 끝난 순간의 하늘, 아래쪽은 고를 것을 담은 판.
private struct ArrivalPage<Content: View>: View {
    let model: FlightModel
    let flight: Flight
    @ViewBuilder let content: () -> Content
    @AppStorage("flight.sky") private var skyMode = SkyMode.journey

    var body: some View {
        let progress = flight.progress(at: .now)
        let elevation = FlightSky.elevation(of: flight, progress: progress, mode: skyMode, airports: model.airports, at: progress.endedAt ?? .now)
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: Theme.Space.s1) {
                    Text(progress.phase == .abandoned ? "비행을 그만뒀습니다" : "\(model.city(flight.destination))에 도착했습니다")
                        .font(Theme.font(.largeTitle, .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text([
                        FlightText.duration(progress.flownSeconds),
                        FlightText.km(progress.flownKm),
                        flight.seat.map { "좌석 \($0)" },
                    ].compactMap { $0 }.joined(separator: ", "))
                        .font(Theme.font(.rowTitle, .semibold))
                }
                .foregroundStyle(Theme.Sky.ink)
                .shadow(color: Theme.Sky.shade.opacity(Theme.Sky.shadeTop), radius: Theme.Shadow.raisedRadius)
                .padding(Theme.Space.s5)
                .frame(maxWidth: .infinity, minHeight: flight.progress(at: .now).isFinished ? Theme.Size.heightSkyShort : Theme.Size.heightSky)
                VStack(spacing: Theme.Space.s5, content: content)
                    .frame(maxWidth: Theme.Size.widthPass)
                    .padding(Theme.Space.s5)
                    .frame(maxWidth: Theme.Size.widthForm)
                    .background(Theme.Colors.bgPane, in: RoundedRectangle(cornerRadius: Theme.Radius.sheet))
                    .padding(.horizontal, Theme.Space.s3)
                    .padding(.bottom, Theme.Space.s5)
            }
            .multilineTextAlignment(.center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background {
            ZStack {
                SkyView(elevation: elevation, azimuth: FlightSky.isRightSide(flight.seat) ? FlightSky.sunSide : -FlightSky.sunSide, lift: 0.1)
                SkyShade(elevation: elevation)
            }
            .ignoresSafeArea()
        }
        #if os(macOS)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
    }
}
