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
        ScrollView {
            TodaySky(model: model)
            VStack(alignment: .leading, spacing: 0) {
                WeekStrip(selected: model.day, today: model.today, lights: model.weekLights) { model.show(day: $0) }
                OverdueSection(model: model, onOpen: onOpen, onEdit: onEdit, isCompact: isCompact)
                DayFlow(model: model, onOpen: onOpen, onEdit: onEdit)
                later
            }
            .frame(maxWidth: Theme.Size.widthReading)
            .padding(.horizontal, isCompact ? Theme.Space.s4 : Theme.Space.s5)
            .padding(.vertical, Theme.Space.s5)
            .frame(maxWidth: .infinity)
            // 판이 하늘 위로 올라와 겹친다.
            .background(Theme.Colors.bgPane, in: UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.sheet, topTrailingRadius: Theme.Radius.sheet))
            .padding(.top, -Theme.Radius.sheet)
        }
        .ignoresSafeArea(edges: .top)
        #if os(macOS)
        .safeAreaInset(edge: .bottom) { QuickAddField { model.add($0) } }
        #endif
        .background(Theme.Colors.bgPane)
        .modifier(TodayBar(
            model: model, adding: $adding, showingMonth: $showingMonth, onGo: onGo,
            onMonth: { month = model.day; showingMonth = true }, onSync: onSync, syncStatus: syncStatus,
            modeItems: { modeItems }, monthPicker: { monthPicker }
        ))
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

    /// 이달의 신호등. 날을 누르면 그날로 간다.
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
                    .font(Theme.font(.caption, .semibold))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .padding(.bottom, Theme.Space.s1)
                    .accessibilityAddTraits(.isHeader)
                ForEach(items) { item in
                    HStack(spacing: Theme.Space.s2) {
                        ItemControl(item: item) { model.toggle(item.id) }
                        RowBody(item: item, today: model.today, isSelected: !isCompact && model.selection == item.id)
                            .opens { onOpen(item.id) }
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

/// 하루 흐름: 아침·낮·저녁으로 묶고, 지난 것과 남은 것 사이에 지금 위치를 표시한다.
struct DayFlow: View {
    let model: TodayModel
    let onOpen: (ItemID) -> Void
    let onEdit: (ItemID) -> Void
    #if os(macOS)
    private let showsSelection = true
    #else
    private let showsSelection = false
    #endif

    private enum Entry {
        case item(TodayItem, period: String?)
        case now(Date)
    }

    var body: some View {
        let entries = Self.entries(model)
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in row(entry) }
        }
    }

    @ViewBuilder
    private func row(_ entry: Entry) -> some View {
        switch entry {
        case .item(let item, let period):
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
                RowBody(item: item, today: model.today, isSelected: showsSelection && model.selection == item.id)
                    .opens { onOpen(item.id) }
                    .itemMenu(item, model: model, onEdit: onEdit)
            }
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

    /// 지난 항목과 남은 항목 사이에 지금 표시를 끼운다.
    private static func entries(_ model: TodayModel) -> [Entry] {
        var result: [Entry] = []
        var nowPlaced = !model.isToday
        for period in [Period.morning, .day, .evening] {
            let items = model.items(in: period)
            guard !items.isEmpty else { continue }
            for (index, item) in items.enumerated() {
                if !nowPlaced, !model.isBeforeNow(item) {
                    result.append(.now(model.now))
                    nowPlaced = true
                }
                result.append(.item(item, period: index == 0 ? period.title : nil))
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
