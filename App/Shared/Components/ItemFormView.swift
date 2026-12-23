import DoloopCore
import SwiftUI

/// 습관·할 일 편집 폼. Mac의 편집 창과 iPhone의 시트가 같이 쓴다.
struct ItemFormView: View {
    enum Value {
        case task(TaskForm)
        case routine(RoutineForm)
    }

    @State var value: Value
    /// 습관 폼에서 고를 수 있는 묶음과 모드.
    var groups: [RoutineGroup] = []
    var modes: [Mode] = []
    let onSave: (Value) -> Void
    let onCancel: () -> Void
    @State private var titleMissing = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("취소", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text(heading)
                    .font(Theme.font(.popoverTitle, .semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                Button("저장", action: save)
                    .keyboardShortcut(.defaultAction)
                    .font(Theme.font(.body, .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.Colors.accent)
            .padding(Theme.Space.s4)
            Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch value {
                    case .task: taskFields
                    case .routine: routineFields
                    }
                }
                .padding(.horizontal, Theme.Space.s4)
            }
        }
        .background(Theme.Colors.bgRaised)
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
    }

    private var heading: String {
        switch value {
        case .task: "할 일 고치기"
        case .routine: "습관 고치기"
        }
    }

    private func save() {
        let title: String
        switch value {
        case .task(let form): title = form.title
        case .routine(let form): title = form.title
        }
        titleMissing = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if !titleMissing { onSave(value) }
    }

    // MARK: 할 일

    @ViewBuilder private var taskFields: some View {
        if case .task(var form) = value {
            let set: (TaskForm) -> Void = { value = .task($0) }
            titleRow(Binding(get: { form.title }, set: { form.title = $0; set(form) }))
            FormRow("무게") {
                HStack(spacing: Theme.Space.s2) {
                    Chip(title: "무거움, 1시간 이상", isOn: form.weight == .heavy) { form.weight = .heavy; set(form) }
                    Chip(title: "가벼움, 30분 이내", isOn: form.weight == .light) { form.weight = .light; set(form) }
                }
            }
            whenRow(Binding(get: { form.schedule }, set: { form.schedule = $0; set(form) }))
            FormRow("마감") {
                DueDayPicker(day: Binding(get: { form.dueDay }, set: { form.dueDay = $0; set(form) }))
            }
            FormRow("메모") {
                TextField("", text: Binding(get: { form.note }, set: { form.note = $0; set(form) }), axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...6)
                    .accessibilityLabel("메모")
            }
        }
    }

    // MARK: 습관

