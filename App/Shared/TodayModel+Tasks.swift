import DoloopCore
import Foundation

/// 목록·폴더·태그·상세 칸의 읽기와 쓰기. 고친 일은 모두 알림 띠와 ⌘Z로 되돌릴 수 있다.
extension TodayModel {
    // MARK: 읽기

    func loadPlaces() throws {
        folders = try store.folders()
        lists = try store.lists()
        tags = try store.tags()
        listCounts = try store.openTaskCounts()
        switch place {
        case .today:
            placeTasks = []
        case .inbox:
            placeTasks = try store.openTasks(inList: nil)
        case .list(let id):
            if lists.contains(where: { $0.id == id }) {
                placeTasks = try store.openTasks(inList: id)
            } else {
                // 다른 기기에서 지운 목록이다.
                place = .inbox
                placeTasks = try store.openTasks(inList: nil)
            }
        case .tag(let id):
            if tags.contains(where: { $0.id == id }) {
                placeTasks = try store.openTasks(taggedWith: id)
            } else {
                place = .inbox
                placeTasks = try store.openTasks(inList: nil)
            }
        case .completed, .trash, .calendar, .flight, .run, .closing, .stats:
            placeTasks = []
        }
        doneTodayIDs = Set(try store.tasks(on: today).filter(\.isCompleted).map(\.task.id))
        completedTasks = place == .completed ? try store.completedTasks() : []
        trashTasks = place == .trash ? try store.deletedTasks() : []
        trashItems = place == .trash ? try store.trash() : []
        if place == .calendar { try loadCalendar() } else { calendarDays = []; calendarPool = [] }
    }

    func show(place newPlace: Place) {
        place = newPlace
        // 비행·실행·마감은 오늘 일을 다루므로 지난 날을 보고 있었어도 오늘로 돌아온다.
        if [.today, .flight, .run, .closing].contains(newPlace), !isToday { show(day: today) }
        reload()
    }

    var placeTitle: String {
        switch place {
        case .today: "오늘"
        case .inbox: "수집함"
        case .list(let id): lists.first { $0.id == id }?.name ?? "목록"
        case .tag(let id): "#" + (tags.first { $0.id == id }?.name ?? "태그")
        case .completed: "완료"
        case .trash: "휴지통"
        case .calendar: "캘린더"
        case .flight: "비행"
        case .run: "루틴 실행"
        case .closing: "하루 마감"
        case .stats: "통계"
        }
    }

    func listName(_ id: String?) -> String {
        guard let id else { return "수집함" }
        return lists.first { $0.id == id }?.name ?? "수집함"
    }

    func tagNames(of taskID: String) -> [String] {
        (taskTags[taskID] ?? []).compactMap { id in tags.first { $0.id == id }?.name }
    }

    /// 상세 칸에 보일 것. 저장소에서 바로 읽고, `revision`이 바뀌면 다시 읽는다.
    func detail(of taskID: String) -> TaskDetail? {
        _ = revision
        guard let task = tasks[taskID] else { return nil }
        do {
            return TaskDetail(
                task: task,
                isDone: isDone(task),
                checklist: try store.checklist(ofTask: taskID),
                subtasks: try store.subtasks(of: taskID).map { ($0, isDone($0)) },
                reminders: try store.reminders(ofTask: taskID).map(\.rule),
                tagIDs: taskTags[taskID] ?? []
            )
        } catch {
            return nil
        }
    }

    /// 오늘 기준으로 끝냈는가. 반복하는 일은 오늘 회차를 본다.
    func isDone(_ task: DoloopTask) -> Bool {
        if task.repeatRule == nil { return task.completedDay != nil }
        return doneTodayIDs.contains(task.id)
    }

    // MARK: 할 일

    /// 화면에 실린 일, 아니면 저장소에서 읽은 일. 하위 작업처럼 목록에 안 보이는 일도 다룬다.
    func anyTask(_ id: String) -> DoloopTask? {
        tasks[id] ?? (try? store.task(id: id))
    }

