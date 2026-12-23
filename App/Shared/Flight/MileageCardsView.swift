import DoloopCore
import SwiftUI

extension MileageCard {
    var title: String {
        switch self {
        case .firstFlight: "첫 비행"
        case .atlantic: "대서양 횡단"
        case .longestRoute: "가장 긴 하늘길"
        case .equator: "지구 한 바퀴"
        case .oceans: "다시, 또다시"
        case .moon: "달까지"
        case .beyond: "달을 넘어"
        }
    }

    /// 카드가 뜻하는 거리.
    var story: String {
        switch self {
        case .firstFlight: "한 번 날아올라 한 번 내려앉았습니다. 앞으로의 거리는 모두 여기서부터 셉니다."
        case .atlantic: "뉴욕에서 파리까지의 거리만큼 집중했습니다. 바다 하나를 건넌 셈입니다."
        case .longestRoute: "싱가포르에서 뉴욕까지, 여객기가 쉬지 않고 나는 가장 긴 길 가운데 하나를 채웠습니다."
        case .equator: "적도를 따라 한 바퀴를 돌아 처음 자리로 왔습니다."
        case .oceans: "적도를 두 바퀴 반 넘게 돌았습니다. 이제 거리는 습관이 됐습니다."
        case .moon: "지구에서 달까지의 평균 거리에 닿았습니다."
        case .beyond: "달까지 갔다가 돌아오고도 남는 거리입니다."
        }
    }

    var color: Color {
        self == .firstFlight ? Theme.Colors.statusRest : Theme.Colors.label(rawValue)
    }
}

/// 카드마다 다른 무늬. 모두 선과 원만으로 그린다.
struct MileagePattern: View {
    let card: MileageCard

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(card.color))
            let ink = GraphicsContext.Shading.color(Theme.Colors.onStatus.opacity(0.35))
            let unit = max(size.width, size.height)
            func stroke(_ path: Path, _ width: CGFloat = Theme.Line.focusRing) { context.stroke(path, with: ink, lineWidth: width) }
            func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
            switch card {
            case .firstFlight:
                // 땅에서 떠오르는 한 줄
                stroke(Path { path in
                    path.move(to: CGPoint(x: 0, y: size.height * 0.55))
                    path.addCurve(to: CGPoint(x: size.width, y: size.height * 0.2), control1: CGPoint(x: size.width * 0.5, y: size.height * 0.55), control2: CGPoint(x: size.width * 0.6, y: size.height * 0.2))
                })
            case .atlantic:
                // 물결
                for row in 0..<7 {
                    let y = size.height * (0.15 + 0.13 * CGFloat(row))
                    stroke(Path { path in
                        path.move(to: CGPoint(x: 0, y: y))
                        for step in 0...40 {
                            let x = size.width * CGFloat(step) / 40
                            path.addLine(to: CGPoint(x: x, y: y + sin(CGFloat(step) / 40 * .pi * 6 + CGFloat(row)) * size.height * 0.03))
                        }
                    }, Theme.Line.border)
                }
            case .longestRoute:
                // 점선 하늘길
                let arc = Path { path in
                    path.move(to: CGPoint(x: size.width * 0.08, y: size.height * 0.5))
                    path.addQuadCurve(to: CGPoint(x: size.width * 0.92, y: size.height * 0.5), control: CGPoint(x: size.width * 0.5, y: -size.height * 0.35))
                }
                context.stroke(arc, with: ink, style: StrokeStyle(lineWidth: Theme.Line.focusRing, dash: [Theme.Space.s2, Theme.Space.s1]))
                for x in [0.08, 0.92] { context.fill(circle(size.width * x, size.height * 0.5, Theme.Size.dot), with: ink) }
            case .equator:
                // 지구와 위선·경선
                let r = size.height * 0.62
                let center = CGPoint(x: size.width * 0.78, y: size.height * 0.62)
                stroke(circle(center.x, center.y, r))
                for scale in [0.35, 0.7] {
                    stroke(Path(ellipseIn: CGRect(x: center.x - r * scale, y: center.y - r, width: r * 2 * scale, height: r * 2)), Theme.Line.border)
                    stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r * scale * 0.5, width: r * 2, height: r * scale)), Theme.Line.border)
                }
            case .oceans:
                // 겹쳐 도는 고리
                for step in 1...6 { stroke(circle(size.width * 0.8, size.height * 0.3, unit * 0.1 * CGFloat(step)), Theme.Line.border) }
            case .moon:
                // 초승달
                let r = size.height * 0.34
                let moon = circle(size.width * 0.76, size.height * 0.45, r).subtracting(circle(size.width * 0.76 - r * 0.5, size.height * 0.45 - r * 0.2, r * 0.95))
                context.fill(moon, with: ink)
            case .beyond:
                // 별과 멀어지는 길
                for (index, x) in [0.12, 0.27, 0.41, 0.55, 0.68, 0.83, 0.93].enumerated() {
                    let y = (Double(index) * 0.37 + 0.12).truncatingRemainder(dividingBy: 0.8) + 0.08
                    context.fill(circle(size.width * x, size.height * y, Theme.Line.focusRing * (index.isMultiple(of: 2) ? 1.5 : 1)), with: ink)
                }
                stroke(Path { path in
                    path.move(to: CGPoint(x: 0, y: size.height))
                    path.addQuadCurve(to: CGPoint(x: size.width, y: 0), control: CGPoint(x: size.width * 0.8, y: size.height * 0.9))
                }, Theme.Line.border)
            }
        }
        .accessibilityHidden(true)
    }
}

