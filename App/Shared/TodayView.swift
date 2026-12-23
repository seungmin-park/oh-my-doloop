import DoloopCore
import SwiftUI

/// 오늘 화면: 머리, 주간 띠, 하루 줄기, 시간 안 정한 일, 입력창. Mac의 가운데 칸과 iPhone의 오늘 탭이 같이 쓴다.
struct TodayView: View {
    @Bindable var model: TodayModel
    /// 행 본문을 눌렀을 때. Mac은 고르고, iPhone은 편집 시트를 연다.
    let onOpen: (ItemID) -> Void
    let onEdit: (ItemID) -> Void
    var isCompact = false
    /// 루틴 실행이나 하루 마감으로 간다.
    var onGo: (Place) -> Void = { _ in }
    /// iPhone의 더 보기 메뉴에서 동기화 설정을 연다.
    var onSync: () -> Void = {}
    var syncStatus = SyncController.Status.notSetUp
    @State private var adding = false
    @State private var showingSettings = false
    @State private var showingMonth = false
    @State private var month: LogicalDay?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                if isCompact { TodaySky(model: model) }
                VStack(alignment: .leading, spacing: 0) {
                    header
                    OverdueSection(model: model, onOpen: onOpen, onEdit: onEdit, isCompact: isCompact)
                    DayFlow(model: model, onOpen: onOpen, onEdit: onEdit, isCompact: isCompact)
                        .padding(.top, isCompact ? 0 : Theme.Space.s3)
                    later
                }
                .padding(.horizontal, isCompact ? Theme.Space.s4 : Theme.Space.s5)
                .padding(.vertical, isCompact ? Theme.Space.s5 : Theme.Space.s4)
                // 판이 하늘 위로 올라와 겹친다.
                .background(Theme.Colors.bgPane, in: UnevenRoundedRectangle(topLeadingRadius: isCompact ? Theme.Radius.sheet : 0, topTrailingRadius: isCompact ? Theme.Radius.sheet : 0))
                .padding(.top, isCompact ? -Theme.Radius.sheet : 0)
            }
            .ignoresSafeArea(edges: isCompact ? .top : [])
            if !isCompact {
                QuickAddField { model.add($0) }
                    .padding(.horizontal, Theme.Space.s5)
            }
        }
        .background(Theme.Colors.bgPane)
        .modifier(phoneBar)
        .sheet(isPresented: $showingSettings) {
            RoutineSettingsView(model: model) { showingSettings = false }
                #if os(macOS)
                .frame(width: Theme.Size.widthForm)
                .frame(minHeight: Theme.Size.heightWindowMin)
                #else
                .presentationDetents([.large])
                #endif
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: Theme.Space.s3) {
            if !isCompact {
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.isToday ? "오늘" : DayText.short(model.day))
                        .font(Theme.font(.largeTitle, .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("\(DayText.long(model.day)), 루틴 \(model.routineCount)개 중 \(model.routineDoneCount)개 달성")
                        .font(Theme.font(.body))
                        .foregroundStyle(Theme.Colors.textSecondary)
                    HStack(spacing: Theme.Space.s3) {
                        modeMenu
                        monthButton
                        if model.isToday {
                            shortcut(model.runs.run == nil ? "순서대로" : "실행 중", "play.circle") { onGo(.run) }
                            shortcut("마감", model.closing.isClosed ? "moon.fill" : "moon") { onGo(.closing) }
                        }
                    }
                    .padding(.top, Theme.Space.s1)
                }
                Spacer(minLength: 0)
            }
            WeekStrip(selected: model.day, today: model.today, lights: model.weekLights) { model.show(day: $0) }
                .frame(maxWidth: isCompact ? .infinity : Theme.Size.widthWeek)
        }
    }

    /// 오늘의 모드를 바꾸고 루틴 설정을 연다. 지난 날은 그날의 모드를 보여 주기만 한다.
    private var modeMenu: some View {
        Menu {
            modeItems
        } label: {
            Label("\(model.currentMode?.name ?? "기본") 모드", systemImage: "square.stack")
                .font(Theme.font(.caption, .semibold))
                .foregroundStyle(Theme.Colors.accent)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("모드: \(model.currentMode?.name ?? "기본")")
    }

    @ViewBuilder private var modeItems: some View {
        if model.isToday {
            Picker("오늘의 모드", selection: Binding(get: { model.currentMode?.id }, set: { model.setTodayMode($0) })) {
                Text("기본").tag(String?.none)
                ForEach(model.modes) { mode in Text(mode.name).tag(Optional(mode.id)) }
            }
            .pickerStyle(.inline)
            Divider()
        }
        Button("루틴 설정…", systemImage: "slider.horizontal.3") { showingSettings = true }
    }

    /// iPhone의 제목과 도구. Mac은 창 안의 머리를 그대로 쓴다.
    private var phoneBar: some ViewModifier {
        #if os(iOS)
        TodayPhoneBar(model: model, adding: $adding, onGo: onGo, onMonth: { month = model.day; showingMonth = true }, onSync: onSync, syncStatus: syncStatus, modeItems: { modeItems }, monthPicker: { monthPicker }, showingMonth: $showingMonth)
        #else
        EmptyModifier()
        #endif
    }

    private func shortcut(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(Theme.font(.caption, .semibold))
                .foregroundStyle(Theme.Colors.accent)
        }
        .buttonStyle(.plain)
    }

    /// 이달의 신호등. 날을 누르면 그날로 간다.
    private var monthButton: some View {
        Button {
            month = model.day
            showingMonth = true
        } label: {
            Label("달력", systemImage: "calendar")
                .font(Theme.font(.caption, .semibold))
                .foregroundStyle(Theme.Colors.accent)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showingMonth) { monthPicker }
    }

    private var monthPicker: some View {
        let shown = month ?? model.day
        let lights = model.monthLights(shown)
        return MonthGrid(
            month: Binding(get: { month ?? model.day }, set: { month = $0 }),
            today: model.today,
            selected: model.day,
            dot: { day in
                let light = lights[day] ?? .empty
                return (LightText.color(light), LightText.name(light))
            },
            onSelect: { day in
                model.show(day: day)
                showingMonth = false
            }
        )
        .padding(Theme.Space.s4)
        .frame(width: Theme.Size.widthWeek)
    }

    @ViewBuilder private var later: some View {
        let items = model.items(in: .anytime)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("시간 안 정한 일")
                    .font(Theme.font(isCompact ? .caption : .body, .semibold))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .padding(.bottom, Theme.Space.s1)
                    .accessibilityAddTraits(.isHeader)
                ForEach(items) { item in
                    HStack(spacing: isCompact ? Theme.Space.s2 : Theme.Space.s3) {
                        ItemControl(item: item) { model.toggle(item.id) }
                        RowBody(item: item, today: model.today, isSelected: !isCompact && model.selection == item.id)
                            .onTapGesture { onOpen(item.id) }
                            .itemMenu(item, model: model, onEdit: onEdit)
                    }
                    .overlay(alignment: .bottom) {
                        if item.id != items.last?.id {
                            Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border)
                                .padding(.leading, Theme.Size.control + Theme.Space.s3)
                        }
                    }
                }
            }
            .padding(.top, Theme.Space.s5)
        } else if model.items.isEmpty {
            ContentUnavailableView {
                Label(model.isToday ? "오늘은 비어 있습니다" : "이날은 기록이 없습니다", systemImage: "sun.max")
            } description: {
                if model.isToday { Text("할 일이나 습관을 더하면 하루가 채워집니다.") }
            } actions: {
                if model.isToday, isCompact {
                    Button("할 일 추가") { adding = true }.buttonStyle(.bordered)
                }
            }
            .padding(.top, Theme.Space.s5)
        }
    }
}

