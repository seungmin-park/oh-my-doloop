import DoloopCore
import SwiftUI

/// 할 일 상세: 제목, 날짜·반복·알림·무게·목록·태그, 메모, 체크 항목, 하위 작업.
/// Mac의 오른쪽 칸과 iPhone의 시트가 같이 쓴다. 고친 값은 바로 저장하고 알림 띠로 되돌릴 수 있다.
struct TaskDetailView: View {
    let model: TodayModel
    let taskID: String
    var onClose: (() -> Void)?

    @State private var title = TextDraft("")
    @State private var note = TextDraft("")
    @State private var newChecklist = ""
    @State private var newSubtask = ""
    @State private var newTag = ""
    @State private var popover: Popover?
    @FocusState private var focus: Field?

    private enum Popover: Identifiable {
        case due, repeating, reminder
        var id: Self { self }
    }

    private enum Field: Hashable {
        case title, note
    }

    var body: some View {
        if let detail = model.detail(of: taskID) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    titleRow(detail)
                    attributes(detail)
                    tagRow(detail)
                    noteField
                    checklist(detail)
                    if detail.task.parentID == nil { subtasks(detail) }
                    footer(detail)
                }
                .padding(Theme.Space.s4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.Colors.bgPane)
            .font(Theme.font(.body))
            .foregroundStyle(Theme.Colors.textPrimary)
            .onAppear { load(detail.task) }
            .onChange(of: taskID) { _, _ in if let task = model.tasks[taskID] { load(task) } }
            // 고치지 않은 칸은 다른 기기에서 고친 값을 따른다.
            .onChange(of: detail.task.title) { _, new in title.update(saved: new) }
            .onChange(of: detail.task.note) { _, new in note.update(saved: new) }
            .onChange(of: focus) { previous, _ in commit(previous) }
            .onDisappear { commit(.title); commit(.note) }
        } else {
            Text("지운 할 일입니다.")
                .foregroundStyle(Theme.Colors.textTertiary)
                .padding(Theme.Space.s4)
        }
    }

    // MARK: 줄들

    private func titleRow(_ detail: TaskDetail) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            Button { model.toggleTask(taskID) } label: { CheckMark(isDone: detail.isDone) }
                .buttonStyle(.plain)
                .accessibilityLabel(detail.isDone ? "완료됨, 되돌리기" : "완료")
            TextField("", text: $title.text, prompt: Text("이름"), axis: .vertical)
                .textFieldStyle(.plain)
                .font(Theme.font(.popoverTitle, .semibold))
                .focused($focus, equals: .title)
                .onSubmit { commit(.title) }
                .accessibilityLabel("이름")
        }
    }

    private func attributes(_ detail: TaskDetail) -> some View {
        let task = detail.task
        return FlowLayout(spacing: Theme.Space.s2) {
            AttributeButton(icon: "calendar", text: dueText(task)) { popover = .due }
                .popover(item: Binding(get: { popover == .due ? popover : nil }, set: { popover = $0 })) { _ in
                    DuePopover(today: model.today, day: task.dueDay, schedule: task.schedule, onSave: { day, schedule in
                        popover = nil
                        var patch = TaskPatch()
                        if day != task.dueDay { patch.dueDay = .some(day) }
                        if schedule != task.schedule { patch.schedule = schedule }
                        // 반복은 마감일에서 세므로 마감을 지우면 반복도 끈다.
                        if day == nil, task.repeatRule != nil { patch.repeatRule = .some(nil) }
                        model.update(task: taskID, patch)
                    }, onCancel: { popover = nil })
                }
            AttributeButton(icon: "repeat", text: task.repeatRule.map(RepeatText.describe) ?? "반복 안 함") { popover = .repeating }
                .popover(item: Binding(get: { popover == .repeating ? popover : nil }, set: { popover = $0 })) { _ in
                    RepeatPopover(form: TaskRepeatForm(rule: task.repeatRule, due: task.dueDay), onSave: { rule in
                        popover = nil
                        var patch = TaskPatch(repeatRule: .some(rule))
                        if rule != nil, task.dueDay == nil { patch.dueDay = .some(model.today) }
                        model.update(task: taskID, patch)
                    }, onCancel: { popover = nil })
                }
            AttributeButton(icon: "bell", text: reminderText(detail.reminders)) { popover = .reminder }
                .popover(item: Binding(get: { popover == .reminder ? popover : nil }, set: { popover = $0 })) { _ in
                    ReminderPopover(rules: detail.reminders, hasTime: task.schedule != .none, onSave: { rules in
                        popover = nil
                        model.setReminders(rules, for: taskID)
                        if !rules.isEmpty { ReminderScheduler.shared.requestPermission(then: model.store) }
                    }, onCancel: { popover = nil })
                }
                .disabled(task.dueDay == nil)
                .help(task.dueDay == nil ? "날짜를 정하면 알림을 걸 수 있습니다" : "")
            Menu {
                Button("무거움, 1시간 이상") { model.update(task: taskID, TaskPatch(weight: .heavy)) }
                Button("가벼움, 30분 이내") { model.update(task: taskID, TaskPatch(weight: .light)) }
            } label: {
                AttributeLabel(icon: task.weight == .heavy ? "circle.fill" : "circle", text: task.weight == .heavy ? "무거움" : "가벼움")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .fixedSize()
            Menu {
                Button("수집함") { model.moveTask(taskID, toList: nil) }
                ForEach(model.lists) { list in
                    Button(list.name) { model.moveTask(taskID, toList: list.id) }
                }
            } label: {
                AttributeLabel(icon: "tray", text: model.listName(task.listID))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .fixedSize()
            .disabled(task.parentID != nil)
        }
    }

    private func tagRow(_ detail: TaskDetail) -> some View {
        FlowLayout(spacing: Theme.Space.s2) {
            ForEach(detail.tagIDs, id: \.self) { tagID in
                let name = model.tags.first { $0.id == tagID }?.name ?? ""
                Button {
                    model.setTags(Set(detail.tagIDs).subtracting([tagID]), for: taskID)
                } label: {
                    HStack(spacing: Theme.Space.s1) {
                        Text("#\(name)")
                        Image(systemName: "xmark").font(.system(size: Theme.Size.controlMark))
                    }
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .padding(.horizontal, Theme.Space.s2)
                    .frame(height: Theme.Size.badge)
                    .background(Theme.Colors.bgWindow, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(name) 태그 떼기")
            }
            TextField("", text: $newTag, prompt: Text("#태그"))
                .textFieldStyle(.plain)
                .font(Theme.font(.caption))
                .frame(width: Theme.Size.widthPeriod * 2)
                .onSubmit {
                    model.addTag(named: newTag, to: taskID)
                    newTag = ""
                }
                .accessibilityLabel("태그 붙이기")
        }
    }

    private var noteField: some View {
        TextField("", text: $note.text, prompt: Text("메모"), axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(3...12)
            .focused($focus, equals: .note)
            .padding(Theme.Space.s2)
            .background(Theme.Colors.bgRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.row).strokeBorder(Theme.Colors.border, lineWidth: Theme.Line.border))
            .accessibilityLabel("메모")
    }

    private func checklist(_ detail: TaskDetail) -> some View {
        Section(title: "체크 항목", count: detail.checklist.isEmpty ? nil : "\(detail.checklist.filter(\.isDone).count)/\(detail.checklist.count)") {
            ForEach(detail.checklist) { item in
                HStack(spacing: Theme.Space.s3) {
                    Button { model.toggleChecklistItem(item) } label: { CheckMark(isDone: item.isDone) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.title)
                        .accessibilityValue(item.isDone ? "체크됨" : "안 됨")
                    ChecklistTitle(item: item) { model.renameChecklistItem(item, to: $0) }
                    Button { model.deleteChecklistItem(item) } label: {
                        Image(systemName: "xmark").font(.system(size: Theme.Size.controlMark))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .accessibilityLabel("\(item.title) 지우기")
                }
                .frame(minHeight: Theme.Size.rowSidebar)
            }
            AddLine(text: $newChecklist, prompt: "체크 항목 추가") {
                model.addChecklistItem(newChecklist, to: taskID)
                newChecklist = ""
            }
        }
    }

    private func subtasks(_ detail: TaskDetail) -> some View {
        Section(title: "하위 작업", count: detail.subtasks.isEmpty ? nil : "\(detail.subtasks.filter(\.isDone).count)/\(detail.subtasks.count)") {
            ForEach(detail.subtasks, id: \.task.id) { sub in
                HStack(spacing: Theme.Space.s3) {
                    Button { model.toggleTask(sub.task.id) } label: { CheckMark(isDone: sub.isDone) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(sub.task.title)
                        .accessibilityValue(sub.isDone ? "완료" : "남음")
                    Text(sub.task.title)
                        .foregroundStyle(sub.isDone ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { model.selection = .task(sub.task.id) }
                    if let due = sub.task.dueDay {
                        DueBadge(dueDay: due, today: model.today, isDone: sub.isDone)
                    }
                }
                .frame(minHeight: Theme.Size.rowSidebar)
                .contextMenu {
                    Button("지우기", role: .destructive) { model.deleteTask(sub.task.id) }
                }
            }
            AddLine(text: $newSubtask, prompt: "하위 작업 추가") {
                model.addSubtask(newSubtask, to: taskID)
                newSubtask = ""
            }
        }
    }

    private func footer(_ detail: TaskDetail) -> some View {
        HStack(spacing: Theme.Space.s4) {
            if let parentID = detail.task.parentID, let parent = model.tasks[parentID] ?? (try? model.store.task(id: parentID)) {
                Button("↑ \(parent.title)") { model.selection = .task(parentID) }
                    .foregroundStyle(Theme.Colors.accent)
            }
            Spacer()
            Button("휴지통으로", role: .destructive) {
                model.deleteTask(taskID)
                onClose?()
            }
            .foregroundStyle(Theme.Colors.statusMissed)
        }
        .buttonStyle(.plain)
        .padding(.top, Theme.Space.s3)
    }

    // MARK: 저장

    private func load(_ task: DoloopTask) {
        title = TextDraft(task.title)
        note = TextDraft(task.note)
    }

    private func commit(_ field: Field?) {
        guard let task = model.tasks[taskID] else { return }
        switch field {
        case .title:
            guard let text = title.commit() else { return }
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.isEmpty { title = TextDraft(task.title) } else if cleaned != task.title { model.update(task: taskID, TaskPatch(title: cleaned)) }
        case .note:
            if let text = note.commit(), text != task.note { model.update(task: taskID, TaskPatch(note: text)) }
        case nil:
            break
        }
    }

    private func dueText(_ task: DoloopTask) -> String {
        guard let due = task.dueDay else { return "날짜 없음" }
        let left = due.days(since: model.today)
        let day = switch left {
        case 0: "오늘"
        case 1: "내일"
        case -1: "어제"
        default: DayText.short(due)
        }
        return task.schedule == .none ? day : "\(day) \(ScheduleText.describe(task.schedule))"
    }

    private func reminderText(_ rules: [ReminderRule]) -> String {
        switch rules.count {
        case 0: "알림 없음"
        case 1: RepeatText.describe(rules[0])
        default: "알림 \(rules.count)개"
        }
    }
}

/// 상세 칸의 속성 버튼: 아이콘과 짧은 글.
private struct AttributeButton: View {
    let icon: String
    let text: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { AttributeLabel(icon: icon, text: text) }
            .buttonStyle(.plain)
    }
}

struct AttributeLabel: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            Image(systemName: icon)
                .font(.system(size: Theme.Icon.row))
                .accessibilityHidden(true)
            Text(text)
                .lineLimit(1)
        }
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textSecondary)
        .padding(.horizontal, Theme.Space.s2)
        .frame(minHeight: Theme.Size.chip)
        .overlay(Capsule().strokeBorder(Theme.Colors.border, lineWidth: Theme.Line.border))
        .contentShape(Capsule())
    }
}

/// 상세 칸의 구획: 제목과 개수, 내용.
private struct Section<Content: View>: View {
    let title: String
    let count: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(Theme.font(.body, .semibold))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let count {
                    Text(count)
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            .padding(.bottom, Theme.Space.s1)
            content
        }
        .padding(.top, Theme.Space.s2)
    }
}

/// 구획 끝의 추가 줄.
private struct AddLine: View {
    @Binding var text: String
    let prompt: String
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: "plus")
                .font(.system(size: Theme.Icon.row))
                .foregroundStyle(Theme.Colors.accent)
                .frame(width: Theme.Size.control)
                .accessibilityHidden(true)
            TextField("", text: $text, prompt: Text(prompt))
                .textFieldStyle(.plain)
                .onSubmit(onSubmit)
                .accessibilityLabel(prompt)
        }
        .frame(minHeight: Theme.Size.rowSidebar)
    }
}

/// 체크 항목 제목. 고치고 Enter를 누르면 저장한다.
private struct ChecklistTitle: View {
    let item: ChecklistItem
    let onRename: (String) -> Void
    @State private var text = ""

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .foregroundStyle(item.isDone ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
            .strikethrough(item.isDone)
            .onAppear { text = item.title }
            .onChange(of: item.title) { _, value in text = value }
            .onSubmit { onRename(text) }
            .accessibilityLabel("체크 항목 이름")
    }
}
