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

/// 탑승권. 아래쪽을 끌어 뜯거나 버튼을 누르면 이륙 화면으로 간다.
struct BoardingView: View {
    let model: FlightModel
    @State private var isTorn = false
    @State private var pull: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            FlightHeader(title: "탑승권", subtitle: "표를 뜯으면 탑승합니다", onBack: { model.go(.seat) }) {
                if FlightMetrics.actionOnTop { HStack { actions } }
            }
            ScrollView {
                if let origin = model.origin, let destination = model.destination {
                    BoardingPass(
                        origin: origin, destination: destination.airport, minutes: destination.minutes, distanceKm: destination.distanceKm,
                        seat: model.seat, choices: model.links.map(model.choice), pull: isTorn ? Theme.Size.globe : pull, isTorn: isTorn,
                        onPull: { if !isTorn { pull = $0 } }, onRelease: release
                    )
                    .padding(Theme.Space.s5)
                    .frame(maxWidth: .infinity)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center)
            if !FlightMetrics.actionOnTop {
                VStack(spacing: Theme.Space.s2) { actions }
                    .padding(.horizontal, Theme.Space.s4)
                    .padding(.vertical, Theme.Space.s3)
            }
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: isTorn)
        .modifier(SkyBackdrop(elevation: FlightSky.elevation(at: model.origin)))
        #if os(iOS)
        .toolbarVisibility(.hidden, for: .tabBar)
        #endif
    }

    @ViewBuilder private var actions: some View {
        PrimaryButton(title: "표 뜯고 탑승", isOnSky: true) { tear() }
    }

    /// 충분히 끌었으면 뜯기고, 아니면 제자리로 돌아간다.
    private func release() {
        if pull > Theme.Size.touch { tear() } else { withAnimation(.spring) { pull = 0 } }
    }

    private func tear() {
        guard !isTorn else { return }
        if reduceMotion {
            model.go(.takeoff)
            return
        }
        withAnimation(.easeIn(duration: Theme.Motion.tear)) { isTorn = true } completion: {
            // 뜯는 동안 뒤로를 눌렀으면 그대로 둔다.
            if model.stage == .pass { model.go(.takeoff) }
        }
    }
}

/// 하늘을 바탕에 깔고 그 위의 글자를 밝게 쓴다.
struct SkyBackdrop: ViewModifier {
    let elevation: Double

    func body(content: Content) -> some View {
        content
            .foregroundStyle(Theme.Sky.ink)
            .background {
                ZStack {
                    SkyView(elevation: elevation, lift: -0.1)
                    SkyShade(elevation: elevation)
                }
                .ignoresSafeArea()
            }
            .environment(\.colorScheme, .dark)
            #if os(iOS)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .modifier(DarkScreen())
            #else
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            #endif
    }
}

/// 종이 표. 위쪽 몸통과 뜯는 조각이 구멍 줄에서 만난다.
struct BoardingPass: View {
    let origin: Airport
    let destination: Airport
    let minutes: Int
    let distanceKm: Double
    let seat: String?
    let choices: [FlightModel.Choice]
    /// 뜯는 조각이 내려온 거리.
    var pull: CGFloat = 0
    var isTorn = false
    var onPull: (CGFloat) -> Void = { _ in }
    var onRelease: () -> Void = {}
    @State private var tilt = Tilt()

