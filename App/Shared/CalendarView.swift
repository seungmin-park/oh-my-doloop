import DoloopCore
import SwiftUI

/// 캘린더. Mac은 시간 안 정한 일 칸과 주 시간표(또는 월 달력)를, iPhone은 하루 시간표와 아래 막대를 보여 준다.
/// 할 일은 끌어 놓거나, 고른 뒤 빈 칸을 눌러 놓는다. 빈 칸을 위아래로 끌면 고정 일정을 그린다.
struct CalendarView: View {
    @Bindable var model: TodayModel
    var isCompact = false
    /// 할 일 블록을 눌렀을 때.
    var onOpenTask: (String) -> Void = { _ in }
    @State private var picked: String?
    @State private var editing: TimeBlockEditing?
    @State private var showingPool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let over = overDay { banner(over) }
            if model.calendarIsMonth {
                ScrollView { monthGrid.padding(.bottom, Theme.Space.s4) }
            } else if isCompact {
                phoneDay
            } else {
                HStack(alignment: .top, spacing: Theme.Space.s4) {
                    ScrollView { pool.frame(width: Theme.Size.widthCalendarPool) }
                    ScrollView { weekGrid }
                }
            }
        }
        .padding(.horizontal, isCompact ? Theme.Space.s4 : Theme.Space.s5)
        .padding(.top, isCompact ? Theme.Space.s2 : Theme.Space.s4)
        .background(Theme.Colors.bgPane)
        #if os(iOS)
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Group {
                    Button("이전", systemImage: "chevron.left") { move(-1) }
                    Button("오늘") { model.showCalendar(focus: model.today) }
                    Button("다음", systemImage: "chevron.right") { move(1) }
                }
                .tint(Theme.Colors.textPrimary)
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button("고정 일정", systemImage: "plus", action: addFixed).tint(Theme.Colors.textPrimary)
            }
        }
        #endif
        .sheet(item: $editing) { item in
            TimeBlockFormView(
                editing: item,
                onSave: { draft in
                    if let block = item.block { model.updateTimeBlock(block, draft) } else { model.createTimeBlock(draft) }
                    editing = nil
                },
                onDelete: { block in model.deleteTimeBlock(block); editing = nil },
                onCancel: { editing = nil }
            )
            #if os(macOS)
            .frame(width: Theme.Size.widthForm)
            #else
            .presentationDetents([.medium, .large])
            #endif
        }
        .sheet(isPresented: $showingPool) { phonePoolSheet }
    }

    /// 넘친 날 알림은 주 보기에서는 그 주의, iPhone 하루 보기에서는 그날의 것만 보인다.
    private var overDay: CalendarDay? {
        if model.calendarIsMonth { return nil }
        if isCompact { return model.calendarDay(model.calendarFocus).flatMap { $0.isOver && $0.day >= model.today ? $0 : nil } }
        return model.firstOverDay
    }

    // MARK: 머리

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            if !isCompact {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
                    Text(title)
                        .font(Theme.font(.largeTitle, .semibold))
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    navigation
                }
            }
            HStack(spacing: Theme.Space.s3) {
                Picker("보기", selection: Binding(get: { model.calendarIsMonth }, set: { model.showCalendar(month: $0) })) {
                    Text(isCompact ? "하루" : "주").tag(false)
                    Text("월").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                if !isCompact {
                    Button("고정 일정", systemImage: "plus", action: addFixed)
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.Colors.accent)
                    Spacer(minLength: 0)
                    legend("루틴", Theme.Colors.accentSoft)
                    legend("할 일", Theme.Colors.bgRaised)
                    legend("고정 일정", Theme.Colors.bgWindow)
                    Text("날짜 아래: 담은 시간/빈 시간(시간)")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
        }
        .padding(.bottom, Theme.Space.s3)
    }

    private func addFixed() {
        editing = TimeBlockEditing(block: nil, day: model.calendarFocus, start: WallTime(hour: 9, minute: 0)!, minutes: 60)
    }

    #if os(iOS)
    /// iPhone 하루 보기의 제목 아래 글.
    private var subtitle: String {
        guard !model.calendarIsMonth, let day = model.calendarDay(model.calendarFocus) else { return "" }
        return "담은 일 \(DurationText.text(day.loadMinutes)), 빈 시간 \(DurationText.text(day.freeMinutes))"
    }
    #endif

    private var title: String {
        let range = model.calendarRange
        if model.calendarIsMonth { return "\(String(range.lowerBound.year))년 \(range.lowerBound.month)월" }
        if isCompact { return DayText.long(model.calendarFocus) }
        let end = range.upperBound
        let endText = end.month == range.lowerBound.month ? "\(end.day)일" : DayText.short(end)
        return "\(DayText.short(range.lowerBound)) – \(endText)"
    }

    private var navigation: some View {
        HStack(spacing: Theme.Space.s2) {
            Button { move(-1) } label: {
                Image(systemName: "chevron.left").frame(minWidth: Theme.Size.chip, minHeight: Theme.Size.chip)
            }
            .accessibilityLabel(isCompact ? "이전" : "지난주")
            Button("오늘") { model.showCalendar(focus: model.today) }
            Button { move(1) } label: {
                Image(systemName: "chevron.right").frame(minWidth: Theme.Size.chip, minHeight: Theme.Size.chip)
            }
            .accessibilityLabel(isCompact ? "다음" : "다음 주")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.Colors.textSecondary)
    }

    private func move(_ direction: Int) {
        let focus = model.calendarFocus
        if model.calendarIsMonth {
            model.showCalendar(focus: direction > 0 ? MonthMath.nextMonth(focus) : MonthMath.previousMonth(focus))
        } else {
            model.showCalendar(focus: focus.adding(days: direction * (isCompact ? 1 : 7)))
        }
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: Theme.Space.s1) {
            RoundedRectangle(cornerRadius: Theme.Radius.control)
                .fill(color)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.Colors.border, lineWidth: Theme.Line.border))
                .frame(width: Theme.Space.s2, height: Theme.Space.s2)
            Text(title)
        }
        .font(Theme.font(.caption))
        .foregroundStyle(Theme.Colors.textTertiary)
    }

    private func banner(_ day: CalendarDay) -> some View {
        let label = isCompact ? "" : "\(DayText.long(day.day))은 "
        return HStack(spacing: Theme.Space.s3) {
            Text("\(label)담은 일이 빈 시간보다 \(DurationText.text(day.loadMinutes - day.freeMinutes)) 많습니다.")
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("가장 가벼운 일을 다음 날로") { model.relieve(day.day) }
                .buttonStyle(.plain)
                .font(Theme.font(.body, .semibold))
                .foregroundStyle(Theme.Colors.accent)
        }
        .padding(Theme.Space.s3)
        .background(Theme.Colors.bgWindow, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .overlay(alignment: .leading) {
            Rectangle().fill(Theme.Colors.statusMissed).frame(width: Theme.Line.focusRing)
        }
        .padding(.bottom, Theme.Space.s3)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    // MARK: 시간 안 정한 일

    private var pool: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            Text("시간 안 정한 일")
                .font(Theme.font(.body, .semibold))
                .foregroundStyle(Theme.Colors.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Text("끌어서 놓거나, 고른 뒤 빈 칸을 누르세요.")
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textTertiary)
                .padding(.bottom, Theme.Space.s2)
            poolItems { item in
                picked = picked == item.id ? nil : item.id
            }
        }
    }

    /// 무게로 묶어 무거운 일부터 보여 준다.
    @ViewBuilder private func poolItems(onPick: @escaping (CalendarPoolItem) -> Void) -> some View {
        if model.calendarPool.isEmpty {
            Text("모든 일에 시간을 정했습니다.")
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textTertiary)
        }
        ForEach([TaskWeight.heavy, .light], id: \.self) { weight in
            let items = model.calendarPool.filter { $0.task.weight == weight }
            if !items.isEmpty {
                Text(weight == .heavy ? "무거움, 1시간" : "가벼움, 30분")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .padding(.top, Theme.Space.s2)
                ForEach(items) { item in
                    Button { onPick(item) } label: { poolRow(item) }
                        .buttonStyle(.plain)
                        .draggable(TaskDrag.text(item.id))
                        .accessibilityAddTraits(picked == item.id ? .isSelected : [])
                }
            }
        }
    }

    private func poolRow(_ item: CalendarPoolItem) -> some View {
        HStack(spacing: Theme.Space.s2) {
            WeightDot(weight: item.task.weight)
            Text(item.task.title)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let due = item.task.dueDay {
                Text(DayText.weekday(due))
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .font(Theme.font(.body, picked == item.id ? .semibold : .regular))
        .padding(.horizontal, Theme.Space.s2)
        .frame(minHeight: isCompact ? Theme.Size.rowList : Theme.Size.rowSidebar)
        .background(picked == item.id ? Theme.Colors.accentSoft : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .contentShape(Rectangle())
    }

    // MARK: 주 시간표

    private var weekGrid: some View {
        let days = model.calendarDays
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: Theme.Size.widthCalendarGutter)
                ForEach(days, id: \.day) { day in head(day).frame(maxWidth: .infinity) }
            }
            HStack(alignment: .top, spacing: 0) {
                CalendarGutter(slot: Theme.Size.calendarSlot)
                ForEach(days, id: \.day) { day in column(day, slot: Theme.Size.calendarSlot) }
            }
            .overlay(alignment: .top) { Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border) }
        }
        .padding(.bottom, Theme.Space.s4)
    }

    private func head(_ day: CalendarDay) -> some View {
        let isToday = day.day == model.today
        return VStack(spacing: 0) {
            Text(DayText.weekday(day.day))
            Text("\(day.day.day)")
                .font(Theme.font(.body, isToday ? .semibold : .regular))
                .foregroundStyle(isToday ? Theme.Colors.onAccent : Theme.Colors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: Theme.Size.day, height: Theme.Size.day)
                .background(Circle().fill(isToday ? Theme.Colors.accent : .clear))
            Text("\(DurationText.hours(day.loadMinutes))/\(DurationText.hours(day.freeMinutes))")
                .font(Theme.font(.caption, day.isOver ? .semibold : .regular))
                .lineLimit(1)
                .foregroundStyle(day.isOver ? Theme.Colors.statusMissed : Theme.Colors.textTertiary)
        }
        .font(Theme.font(.caption))
        .foregroundStyle(Theme.Colors.textTertiary)
        .padding(.bottom, Theme.Space.s1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(DayText.long(day.day)), 담은 일 \(DurationText.text(day.loadMinutes)), 빈 시간 \(DurationText.text(day.freeMinutes))\(day.isOver ? ", 넘침" : "")")
    }

    private func column(_ day: CalendarDay, slot: CGFloat) -> some View {
        CalendarColumn(
            day: day,
            slot: slot,
            nowMinute: day.day == model.today ? minuteOfDay(model.now) : nil,
            onDrop: { taskID, time in model.place(taskID: taskID, on: day.day, at: time); picked = nil },
            onTap: { time in
                guard let picked else { return }
                model.place(taskID: picked, on: day.day, at: time)
                self.picked = nil
            },
            onDraw: { start, minutes in
                editing = TimeBlockEditing(block: nil, day: day.day, start: start, minutes: minutes)
            },
            onOpenFixed: { block in
                editing = TimeBlockEditing(block: block, day: block.day, start: block.start, minutes: block.minutes)
            },
            onOpenTask: onOpenTask,
            onUnplace: { model.unplace(taskID: $0) }
        )
    }

    private func minuteOfDay(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    // MARK: 월 달력

    private var monthGrid: some View {
        let first = MonthMath.first(of: model.calendarFocus)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.s1), count: 7), spacing: Theme.Space.s1) {
            ForEach(["월", "화", "수", "목", "금", "토", "일"], id: \.self) { name in
                Text(name)
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .accessibilityHidden(true)
            }
            ForEach(0..<(first.weekday.rawValue - 1), id: \.self) { _ in Color.clear }
            ForEach(model.calendarDays, id: \.day) { day in monthCell(day) }
        }
    }

    private func monthCell(_ day: CalendarDay) -> some View {
        let isToday = day.day == model.today
        return Button {
            model.showCalendar(focus: day.day, month: false)
        } label: {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text("\(day.day.day)")
                    .font(Theme.font(.body, isToday ? .semibold : .regular))
                    .foregroundStyle(isToday ? Theme.Colors.accent : Theme.Colors.textPrimary)
                if !isCompact {
                    ForEach(day.blocks.prefix(2).map(\.title) + day.unplaced.prefix(max(0, 2 - day.blocks.count)).map(\.task.title), id: \.self) { title in
                        Text(title).lineLimit(1)
                    }
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textSecondary)
                }
                Spacer(minLength: 0)
                Text("\(DurationText.hours(day.loadMinutes))/\(DurationText.hours(day.freeMinutes))")
                    .font(Theme.font(.caption, day.isOver ? .semibold : .regular))
                    .foregroundStyle(day.isOver ? Theme.Colors.statusMissed : Theme.Colors.textTertiary)
            }
            .padding(Theme.Space.s1)
            .frame(maxWidth: .infinity, minHeight: isCompact ? Theme.Size.rowListTwoLine : Theme.Size.rowListTwoLine * 1.5, alignment: .topLeading)
            .background(isToday ? Theme.Colors.accentSoft : Theme.Colors.bgWindow, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(DayText.long(day.day)), 담은 일 \(DurationText.text(day.loadMinutes)), 빈 시간 \(DurationText.text(day.freeMinutes))\(day.isOver ? ", 넘침" : "")")
    }

    // MARK: iPhone 하루

    private var phoneDay: some View {
        VStack(spacing: 0) {
            phoneStrip
            ScrollView {
                if let day = model.calendarDay(model.calendarFocus) {
                    HStack(alignment: .top, spacing: 0) {
                        CalendarGutter(slot: Theme.Size.calendarSlotPhone)
                        column(day, slot: Theme.Size.calendarSlotPhone)
                    }
                    .padding(.vertical, Theme.Space.s2)
                }
            }
            phoneBar
        }
    }

    private var phoneStrip: some View {
        let start = model.calendarFocus.weekStart
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { offset in
                let date = start.adding(days: offset)
                let over = model.calendarDay(date)?.isOver ?? false
                Button { model.showCalendar(focus: date) } label: {
                    VStack(spacing: Theme.Space.s1) {
                        Text(DayText.weekday(date))
                            .font(Theme.font(.caption))
                            .foregroundStyle(Theme.Colors.textTertiary)
                        Text("\(date.day)")
                            .font(Theme.font(.body, date == model.calendarFocus ? .semibold : .regular))
                            .foregroundStyle(date == model.today ? Theme.Colors.onAccent : Theme.Colors.textPrimary)
                            .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: Theme.Size.day, height: Theme.Size.day)
                            .background(Circle().fill(date == model.today ? Theme.Colors.accent : date == model.calendarFocus ? Theme.Colors.accentSoft : .clear))
                        LightDot(light: over ? .red : .empty)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(DayText.long(date) + (over ? ", 일이 넘침" : ""))
                .accessibilityAddTraits(date == model.calendarFocus ? .isSelected : [])
            }
        }
        .padding(.bottom, Theme.Space.s2)
    }

    @ViewBuilder private var phoneBar: some View {
        HStack(spacing: Theme.Space.s3) {
            if let picked, let item = model.calendarPool.first(where: { $0.id == picked }) {
                Text("\(item.task.title): 놓을 빈 칸을 누르세요")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("취소") { self.picked = nil }
                    .foregroundStyle(Theme.Colors.accent)
            } else {
                Button("시간 안 정한 일 \(model.calendarPool.count)개") { showingPool = true }
                    .font(Theme.font(.body, .semibold))
                    .foregroundStyle(Theme.Colors.accent)
                    .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.plain)
        .frame(minHeight: Theme.Size.touch)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border) }
    }

    private var phonePoolSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Text("시간 안 정한 일").font(Theme.font(.popoverTitle, .semibold))
                Spacer()
                Button("닫기") { showingPool = false }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.Colors.accent)
            }
            .padding(.vertical, Theme.Space.s4)
            Text("고른 뒤 시간표의 빈 칸을 누르세요.")
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textTertiary)
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    poolItems { item in
                        picked = item.id
                        showingPool = false
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Space.s4)
        .background(Theme.Colors.bgRaised)
        .presentationDetents([.medium, .large])
    }
}

