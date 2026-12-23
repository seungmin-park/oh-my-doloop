import DoloopCore
import SwiftUI

extension View {
    /// 행 본문을 눌러 여는 동작. VoiceOver에서는 버튼 하나로 읽힌다.
    func opens(_ action: @escaping () -> Void) -> some View {
        onTapGesture(perform: action)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }
}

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
