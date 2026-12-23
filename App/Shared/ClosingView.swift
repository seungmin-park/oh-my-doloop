import DoloopCore
import SwiftUI

/// 하루 마감: 남은 일과 습관을 정리하고, 한 일과 쓴 시간을 돌아보고, 회고 한 줄을 남긴다.
struct ClosingView: View {
    @Bindable var model: TodayModel
    let onDone: () -> Void
    @State private var note = TextDraft("")
    @State private var noteDay: LogicalDay?
    @State private var showsMissing = false
    @FocusState private var isWriting: Bool
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ScrollView {
            Group {
                if model.closing.isClosed { closed } else { open }
            }
            .padding(Theme.Space.s5)
            .frame(maxWidth: Theme.Size.widthReading, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.Colors.bgPane)
        .navigationTitle("")
        #if os(macOS)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
        .onAppear { load() }
        .onChange(of: model.closing) { _, new in
            if new.day == noteDay { note.update(saved: new.note) } else { save(); load() }
        }
        .onChange(of: isWriting) { _, writing in if !writing { save() } }
        .onChange(of: phase) { _, now in if now != .active { save() } }
        .onDisappear { save() }
        .task(id: note.text) {
            try? await Task.sleep(for: .seconds(1))
            // 글자 수를 넘긴 동안은 자르지 않고 기다린다.
            if !Task.isCancelled, !isTooLong { save() }
        }
    }

    private func load() {
        note = TextDraft(model.closing.note)
        noteDay = model.closing.day
    }

    private func save() {
        guard let noteDay, let text = note.commit() else { return }
        model.saveDayNote(text, on: noteDay)
    }

    private var isTooLong: Bool { note.text.count > DayClosing.noteLimit }

    // MARK: 마치기 전

    private var open: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s5) {
            heading("하루 마감")
            stats
            if !model.unsettledTasks.isEmpty {
                section("남은 일") {
                    Button("모두 내일로") { model.deferToTomorrow(model.unsettledTasks) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.Colors.accent)
                        .frame(minHeight: FlightMetrics.target)
                } rows: {
                    ForEach(model.unsettledTasks) { task in
                        row { WeightDot(weight: task.weight) } title: { task.title } actions: {
                            action("내일로", for: task.title) { model.deferToTomorrow([task]) }
                            action("버리기", for: task.title) { model.deleteTask(task.id) }
                        }
                    }
                }
            }
            if !model.openHabits.isEmpty {
                section("남은 습관") {
                    Text("고르지 않으면 미달").font(Theme.font(.caption)).foregroundStyle(Theme.Colors.textTertiary)
                } rows: {
                    ForEach(model.openHabits) { habit in
                        if case .routine(let id) = habit.id {
                            row { StatusMark(status: .empty) } title: { habit.title } actions: {
                                action("달성", for: habit.title) { model.setStatus(id, to: .done) }
                                action("쉼", for: habit.title) { model.setStatus(id, to: .rest) }
                                action("건너뜀", for: habit.title) { model.setStatus(id, to: .skipped) }
                            }
                        }
                    }
                }
            }
            if !model.finishedItems.isEmpty {
                section("한 일") {
                    Text("\(model.finishedItems.count)개").font(Theme.font(.caption)).foregroundStyle(Theme.Colors.textTertiary)
                } rows: {
                    ForEach(model.finishedItems) { item in
                        row {
                            if case .routine = item.id { StatusMark(status: .done) } else { CheckMark(isDone: true) }
                        } title: { item.title } actions: {
                            if case .routine(let id) = item.id, let seconds = model.runSeconds[id] {
                                Text(FlightText.duration(seconds)).font(Theme.font(.caption)).foregroundStyle(Theme.Colors.textSecondary)
                            }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                HStack {
                    Text("오늘 한 줄 (선택)").font(Theme.font(.body, .semibold)).foregroundStyle(Theme.Colors.textSecondary)
                    Spacer()
                    Text("\(note.text.count)/\(DayClosing.noteLimit)")
                        .font(Theme.font(.caption))
                        .foregroundStyle(isTooLong ? Theme.Colors.statusMissed : Theme.Colors.textTertiary)
                        .accessibilityLabel("\(DayClosing.noteLimit)자 중 \(note.text.count)자")
                }
                TextField("오늘 실제로 한 일을 한 줄로 남겨 보세요", text: $note.text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(2...4)
                    .focused($isWriting)
                    .padding(Theme.Space.s2)
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(isWriting ? Theme.Colors.accent : Theme.Colors.borderStrong, lineWidth: Theme.Line.border))
                    .accessibilityLabel("오늘 한 줄")
            }
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                if showsMissing, !model.unsettledTasks.isEmpty {
                    Text("남은 일 \(model.unsettledTasks.count)개를 내일로 넘기거나 버려 주세요").foregroundStyle(Theme.Colors.statusMissed)
                }
                PrimaryButton(title: "하루 마치기", isDefault: false) {
                    let closed = model.closeDay(noteDay ?? model.today, note: note.text)
                    showsMissing = !closed
                    if closed { load() }
                }
                .disabled(isTooLong)
                Text("새벽 4시 전까지는 오늘 기록으로 남고 다시 열 수 있습니다.")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
    }

    // MARK: 마친 뒤

    private var closed: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s5) {
            heading("오늘을 마쳤습니다")
            stats
            if !model.closing.note.isEmpty {
                Text(model.closing.note)
                    .font(Theme.font(.rowTitle))
                    .padding(.leading, Theme.Space.s3)
                    .overlay(alignment: .leading) { Rectangle().fill(Theme.Colors.accent).frame(width: Theme.Size.widthSpine) }
            }
            HStack(spacing: Theme.Space.s2) {
                PrimaryButton(title: "오늘로 돌아가기", action: onDone)
                SecondaryButton(title: "다시 열기") { model.reopenDay() }
            }
        }
    }

    // MARK: 부품

    private func heading(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(Theme.font(.largeTitle, .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(DayText.long(model.today)).foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private var stats: some View {
        let tasks = model.items.filter { if case .task = $0.id { true } else { false } }
        return HStack(alignment: .top, spacing: Theme.Space.s5) {
            stat("루틴", "\(model.routineDoneCount)/\(model.routineCount)")
            stat("할 일", "\(tasks.filter(\.isComplete).count)/\(tasks.count)")
            stat("쓴 시간", model.trackedSeconds < 60 ? "0분" : DurationText.text(Int(model.trackedSeconds / 60)))
                .help("비행과 루틴 실행에서 잰 시간")
        }
    }

    private func stat(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(Theme.font(.caption)).foregroundStyle(Theme.Colors.textTertiary)
            Text(value).font(Theme.font(.screenTitle, .semibold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func section(_ title: String, @ViewBuilder trailing: () -> some View, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(Theme.font(.body, .semibold))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                trailing()
            }
            rows()
        }
    }

    private func row(@ViewBuilder mark: () -> some View, title: () -> String, @ViewBuilder actions: () -> some View) -> some View {
        HStack(spacing: Theme.Space.s2) {
            mark().frame(width: Theme.Size.control)
            Text(title()).font(Theme.font(.rowTitle)).lineLimit(2)
            Spacer(minLength: Theme.Space.s2)
            actions()
        }
        .frame(minHeight: Theme.Size.rowList)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border) }
    }

    private func action(_ name: String, for title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(name)
                .padding(.horizontal, Theme.Space.s2)
                .frame(minHeight: FlightMetrics.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.Colors.accent)
        .fixedSize()
        .accessibilityLabel("\(title) \(name)")
    }
}