/// 왼쪽 시각 눈금. 두 시간마다 적는다.
struct CalendarGutter: View {
    let slot: CGFloat

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ForEach(Array(stride(from: CalendarWindow.startHour, to: CalendarWindow.endHour, by: 2)), id: \.self) { hour in
                Text(String(format: "%02d", hour))
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .padding(.trailing, Theme.Space.s1)
                    .offset(y: CGFloat(hour - CalendarWindow.startHour) * 2 * slot)
            }
        }
        .frame(width: Theme.Size.widthCalendarGutter, height: slot * CGFloat(CalendarWindow.slotCount), alignment: .topTrailing)
        .accessibilityHidden(true)
    }
}

/// 하루 시간표 한 줄. 블록을 그리고, 끌어 놓기·누르기·끌어 그리기를 받는다.
struct CalendarColumn: View {
    let day: CalendarDay
    let slot: CGFloat
    let nowMinute: Int?
    let onDrop: (String, WallTime) -> Void
    let onTap: (WallTime) -> Void
    let onDraw: (WallTime, Int) -> Void
    let onOpenFixed: (TimeBlock) -> Void
    let onOpenTask: (String) -> Void
    let onUnplace: (String) -> Void
    @State private var drawing: (start: Int, end: Int)?

    private var height: CGFloat { slot * CGFloat(CalendarWindow.slotCount) }