    @ViewBuilder private var routineFields: some View {
        if case .routine(var form) = value {
            let set: (RoutineForm) -> Void = { value = .routine($0) }
            titleRow(Binding(get: { form.title }, set: { form.title = $0; set(form) }))
            FormRow("상황") {
                TextField("", text: Binding(get: { form.cue }, set: { form.cue = $0; set(form) }), prompt: Text("예: 커피 내리기 전"))
                    .textFieldStyle(.plain)
                    .accessibilityLabel("상황")
            }
            FormRow("작게·크게") {
                HStack(spacing: Theme.Space.s2) {
                    TextField("", text: Binding(get: { form.miniTitle }, set: { form.miniTitle = $0; set(form) }), prompt: Text("작은 목표"))
                        .accessibilityLabel("작은 목표")
                    TextField("", text: Binding(get: { form.maxTitle }, set: { form.maxTitle = $0; set(form) }), prompt: Text("큰 목표"))
                        .accessibilityLabel("큰 목표")
                }
                .textFieldStyle(.plain)
            }
            FormRow("하루 횟수", alignment: .center) {
                Stepper("\(form.maxCountPerDay)회", value: Binding(get: { form.maxCountPerDay }, set: { form.maxCountPerDay = $0; set(form) }), in: 1...9)
                    .accessibilityLabel("하루 횟수")
            }
            FormRow("걸리는 시간", alignment: .center) {
                Stepper(
                    "\(form.minutes ?? RoutineVersion.defaultMinutes)분",
                    value: Binding(get: { form.minutes ?? RoutineVersion.defaultMinutes }, set: { form.minutes = $0; set(form) }),
                    in: RoutineVersion.minuteRange
                )
                .accessibilityLabel("순서대로 실행할 때 걸리는 시간")
            }
            FormRow("반복") {
                RepeatEditor(kind: Binding(get: { form.repeatKind }, set: { form.repeatKind = $0; set(form) }))
            }
            whenRow(Binding(get: { form.schedule }, set: { form.schedule = $0; set(form) }))
            FormRow("묶음") {
                Picker("묶음", selection: Binding(get: { form.groupID }, set: { form.groupID = $0; set(form) })) {
                    Text("없음").tag(String?.none)
                    ForEach(groups) { group in Text(group.title).tag(Optional(group.id)) }
                    // 다른 기기에서 지운 묶음도 고른 채로 보이게 한다.
                    if let id = form.groupID, !groups.contains(where: { $0.id == id }) {
                        Text("지운 묶음").tag(Optional(id))
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            if !modes.isEmpty || !form.modeIDs.isEmpty {
                FormRow("모드") {
                    ModePicker(modeIDs: Binding(get: { form.modeIDs }, set: { form.modeIDs = $0; set(form) }), modes: modes)
                }
            }
            Text("고친 내용은 내일부터 적용됩니다. 오늘까지의 기록은 그대로입니다.")
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textTertiary)
                .padding(.vertical, Theme.Space.s3)
        }
    }

    // MARK: 공통

    private func titleRow(_ title: Binding<String>) -> some View {
        FormRow("이름") {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                TextField("", text: title)
                    .textFieldStyle(.plain)
                    .font(Theme.font(.rowTitle))
                    .accessibilityLabel("이름")
                if titleMissing {
                    Text("이름을 입력하세요")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.statusMissed)
                }
            }
        }
    }

    private func whenRow(_ schedule: Binding<Schedule>) -> some View {
        FormRow("언제") {
            ScheduleEditor(schedule: schedule)
        }
    }
}

/// 습관이 나올 모드. "모든 모드"를 고르거나 기본과 각 모드를 골라 담는다. 하나도 안 고르면 모든 모드가 된다.
struct ModePicker: View {
    @Binding var modeIDs: Set<String>
    let modes: [Mode]

    var body: some View {
        FlowLayout(spacing: Theme.Space.s2) {
            Chip(title: "모든 모드", isOn: modeIDs.isEmpty) { modeIDs = [] }
            chip(Mode.defaultID, "기본")
            ForEach(modes) { mode in chip(mode.id, mode.name) }
            // 지운 모드도 고른 채로 보여서 뺄 수 있게 한다.
            ForEach(modeIDs.filter { id in id != Mode.defaultID && !modes.contains { $0.id == id } }.sorted(), id: \.self) { id in
                chip(id, "지운 모드")
            }
        }
    }

    private func chip(_ id: String, _ title: String) -> some View {
        Chip(title: title, isOn: modeIDs.contains(id)) {
            if modeIDs.contains(id) { modeIDs.remove(id) } else { modeIDs.insert(id) }
        }
    }
}

/// 폼의 한 줄: 왼쪽 이름표, 오른쪽 값.
struct FormRow<Content: View>: View {
    let label: String
    let alignment: VerticalAlignment
    @ViewBuilder let content: Content

    init(_ label: String, alignment: VerticalAlignment = .firstTextBaseline, @ViewBuilder content: () -> Content) {
        self.label = label
        self.alignment = alignment
        self.content = content()
    }

    var body: some View {
        HStack(alignment: alignment, spacing: Theme.Space.s3) {
            Text(label)
                .foregroundStyle(Theme.Colors.textTertiary)
                .frame(width: Theme.Size.widthFormLabel, alignment: .leading)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Theme.Space.s3)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border)
        }
    }
}

