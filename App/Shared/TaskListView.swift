import DoloopCore
import SwiftUI

/// 수집함·목록·태그·완료·휴지통 화면. Mac의 가운데 칸과 iPhone의 목록 화면이 같이 쓴다.
struct TaskListView: View {
    @Bindable var model: TodayModel
    /// 행을 눌렀을 때. Mac은 고르고, iPhone은 상세 시트를 연다.
    let onOpen: (String) -> Void
    var isCompact = false
    @State private var confirmEmpty = false
    @State private var adding = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !isCompact { header }
                    content
                }
                .padding(.horizontal, isCompact ? Theme.Space.s4 : Theme.Space.s5)
                .padding(.vertical, Theme.Space.s4)
            }
            if canAdd, !isCompact {
                QuickAddField(prompt: addPrompt) { model.addTask($0) }
                    .padding(.horizontal, Theme.Space.s5)
            }
        }
        .background(Theme.Colors.bgPane)
        #if os(iOS)
        .navigationTitle(model.placeTitle)
        .toolbar {
            if model.place == .trash {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("휴지통 비우기", systemImage: "trash.slash") { confirmEmpty = true }
                        .disabled(model.trashItems.isEmpty)
                }
            }
            if canAdd {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("추가", systemImage: "plus") { adding = true }
                        .tint(Theme.Colors.textPrimary)
                    Menu("더 보기", systemImage: "ellipsis") {
                        Toggle("무게로 묶기", systemImage: "square.grid.2x2", isOn: $model.groupByWeight)
                    }
                    .tint(Theme.Colors.textPrimary)
                }
            }
        }
        .sheet(isPresented: $adding) { QuickAddSheet(prompt: addPrompt, hint: "입력을 마치면 바로 이어서 적을 수 있습니다.") { model.addTask($0) } }
        #endif
        .confirmationDialog("휴지통을 비울까요?", isPresented: $confirmEmpty, titleVisibility: .visible) {
            Button("\(model.trashItems.count)개 영구 삭제", role: .destructive) { model.emptyTrash() }
        } message: {
            Text("비운 것은 휴지통에서 사라집니다. 바로 뒤에는 실행 취소로 되돌릴 수 있습니다.")
        }
    }

    private var canAdd: Bool {
        switch model.place {
        case .inbox, .list, .tag: true
        case .today, .completed, .trash, .calendar, .flight, .run, .closing: false
        }
    }

    private var addPrompt: String {
        switch model.place {
        case .tag(let id): "#\(model.tags.first { $0.id == id }?.name ?? "")에 할 일 추가"
        default: "\(model.placeTitle)에 할 일 추가"
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            Text(model.placeTitle)
                .font(Theme.font(.largeTitle, .semibold))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            switch model.place {
            case .inbox, .list, .tag:
                Chip(title: "무게로 묶기", isOn: model.groupByWeight) { model.groupByWeight.toggle() }
            case .trash:
                if !model.trashItems.isEmpty {
                    Button("휴지통 비우기") { confirmEmpty = true }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.Colors.statusMissed)
                }
            case .today, .completed, .calendar, .flight, .run, .closing:
                EmptyView()
            }
        }
        .padding(.bottom, Theme.Space.s3)
    }

    @ViewBuilder private var content: some View {
        switch model.place {
        case .completed:
            completed
        case .trash:
            trash
        default:
            open
        }
    }

    // MARK: 남은 일

    @ViewBuilder private var open: some View {
        if model.placeTasks.isEmpty {
            empty("남은 일이 없습니다", "tray")
        }
        ForEach(Array(model.placeSections.enumerated()), id: \.offset) { _, section in
            if let title = section.title {
                sectionTitle(title, count: section.tasks.count)
            }
            ForEach(section.tasks) { task in
                taskRow(task, isDone: model.isDone(task), dayOverride: nil)
            }
        }
    }

    // MARK: 완료

    @ViewBuilder private var completed: some View {
        if model.completedTasks.isEmpty {
            empty("끝낸 일이 아직 없습니다", "checkmark.circle")
        }
        let days = Array(Dictionary(grouping: model.completedTasks, by: \.day).keys).sorted(by: >)
        ForEach(days, id: \.self) { day in
            sectionTitle(day == model.today ? "오늘" : DayText.long(day), count: nil)
            ForEach(model.completedTasks.filter { $0.day == day }, id: \.self) { occurrence in
                taskRow(occurrence.task, isDone: true, dayOverride: occurrence.day)
            }
        }
    }

    // MARK: 휴지통

    @ViewBuilder private var trash: some View {
        Text("지운 것은 \(DoloopStore.trashRetentionDays)일 동안 여기 남고, 그 뒤에는 완전히 지워집니다.")
            .font(Theme.font(.caption))
            .foregroundStyle(Theme.Colors.textTertiary)
            .padding(.bottom, Theme.Space.s2)
        if model.trashItems.isEmpty {
            empty("휴지통이 비어 있습니다", "trash")
        }
        ForEach(model.trashItems) { item in
            HStack(spacing: Theme.Space.s3) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title)
                        .font(Theme.font(.rowTitle))
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                    Text("\(Self.kindName(item.kind)) · \(Self.daysLeft(item, now: model.now))일 뒤 완전히 지워짐")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("되살리기") { model.restoreFromTrash(item) }
                    .foregroundStyle(Theme.Colors.accent)
                Button("영구 삭제") { model.purge(item) }
                    .foregroundStyle(Theme.Colors.statusMissed)
            }
            .buttonStyle(.plain)
            .frame(minHeight: Theme.Size.rowListTwoLine)
            .overlay(alignment: .bottom) { divider }
        }
    }

    private static func kindName(_ kind: TrashKind) -> String {
        switch kind {
        case .task: "할 일"
        case .routine: "습관"
        case .list: "목록"
        case .folder: "폴더"
        case .tag: "태그"
        case .mode: "모드"
        case .routineGroup: "루틴 묶음"
        case .timeBlock: "고정 일정"
        }
    }

    /// 남은 날. 하루가 덜 남아도 1일로 보여 준다.
    private static func daysLeft(_ item: TrashItem, now: Date) -> Int {
        max(1, Int((item.expiresAt.timeIntervalSince(now) / 86_400).rounded(.up)))
    }

    // MARK: 부품

    private func taskRow(_ task: DoloopTask, isDone: Bool, dayOverride: LogicalDay?) -> some View {
        let item = TodayItem(task: task, isDone: isDone)
        return HStack(spacing: Theme.Space.s3) {
            ItemControl(item: item) {
                if let day = dayOverride, task.repeatRule != nil {
                    model.perform { try model.store.reopenTask(id: task.id, on: day) } toast: {
                        Toast(message: "\(task.title): 되돌렸습니다") { [store = model.store] in try store.completeTask(id: task.id, on: day) }
                    }
                } else {
                    model.toggleTask(task.id)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                RowBody(item: item, today: model.today, isSelected: !isCompact && model.selection == item.id)
                let tags = model.tagNames(of: task.id)
                // 여러 목록의 일이 섞이는 곳(태그, 완료)에서는 어느 목록의 일인지 함께 적는다.
                let showList = if case .tag = model.place { true } else { model.place == .completed }
                if !tags.isEmpty || showList || task.repeatRule != nil {
                    HStack(spacing: Theme.Space.s2) {
                        if showList { Text(model.listName(task.listID)) }
                        ForEach(tags, id: \.self) { Text("#\($0)") }
                        if task.repeatRule != nil { Image(systemName: "repeat").accessibilityLabel("반복") }
                    }
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .padding(.horizontal, Theme.Space.s2)
                    .padding(.bottom, Theme.Space.s1)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { onOpen(task.id) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onOpen(task.id) }
            .draggable(TaskDrag.text(task.id))
            .contextMenu {
                Button(isDone ? "되돌리기" : "완료") { model.toggleTask(task.id) }
                Menu("옮기기") {
                    Button("수집함") { model.moveTask(task.id, toList: nil) }
                    ForEach(model.lists) { list in
                        Button(list.name) { model.moveTask(task.id, toList: list.id) }
                    }
                }
                Divider()
                Button("휴지통으로", role: .destructive) { model.deleteTask(task.id) }
            }
        }
        .overlay(alignment: .bottom) { divider.padding(.leading, Theme.Size.control + Theme.Space.s3) }
    }

    private func sectionTitle(_ title: String, count: Int?) -> some View {
        HStack {
            Text(title)
                .font(Theme.font(.body, .semibold))
                .foregroundStyle(Theme.Colors.textSecondary)
                .accessibilityAddTraits(.isHeader)
            if let count {
                Text("\(count)")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .padding(.top, Theme.Space.s4)
        .padding(.bottom, Theme.Space.s1)
    }

    private func empty(_ text: String, _ icon: String) -> some View {
        ContentUnavailableView(text, systemImage: icon)
            .padding(.top, Theme.Space.s5)
    }

    private var divider: some View {
        Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border)
    }
}

/// 끌어 옮기기에 실어 보내는 글. 할 일과 목록을 앞말로 구분한다.
enum TaskDrag {
    static func text(_ taskID: String) -> String { "doloop-task:\(taskID)" }
    static func list(_ listID: String) -> String { "doloop-list:\(listID)" }

    static func taskID(_ text: String) -> String? {
        text.hasPrefix("doloop-task:") ? String(text.dropFirst("doloop-task:".count)) : nil
    }

    static func listID(_ text: String) -> String? {
        text.hasPrefix("doloop-list:") ? String(text.dropFirst("doloop-list:".count)) : nil
    }
}

/// 오늘 화면 위쪽의 지난 일 구획. "모두 오늘로"로 한 번에 옮긴다.
struct OverdueSection: View {
    let model: TodayModel
    let onOpen: (ItemID) -> Void
    let onEdit: (ItemID) -> Void
    var isCompact = false

    var body: some View {
        let items = model.overdueItems
        if model.isToday, !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("지난 일")
                        .font(Theme.font(isCompact ? .caption : .body, .semibold))
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(items.count)")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textTertiary)
                    Spacer()
                    Button("모두 오늘로") { model.moveOverdueToToday() }
                        .buttonStyle(.plain)
                        .font(Theme.font(isCompact ? .caption : .body, .semibold))
                        .foregroundStyle(Theme.Colors.accent)
                }
                .padding(.bottom, Theme.Space.s1)
                ForEach(items) { item in
                    HStack(spacing: isCompact ? Theme.Space.s2 : Theme.Space.s3) {
                        ItemControl(item: item) { model.toggle(item.id) }
                        RowBody(item: item, today: model.today, isSelected: !isCompact && model.selection == item.id)
                            .onTapGesture { onOpen(item.id) }
                            .itemMenu(item, model: model, onEdit: onEdit)
                    }
                }
            }
            .padding(.top, Theme.Space.s4)
        }
    }
}