    var body: some View {
        ZStack(alignment: .top) {
            background
            if let drawing {
                RoundedRectangle(cornerRadius: Theme.Radius.control)
                    .fill(Theme.Colors.accentSoft)
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.Colors.accent, lineWidth: Theme.Line.border))
                    .frame(height: y(drawing.end) - y(drawing.start))
                    .offset(y: y(drawing.start))
                    .allowsHitTesting(false)
            }
            ForEach(Array(day.blocks.enumerated()), id: \.offset) { _, block in
                if block.end > CalendarWindow.startMinute, block.start < CalendarWindow.endMinute {
                    blockView(block)
                }
            }
            if let nowMinute, (CalendarWindow.startMinute..<CalendarWindow.endMinute).contains(nowMinute) {
                Rectangle()
                    .fill(Theme.Colors.accent)
                    .frame(height: Theme.Size.widthSpine)
                    .offset(y: y(nowMinute))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height, alignment: .top)
        .clipped()
        .overlay(alignment: .leading) { Rectangle().fill(Theme.Colors.border).frame(width: Theme.Line.border) }
        .dropDestination(for: String.self) { items, location in
            guard let id = items.compactMap(TaskDrag.taskID).first else { return false }
            onDrop(id, time(at: location.y))
            return true
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(DayText.long(day.day)) 시간표")
    }

