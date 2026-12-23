import DoloopCore
import SwiftUI

/// 오늘 화면의 머리. 사용자가 있는 곳의 지금 하늘 위에 날짜와 남은 일을 쓴다.
struct TodaySky: View {
    let model: TodayModel

    @State private var home = Self.guessHome()
    /// 하늘이 스크롤로 화면을 벗어나면 구름을 멈춘다.
    @State private var isVisible = true

    /// 위치를 묻지 않고 기기 지역과 시간대로 짐작한 자리.
    private static func guessHome() -> (latitude: Double, longitude: Double) {
        SkyRules.homePlace(region: Locale.current.region?.identifier, timeZone: .current, at: .now, airports: AirportDirectory.shared.airports)
    }

    /// 해가 이보다 높으면 구름이 밝아서 글자를 어둡게 쓴다.
    private static let brightElevation = 2.0

    var body: some View {
        let elevation = SkyRules.sunElevation(at: model.now, latitude: home.latitude, longitude: home.longitude)
        let isMorning = SkyRules.isRising(at: model.now, latitude: home.latitude, longitude: home.longitude)
        let isBright = elevation > Self.brightElevation
        VStack(alignment: .leading, spacing: 0) {
            Text(model.isToday ? "오늘" : DayText.short(model.day))
                .font(Theme.font(.skyTitle, .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(DayText.long(model.day)).font(Theme.font(.body, .semibold))
            if let summary { Text(summary).font(Theme.font(.body)).lineLimit(1) }
        }
        .foregroundStyle(isBright ? Theme.Sky.paperInk : Theme.Sky.ink)
        .shadow(color: isBright ? .clear : Theme.Sky.shade.opacity(Theme.Sky.shadeTop), radius: Theme.Space.s2)
        // 아래 목록과 왼쪽 줄을 맞춘다.
        .frame(maxWidth: Theme.Size.widthReading, alignment: .leading)
        .padding(.horizontal, Theme.Space.s5)
        .padding(.bottom, Theme.Radius.sheet + Theme.Space.s4)
        .frame(maxWidth: .infinity, minHeight: Theme.Size.heightSky, alignment: .bottom)
        .background {
            ZStack {
                SkyView(elevation: elevation, azimuth: isMorning ? -FlightSky.sunSide : FlightSky.sunSide, lift: 0.12, isMoving: isVisible)
                if !isBright {
                    LinearGradient(colors: [.clear, SkyShade.color(at: elevation).opacity(Theme.Sky.shadeBottom)], startPoint: .center, endPoint: .bottom)
                }
            }
            // 아래로 당기면 하늘이 늘어난다.
            .visualEffect { content, box in
                let pulled = max(0, box.frame(in: .scrollView).minY)
                return content.scaleEffect(1 + pulled / max(1, box.size.height), anchor: .bottom)
            }
        }
        .onScrollVisibilityChange(threshold: 0.05) { isVisible = $0 }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange).receive(on: RunLoop.main)) { _ in home = Self.guessHome() }
    }

    private var summary: String? {
        let left = Period.allCases.flatMap { model.items(in: $0) }.filter { !$0.isComplete }
        guard model.isToday else { return "루틴 \(model.routineCount)개 중 \(model.routineDoneCount)개 달성" }
        guard !model.items.isEmpty else { return nil }
        guard let next = left.first else { return "오늘 할 일을 모두 마쳤습니다" }
        return "\(left.count)개 남음, 다음은 \(next.title)"
    }
}
