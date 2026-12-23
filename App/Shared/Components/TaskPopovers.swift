import DoloopCore
import SwiftUI

// MARK: 날짜

/// 날짜와 시간 팝오버. 빠른 날짜, 달력, 시간대·시각을 고르고 저장한다.
struct DuePopover: View {
    let today: LogicalDay
    @State var day: LogicalDay?
    @State var schedule: Schedule
    let onSave: (LogicalDay?, Schedule) -> Void
    let onCancel: () -> Void

    var body: some View {
        PopoverFrame(title: "날짜 정하기", onSave: { onSave(day, schedule) }, onCancel: onCancel) {
            HStack(spacing: Theme.Space.s2) {
                Chip(title: "오늘", isOn: day == today) { day = today }
                Chip(title: "내일", isOn: day == today.adding(days: 1)) { day = today.adding(days: 1) }
                Chip(title: "다음 주", isOn: day == today.adding(days: 7)) { day = today.adding(days: 7) }
                Chip(title: "날짜 없음", isOn: day == nil) { day = nil }
            }
            DatePicker("날짜", selection: Binding(
                get: { (day ?? today).calendarDate },
                set: { day = LogicalDay(calendarDate: $0) }
            ), displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            ScheduleEditor(schedule: $schedule)
        }
    }
}

// MARK: 반복

/// 할 일 반복 폼의 값. 규칙과 폼을 오간다.
struct TaskRepeatForm: Equatable {
    enum Kind: Hashable, CaseIterable {
        case none, daily, workdays, weekly, monthly, timesPerWeek, spaced

        var title: String {
            switch self {
            case .none: "안 함"
            case .daily: "며칠마다"
            case .workdays: "근무일"
            case .weekly: "매주"
            case .monthly: "매달"
            case .timesPerWeek: "주 n회"
            case .spaced: "기억 곡선"
            }
        }
    }

    var kind: Kind = .none
    /// 며칠·몇 주·몇 달마다.
    var interval = 1
    var weekdays: Set<Weekday> = []
    var dayOfMonth = 1
    var timesPerWeek = 3
    var excluded: Set<Weekday> = []
    var fromCompletion = false
    var hasLimit = false
    var limit = 10

    init(rule: RepeatRule?, due: LogicalDay?) {
        let anchor = due ?? LogicalDay(date: Date(), timeZone: .current)
        weekdays = [anchor.weekday]
        dayOfMonth = anchor.day
        guard let rule else { return }
        excluded = rule.excludedWeekdays
        fromCompletion = rule.basis == .completion
        if let value = rule.limit {
            hasLimit = true
            limit = value
        }
        switch rule.cadence {
        case .everyDays(let n): kind = .daily; interval = n
        case .everyWeeks(let n, let days): kind = .weekly; interval = n; weekdays = days
        case .everyMonths(let n, let day): kind = .monthly; interval = n; dayOfMonth = day
        case .timesPerWeek(let n): kind = .timesPerWeek; timesPerWeek = n
        case .workdays: kind = .workdays
        case .spaced: kind = .spaced
        }
    }

    /// 끝낸 날 기준을 고를 수 있는 반복인가. 주 n회는 주마다 세고, 기억 곡선은 늘 끝낸 날 기준이다.
    var allowsCompletionBasis: Bool { kind != .timesPerWeek && kind != .spaced && kind != .none }

    func rule() throws -> RepeatRule? {
        let cadence: RepeatRule.Cadence
        switch kind {
        case .none: return nil
        case .daily: cadence = .everyDays(interval)
        case .workdays: cadence = .workdays
        case .weekly: cadence = .everyWeeks(interval, on: weekdays)
        case .monthly: cadence = .everyMonths(interval, dayOfMonth: dayOfMonth)
        case .timesPerWeek: cadence = .timesPerWeek(timesPerWeek)
        case .spaced: cadence = .spaced
        }
        return try RepeatRule(
            cadence,
            excluding: kind == .spaced ? [] : excluded,
            basis: fromCompletion && allowsCompletionBasis ? .completion : .schedule,
            limit: hasLimit ? limit : nil
        )
    }
}

/// 반복 팝오버. 반복은 마감일에서 세므로, 마감이 없으면 오늘을 마감으로 넣는다.
struct RepeatPopover: View {
    @State var form: TaskRepeatForm
    let onSave: (RepeatRule?) -> Void
    let onCancel: () -> Void
    @State private var problem: String?

    var body: some View {
        PopoverFrame(title: "반복", onSave: save, onCancel: onCancel) {
            FlowChips(items: TaskRepeatForm.Kind.allCases, title: \.title, selected: form.kind) { form.kind = $0 }
            switch form.kind {
            case .daily:
                Stepper("\(form.interval)일마다", value: $form.interval, in: 1...365)
            case .weekly:
                Stepper(form.interval == 1 ? "매주" : "\(form.interval)주마다", value: $form.interval, in: 1...52)
                WeekdayPicker(selection: $form.weekdays, label: "요일")
            case .monthly:
                Stepper(form.interval == 1 ? "매달" : "\(form.interval)달마다", value: $form.interval, in: 1...24)
                Stepper("\(form.dayOfMonth)일", value: $form.dayOfMonth, in: 1...31)
            case .timesPerWeek:
                Stepper("주 \(form.timesPerWeek)회", value: $form.timesPerWeek, in: 1...7)
            case .spaced:
                Text("끝낸 날에서 1·1·2·3·8일 뒤, 그다음부터 15일마다 다시 옵니다.")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
            case .workdays, .none:
                EmptyView()
            }
            if form.kind != .none {
                if form.allowsCompletionBasis {
                    Toggle("끝낸 날부터 세기", isOn: $form.fromCompletion)
                        .toggleStyle(.switch)
                }
                if form.kind != .spaced {
                    WeekdayPicker(selection: $form.excluded, label: "빼는 요일")
                }
                Toggle("횟수 채우면 끝내기", isOn: $form.hasLimit)
                    .toggleStyle(.switch)
                if form.hasLimit {
                    Stepper("\(form.limit)회 뒤 끝", value: $form.limit, in: 1...999)
                }
            }
            if let problem {
                Text(problem)
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.statusMissed)
            }
        }
    }