    /// 두 시간마다 선을 긋는다. 빈 곳을 누르면 고른 일을 놓고, 위아래로 끌면 고정 일정을 그린다.
    private var background: some View {
        VStack(spacing: 0) {
            ForEach(0..<(CalendarWindow.slotCount / 4), id: \.self) { _ in
                Color.clear
                    .frame(height: slot * 4)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border) }
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard abs(value.translation.height) > slot / 2 else { return }
                    let a = minute(at: value.startLocation.y)
                    let b = minute(at: value.location.y)
                    drawing = (min(a, b), max(a, b) + CalendarWindow.slotMinutes)
                }
                .onEnded { value in
                    if let drawing {
                        onDraw(wallTime(drawing.start), drawing.end - drawing.start)
                    } else {
                        onTap(time(at: value.location.y))
                    }
                    drawing = nil
                }
        )
    }

    @ViewBuilder private func blockView(_ block: CalendarBlock) -> some View {
        switch block.kind {
        case .fixed(let fixed):
            shaped(block, fill: Theme.Colors.bgWindow, stroke: nil, text: Theme.Colors.textTertiary)
                .onTapGesture { onOpenFixed(fixed) }
                .accessibilityLabel("\(fixed.title), 고정 일정, \(fixed.start)부터 \(DurationText.text(fixed.minutes))")
                .accessibilityAddTraits(.isButton)
        case .routine(let occurrence):
            shaped(block, fill: Theme.Colors.accentSoft, stroke: nil, text: Theme.Colors.textPrimary)
                .allowsHitTesting(false)
                .accessibilityLabel("\(occurrence.version.title), 루틴")
        case .task(let occurrence):
            shaped(block, fill: Theme.Colors.bgRaised, stroke: Theme.Colors.borderStrong, text: occurrence.isCompleted ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
                .onTapGesture { onOpenTask(occurrence.task.id) }
                .draggable(TaskDrag.text(occurrence.task.id))
                .contextMenu {
                    Button("열기") { onOpenTask(occurrence.task.id) }
                    Button("시간 안 정한 일로") { onUnplace(occurrence.task.id) }
                }
                .accessibilityLabel("\(occurrence.task.title), 할 일, \(wallTime(block.start))")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: "시간 안 정한 일로") { onUnplace(occurrence.task.id) }
        }
    }

    /// 블록 모양: 시간표 범위로 자른 높이에 이름을 위 왼쪽에 적는다.
    private func shaped(_ block: CalendarBlock, fill: Color, stroke: Color?, text: Color) -> some View {
        let top = max(block.start, CalendarWindow.startMinute)
        let bottom = min(block.end, CalendarWindow.endMinute)
        let height = max(y(bottom) - y(top) - Theme.Line.border, Theme.Line.border)
        return Text(block.title)
            .font(Theme.font(.caption))
            .foregroundStyle(text)
            .lineLimit(height > slot * 2 ? 2 : 1)
            .padding(.horizontal, Theme.Space.s1)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: height, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(fill))
            .overlay {
                if let stroke {
                    RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(stroke, lineWidth: Theme.Line.border)
                }
            }
            .contentShape(Rectangle())
            .padding(.horizontal, Theme.Line.border)
            .offset(y: y(top))
    }

    private func y(_ minute: Int) -> CGFloat {
        CGFloat(minute - CalendarWindow.startMinute) / CGFloat(CalendarWindow.slotMinutes) * slot
    }

    /// 칸에 맞춰 내린 분. 시간표 밖으로 나가지 않는다.
    private func minute(at y: CGFloat) -> Int {
        let index = min(max(Int((y / slot).rounded(.down)), 0), CalendarWindow.slotCount - 1)
        return CalendarWindow.startMinute + index * CalendarWindow.slotMinutes
    }

    private func time(at y: CGFloat) -> WallTime {
        wallTime(minute(at: y))
    }

    private func wallTime(_ minute: Int) -> WallTime {
        WallTime(hour: minute / 60 % 24, minute: minute % 60)!
    }
}

