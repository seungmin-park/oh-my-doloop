import Charts
import DoloopCore
import MapKit
import SwiftUI

/// 비행 통계: 기간을 고르고 차트를 정한 순서대로 보여 준다.
struct FlightStatsView: View {
    let model: StatsModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            if let stats = model.flights, stats.first != nil {
                Picker("기간", selection: Binding(get: { model.unit }, set: model.setUnit)) {
                    ForEach(StatPeriod.Unit.allCases, id: \.self) { Text(StatText.title($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                PeriodBar(
                    title: StatText.title(stats.period, first: stats.first, today: model.currentDay),
                    canGoBack: model.canGoBack, canGoForward: model.canGoForward, showsArrows: model.unit != .total,
                    onBack: model.goBack, onForward: model.goForward
                )
                ForEach(model.shownCharts) { chart in
                    switch chart {
                    case .streak: StreakCard(streak: stats.streak, today: model.currentDay)
                    case .time: TimeCard(stats: stats).id(stats.period)
                    case .weekday: WeekdayCard(stats: stats).id(stats.period)
                    case .routes: RoutesCard(stats: stats, model: model.flightModel)
                    }
                }
                if model.shownCharts.isEmpty {
                    ContentUnavailableView("차트를 모두 숨겼습니다", systemImage: "chart.bar", description: Text("위쪽 ‘차트 고르기’에서 다시 켤 수 있습니다."))
                }
            } else {
                ContentUnavailableView("아직 끝낸 비행이 없습니다", systemImage: "airplane", description: Text("비행을 마치면 여기에 시간과 항로가 쌓입니다."))
                    .padding(.top, Theme.Space.s5)
            }
        }
        .frame(maxWidth: Theme.Size.widthReading)
        .frame(maxWidth: .infinity)
    }
}

/// 차트 이름과 큰 값 하나.
private struct CardHead: View {
    let title: String
    let value: String
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(Theme.font(.body, .semibold))
                .foregroundStyle(Theme.Colors.textSecondary)
            Text(value)
                .font(Theme.font(.screenTitle, .semibold))
                .monospacedDigit()
            Text(note)
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// 지난 두 주를 비행기 창문 줄로 보여 준다. 착륙한 날은 창이 켜진다.
private struct StreakCard: View {
    let streak: FlightStreak
    let today: LogicalDay

    private static let length = 14

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            CardHead(title: "연속 비행", value: "\(streak.count)일", note: "가장 길게 \(streak.best)일")
            HStack(spacing: Theme.Space.s1) {
                ForEach((1 - Self.length)...0, id: \.self) { offset in
                    window(today.adding(days: offset))
                }
            }
        }
        .statCard()
    }

    private func window(_ day: LogicalDay) -> some View {
        let isLit = streak.days.contains(day)
        return VStack(spacing: Theme.Space.s1) {
            Capsule()
                .fill(isLit ? Theme.Colors.label1 : Theme.Colors.bgWindow)
                .strokeBorder(isLit ? Theme.Colors.label1 : Theme.Colors.borderStrong, lineWidth: Theme.Line.border)
                .frame(maxWidth: Theme.Size.day)
                .frame(height: Theme.Size.heightCabinWindow)
            Text(DayText.weekday(day))
                .font(Theme.font(.caption, day == today ? .semibold : .regular))
                .foregroundStyle(day == today ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DayText.long(day))
        .accessibilityValue(isLit ? "착륙함" : "비행 없음")
    }
}

private struct TimeCard: View {
    let stats: FlightStats
    @State private var picked: String?

    var body: some View {
        let bucket = stats.buckets.first { String($0.id) == picked }
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            CardHead(
                title: "비행 시간",
                value: StatText.duration(bucket?.seconds ?? stats.seconds),
                note: bucket.map(StatText.title) ?? (stats.period.unit == .day ? "이륙한 시각으로 나눔" : "이 기간 전체")
            )
            MinuteBars(bars: stats.buckets.map { bucket in
                MinuteBars.Bar(id: String(bucket.id), name: StatText.title(bucket), label: label(bucket), minutes: bucket.seconds / 60)
            }, picked: $picked)
        }
        .statCard()
    }

    /// 가로축 이름. 자리가 모자란 곳은 띄엄띄엄 붙인다.
    private func label(_ bucket: FlightStats.Bucket) -> String? {
        switch bucket.span {
        case .hour: (bucket.hour + 24 - DayBoundary.startHour) % 6 == 0 ? "\(bucket.hour)시" : nil
        case .day where stats.period.unit == .week: DayText.weekday(bucket.start)
        case .day: bucket.start.day % 7 == 1 ? "\(bucket.start.day)일" : nil
        case .month: stats.buckets.count > MinuteBars.fewBars ? "\(bucket.start.month)" : "\(bucket.start.month)월"
        case .year: String(bucket.start.year)
        }
    }
}

private struct WeekdayCard: View {
    let stats: FlightStats
    @State private var picked: String?

    private static let names = ["월", "화", "수", "목", "금", "토", "일"]

    var body: some View {
        let shown = Weekday.allCases.first { String($0.rawValue) == picked }
            ?? stats.weekdayAverages.filter { $0.value > 0 }.max { ($0.value, -$0.key.rawValue) < ($1.value, -$1.key.rawValue) }?.key
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            CardHead(
                title: "요일별 평균",
                value: shown.map { StatText.duration(stats.weekdayAverages[$0] ?? 0) } ?? "0분",
                note: shown.map { "\(Self.names[$0.rawValue - 1])요일\(picked == nil ? "에 가장 많이 남" : "")" } ?? "이 기간에는 비행이 없습니다"
            )
            MinuteBars(bars: Weekday.allCases.map { weekday in
                let name = Self.names[weekday.rawValue - 1]
                return MinuteBars.Bar(id: String(weekday.rawValue), name: "\(name)요일", label: name, minutes: (stats.weekdayAverages[weekday] ?? 0) / 60)
            }, picked: $picked)
        }
        .statCard()
    }
}