    /// 지금 보고 있는 곳에 할 일을 더한다. 수집함과 목록은 그곳에, 태그는 태그를 붙여 수집함에 넣는다.
    @discardableResult
    func addTask(_ raw: String) -> Bool {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        if place == .today { return add(raw) }
        var created: String?
        let place = place
        perform {
            let listID: String? = if case .list(let id) = place { id } else { nil }
            let task = try store.createTask(TaskDraft(title: title, listID: listID))
            if case .tag(let tagID) = place { try store.setTags([tagID], forTask: task.id) }
            created = task.id
        } toast: {
            Toast(message: "\(Josa.eulReul(title)) 추가했습니다") { [store] in
                if let created { try store.deleteTask(id: created) }
            }
        }
        if let created { selection = .task(created) }
        return created != nil
    }

    /// 상세 칸에서 고친 필드만 저장한다. 되돌리면 그 필드만 고치기 전 값으로 돌아간다.
    func update(task id: String, _ patch: TaskPatch, message: String = "저장했습니다") {
        guard let current = tasks[id], patch != TaskPatch() else { return }
        var undo = TaskPatch()
        if patch.title != nil { undo.title = current.title }
        if patch.note != nil { undo.note = current.note }
        if patch.schedule != nil { undo.schedule = current.schedule }
        if patch.dueDay != nil { undo.dueDay = .some(current.dueDay) }
        if patch.weight != nil { undo.weight = current.weight }
        if patch.repeatRule != nil { undo.repeatRule = .some(current.repeatRule) }
        if patch.listID != nil { undo.listID = .some(current.listID) }
        perform {
            try store.updateTask(id: id, patch)
        } toast: {
            Toast(message: message) { [store] in try store.updateTask(id: id, undo) }
        }
    }

    /// 목록 화면과 상세 칸의 체크. 오늘 회차를 끝내거나 되돌린다.
    func toggleTask(_ id: String) {
        tick()
        guard let task = anyTask(id) else { return }
        let wasDone = isDone(task)
        let day = today
        perform {
            if wasDone { try store.reopenTask(id: id, on: day) } else { try store.completeTask(id: id, on: day) }
        } toast: {
            Toast(message: "\(task.title): \(wasDone ? "되돌렸습니다" : "완료했습니다")") { [store] in
                if wasDone { try store.completeTask(id: id, on: day) } else { try store.reopenTask(id: id, on: day) }
            }
        }
    }

    func deleteTask(_ id: String) {
        guard let task = anyTask(id) else { return }
        perform {
            try store.deleteTask(id: id)
        } toast: {
            Toast(message: "\(Josa.eulReul(task.title)) 휴지통으로 옮겼습니다") { [store] in try store.restoreTask(id: id) }
        }
    }

    func moveTask(_ id: String, toList listID: String?) {
        guard let task = try? store.task(id: id), task.listID != listID else { return }
        let previous = task.listID
        perform {
            try store.updateTask(id: id, TaskPatch(listID: .some(listID)))
        } toast: {
            Toast(message: "\(Josa.eulReul(task.title)) \(listName(listID))에 옮겼습니다") { [store] in
                try store.updateTask(id: id, TaskPatch(listID: .some(previous)))
            }
        }
    }

    /// 지난 일을 모두 오늘로 옮긴다.
    func moveOverdueToToday() {
        tick()
        var previous: [String: LogicalDay] = [:]
        let day = today
        perform {
            previous = try store.moveOverdue(to: day)
        } toast: {
            Toast(message: "지난 일 \(previous.count)개를 오늘로 옮겼습니다") { [store] in try store.setDueDays(previous) }
        }
    }

    func addSubtask(_ title: String, to parentID: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var created: String?
        perform {
            created = try store.createTask(TaskDraft(title: title, parentID: parentID)).id
        } toast: {
            Toast(message: "하위 작업을 추가했습니다") { [store] in
                if let created { try store.deleteTask(id: created) }
            }
        }
    }