/// 고정 일정 폼에 넘기는 값. 새로 만들 때는 `block`이 없다.
struct TimeBlockEditing: Identifiable {
    let id = UUID()
    let block: TimeBlock?
    let day: LogicalDay
    let start: WallTime
    let minutes: Int
}

/// 고정 일정 만들기·고치기: 이름, 날짜, 시작, 길이, 반복.
struct TimeBlockFormView: View {
    let editing: TimeBlockEditing
    let onSave: (TimeBlockDraft) -> Void
    let onDelete: (TimeBlock) -> Void
    let onCancel: () -> Void

    enum Repeat: Hashable { case none, daily, workdays, weekdays }

    @State private var title = ""
    @State private var date = Date()
    @State private var start = Date()
    @State private var minutes = 60
    @State private var repeatKind: Repeat = .none
    @State private var weekdays: Set<Weekday> = []
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("취소", action: onCancel).keyboardShortcut(.cancelAction)
                Spacer()
                Text(editing.block == nil ? "고정 일정" : "고정 일정 고치기").font(Theme.font(.popoverTitle, .semibold))
                Spacer()
                Button("저장", action: save).keyboardShortcut(.defaultAction).font(Theme.font(.body, .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.Colors.accent)
            .padding(Theme.Space.s4)
            Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    FormRow("이름") {
                        VStack(alignment: .leading, spacing: Theme.Space.s1) {
                            TextField("", text: $title, prompt: Text("예: 회사, 저녁 약속"))
                                .textFieldStyle(.plain)
                                .accessibilityLabel("이름")
                            if failed {
                                Text("이름을 입력하세요")
                                    .font(Theme.font(.caption))
                                    .foregroundStyle(Theme.Colors.statusMissed)
                            }
                        }
                    }
                    FormRow(repeatKind == .none ? "날짜" : "시작일") {
                        DatePicker("날짜", selection: $date, displayedComponents: .date).labelsHidden()
                    }
                    FormRow("시작") {
                        DatePicker("시작", selection: $start, displayedComponents: .hourAndMinute).labelsHidden()
                    }
                    FormRow("길이") {
                        Stepper(DurationText.text(minutes), value: $minutes, in: 30...(16 * 60), step: 30)
                    }
                    FormRow("반복") {
                        VStack(alignment: .leading, spacing: Theme.Space.s2) {
                            HStack(spacing: Theme.Space.s2) {
                                Chip(title: "없음", isOn: repeatKind == .none) { repeatKind = .none }
                                Chip(title: "매일", isOn: repeatKind == .daily) { repeatKind = .daily }
                                Chip(title: "근무일", isOn: repeatKind == .workdays) { repeatKind = .workdays }
                                Chip(title: "요일 지정", isOn: repeatKind == .weekdays) {
                                    repeatKind = .weekdays
                                    if weekdays.isEmpty { weekdays = [Self.day(from: date)?.weekday ?? .monday] }
                                }
                            }
                            if repeatKind == .weekdays {
                                WeekdayPicker(selection: $weekdays, label: "요일")
                            }
                        }
                    }
                    Text("고정 일정 시간은 캘린더의 빈 시간에서 뺍니다.")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .padding(.vertical, Theme.Space.s3)
                    if let block = editing.block {
                        Button("휴지통으로", role: .destructive) { onDelete(block) }
                            .buttonStyle(.plain)
                            .foregroundStyle(Theme.Colors.statusMissed)
                    }
                }
                .padding(.horizontal, Theme.Space.s4)
            }
        }
        .background(Theme.Colors.bgRaised)
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
        .onAppear(perform: load)
    }

    private func load() {
        let block = editing.block
        title = block?.title ?? ""
        date = Self.date(from: editing.day)
        start = Calendar.current.date(bySettingHour: editing.start.hour, minute: editing.start.minute, second: 0, of: Date()) ?? Date()
        minutes = max(30, editing.minutes)
        switch block?.repeatRule?.cadence {
        case .everyDays(1)?: repeatKind = .daily
        case .workdays?: repeatKind = .workdays
        case .everyWeeks(1, let days)?: repeatKind = .weekdays; weekdays = days
        default: repeatKind = .none
        }
    }

    private func save() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        failed = name.isEmpty
        guard !failed, let day = Self.day(from: date) else { return }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: start)
        guard let time = WallTime(hour: parts.hour ?? 9, minute: parts.minute ?? 0) else { return }
        let rule: RepeatRule?
        switch repeatKind {
        case .none: rule = nil
        case .daily: rule = try? RepeatRule(.everyDays(1))
        case .workdays: rule = try? RepeatRule(.workdays)
        case .weekdays: rule = weekdays.isEmpty ? nil : try? RepeatRule(.everyWeeks(1, on: weekdays))
        }
        onSave(TimeBlockDraft(title: name, day: day, start: time, minutes: minutes, repeatRule: rule))
    }

    private static func day(from date: Date) -> LogicalDay? {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return LogicalDay(year: year, month: month, day: day)
    }

    private static func date(from day: LogicalDay) -> Date {
        Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? Date()
    }
}