struct MileageCardFace: View {
    let card: MileageCard
    var isLocked = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if isLocked { Theme.Colors.bgWindow } else { MileagePattern(card: card) }
            VStack(alignment: .leading, spacing: 0) {
                if isLocked { Image(systemName: "lock").accessibilityLabel("잠김") }
                Text(card.title).font(Theme.font(.screenTitle, .semibold))
                Text(card == .firstFlight ? "첫 착륙" : FlightText.km(card.thresholdKm)).font(Theme.font(.body))
            }
            .foregroundStyle(isLocked ? Theme.Colors.textSecondary : Theme.Colors.onStatus)
            .padding(Theme.Space.s4)
        }
        .frame(maxWidth: Theme.Size.widthPass)
        .frame(height: Theme.Size.heightCard)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.raised))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.raised).strokeBorder(Theme.Colors.border, lineWidth: Theme.Line.border))
        .accessibilityElement(children: .combine)
    }
}

/// 누적 거리와 카드. 열린 카드는 탑승 준비 화면의 배경으로 고를 수 있다.
struct MileageCardsView: View {
    let model: FlightModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.s4) {
                summary
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.Size.widthDetail), spacing: Theme.Space.s4, alignment: .topLeading)], alignment: .leading, spacing: Theme.Space.s5) {
                    ForEach(MileageCard.allCases) { card in cell(card) }
                }
            }
            .padding(.horizontal, Theme.Space.s4)
            .padding(.bottom, Theme.Space.s4)
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text(Int(model.mileage.totalKm.rounded()).formatted()).font(Theme.font(.stat, .semibold))
                Text("km")
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("누적 거리")
            .accessibilityValue(FlightText.km(model.mileage.totalKm))
            ProgressView(value: model.mileage.progress).accessibilityHidden(true)
            Text(nextText).foregroundStyle(Theme.Colors.textSecondary)
        }
        .frame(maxWidth: Theme.Size.widthForm, alignment: .leading)
    }

    private var nextText: String {
        guard let next = model.mileage.next else { return "카드를 모두 열었습니다" }
        guard next != .firstFlight, let left = model.mileage.remainingKm else { return "첫 비행을 마치면 카드가 열립니다" }
        return "다음 카드 ‘\(next.title)’까지 \(FlightText.km(left))"
    }

    private func cell(_ card: MileageCard) -> some View {
        let isOpen = model.mileage.unlocked.contains(card)
        let isHome = model.homeCard == card
        return VStack(alignment: .leading, spacing: Theme.Space.s2) {
            MileageCardFace(card: card, isLocked: !isOpen)
            if isOpen {
                Text(card.story).foregroundStyle(Theme.Colors.textSecondary)
                Button(isHome ? "배경에서 빼기" : "배경으로 쓰기") { model.setHomeCard(isHome ? nil : card) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.Colors.accent)
                    .frame(minHeight: FlightMetrics.target)
            }
        }
        .frame(maxWidth: Theme.Size.widthPass, alignment: .leading)
    }
}
