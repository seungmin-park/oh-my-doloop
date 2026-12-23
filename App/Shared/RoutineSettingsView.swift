import DoloopCore
import SwiftUI

/// 루틴 설정: 모드 만들기와 날짜 예약, 루틴 묶음, 신호등 초록 기준. Mac과 iPhone의 시트가 같이 쓴다.
struct RoutineSettingsView: View {
    @Bindable var model: TodayModel
    let onClose: () -> Void

    @State private var newMode = ""
    @State private var newGroup = ""
    @State private var renaming: Renaming?
    @State private var renameText = ""
    @State private var reserveMode: String?
    @State private var reserveStart = Date()
    @State private var reserveEnd = Date()
    @State private var deletingMode: Mode?

    private enum Renaming: Identifiable {
        case mode(String)
        case group(String)

        var id: String {
            switch self {
            case .mode(let id): "mode:\(id)"
            case .group(let id): "group:\(id)"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Text("루틴 설정")
                    .font(Theme.font(.popoverTitle, .semibold))
                Spacer()
                Button("닫기", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.Colors.accent)
            }
            .padding(Theme.Space.s4)
            Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    modesSection
                    reserveSection
                    groupsSection
                    lightSection
                }
                .padding(.horizontal, Theme.Space.s4)
                .padding(.bottom, Theme.Space.s4)
            }
        }
        .background(Theme.Colors.bgRaised)
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
        .confirmationDialog(
            deletingMode.map { "\($0.name) 모드를 지울까요?" } ?? "",
            isPresented: Binding(get: { deletingMode != nil }, set: { if !$0 { deletingMode = nil } }),
            titleVisibility: .visible,
            presenting: deletingMode
        ) { mode in
            Button("지우기", role: .destructive) { model.deleteMode(mode.id) }
            Button("취소", role: .cancel) {}
        } message: { mode in
            Text(deleteMessage(mode))
        }
        .alert("이름 바꾸기", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("이름", text: $renameText)
            Button("취소", role: .cancel) { renaming = nil }
            Button("바꾸기") { rename() }
        }
    }

    // MARK: 모드

    private var modesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("모드", note: "습관 편집에서 습관이 나올 모드를 고릅니다. 모드를 정하지 않은 날은 기본 모드입니다.")
            ForEach(model.modes) { mode in
                nameRow(mode.name) {
                    renameText = mode.name
                    renaming = .mode(mode.id)
                } onDelete: {
                    deletingMode = mode
                }
            }
            addRow("새 모드 이름", text: $newMode) { model.createMode($0) }
        }
    }

    private var reserveSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("날짜 예약", note: "고른 기간 동안 그 모드를 씁니다. 오늘만 바꾸려면 오늘 화면의 모드 메뉴를 쓰세요.")
            FormRow("모드") {
                Picker("모드", selection: $reserveMode) {
                    Text("기본").tag(String?.none)
                    ForEach(model.modes) { mode in Text(mode.name).tag(Optional(mode.id)) }
                }
                .labelsHidden()
            }
            FormRow("기간") {
                HStack(spacing: Theme.Space.s2) {
                    DatePicker("시작", selection: $reserveStart, in: Calendar.current.startOfDay(for: Self.date(from: model.today))..., displayedComponents: .date)
                        .labelsHidden()
                    Text("~").foregroundStyle(Theme.Colors.textTertiary)
                    DatePicker("끝", selection: $reserveEnd, in: reserveStart..., displayedComponents: .date)
                        .labelsHidden()
                }
            }
            Button(reserveMode == nil ? "예약 지우기" : "예약하기") {
                guard let start = Self.day(from: reserveStart), let end = Self.day(from: reserveEnd) else { return }
                model.scheduleMode(reserveMode, from: max(start, model.today), through: end)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.Colors.accent)
            .padding(.vertical, Theme.Space.s3)
            let upcoming = model.upcomingModes()
            if !upcoming.isEmpty {
                ForEach(upcoming, id: \.day) { entry in
                    HStack {
                        Text(DayText.long(entry.day))
                        Spacer()
                        Text(model.modes.first { $0.id == entry.modeID }?.name ?? "")
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    .padding(.vertical, Theme.Space.s1)
                }
            }
        }
    }

    // MARK: 묶음

    private var groupsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("루틴 묶음", note: "습관 편집에서 묶음을 고릅니다. 묶음을 지워도 습관은 남습니다.")
            ForEach(model.routineGroups) { group in
                nameRow(group.title, color: group.color, onColor: { model.setRoutineGroupColor(group.id, to: $0) }) {
                    renameText = group.title
                    renaming = .group(group.id)
                } onDelete: {
                    model.deleteRoutineGroup(group.id)
                }
            }
            addRow("새 묶음 이름", text: $newGroup) { model.createRoutineGroup($0) }
        }
    }

    // MARK: 신호등

    private var lightSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("신호등", note: "하루 비율 = (달성 + 쉼 × 0.5) ÷ (예정 습관 − 건너뜀)")
            FormRow("초록 기준") {
                Stepper(
                    "\(model.greenThreshold)% 이상",
                    value: Binding(get: { model.greenThreshold }, set: { model.setGreenThreshold($0) }),
                    in: 10...100,
                    step: 5
                )
            }
            Text("노랑은 \(Self.percent(Double(model.greenThreshold) / 3)) 이상입니다.")
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textTertiary)
                .padding(.vertical, Theme.Space.s2)
        }
    }

    // MARK: 부품

    private func heading(_ title: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            Text(title)
                .font(Theme.font(.body, .semibold))
                .foregroundStyle(Theme.Colors.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Text(note)
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textTertiary)
        }
        .padding(.top, Theme.Space.s5)
        .padding(.bottom, Theme.Space.s1)
    }

    private func nameRow(_ name: String, color: Int? = nil, onColor: ((Int?) -> Void)? = nil, onRename: @escaping () -> Void, onDelete: @escaping () -> Void) -> some View {
        HStack(spacing: Theme.Space.s3) {
            if onColor != nil {
                Circle()
                    .fill(Theme.Colors.label(color))
                    .frame(width: Theme.Size.nowDot, height: Theme.Size.nowDot)
                    .accessibilityHidden(true)
            }
            Text(name)
            Spacer()
            if let onColor {
                LabelColorMenu(color: color, onPick: onColor)
                    .menuStyle(.button)
                    .fixedSize()
                    .foregroundStyle(Theme.Colors.accent)
            }
            Button("이름 바꾸기", action: onRename)
                .foregroundStyle(Theme.Colors.accent)
            Button("지우기", role: .destructive, action: onDelete)
                .foregroundStyle(Theme.Colors.statusMissed)
        }
        .buttonStyle(.plain)
        .frame(minHeight: Theme.Size.rowList)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border)
        }
    }

    private func addRow(_ prompt: String, text: Binding<String>, add: @escaping (String) -> Void) -> some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: "plus")
                .font(.system(size: Theme.Icon.row, weight: .semibold))
                .foregroundStyle(Theme.Colors.accent)
                .accessibilityHidden(true)
            TextField("", text: text, prompt: Text(prompt).foregroundStyle(Theme.Colors.textTertiary))
                .textFieldStyle(.plain)
                .accessibilityLabel(prompt)
                .onSubmit {
                    let name = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    add(name)
                    text.wrappedValue = ""
                }
        }
        .frame(minHeight: Theme.Size.rowList)
    }

    /// 이 모드에만 나오는 습관은 지운 뒤 나올 날이 없어진다. 지우기 전에 그 습관을 알린다.
    private func deleteMessage(_ mode: Mode) -> String {
        let habits = model.habitsOnly(inMode: mode.id)
        let base = "오늘부터 이 모드를 예약한 날은 기본 모드가 됩니다. 휴지통에서 \(DoloopStore.trashRetentionDays)일 안에 되살릴 수 있습니다."
        guard !habits.isEmpty else { return base }
        let names = habits.prefix(3).joined(separator: ", ") + (habits.count > 3 ? " 외" : "")
        return "이 모드에만 나오는 습관이 \(habits.count)개 있습니다(\(names)). 지우면 이 습관들은 모드를 되살릴 때까지 나오지 않습니다. 계속 쓰려면 먼저 습관 편집에서 모드를 바꾸세요.\n\n" + base
    }

    private func rename() {
        let text = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { renaming = nil }
        guard !text.isEmpty else { return }
        switch renaming {
        case .mode(let id): model.renameMode(id, to: text)
        case .group(let id): model.renameRoutineGroup(id, to: text)
        case nil: break
        }
    }

    private static func percent(_ value: Double) -> String {
        value.rounded() == value ? "\(Int(value))%" : String(format: "%.1f%%", value)
    }

    /// 고른 날의 연·월·일만 쓴다.
    private static func day(from date: Date) -> LogicalDay? {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return LogicalDay(year: year, month: month, day: day)
    }

    /// 그날 정오로 바꿔서 새벽 경계와 상관없이 같은 날이 나오게 한다.
    private static func date(from day: LogicalDay) -> Date {
        Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? Date()
    }
}