    // MARK: 태그

    func setTags(_ ids: Set<String>, for taskID: String) {
        let before = Set(taskTags[taskID] ?? [])
        guard ids != before else { return }
        perform {
            try store.setTags(ids, forTask: taskID)
        } toast: {
            Toast(message: "태그를 바꿨습니다") { [store] in try store.setTags(before, forTask: taskID) }
        }
    }

    /// 이름으로 태그를 붙인다. 없는 이름이면 새로 만든다.
    func addTag(named name: String, to taskID: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard !name.isEmpty else { return }
        let before = Set(taskTags[taskID] ?? [])
        perform {
            let tag = try store.createTag(name: name)
            try store.setTags(before.union([tag.id]), forTask: taskID)
        } toast: {
            Toast(message: "#\(name) 태그를 붙였습니다") { [store] in try store.setTags(before, forTask: taskID) }
        }
    }

    // MARK: 체크 항목

    func addChecklistItem(_ title: String, to taskID: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var created: String?
        perform {
            created = try store.addChecklistItem(title, toTask: taskID).id
        } toast: {
            Toast(message: "체크 항목을 추가했습니다") { [store] in
                if let created { try store.deleteChecklistItem(id: created) }
            }
        }
    }

    func toggleChecklistItem(_ item: ChecklistItem) {
        perform {
            try store.updateChecklistItem(id: item.id, isDone: !item.isDone)
        } toast: {
            Toast(message: "\(item.title): \(item.isDone ? "되돌렸습니다" : "체크했습니다")") { [store] in
                try store.updateChecklistItem(id: item.id, isDone: item.isDone)
            }
        }
    }

    func renameChecklistItem(_ item: ChecklistItem, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != item.title else { return }
        perform {
            try store.updateChecklistItem(id: item.id, title: title)
        } toast: {
            Toast(message: "저장했습니다") { [store] in try store.updateChecklistItem(id: item.id, title: item.title) }
        }
    }

    func deleteChecklistItem(_ item: ChecklistItem) {
        perform {
            try store.deleteChecklistItem(id: item.id)
        } toast: {
            Toast(message: "\(Josa.eulReul(item.title)) 지웠습니다") { [store] in try store.restoreChecklistItem(id: item.id) }
        }
    }

    // MARK: 알림

    func setReminders(_ rules: [ReminderRule], for taskID: String) {
        let before = (try? store.reminders(ofTask: taskID).map(\.rule)) ?? []
        guard rules != before else { return }
        perform {
            try store.setReminders(rules, forTask: taskID)
        } toast: {
            Toast(message: rules.isEmpty ? "알림을 껐습니다" : "알림을 바꿨습니다") { [store] in
                try store.setReminders(before, forTask: taskID)
            }
        }
    }

    // MARK: 목록·폴더

    @discardableResult
    func createList(_ name: String, in folderID: String? = nil) -> TaskList? {
        var created: TaskList?
        perform {
            created = try store.createList(name: name, folderID: folderID)
        } toast: {
            Toast(message: "\(Josa.eulReul(name)) 만들었습니다") { [store] in
                if let created { try store.deleteList(id: created.id) }
            }
        }
        if let created { show(place: .list(created.id)) }
        return created
    }

    func createFolder(_ name: String) {
        var created: ListFolder?
        perform {
            created = try store.createFolder(name: name)
        } toast: {
            Toast(message: "\(Josa.eulReul(name)) 만들었습니다") { [store] in
                if let created { try store.deleteFolder(id: created.id) }
            }
        }
    }

    func renameList(_ id: String, to name: String) {
        guard let list = lists.first(where: { $0.id == id }) else { return }
        perform {
            try store.renameList(id: id, to: name)
        } toast: {
            Toast(message: "이름을 바꿨습니다") { [store] in try store.renameList(id: id, to: list.name) }
        }
    }