/// 하루 줄기: 아침·낮·저녁 항목을 한 줄기로 잇고, 지금 위치를 표시한다.
struct DayFlow: View {
    let model: TodayModel
    let onOpen: (ItemID) -> Void
    let onEdit: (ItemID) -> Void
    /// iPhone은 폭이 좁아 줄기 대신 시간대 이름을 묶음 위에 둔다.
    var isCompact = false

    private enum Entry {
        case item(TodayItem, period: String?, isPast: Bool)
        case gap(isPast: Bool)
        case now(Date)
    }

    var body: some View {
        let entries = Self.entries(model)
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                if isCompact { compactRow(entry) } else { row(entry, isFirst: index == 0, isLast: index == entries.count - 1) }
            }
        }
    }

    @ViewBuilder
    private func compactRow(_ entry: Entry) -> some View {
        switch entry {
        case .item(let item, let period, _):
            if let period {
                Text(period)
                    .font(Theme.font(.caption, .semibold))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, Theme.Space.s5)
                    .accessibilityAddTraits(.isHeader)
            }
            HStack(spacing: Theme.Space.s2) {
                ItemControl(item: item) { model.toggle(item.id) }
                RowBody(item: item, today: model.today)
                    .onTapGesture { onOpen(item.id) }
                    .itemMenu(item, model: model, onEdit: onEdit)
            }
        case .gap:
            EmptyView()
        case .now(let date):
            HStack(spacing: Theme.Space.s2) {
                Circle().fill(Theme.Colors.accent).frame(width: Theme.Size.dot, height: Theme.Size.dot)
                    .frame(width: Theme.Size.control)
                Text(DayText.clock(date)).font(Theme.font(.caption, .semibold)).monospacedDigit()
                Rectangle().fill(Theme.Colors.accent).frame(height: Theme.Line.border)
            }
            .foregroundStyle(Theme.Colors.accent)
            .padding(.vertical, Theme.Space.s1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("지금 \(date.formatted(date: .omitted, time: .shortened))"))
        }
    }

    @ViewBuilder
    private func row(_ entry: Entry, isFirst: Bool, isLast: Bool) -> some View {
        switch entry {
        case .item(let item, let period, let isPast):
            HStack(spacing: Theme.Space.s3) {
                periodLabel(period, color: Theme.Colors.textSecondary)
                ZStack {
                    Spine(isPast: isPast, cutTop: isFirst, cutBottom: isLast)
                    ItemControl(item: item) { model.toggle(item.id) }
                }
                RowBody(item: item, today: model.today, isSelected: model.selection == item.id)
                    .onTapGesture { onOpen(item.id) }
                    .itemMenu(item, model: model, onEdit: onEdit)
            }
        case .gap(let isPast):
            HStack(spacing: Theme.Space.s3) {
                periodLabel(nil, color: .clear)
                Spine(isPast: isPast, cutTop: isFirst, cutBottom: isLast)
                Spacer(minLength: 0)
            }
            .frame(height: Theme.Space.s3)
        case .now(let date):
            HStack(spacing: Theme.Space.s3) {
                periodLabel("지금", color: Theme.Colors.accent)
                ZStack {
                    Spine(isPast: true, cutTop: isFirst, cutBottom: true)
                    Spine(isPast: false, cutTop: true, cutBottom: isLast)
                    Circle().fill(Theme.Colors.accent).frame(width: Theme.Size.nowDot, height: Theme.Size.nowDot)
                }
                HStack(spacing: Theme.Space.s2) {
                    Text(DayText.clock(date))
                        .font(Theme.font(.caption, .semibold))
                    Rectangle().fill(Theme.Colors.accent).frame(height: Theme.Size.widthSpine)
                }
                .foregroundStyle(Theme.Colors.accent)
            }
            .frame(minHeight: Theme.Size.rowSidebar)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("지금 \(date.formatted(date: .omitted, time: .shortened))"))
        }
    }

    private func periodLabel(_ text: String?, color: Color) -> some View {
        Text(text ?? "")
            .font(Theme.font(.body, .semibold))
            .foregroundStyle(color)
            .frame(width: Theme.Size.widthPeriod, alignment: .leading)
            .accessibilityHidden(text == nil)
    }

    /// 시간대 묶음 사이에 틈을 두고, 지난 항목과 남은 항목 사이에 지금 표시를 끼운다.
    private static func entries(_ model: TodayModel) -> [Entry] {
        var result: [Entry] = []
        var nowPlaced = !model.isToday
        for period in [Period.morning, .day, .evening] {
            let items = model.items(in: period)
            guard !items.isEmpty else { continue }
            if !result.isEmpty {
                result.append(.gap(isPast: !nowPlaced))
            }
            for (index, item) in items.enumerated() {
                let isPast = model.isBeforeNow(item)
                if !nowPlaced, !isPast {
                    result.append(.now(model.now))
                    nowPlaced = true
                }
                result.append(.item(item, period: index == 0 ? period.title : nil, isPast: isPast))
            }
        }
        if !nowPlaced { result.append(.now(model.now)) }
        return result
    }
}

