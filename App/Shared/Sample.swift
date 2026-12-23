#if DEBUG
import DoloopCore
import Foundation

/// 화면 확인용 예시 데이터. 디버그 빌드에서 `--sample`로 켤 때, 저장소가 비어 있으면 채운다.
enum Sample {
    static func fill(_ store: DoloopStore) throws {
        let today = store.today()
        guard try store.routines(on: today).isEmpty, try store.tasks(on: today).isEmpty, try store.undatedTasks().isEmpty else { return }
        let daily = try RepeatRule(.everyDays(1))
        let start = today.adding(days: -14)
        let vitamin = try store.createRoutine(RoutineDraft(title: "비타민 먹기", cue: "커피 내리기 전", schedule: .band(.morning), repeatRule: daily), startDay: start)
        let reading = try store.createRoutine(RoutineDraft(title: "책 10쪽 읽기", cue: "출근길에", schedule: .time(WallTime(hour: 8, minute: 30)!), repeatRule: daily), startDay: start)
        let run = try store.createRoutine(RoutineDraft(title: "저녁 달리기", cue: "퇴근 후", schedule: .band(.evening), repeatRule: daily), startDay: start)
        let english = try store.createRoutine(RoutineDraft(title: "영어 듣기", cue: "설거지하며", schedule: .band(.evening), repeatRule: daily), startDay: start)
        _ = try store.createRoutine(RoutineDraft(title: "일기 세 줄", cue: "자기 전", schedule: .time(WallTime(hour: 23, minute: 0)!), repeatRule: daily, miniTitle: "한 줄 쓰기", maxTitle: "한 쪽 쓰기"), startDay: start)
        for (index, routine) in [vitamin, reading, run, english].enumerated() {
            for offset in 0..<14 where (offset + index) % (3 + index * 2) != 2 || index == 0 {
                try store.setRoutineStatus(id: routine.id, on: start.adding(days: offset), to: (offset * 3 + index) % 11 == 10 ? .rest : .done)
            }
        }
        try store.setRoutineStatus(id: vitamin.id, to: .done)
        try store.setRoutineStatus(id: reading.id, to: .done)
        try store.setRoutineStatus(id: run.id, to: .rest)
        try store.setRoutineStatus(id: english.id, to: .skipped)
        _ = try store.createTask(TaskDraft(title: "세금 신고 자료 모으기", note: "집안일", schedule: .band(.day), dueDay: today, weight: .heavy))
        _ = try store.createTask(TaskDraft(title: "장보기 목록 정리", note: "집안일", schedule: .band(.day), dueDay: today))
        let call = try store.createTask(TaskDraft(title: "치과 예약 전화", note: "집안일", schedule: .time(WallTime(hour: 14, minute: 0)!), dueDay: today))
        try store.completeTask(id: call.id)
        let personal = try store.createFolder(name: "개인")
        let home = try store.createList(name: "집안일", folderID: personal.id)
        let trip = try store.createList(name: "여행 준비", folderID: personal.id)
        let work = try store.createList(name: "회사")
        let hotel = try store.createTask(TaskDraft(title: "여행 숙소 비교", note: "후기 많은 곳 위주로", listID: trip.id))
        try store.addChecklistItem("교통 좋은 곳", toTask: hotel.id)
        let checked = try store.addChecklistItem("조식 포함", toTask: hotel.id)
        try store.updateChecklistItem(id: checked.id, isDone: true)
        _ = try store.createTask(TaskDraft(title: "항공권 가격 알림 확인", parentID: hotel.id))
        _ = try store.createTask(TaskDraft(title: "화분 물 주기", dueDay: today.adding(days: -2), repeatRule: try RepeatRule(.everyDays(4), basis: .completion), listID: home.id))
        _ = try store.createTask(TaskDraft(title: "분기 보고서 초안", schedule: .band(.morning), dueDay: today.adding(days: 3), weight: .heavy, listID: work.id))
        let review = try store.createTask(TaskDraft(title: "회의록 정리", dueDay: today.adding(days: -1), listID: work.id))
        let urgent = try store.createTag(name: "급함")
        try store.setTags([urgent.id], forTask: review.id)
        _ = try store.createTask(TaskDraft(title: "영어 단어 복습", dueDay: today, repeatRule: try RepeatRule(.spaced)))
        _ = try store.createTask(TaskDraft(title: "새 노트 정리", note: "목록 없이 수집함에 둔 일"))
    }
}
#endif