    func setListColor(_ id: String, to color: Int?) {
        guard let list = lists.first(where: { $0.id == id }), list.color != color else { return }
        perform {
            try store.setListColor(id: id, to: color)
        } toast: {
            Toast(message: "색을 바꿨습니다") { [store] in try store.setListColor(id: id, to: list.color) }
        }
    }

    func renameFolder(_ id: String, to name: String) {
        guard let folder = folders.first(where: { $0.id == id }) else { return }
        perform {
            try store.renameFolder(id: id, to: name)
        } toast: {
            Toast(message: "이름을 바꿨습니다") { [store] in try store.renameFolder(id: id, to: folder.name) }
        }
    }

    func renameTag(_ id: String, to name: String) {
        guard let tag = tags.first(where: { $0.id == id }) else { return }
        perform {
            try store.renameTag(id: id, to: name)
        } toast: {
            Toast(message: "이름을 바꿨습니다") { [store] in try store.renameTag(id: id, to: tag.name) }
        }
    }

    /// 목록을 휴지통으로 옮긴다. 안의 일은 그동안 수집함에 보이고, 목록을 되살리면 돌아간다.
    func deleteList(_ id: String) {
        guard let list = lists.first(where: { $0.id == id }) else { return }
        if place == .list(id) { place = .inbox }
        moveToTrash(.list, id: id, message: "\(Josa.eulReul(list.name)) 휴지통으로 옮겼습니다. 안의 일은 수집함에 보입니다") {
            try $0.deleteList(id: id)
        }
    }

    func deleteFolder(_ id: String) {
        guard let folder = folders.first(where: { $0.id == id }) else { return }
        moveToTrash(.folder, id: id, message: "\(Josa.eulReul(folder.name)) 휴지통으로 옮겼습니다. 안의 목록은 밖에 보입니다") {
            try $0.deleteFolder(id: id)
        }
    }

    func deleteTag(_ id: String) {
        guard let tag = tags.first(where: { $0.id == id }) else { return }
        if place == .tag(id) { place = .inbox }
        moveToTrash(.tag, id: id, message: "#\(tag.name) 태그를 휴지통으로 옮겼습니다") {
            try $0.deleteTag(id: id)
        }
    }

    /// 휴지통으로 옮기고, 실행 취소하면 되살린다.
    func moveToTrash(_ kind: TrashKind, id: String, message: String, delete: (DoloopStore) throws -> Void) {
        perform {
            try delete(store)
        } toast: {
            Toast(message: message) { [store] in try store.restore(kind, id: id) }
        }
    }

    func moveList(_ id: String, toFolder folderID: String?, before: String? = nil) {
        guard let list = lists.first(where: { $0.id == id }) else { return }
        let previousFolder = list.folderID
        perform {
            try store.moveList(id: id, toFolder: folderID, before: before)
        } toast: {
            Toast(message: "\(Josa.eulReul(list.name)) 옮겼습니다") { [store] in
                try store.moveList(id: id, toFolder: previousFolder)
            }
        }
    }

    // MARK: 가져오기

    /// 할 일 백업 CSV를 가져온다. 결과는 알림 띠로 알린다. 가져온 일은 백업의 id로 알아봐서 다시 가져와도 겹치지 않는다.
    func importTaskBackup(from url: URL) {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        let backup: TaskBackup
        do {
            backup = try TaskBackup(text: String(decoding: try Data(contentsOf: url), as: UTF8.self))
        } catch TaskBackup.ParseError.notBackup {
            errorMessage = "읽을 수 있는 할 일 백업이 아닙니다. 목록 이름과 제목 열이 있는 백업 CSV를 고르세요"
            return
        } catch {
            errorMessage = "파일을 읽지 못했습니다: \(error.localizedDescription)"
            return
        }
        var report = TaskBackupReport()
        perform {
            report = try store.importTaskBackup(backup)
        } toast: {
            var message = "백업에서 할 일 \(report.addedTasks)개를 가져왔습니다"
            if report.skippedTasks > 0 { message += ". 앞서 가져온 \(report.skippedTasks)개는 그대로 뒀습니다" }
            if !report.unsupportedRepeats.isEmpty { message += ". 반복 \(report.unsupportedRepeats.count)개는 따르지 못해 반복 없이 넣었습니다" }
            return Toast(message: message, undo: nil)
        }
        show(place: .inbox)
    }

