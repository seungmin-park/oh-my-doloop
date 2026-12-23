import DoloopCore
import SwiftUI

/// 좌석 고르기. 고른 좌석은 연결한 항목의 색으로 칠한다.
struct SeatView: View {
    let model: FlightModel
    private static let rows = 9

    var body: some View {
        VStack(spacing: 0) {
            FlightHeader(title: "좌석 고르기", subtitle: subtitle, onBack: { model.go(.booking) }) {
                if FlightMetrics.actionOnTop { next }
            }
            ScrollView {
                plane.padding(Theme.Space.s3).frame(maxWidth: .infinity)
            }
            .background(Theme.Colors.mapSea)
            items
            if !FlightMetrics.actionOnTop {
                next.padding(.horizontal, Theme.Space.s4).padding(.bottom, Theme.Space.s3)
            }
        }
        #if os(iOS)
        .toolbarVisibility(.hidden, for: .tabBar)
        #endif
    }

    private var subtitle: String {
        guard let origin = model.origin, let destination = model.destination else { return "" }
        return "\(origin.city) → \(destination.airport.city), \(DurationText.text(destination.minutes))"
    }

    private var next: some View {
        PrimaryButton(title: "탑승권 받기") { model.go(.pass) }
            .disabled(model.seat == nil)
    }