    var body: some View {
        VStack(spacing: 0) {
            main
            stub
                // 표 전체를 끌면 스크롤과 부딪치므로 뜯는 조각만 끌린다.
                .gesture(DragGesture(coordinateSpace: .global).onChanged { onPull(max(0, $0.translation.height) * 0.5) }.onEnded { _ in onRelease() })
                .rotationEffect(.degrees(pull / 14), anchor: .topLeading)
                .offset(y: pull)
                .opacity(isTorn ? 0 : 1)
        }
        .foregroundStyle(Theme.Sky.paperInk)
        .frame(maxWidth: Theme.Size.widthPass)
        .rotationEffect(.degrees(-1.5))
        .onAppear { tilt.start() }
        .onDisappear { tilt.stop() }
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(ShaderLibrary.passFoil(.boundingRect, .float2(tilt.value)))
                .saturation(0.6)
                .frame(height: Theme.Size.foil)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.s5) {
                HStack(alignment: .firstTextBaseline) {
                    end(origin, .leading)
                    Spacer(minLength: Theme.Space.s2)
                    end(destination, .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(origin.city)에서 \(destination.city)")
                Grid(alignment: .leading, horizontalSpacing: Theme.Space.s5, verticalSpacing: Theme.Space.s3) {
                    GridRow { fact("날짜", Date.now.formatted(.dateTime.month().day())); fact("비행 시간", DurationText.text(minutes)) }
                    GridRow { fact("좌석", seat ?? "없음"); fact("거리", FlightText.km(distanceKm)) }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("이번 비행에서").font(Theme.font(.caption)).foregroundStyle(Theme.Sky.paperFaint)
                    if choices.isEmpty {
                        Text("한 가지에 집중하기").font(Theme.font(.rowTitle, .semibold))
                    }
                    ForEach(choices) { Text($0.title).font(Theme.font(.rowTitle, .semibold)).lineLimit(1) }
                }
            }
            .padding(Theme.Space.s5)
            .padding(.bottom, Theme.Space.s2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(Paper(edge: .bottom))
    }

    private var stub: some View {
        HStack(alignment: .bottom) {
            CodeBlock(seed: origin.code + destination.code + (seat ?? ""))
                .frame(maxWidth: Theme.Size.widthPass / 2)
                .frame(height: Theme.Size.heightBarcode)
            Spacer()
            Text(seat ?? "").font(Theme.font(.largeTitle, .semibold))
        }
        .padding(Theme.Space.s5)
        .modifier(Paper(edge: .top))
        .accessibilityHidden(true)
    }

    private func end(_ airport: Airport, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(airport.code).font(Theme.font(.skyTitle, .semibold)).lineLimit(1).minimumScaleFactor(0.5)
            Text(airport.city).font(Theme.font(.body)).foregroundStyle(Theme.Sky.paperFaint)
        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(Theme.font(.caption)).foregroundStyle(Theme.Sky.paperFaint)
            Text(value).font(Theme.font(.popoverTitle, .semibold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// 종이 결과 그림자. `edge` 쪽이 구멍 줄로 잘린다.
private struct Paper: ViewModifier {
    let edge: VerticalEdge

    func body(content: Content) -> some View {
        content
            .background(Theme.Sky.paper)
            .colorEffect(ShaderLibrary.passPaper(.float2(-0.45, -0.9)))
            .clipShape(TicketPart(edge: edge))
            .shadow(color: Theme.Sky.shade.opacity(Theme.Sky.shadeTop), radius: Theme.Shadow.raisedRadius, y: Theme.Shadow.raisedY * 2)
    }
}

/// 표의 한쪽. 뜯는 변에는 양 끝의 반원 홈과 작은 반원 구멍이 난다.
private struct TicketPart: Shape {
    let edge: VerticalEdge

    func path(in rect: CGRect) -> Path {
        let r = Theme.Radius.raised, notch = Theme.Size.ticketNotch, hole = Theme.Line.focusRing * 0.8
        let y = edge == .bottom ? rect.maxY : rect.minY
        let body = edge == .bottom
            ? Path(roundedRect: rect, cornerRadii: RectangleCornerRadii(topLeading: r, topTrailing: r), style: .continuous)
            : Path(roundedRect: rect, cornerRadii: RectangleCornerRadii(bottomLeading: r, bottomTrailing: r), style: .continuous)
        var holes = Path()
        for x in [rect.minX, rect.maxX] { holes.addEllipse(in: CGRect(x: x - notch, y: y - notch, width: notch * 2, height: notch * 2)) }
        var x = rect.minX + notch * 2
        while x < rect.maxX - notch * 1.6 {
            holes.addEllipse(in: CGRect(x: x - hole, y: y - hole, width: hole * 2, height: hole * 2))
            x += Theme.Space.s2
        }
        return body.subtracting(holes)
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

/// 글자에서 정한 네모 칸 무늬. 장식이고 읽을 수 있는 값은 없다.
private struct CodeBlock: View {
    let seed: String

    var body: some View {
        Canvas { context, size in
            let (columns, rows) = (72, 11)
            let cell = CGSize(width: size.width / CGFloat(columns), height: size.height / CGFloat(rows))
            var state = seed.unicodeScalars.reduce(UInt64(7)) { $0 &* 31 &+ UInt64($1.value) }
            for row in 0..<rows {
                for column in 0..<columns {
                    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                    guard column < 3 || column > columns - 4 || (state >> 40) & 1 == 1 else { continue }
                    let box = CGRect(x: CGFloat(column) * cell.width, y: CGFloat(row) * cell.height, width: cell.width + 0.2, height: cell.height + 0.2)
                    context.fill(Path(box), with: .color(Theme.Sky.paperInk))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct TakeoffView: View {
    let model: FlightModel

    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            Spacer()
            Text("\(Josa.euro(model.destination?.airport.city ?? "")) 떠날 준비가 됐습니다")
                .font(Theme.font(.largeTitle, .semibold))
                .accessibilityAddTraits(.isHeader)
            Text("\(DurationText.text(model.destination?.minutes ?? 0)) 동안 \(model.links.isEmpty ? "한 가지에만" : "‘\(model.summary(of: model.links))’에만") 집중하세요.")
                .font(Theme.font(.rowTitle, .semibold))
            Spacer()
            VStack(spacing: Theme.Space.s2) {
                PrimaryButton(title: "이륙", isOnSky: true) {
                    ReminderScheduler.shared.requestPermission(then: model.store, flights: model)
                    model.takeOff()
                    if let flight = model.active, let progress = model.progress { FlightSound.shared.takeOff(flight, progress: progress) }
                }
                SecondaryButton(title: "탑승권으로 돌아가기") { model.go(.pass) }
            }
            .frame(maxWidth: Theme.Size.widthPass)
        }
        .multilineTextAlignment(.center)
        .padding(Theme.Space.s5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(SkyBackdrop(elevation: FlightSky.elevation(at: model.origin)))
        #if os(iOS)
        .toolbarVisibility(.hidden, for: .tabBar, .navigationBar)
        #endif
    }
}