/// 분을 세는 막대 차트. 누르거나 가리킨 막대의 값은 카드 머리에 나온다.
private struct MinuteBars: View {
    struct Bar: Identifiable {
        let id: String
        let name: String
        let label: String?
        let minutes: Double
    }

    let bars: [Bar]
    @Binding var picked: String?

    /// 막대가 이보다 적으면 칸을 채우지 않고 폭을 정한다.
    static let fewBars = 6

    var body: some View {
        let ticks = StatText.ticks(upTo: bars.map(\.minutes).max() ?? 0)
        let labels = Dictionary(uniqueKeysWithValues: bars.compactMap { bar in bar.label.map { (bar.id, $0) } })
        Chart(bars) { bar in
            BarMark(x: .value("때", bar.id), y: .value("시간", bar.minutes), width: bars.count > Self.fewBars ? .ratio(0.7) : .fixed(Theme.Size.day))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: Theme.Space.s1, topTrailingRadius: Theme.Space.s1))
                .foregroundStyle(Theme.Colors.label1.opacity(picked == nil || picked == bar.id ? 1 : 0.4))
                .accessibilityLabel(bar.name)
                .accessibilityValue(StatText.duration(bar.minutes * 60))
        }
        .chartXScale(domain: bars.map(\.id))
        .chartYScale(domain: 0...(ticks.last ?? 0))
        .chartXAxis {
            AxisMarks(values: bars.filter { $0.label != nil }.map(\.id)) { value in
                AxisValueLabel {
                    if let id = value.as(String.self) {
                        Text(labels[id] ?? "")
                            .font(Theme.font(.caption))
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .fixedSize()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: ticks) { value in
                AxisGridLine().foregroundStyle(Theme.Colors.border)
                AxisValueLabel {
                    if let minutes = value.as(Int.self) {
                        Text(minutes == 0 ? "0" : DurationText.text(minutes))
                            .font(Theme.font(.caption))
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
            }
        }
        #if os(iOS)
        // 손을 떼도 고른 막대가 남는다. 다시 누르면 풀린다.
        .chartGesture { proxy in
            SpatialTapGesture().onEnded { tap in
                let new = proxy.value(atX: tap.location.x, as: String.self)
                picked = new == picked ? nil : new
            }
        }
        #else
        .chartXSelection(value: $picked)
        #endif
        .frame(height: Theme.Size.heightChart)
    }
}

/// 기간에 착륙한 비행의 항로.
private struct RoutesCard: View {
    let stats: FlightStats
    let model: FlightModel

    var body: some View {
        let routes = FlightModel.routes(of: stats.landed)
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            CardHead(
                title: "비행 지도",
                value: "\(stats.landed.count)편",
                note: stats.landed.isEmpty ? "이 기간에 착륙한 비행이 없습니다" : FlightText.km(stats.km)
            )
            if !routes.isEmpty {
                map(routes)
                    .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
                    .frame(height: Theme.Size.heightFlightMap)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.raised))
                    // 기간을 바꾸거나 다른 기기의 비행이 들어오면 새 항로에 맞춰 다시 잡는다.
                    .id(routes.map(\.id))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("항로 \(routes.count)개")
                    .accessibilityValue(routes.prefix(5).map { "\(model.city($0.origin))와 \(model.city($0.destination))" }.joined(separator: ", "))
                let legend = model.legend(of: routes)
                // 색을 정한 항로가 없으면 알려 줄 것이 없다.
                if legend.contains(where: { $0.color != nil }) {
                    RouteLegend(entries: legend).font(Theme.font(.caption))
                }
            }
        }
        .statCard()
    }

    /// 항로가 모두 들어오는 범위. 가장자리 공항의 이름이 잘리거나 지도 표기와 겹치지 않게 둘레를 비운다.
    private func position(_ routes: [Flight]) -> MapCameraPosition {
        let area = routes.reduce(MKMapRect.null) { area, flight in
            guard let from = model.airports.airport(flight.origin), let to = model.airports.airport(flight.destination) else { return area }
            return area.union(MKGeodesicPolyline(coordinates: [from.coordinate, to.coordinate], count: 2).boundingMapRect)
        }
        guard !area.isNull else { return .automatic }
        let margin = max(area.width, area.height) * 0.25
        return .rect(area.insetBy(dx: -margin, dy: -margin))
    }

    /// 화면을 내리는 손짓을 막지 않도록 지도는 움직이지 않는다.
    private func map(_ routes: [Flight]) -> some View {
        Map(initialPosition: position(routes), interactionModes: []) {
            ForEach(routes) { flight in
                if let from = model.airports.airport(flight.origin), let to = model.airports.airport(flight.destination) {
                    MapPolyline(coordinates: [from.coordinate, to.coordinate], contourStyle: .geodesic)
                        .stroke(Theme.Colors.label(model.color(of: flight.links)), lineWidth: Theme.Line.focusRing)
                }
            }
            ForEach(Set(routes.flatMap { [$0.origin, $0.destination] }).sorted(), id: \.self) { code in
                if let airport = model.airports.airport(code) {
                    Annotation(code, coordinate: airport.coordinate) { AirportDot(isOn: true) }
                }
            }
        }
    }
}
