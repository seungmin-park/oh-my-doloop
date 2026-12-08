import DoloopCore
import SwiftUI

/// 오른쪽 상세 칸. 고른 항목의 내용과 고치기·지우기를 보여 준다.
struct DetailPane: View {
    let model: TodayModel
    let onEdit: (ItemID) -> Void

    var body: some View {
        if case .task(let taskID)? = model.selection {
            TaskDetailView(model: model, taskID: taskID)
                .id(taskID)
        } else {
            routineDetail
        }
    }

    private var routineDetail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let id = model.selection, let item = model.items.first(where: { $0.id == id }) {
                    Text(item.title)
                        .font(Theme.font(.popoverTitle, .medium))
                    if !item.context.isEmpty {
                        Text(item.context)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    fields(item)
                        .padding(.top, Theme.Space.s3)
                    HStack(spacing: Theme.Space.s4) {
                        Button(isRoutine(item) ? "습관 고치기" : "고치기") { onEdit(id) }
                        Button("지우기", role: .destructive) { model.delete(id) }
                            .foregroundStyle(Theme.Colors.statusMissed)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.Colors.accent)
                    .padding(.top, Theme.Space.s4)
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

    private func isRoutine(_ item: TodayItem) -> Bool {
        if case .routine = item.kind { true } else { false }
    }

    @ViewBuilder private func fields(_ item: TodayItem) -> some View {
        switch item.id {
        case .routine(let id):
            if let occurrence = model.routines[id] {
                field("반복", RepeatText.describe(occurrence.version.repeatRule))
                field("언제", ScheduleText.describe(occurrence.version.schedule))
                field(model.isToday ? "오늘" : DayText.short(model.day), StatusText.name(occurrence.status))
                if let mini = occurrence.version.miniTitle { field("작게", mini) }
                if let max = occurrence.version.maxTitle { field("크게", max) }
            }
        case .task(let id):
            if let task = model.tasks[id] {
                field("마감", task.dueDay.map(DayText.long) ?? "날짜 없음")
                field("무게", task.weight == .heavy ? "무거움, 1시간 이상" : "가벼움, 30분 이내")
                field("언제", ScheduleText.describe(task.schedule))
                field("상태", item.isComplete ? "완료" : "남음")
                if !task.note.isEmpty {
                    Text(task.note)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .padding(.top, Theme.Space.s3)
                }
            }
        }
    }

    private func field(_ label: String, _ value: String) -> some View {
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
