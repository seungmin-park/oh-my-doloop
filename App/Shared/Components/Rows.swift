import DoloopCore
import SwiftUI

/// 행의 본문: 제목, 보조 글, 오른쪽 표시. 습관 행과 할 일 행이 같이 쓴다.
struct RowBody: View {
    let item: TodayItem
    let today: LogicalDay
    var isSelected = false

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title)
                    .font(Theme.font(.rowTitle))
                    .foregroundStyle(item.isComplete ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
                    .lineLimit(1)
                if !item.context.isEmpty {
                    Text(item.context)
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            meta
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(minHeight: item.context.isEmpty ? Theme.Size.rowList : Theme.Size.rowListTwoLine)
        .background(isSelected ? Theme.Colors.accentSoft : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .contentShape(Rectangle())
    }

    @ViewBuilder private var meta: some View {
        switch item.kind {
        case .routine(let status):
            if let text = StatusText.meta(status) ?? StatusText.habitMeta(status, item.habit) {
                Text(text)
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        case .task(let isDone, let weight, let dueDay):
            HStack(spacing: Theme.Space.s2) {
                WeightDot(weight: weight)
                if let dueDay {
                    DueBadge(dueDay: dueDay, today: today, isDone: isDone)
                }
            }
        }
    }
}

/// 하루 줄기의 세로선 한 칸. 지난 쪽은 실선, 남은 쪽은 점선이다.
struct Spine: View {
    var isPast: Bool
    var cutTop = false
    var cutBottom = false

    var body: some View {
        GeometryReader { proxy in
            Path { path in
                let x = proxy.size.width / 2
                path.move(to: CGPoint(x: x, y: cutTop ? proxy.size.height / 2 : 0))
                path.addLine(to: CGPoint(x: x, y: cutBottom ? proxy.size.height / 2 : proxy.size.height))
            }
            .stroke(
                isPast ? Theme.Colors.textTertiary : Theme.Colors.borderStrong,
                style: StrokeStyle(lineWidth: Theme.Size.widthSpine, dash: isPast ? [] : [Theme.Space.s1, Theme.Space.s1])
            )
        }
        .frame(width: Theme.Size.control)
        .accessibilityHidden(true)
    }
}
