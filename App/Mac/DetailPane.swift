import DoloopCore
import SwiftUI

/// 오른쪽 상세 칸. 고른 항목의 내용과 고치기·지우기를 보여 준다.
struct DetailPane: View {
    let model: TodayModel
    let onEdit: (ItemID) -> Void

    var body: some View {
        switch model.selection {
        case .task(let taskID)?:
            TaskDetailView(model: model, taskID: taskID)
                .id(taskID)
        case .routine(let routineID)?:
            RoutineDetailView(model: model, routineID: routineID, onEdit: { onEdit(.routine(routineID)) })
                .id(routineID)
        case nil:
            Text("항목을 고르면 여기에 자세히 보입니다.")
                .foregroundStyle(Theme.Colors.textTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(Theme.Space.s4)
                .background(Theme.Colors.bgPane)
        }
    }
}
