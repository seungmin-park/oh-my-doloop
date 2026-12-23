import DoloopCore
import SwiftUI

/// 습관 상세: 내용, 연속 기록과 방패, 월 달력, 고치기·지우기. Mac의 상세 칸과 iPhone의 시트가 같이 쓴다.
struct RoutineDetailView: View {
    let model: TodayModel
    let routineID: String
    let onEdit: () -> Void
    var onClose: (() -> Void)?
    @State private var month: LogicalDay?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let occurrence = model.routines[routineID] {
                    content(occurrence)
                } else {
                    Text("항목을 고르면 여기에 자세히 보입니다.")
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Space.s4)
        }
        .background(Theme.Colors.bgPane)
    }

    @ViewBuilder private func content(_ occurrence: RoutineOccurrence) -> some View {
        let version = occurrence.version
        HStack(alignment: .firstTextBaseline) {
            Text(version.title)
                .font(Theme.font(.popoverTitle, .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let onClose {
                Button("닫기", action: onClose)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.Colors.accent)
            }
        }
        if !version.cue.isEmpty {
            Text(version.cue)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        VStack(spacing: 0) {
            DetailField("반복", RepeatText.describe(version.repeatRule))
            DetailField("언제", ScheduleText.describe(version.schedule))
            DetailField(model.isToday ? "오늘" : DayText.short(model.day), todayText(occurrence))
            if let title = model.groupTitle(version.groupID) { DetailField("묶음", title) }
            if !model.modes.isEmpty || !version.modeIDs.isEmpty { DetailField("모드", model.modesText(version.modeIDs)) }
            if let mini = version.miniTitle { DetailField("작게", mini) }
            if let max = version.maxTitle { DetailField("크게", max) }
        }
        .padding(.top, Theme.Space.s3)

        if let history = model.history(ofRoutine: routineID) {
            streak(history.streak)
            MonthGrid(
                month: Binding(get: { month ?? model.day }, set: { month = $0 }),
                today: model.today,
                selected: model.isToday ? nil : model.day,
                dot: { day in
                    let mark = history.marks[day]
                    return (mark.map(LightText.color), mark.map(LightText.name))
                },
                onSelect: { model.show(day: $0); model.selection = .routine(routineID) }
            )
            .padding(.top, Theme.Space.s2)
        }

        HStack(spacing: Theme.Space.s4) {
            Button("습관 고치기", action: onEdit)
            Button("지우기", role: .destructive) { model.delete(.routine(routineID)) }
                .foregroundStyle(Theme.Colors.statusMissed)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.Colors.accent)
        .padding(.top, Theme.Space.s4)
    }

    private func todayText(_ occurrence: RoutineOccurrence) -> String {
        let count = occurrence.record?.count ?? 0
        let maxCount = occurrence.version.maxCountPerDay
        if occurrence.status == .empty, maxCount > 1 { return "\(maxCount)번 중 \(count)번" }
        return StatusText.name(occurrence.status)
    }

    @ViewBuilder private func streak(_ streak: Streak) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            Text("\(streak.count)일")
                .font(Theme.font(.stat, .semibold))
                .foregroundStyle(Theme.Colors.textPrimary)
            Text("연속 기록 · 방패 \(streak.shields)개 · 최고 \(streak.best)일")
                .foregroundStyle(Theme.Colors.textSecondary)
            if let broken = streak.brokenCount, let day = streak.brokenDay {
                Text("지난 연속 \(broken)일은 \(DayText.short(day))에 끊겼습니다")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .padding(.top, Theme.Space.s4)
        .padding(.bottom, Theme.Space.s2)
        .accessibilityElement(children: .combine)
    }
}

/// 상세 칸의 한 줄: 왼쪽 이름표, 오른쪽 값.
struct DetailField: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            Text(label).foregroundStyle(Theme.Colors.textTertiary)
            Spacer(minLength: 0)
            Text(value).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, Theme.Space.s2)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border)
        }
    }
}