    // MARK: 휴지통

    func restoreFromTrash(_ id: String) {
        guard let item = trashItems.first(where: { $0.kind == .task && $0.entityID == id }) else { return }
        restoreFromTrash(item)
    }

    /// 휴지통에서 되살린다. 실행 취소하면 다시 휴지통으로 간다.
    func restoreFromTrash(_ item: TrashItem) {
        perform {
            try store.restore(item.kind, id: item.entityID)
        } toast: {
            Toast(message: "\(Josa.eulReul(item.title)) 되살렸습니다") { [store] in try Self.delete(item, in: store) }
        }
    }

    func purge(_ id: String) {
        guard let item = trashItems.first(where: { $0.kind == .task && $0.entityID == id }) else { return }
        purge(item)
    }

    /// 영구 삭제. 휴지통에서도 빠지고, 실행 취소하면 휴지통으로 돌아온다.
    func purge(_ item: TrashItem) {
        perform {
            try store.purge(item.kind, id: item.entityID)
        } toast: {
            Toast(message: "\(Josa.eulReul(item.title)) 영구 삭제했습니다") { [store] in try store.unpurge(item.kind, id: item.entityID) }
        }
    }

    func emptyTrash() {
        guard !trashItems.isEmpty else { return }
        var emptied: [TrashItem] = []
        perform {
            emptied = try store.emptyTrash()
        } toast: {
            Toast(message: "휴지통을 비웠습니다(\(emptied.count)개)") { [store] in
                for item in emptied { try store.unpurge(item.kind, id: item.entityID) }
            }
        }
    }

    /// 되살린 것을 다시 휴지통으로 보낸다. 되살리기의 실행 취소에 쓴다.
    private static func delete(_ item: TrashItem, in store: DoloopStore) throws {
        switch item.kind {
        case .task: try store.deleteTask(id: item.entityID)
        case .routine: try store.deleteRoutine(id: item.entityID)
        case .list: try store.deleteList(id: item.entityID)
        case .folder: try store.deleteFolder(id: item.entityID)
        case .tag: try store.deleteTag(id: item.entityID)
        case .mode: try store.deleteMode(id: item.entityID)
        case .routineGroup: try store.deleteRoutineGroup(id: item.entityID)
        case .timeBlock: try store.deleteTimeBlock(id: item.entityID)
        }
    }

    // MARK: 묶어 보기

    /// 목록 화면의 묶음. 무게로 묶으면 무거운 일, 가벼운 일 순서다.
    var placeSections: [(title: String?, tasks: [DoloopTask])] {
        guard groupByWeight else { return [(nil, placeTasks)] }
        let heavy = placeTasks.filter { $0.weight == .heavy }
        let light = placeTasks.filter { $0.weight == .light }
        return [("무거운 일, 1시간 이상", heavy), ("가벼운 일, 30분 이내", light)].filter { !$0.1.isEmpty }
    }
}

/// 상세 칸에 보일 할 일과 딸린 것들.
struct TaskDetail {
    let task: DoloopTask
    let isDone: Bool
    let checklist: [ChecklistItem]
    let subtasks: [(task: DoloopTask, isDone: Bool)]
    let reminders: [ReminderRule]
    let tagIDs: [String]
}

extension TodayItem {
    /// 목록 화면의 할 일 행.
    init(task: DoloopTask, isDone: Bool) {
        self.init(
            id: .task(task.id),
            kind: .task(isDone: isDone, weight: task.weight, dueDay: task.dueDay),
            title: task.title,
            context: task.note.split(separator: "\n").first.map(String.init) ?? "",
            schedule: task.schedule,
            createdAt: task.createdAt
        )
    }
}