    private var plane: some View {
        Grid(horizontalSpacing: Theme.Space.s2, verticalSpacing: Theme.Space.s2) {
            GridRow {
                ForEach(["A", "C", "", "D", "F"], id: \.self) { name in
                    Text(name).font(Theme.font(.caption)).foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            .accessibilityHidden(true)
            ForEach(1...Self.rows, id: \.self) { row in
                GridRow {
                    seat("\(row)A")
                    seat("\(row)C")
                    Text("\(row)")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .frame(width: Theme.Size.seat)
                        .accessibilityHidden(true)
                    seat("\(row)D")
                    seat("\(row)F")
                }
            }
        }
        .padding(.top, Theme.Size.seat * 2)
        .padding(.bottom, Theme.Size.seat)
        .padding(.horizontal, Theme.Space.s5)
        .background(
            Theme.Colors.bgRaised,
            in: UnevenRoundedRectangle(
                topLeadingRadius: Theme.Size.widthPopover / 2,
                bottomLeadingRadius: Theme.Radius.raised,
                bottomTrailingRadius: Theme.Radius.raised,
                topTrailingRadius: Theme.Size.widthPopover / 2
            )
        )
    }

    private func seat(_ id: String) -> some View {
        let isOn = model.seat == id
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: Theme.Radius.raised, bottomLeadingRadius: Theme.Radius.control,
            bottomTrailingRadius: Theme.Radius.control, topTrailingRadius: Theme.Radius.raised
        )
        let color = Theme.Colors.label(model.color(of: model.links))
        return Button { model.pick(seat: id) } label: {
            Text(isOn ? id : "")
                .font(Theme.font(.body, .semibold))
                .foregroundStyle(Theme.Colors.onStatus)
                .frame(width: Theme.Size.seat, height: Theme.Size.seat)
                .background(isOn ? color : .clear, in: shape)
                .overlay(shape.strokeBorder(isOn ? color : Theme.Colors.borderStrong, lineWidth: Theme.Line.border))
                .contentShape(Rectangle().inset(by: -Theme.Space.s1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("좌석 \(id)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var items: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            if let seat = model.seat {
                Text("\(seat)에서 할 일")
                    .font(Theme.font(.popoverTitle, .semibold))
                    .accessibilityAddTraits(.isHeader)
                if model.choices.isEmpty {
                    Text("오늘 남은 할 일과 습관이 없습니다. 연결하지 않고 비행해도 됩니다.").foregroundStyle(Theme.Colors.textSecondary)
                } else {
                    ScrollView {
                        FlowLayout(spacing: Theme.Space.s2) {
                            ForEach(model.choices) { choice in
                                LabelChip(choice: choice, isOn: model.links.contains(choice.link)) { model.toggle(choice.link) }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: Theme.Size.rowListTwoLine * 2)
                    .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("좌석을 누르면 이번 비행에 할 일과 습관을 고릅니다.").foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Space.s4)
        .padding(.vertical, Theme.Space.s3)
    }
}

/// 색 점이 붙은 고르기 칩. 고른 상태는 테두리와 체크로도 보인다.
private struct LabelChip: View {
    let choice: FlightModel.Choice
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle.fill")
                    .font(.system(size: isOn ? Theme.Icon.row : Theme.Size.nowDot))
                    .foregroundStyle(Theme.Colors.label(choice.color))
                    .accessibilityHidden(true)
                Text(choice.title)
                    .font(Theme.font(.body, isOn ? .semibold : .regular))
                    .lineLimit(1)
            }
            .padding(.horizontal, Theme.Space.s3)
            .frame(minHeight: Theme.Size.chip)
            .background(isOn ? Theme.Colors.accentSoft : .clear, in: Capsule())
            .overlay(Capsule().strokeBorder(isOn ? Theme.Colors.label(choice.color) : Theme.Colors.border, lineWidth: Theme.Line.border))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// 탑승권. 체크인하고 표를 뜯으면 이륙 화면으로 간다.
struct BoardingView: View {
    let model: FlightModel
    @State private var checkedIn = false
    @State private var isTorn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            FlightHeader(title: "탑승권", subtitle: "체크인하고 표를 뜯으면 탑승합니다", onBack: { model.go(.seat) }) {
                if FlightMetrics.actionOnTop { HStack { actions } }
            }
            ScrollView {
                if let origin = model.origin, let destination = model.destination {
                    BoardingPass(
                        origin: origin, destination: destination.airport, minutes: destination.minutes, distanceKm: destination.distanceKm,
                        seat: model.seat, choices: model.links.map(model.choice), color: model.color(of: model.links), isTorn: isTorn
                    )
                    .padding(Theme.Space.s5)
                    .frame(maxWidth: .infinity)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center)
            .background(Theme.Colors.mapSea)
            if !FlightMetrics.actionOnTop {
                VStack(spacing: Theme.Space.s2) { actions }
                    .padding(.horizontal, Theme.Space.s4)
                    .padding(.vertical, Theme.Space.s3)
            }
        }
        #if os(iOS)
        .toolbarVisibility(.hidden, for: .tabBar)
        #endif
    }

    @ViewBuilder private var actions: some View {
        if checkedIn {
            if FlightMetrics.actionOnTop { skip }
            PrimaryButton(title: "표 뜯기") { tear() }
            if !FlightMetrics.actionOnTop { skip }
        } else {
            PrimaryButton(title: "체크인") { checkedIn = true }
        }
    }

    private var skip: some View {
        SecondaryButton(title: "바로 탑승") { model.go(.takeoff) }
    }

    private func tear() {
        guard !isTorn else { return }
        if reduceMotion {
            model.go(.takeoff)
            return
        }
        withAnimation(.easeIn(duration: Theme.Motion.tear)) { isTorn = true } completion: {
            // 뜯는 동안 바로 탑승이나 뒤로를 눌렀으면 그대로 둔다.
            if model.stage == .pass { model.go(.takeoff) }
        }
    }
}

struct BoardingPass: View {
    let origin: Airport
    let destination: Airport
    let minutes: Int
    let distanceKm: Double
    let seat: String?
    let choices: [FlightModel.Choice]
    let color: Int?
    var isTorn = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Space.s5) {
                HStack {
                    end(origin, .leading)
                    Spacer()
                    Image(systemName: "airplane")
                        .font(.system(size: Theme.Icon.button))
                        .foregroundStyle(Theme.Colors.label(color))
                        .accessibilityLabel("에서")
                    Spacer()
                    end(destination, .trailing)
                }
                FactGrid(facts: [
                    ("날짜", Date.now.formatted(.dateTime.month().day())), ("좌석", seat ?? "없음"),
                    ("비행 시간", DurationText.text(minutes)), ("거리", FlightText.km(distanceKm)),
                ])
                LinkTags(choices: choices)
            }
            .padding(Theme.Space.s5)
            .background(Theme.Colors.bgRaised, in: UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.raised, topTrailingRadius: Theme.Radius.raised))
            Barcode(seed: origin.code + destination.code + (seat ?? ""))
                .frame(height: Theme.Size.heightBarcode)
                .padding(.horizontal, Theme.Space.s5)
                .padding(.vertical, Theme.Space.s4)
                .background(Theme.Colors.bgRaised, in: UnevenRoundedRectangle(bottomLeadingRadius: Theme.Radius.raised, bottomTrailingRadius: Theme.Radius.raised))
                .overlay(alignment: .top) {
                    DashedLine()
                        .stroke(Theme.Colors.borderStrong, style: StrokeStyle(lineWidth: Theme.Line.focusRing, dash: [Theme.Space.s2, Theme.Space.s1]))
                        .frame(height: Theme.Line.focusRing)
                }
                .rotationEffect(.degrees(isTorn ? 9 : 0), anchor: .topLeading)
                .offset(y: isTorn ? Theme.Size.hold : 0)
                .opacity(isTorn ? 0 : 1)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: Theme.Size.widthPass)
    }

    private func end(_ airport: Airport, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(airport.code).font(Theme.lcd(.lcdLarge))
            Text(airport.city).foregroundStyle(Theme.Colors.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(airport.city)
    }
}

/// 연결한 항목의 이름과 색 점.
struct LinkTags: View {
    let choices: [FlightModel.Choice]

    var body: some View {
        if choices.isEmpty {
            Text("연결한 일 없음").foregroundStyle(Theme.Colors.textSecondary)
        } else {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                ForEach(choices) { choice in
                    HStack(spacing: Theme.Space.s2) {
                        Circle()
                            .fill(Theme.Colors.label(choice.color))
                            .frame(width: Theme.Size.nowDot, height: Theme.Size.nowDot)
                            .accessibilityHidden(true)
                        Text(choice.title).lineLimit(1)
                    }
                }
            }
        }
    }
}

private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// 글자에서 막대 굵기를 정하는 장식용 막대 무늬.
private struct Barcode: View {
    let seed: String

    var body: some View {
        Canvas { context, size in
            let codes = seed.unicodeScalars.map { Int($0.value) }
            guard !codes.isEmpty else { return }
            let unit = size.width / 200
            var x = 0.0
            var index = 0
            while x < size.width {
                let width = Double(1 + codes[index % codes.count] * (index + 3) % 4) * unit
                if index.isMultiple(of: 2) {
                    context.fill(Path(CGRect(x: x, y: 0, width: min(width, size.width - x), height: size.height)), with: .color(Theme.Colors.textPrimary))
                }
                x += width
                index += 1
            }
        }
    }
}

struct TakeoffView: View {
    let model: FlightModel

    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            Image(systemName: "airplane.departure")
                .font(.system(size: Theme.Size.hold))
                .foregroundStyle(Theme.Colors.accent)
                .accessibilityHidden(true)
            Text("\(Josa.euro(model.destination?.airport.city ?? "")) 떠날 준비가 됐습니다")
                .font(Theme.font(.largeTitle, .semibold))
                .accessibilityAddTraits(.isHeader)
            Text("\(DurationText.text(model.destination?.minutes ?? 0)) 동안 \(model.links.isEmpty ? "한 가지에만" : "‘\(model.summary(of: model.links))’에만") 집중하세요.")
                .foregroundStyle(Theme.Colors.textSecondary)
            VStack(spacing: Theme.Space.s2) {
                PrimaryButton(title: "이륙") {
                    ReminderScheduler.shared.requestPermission(then: model.store, flights: model)
                    model.takeOff()
                    if let flight = model.active, let progress = model.progress { FlightSound.shared.takeOff(flight, progress: progress) }
                }
                SecondaryButton(title: "탑승권으로 돌아가기") { model.go(.pass) }
            }
            .frame(maxWidth: Theme.Size.widthDetail)
            .padding(.top, Theme.Space.s3)
        }
        .multilineTextAlignment(.center)
        .padding(Theme.Space.s5)
        #if os(iOS)
        .toolbarVisibility(.hidden, for: .tabBar, .navigationBar)
        #endif
    }
}
