import DoloopCore
import SwiftUI

/// 신호등 점. 주간 띠와 월 달력이 같이 쓴다. 색이 없는 날은 자리만 차지한다.
struct LightDot: View {
    let color: Color?

    init(light: TrafficLight) {
        color = LightText.color(light)
    }

    init(mark: RoutineDayMark?) {
        color = mark.map(LightText.color)
    }

    var body: some View {
        Circle()
            .fill(color ?? .clear)
            .frame(width: Theme.Size.dot, height: Theme.Size.dot)
            .accessibilityHidden(true)
    }
}

enum LightText {
    static func color(_ light: TrafficLight) -> Color? {
        switch light {
        case .green: Theme.Colors.statusDone
        case .yellow: Theme.Colors.statusPartial
        case .red: Theme.Colors.statusMissed
        case .rest: Theme.Colors.statusRest
        case .empty: nil
        }
    }

    /// 방패로 막은 날은 일부 색으로, 건너뛴 날은 건너뜀 색으로 칠한다.
    static func color(_ mark: RoutineDayMark) -> Color {
        switch mark {
        case .done: Theme.Colors.statusDone
        case .rest: Theme.Colors.statusRest
        case .skipped: Theme.Colors.statusSkipped
        case .missed: Theme.Colors.statusMissed
        case .shielded: Theme.Colors.statusPartial
        }
    }

    static func name(_ light: TrafficLight) -> String? {
        switch light {
        case .green: "초록"
        case .yellow: "노랑"
        case .red: "빨강"
        case .rest: "쉼"
        case .empty: nil
        }
    }

    static func name(_ mark: RoutineDayMark) -> String {
        switch mark {
        case .done: "달성"
        case .rest: "쉼"
        case .skipped: "건너뜀"
        case .missed: "빠짐"
        case .shielded: "방패로 막음"
        }
    }

    static func label(_ day: String, _ light: TrafficLight?) -> String {
        guard let light, let name = name(light) else { return day }
        return "\(day), \(name)"
    }
}

/// 월 달력. 월요일부터 한 주를 놓고, 날마다 아래에 점을 찍는다.
/// `onSelect`를 주면 오늘까지의 날을 누를 수 있다.
struct MonthGrid: View {
    @Binding var month: LogicalDay
    let today: LogicalDay
    var selected: LogicalDay?
    /// 달 이름과 앞뒤 버튼. 바깥에서 달을 고르는 곳은 끈다.
    var showsHeader = true
    /// 날마다 점 색과 읽어 줄 말.
    let dot: (LogicalDay) -> (color: Color?, name: String?)
    var onSelect: ((LogicalDay) -> Void)?

    private static let weekdays = ["월", "화", "수", "목", "금", "토", "일"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        VStack(spacing: Theme.Space.s2) {
            if showsHeader { header }
            LazyVGrid(columns: columns, spacing: Theme.Space.s1) {
                ForEach(Self.weekdays, id: \.self) { name in
                    Text(name)
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .accessibilityHidden(true)
                }
                let first = MonthMath.first(of: month)
                ForEach(0..<(first.weekday.rawValue - 1), id: \.self) { _ in
                    Color.clear.frame(height: Theme.Size.day)
                }
                ForEach(0..<(MonthMath.last(of: month).day), id: \.self) { offset in
                    cell(first.adding(days: offset))
                }
            }
        }
    }

    private var header: some View {
        HStack {
            Text("\(String(month.year))년 \(month.month)월")
                .font(Theme.font(.body, .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { month = MonthMath.previousMonth(month) } label: {
                Image(systemName: "chevron.left").frame(minWidth: Theme.Size.chip, minHeight: Theme.Size.chip)
            }
            .accessibilityLabel("지난달")
            Button { month = MonthMath.nextMonth(month) } label: {
                Image(systemName: "chevron.right").frame(minWidth: Theme.Size.chip, minHeight: Theme.Size.chip)
            }
            .disabled(MonthMath.first(of: month) >= MonthMath.first(of: today))
            .accessibilityLabel("다음 달")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.Colors.textSecondary)
    }

    @ViewBuilder private func cell(_ day: LogicalDay) -> some View {
        let info = dot(day)
        let isToday = day == today
        let label = [DayText.long(day), info.name].compactMap { $0 }.joined(separator: ", ")
        let content = VStack(spacing: Theme.Space.s1) {
            Text("\(day.day)")
                .font(Theme.font(.caption, isToday ? .semibold : .regular))
                .foregroundStyle(isToday ? Theme.Colors.textPrimary : day > today ? Theme.Colors.textTertiary : Theme.Colors.textSecondary)
            Circle()
                .fill(info.color ?? .clear)
                .frame(width: Theme.Size.dot, height: Theme.Size.dot)
        }
        .padding(.vertical, Theme.Space.s1)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.control)
                .fill(isToday || day == selected ? Theme.Colors.accentSoft : .clear)
        )
        .contentShape(Rectangle())
        if let onSelect {
            Button { onSelect(day) } label: { content }
                .buttonStyle(.plain)
                .disabled(day > today)
                .accessibilityLabel(label)
                .accessibilityAddTraits(day == selected ? .isSelected : [])
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
        }
    }
}
