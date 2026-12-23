import DoloopCore
import SwiftUI

/// 한 달의 습관 통계: 요약과 습관마다 달력 카드.
struct RoutineStatsView: View {
    let model: StatsModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            PeriodBar(
                title: StatText.title(model.month, first: nil, today: model.currentDay),
                canGoBack: true, canGoForward: model.canGoForwardMonth,
                onBack: model.goBackMonth, onForward: model.goForwardMonth
            )
            if model.routines.isEmpty {
                ContentUnavailableView("이달에는 습관이 없습니다", systemImage: "calendar")
                    .padding(.top, Theme.Space.s5)
            } else {
                FactGrid(facts: summary)
                legend
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.Size.widthDetail), spacing: Theme.Space.s4, alignment: .top)], spacing: Theme.Space.s4) {
                    ForEach(model.routines) { routine in
                        RoutineMonthCard(routine: routine, month: model.month.start, today: model.currentDay, isCurrent: model.isCurrentMonth)
                    }
                }
            }
        }
    }

    private var summary: [(name: String, value: String)] {
        var facts = [
            (name: "평균 달성률", value: StatText.percent(model.averageRate)),
            (name: "달성한 횟수", value: "\(model.routines.reduce(0) { $0 + $1.doneCount })번"),
            (name: "쉰 횟수", value: "\(model.routines.reduce(0) { $0 + $1.restCount })번"),
        ]
        // 연속은 지금의 기록이라 지난달에는 보이지 않는다.
        if model.isCurrentMonth {
            facts.append((name: "가장 긴 연속", value: model.longest.map { "\($0.version.title) \($0.currentStreak)일" } ?? "없음"))
        }
        return facts
    }

    private var legend: some View {
        FlowLayout(spacing: Theme.Space.s3) {
            ForEach([RoutineDayMark.done, .shielded, .missed, .rest, .skipped], id: \.self) { mark in
                HStack(spacing: Theme.Space.s1) {
                    LightDot(mark: mark)
                    Text(LightText.name(mark))
                }
            }
        }
        .font(Theme.font(.caption))
        .foregroundStyle(Theme.Colors.textSecondary)
        .accessibilityHidden(true)
    }
}

private struct RoutineMonthCard: View {
    let routine: RoutineMonth
    let month: LogicalDay
    let today: LogicalDay
    let isCurrent: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(routine.version.title)
                    .font(Theme.font(.rowTitle, .semibold))
                    .lineLimit(2)
                Spacer(minLength: 0)
                Text(routine.rate == nil ? "기록 전" : StatText.percent(routine.rate))
                    .font(Theme.font(.popoverTitle, .semibold))
                    .foregroundStyle(routine.rate == nil ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
                    .fixedSize()
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            MonthGrid(month: .constant(month), today: today, showsHeader: false) { day in
                let mark = routine.marks[day]
                return (mark.map(LightText.color), mark.map(LightText.name))
            }
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(foot)
                ForEach(routine.milestones, id: \.self) { milestone in
                    Label("\(DayText.short(milestone.day))에 \(milestone.days)일 연속을 채웠습니다", systemImage: "flag")
                        .foregroundStyle(Theme.Colors.textPrimary)
                }
            }
            .font(Theme.font(.caption))
            .foregroundStyle(Theme.Colors.textSecondary)
        }
        .statCard()
    }

    private var foot: String {
        let counts = "\(routine.doneCount)일 달성, \(routine.restCount)일 쉼"
        return isCurrent && routine.currentStreak > 0 ? "\(routine.currentStreak)일 연속 · \(counts)" : counts
    }
}