extension View {
    /// 오른쪽 클릭(Mac)과 길게 누르기(iPhone)로 여는 메뉴. 습관은 쉼·건너뛰기를 여기서 고른다.
    func itemMenu(_ item: TodayItem, model: TodayModel, onEdit: @escaping (ItemID) -> Void) -> some View {
        contextMenu {
            switch item.id {
            case .routine(let id):
                ForEach([RoutineStatus.done, .rest, .skipped, .empty], id: \.self) { status in
                    Button(StatusText.menu(status)) { model.setStatus(id, to: status) }
                }
                Divider()
            case .task:
                Button(item.isComplete ? "되돌리기" : "완료") { model.toggle(item.id) }
                Divider()
            }
            Button("고치기") { onEdit(item.id) }
            Button("지우기", role: .destructive) { model.delete(item.id) }
        }
        .accessibilityActions {
            if case .routine(let id) = item.id {
                Button("쉼") { model.setStatus(id, to: .rest) }
                Button("건너뛰기") { model.setStatus(id, to: .skipped) }
            }
            Button("고치기") { onEdit(item.id) }
            Button("지우기") { model.delete(item.id) }
        }
    }
}

extension StatusText {
    static func menu(_ status: RoutineStatus) -> String {
        switch status {
        case .done: "달성"
        case .rest: "쉼"
        case .skipped: "건너뛰기"
        case .empty: "비우기"
        }
    }
}