    private func save() {
        do {
            onSave(try form.rule())
        } catch {
            problem = "이 반복은 쓸 수 없습니다. 요일을 하나 이상 남기세요"
        }
    }
}

// MARK: 알림

/// 알림 팝오버. 자주 쓰는 알림을 켜고 끈다.
struct ReminderPopover: View {
    @State var rules: [ReminderRule]
    let hasTime: Bool
    let onSave: ([ReminderRule]) -> Void
    let onCancel: () -> Void

    private static let presets: [ReminderRule] = [
        .beforeStart(minutes: 0),
        .beforeStart(minutes: 10),
        .beforeStart(minutes: 30),
        .beforeStart(minutes: 60),
        .onDay(daysBefore: 0, at: WallTime(hour: 9, minute: 0)!),
        .onDay(daysBefore: 1, at: WallTime(hour: 21, minute: 0)!),
    ]

    var body: some View {
        PopoverFrame(title: "알림", onSave: { onSave(rules) }, onCancel: onCancel) {
            ForEach(Self.presets + rules.filter { !Self.presets.contains($0) }, id: \.description) { rule in
                Toggle(RepeatText.describe(rule), isOn: Binding(
                    get: { rules.contains(rule) },
                    set: { on in
                        if on { rules.append(rule) } else { rules.removeAll { $0 == rule } }
                    }
                ))
                .toggleStyle(.switch)
            }
            if !hasTime {
                Text("시간을 정하지 않은 일은 시작 시각 기준 알림이 울리지 않습니다. 시간대만 정했으면 아침 9시, 낮 12시, 저녁 6시를 씁니다.")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
    }
}

// MARK: 공통 부품

/// 팝오버의 틀: 제목, 내용, 취소·저장.
struct PopoverFrame<Content: View>: View {
    let title: String
    let onSave: () -> Void
    let onCancel: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        // 스크롤을 두면 고른 내용이 늘어도 팝오버가 처음 높이에 머물러 저장 버튼이 가려진다. 내용에 맞춰 키운다.
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            Text(title)
                .font(Theme.font(.popoverTitle, .semibold))
                .accessibilityAddTraits(.isHeader)
            content
            HStack(spacing: Theme.Space.s3) {
                Spacer()
                Button("취소", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("저장", action: onSave)
                    .keyboardShortcut(.defaultAction)
                    .font(Theme.font(.body, .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.Colors.accent)
        }
        // 칩이 한 줄로 늘어서 팝오버가 넓어지지 않게 폭을 정한다.
        .frame(width: Theme.Size.widthDetail, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(Theme.Space.s4)
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
        .tint(Theme.Colors.accent)
        .presentationCompactAdaptation(.popover)
    }
}

/// 칩을 여러 줄로 늘어놓는다.
struct FlowChips<Item: Hashable>: View {
    let items: [Item]
    let title: (Item) -> String
    let selected: Item
    let onSelect: (Item) -> Void

    init(items: [Item], title: KeyPath<Item, String>, selected: Item, onSelect: @escaping (Item) -> Void) {
        self.items = items
        self.title = { $0[keyPath: title] }
        self.selected = selected
        self.onSelect = onSelect
    }

    var body: some View {
        FlowLayout(spacing: Theme.Space.s2) {
            ForEach(items, id: \.self) { item in
                Chip(title: title(item), isOn: item == selected) { onSelect(item) }
            }
        }
    }
}

/// 요일 동그라미 일곱 개. 여러 개를 고른다.
struct WeekdayPicker: View {
    @Binding var selection: Set<Weekday>
    let label: String
    private static let order: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
    private static let names = ["월", "화", "수", "목", "금", "토", "일"]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            Text(label)
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textTertiary)
            HStack(spacing: Theme.Space.s1) {
                ForEach(Array(Self.order.enumerated()), id: \.offset) { index, weekday in
                    let isOn = selection.contains(weekday)
                    Button {
                        if isOn { selection.remove(weekday) } else { selection.insert(weekday) }
                    } label: {
                        Text(Self.names[index])
                            .font(Theme.font(.body, isOn ? .semibold : .regular))
                            .foregroundStyle(isOn ? Theme.Colors.onAccent : Theme.Colors.textSecondary)
                            .frame(width: Theme.Size.chip, height: Theme.Size.chip)
                            .background(Circle().fill(isOn ? Theme.Colors.accent : .clear))
                            .overlay(Circle().strokeBorder(isOn ? Theme.Colors.accent : Theme.Colors.border, lineWidth: Theme.Line.border))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(label) \(Self.names[index])요일")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }
}

/// 남는 폭에 맞춰 줄을 바꾸며 늘어놓는다.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews, width: width)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (indices: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = ([index], size.width, size.height)
            } else {
                current = (current.indices + [index], needed, max(current.height, size.height))
            }
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

extension LogicalDay {
    /// 그날 정오. 날짜 고르기에 넘겨도 새벽 경계와 상관없이 같은 날이 나온다.
    var calendarDate: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    /// 날짜 고르기에서 고른 달력의 그날.
    init?(calendarDate date: Date) {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        self.init(year: year, month: month, day: day)
    }
}