/// 시간대 칩과 정확한 시각. 시각을 켜면 시간대는 시각에서 정해진다.
struct ScheduleEditor: View {
    @Binding var schedule: Schedule

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s2) {
                ForEach(TimeBand.allCases, id: \.self) { band in
                    Chip(title: Period(.band(band)).title, isOn: schedule.band == band) { schedule = .band(band) }
                }
                Chip(title: "안 정함", isOn: schedule == .none) { schedule = .none }
            }
            Toggle("정확한 시각", isOn: Binding(
                get: { if case .time = schedule { true } else { false } },
                set: { on in schedule = on ? .time(Self.defaultTime(for: schedule.band)) : (schedule.band.map(Schedule.band) ?? .none) }
            ))
            .toggleStyle(.switch)
            if case .time(let time) = schedule {
                DatePicker("시각", selection: Binding(
                    get: { Self.date(from: time) },
                    set: { schedule = .time(Self.wallTime(from: $0)) }
                ), displayedComponents: .hourAndMinute)
                .labelsHidden()
            }
        }
    }

    private static func defaultTime(for band: TimeBand?) -> WallTime {
        switch band {
        case .morning, nil: WallTime(hour: 8, minute: 0)!
        case .day: WallTime(hour: 13, minute: 0)!
        case .evening: WallTime(hour: 20, minute: 0)!
        }
    }

    private static func date(from time: WallTime) -> Date {
        Calendar.current.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: Date()) ?? Date()
    }

    private static func wallTime(from date: Date) -> WallTime {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return WallTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0) ?? WallTime(hour: 0, minute: 0)!
    }
}

/// 마감일. 끄면 날짜 없는 일이 된다.
struct DueDayPicker: View {
    @Binding var day: LogicalDay?

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Toggle("마감 있음", isOn: Binding(
                get: { day != nil },
                set: { on in day = on ? LogicalDay(date: Date(), timeZone: .current) : nil }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .accessibilityLabel("마감 있음")
            if let current = day {
                DatePicker("마감", selection: Binding(
                    get: { Self.date(from: current) },
                    set: { day = Self.day(from: $0) }
                ), displayedComponents: .date)
                .labelsHidden()
            } else {
                Text("날짜 없음").foregroundStyle(Theme.Colors.textTertiary)
            }
        }
    }

    /// 고른 날의 연·월·일만 쓴다. 날짜 고르기는 시각과 상관없이 달력의 그날이다.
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

/// 반복 방식: 매일, 요일 지정, 주 n회. 폼이 다루지 않는 규칙은 그대로 둔다.
struct RepeatEditor: View {
    @Binding var kind: RoutineForm.Repeat
    private static let order: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
    private static let names = ["월", "화", "수", "목", "금", "토", "일"]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s2) {
                Chip(title: "매일", isOn: kind == .daily) { kind = .daily }
                Chip(title: "요일 지정", isOn: isWeekdays) { if !isWeekdays { kind = .weekdays(Set(Self.order)) } }
                Chip(title: "주 n회", isOn: isWeekly) { if !isWeekly { kind = .timesPerWeek(3) } }
            }
            switch kind {
            case .weekdays(let days):
                HStack(spacing: Theme.Space.s1) {
                    ForEach(Array(Self.order.enumerated()), id: \.offset) { index, weekday in
                        let isOn = days.contains(weekday)
                        Button {
                            var next = days
                            if isOn { next.remove(weekday) } else { next.insert(weekday) }
                            if !next.isEmpty { kind = .weekdays(next) }
                        } label: {
                            Text(Self.names[index])
                                .font(Theme.font(.body, isOn ? .semibold : .regular))
                                .foregroundStyle(isOn ? Theme.Colors.onAccent : Theme.Colors.textSecondary)
                                .frame(width: Theme.Size.chip, height: Theme.Size.chip)
                                .background(Circle().fill(isOn ? Theme.Colors.accent : .clear))
                                .overlay(Circle().strokeBorder(isOn ? Theme.Colors.accent : Theme.Colors.border, lineWidth: Theme.Line.border))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(Self.names[index])요일")
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            case .timesPerWeek(let count):
                Stepper("주 \(count)회", value: Binding(get: { count }, set: { kind = .timesPerWeek($0) }), in: 1...6)
            case .keep:
                Text("지금 반복 규칙을 그대로 둡니다")
                    .foregroundStyle(Theme.Colors.textTertiary)
            case .daily:
                EmptyView()
            }
        }
    }

    private var isWeekdays: Bool { if case .weekdays = kind { true } else { false } }
    private var isWeekly: Bool { if case .timesPerWeek = kind { true } else { false } }
}
