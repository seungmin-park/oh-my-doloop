import DoloopCore
import SwiftUI
import UniformTypeIdentifiers

/// iPhone 화면. 네 탭으로 나누고, 이동과 제목은 모두 시스템 막대가 맡는다.
/// 할 일을 누르면 할 일 상세 시트가, 습관을 누르면 연속 기록과 월 달력이 있는 습관 상세 시트가 올라온다.
struct PhoneRootView: View {
    private enum PhoneTab: Hashable {
        case today, calendar, flight, lists
    }

    @Bindable var model: TodayModel
    let sync: SyncController
    @State private var tab = PhoneTab.today
    /// 오늘 탭에서 들어간 루틴 실행이나 하루 마감.
    @State private var todayPath: [Place] = []
    @State private var listPath: [Place] = []
    @State private var editing: ItemID?
    @State private var detail: String?
    @State private var routineDetail: String?
    @State private var showingSync = false
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        TabView(selection: $tab) {
            Tab("오늘", systemImage: "sun.max", value: .today) { today }
            Tab("캘린더", systemImage: "calendar", value: .calendar) { calendar }
            Tab("비행", systemImage: "airplane", value: .flight) { flight }
            Tab("목록", systemImage: "list.bullet", value: .lists) { lists }
        }
        .tabViewBottomAccessory(isEnabled: model.flights.active != nil && tab != .flight) {
            if let flight = model.flights.active {
                FlyingBar(model: model.flights, flight: flight) { tab = .flight }
            }
        }
        .onChange(of: shownPlace) { _, now in if model.place != now { model.show(place: now) } }
        .overlay(alignment: .top) { toast }
        .sheet(item: $editing) { id in
            if let value = model.formValue(for: id) {
                ItemFormView(value: value, groups: model.routineGroups, modes: model.modes, onSave: { model.save(id, $0); editing = nil }, onCancel: { editing = nil })
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(item: Binding(get: { detail.map(TaskSheetID.init) }, set: { detail = $0?.id })) { sheet in
            TaskDetailView(model: model, taskID: sheet.id, onClose: { detail = nil })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .overlay(alignment: .top) { toast }
        }
        .sheet(item: Binding(get: { routineDetail.map(TaskSheetID.init) }, set: { routineDetail = $0?.id })) { sheet in
            PhoneRoutineSheet(model: model, routineID: sheet.id) { routineDetail = nil }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .overlay(alignment: .top) { toast }
        }
        .onAppear { model.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in model.undoManager = manager }
        .modifier(ErrorAlert(model: model))
        .sheet(isPresented: $showingSync) {
            SyncSettingsView(sync: sync) { showingSync = false }
                .presentationDetents([.medium, .large])
        }
        .modifier(Ticker(model: model, sync: sync))
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
        .tint(Theme.Colors.accent)
    }

    /// 지금 탭과 들어간 깊이로 정해지는 곳. 모델은 이 값을 따른다.
    private var shownPlace: Place {
        switch tab {
        case .today: todayPath.last ?? .today
        case .calendar: .calendar
        case .flight: .flight
        case .lists: listPath.last ?? .inbox
        }
    }

    private var today: some View {
        NavigationStack(path: $todayPath) {
            TodayView(model: model, onOpen: open, onEdit: open, isCompact: true, onGo: { todayPath = [$0] }, onSync: { showingSync = true }, syncStatus: sync.status)
                .navigationDestination(for: Place.self) { place in
                    Group {
                        if place == .run {
                            RunView(model: model.runs)
                        } else {
                            ClosingView(model: model, onDone: { todayPath = [] })
                        }
                    }
                    .navigationBarTitleDisplayMode(.inline)
                }
        }
    }

    private var calendar: some View {
        NavigationStack {
            CalendarView(model: model, isCompact: true, onOpenTask: { model.selection = .task($0); detail = $0 })
        }
    }

    private var flight: some View {
        NavigationStack {
            FlightView(model: model.flights, onLeave: { tab = .today })
                .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { Orientation.allowLandscape(model.flights.active != nil) }
        .onChange(of: model.flights.active != nil) { _, flying in Orientation.allowLandscape(flying && tab == .flight) }
        .onDisappear { Orientation.allowLandscape(false) }
    }

    private var lists: some View {
        NavigationStack(path: $listPath) {
            PhonePlaces(model: model, onGo: { listPath = [$0] })
                .navigationDestination(for: Place.self) { _ in
                    TaskListView(model: model, onOpen: { detail = $0 }, isCompact: true)
                }
        }
    }

    private func open(_ id: ItemID) {
        switch id {
        case .task(let taskID):
            model.selection = id
            detail = taskID
        case .routine(let routineID):
            model.selection = id
            routineDetail = routineID
        }
    }

    /// 아래 입력창과 키보드를 가리지 않도록 위쪽에 띄운다.
    @ViewBuilder private var toast: some View {
        if let toast = model.toast {
            ToastView(toast: toast, onUndo: { model.undo() }, onDismiss: { model.dismissToast(toast.id) })
                .padding(.horizontal, Theme.Space.s5)
                .padding(.top, Theme.Space.s3)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

private struct TaskSheetID: Identifiable {
    let id: String
}

/// 습관 상세 시트. "습관 고치기"는 이 시트 위에 편집 시트를 띄운다.
private struct PhoneRoutineSheet: View {
    @Bindable var model: TodayModel
    let routineID: String
    let onClose: () -> Void
    @State private var editing = false

    var body: some View {
        RoutineDetailView(model: model, routineID: routineID, onEdit: { editing = true }, onClose: onClose)
            .sheet(isPresented: $editing) {
                if let value = model.formValue(for: .routine(routineID)) {
                    ItemFormView(value: value, groups: model.routineGroups, modes: model.modes, onSave: {
                        model.save(.routine(routineID), $0)
                        editing = false
                    }, onCancel: { editing = false })
                    .presentationDetents([.large])
                }
            }
    }
}

/// iPhone 목록 탭의 첫 화면: 수집함, 폴더와 목록, 태그, 완료와 휴지통.
private struct PhonePlaces: View {
    let model: TodayModel
    let onGo: (Place) -> Void
    @State private var naming = false
    @State private var name = ""
    @State private var importing = false

    var body: some View {
        List {
            Section {
                link(.inbox, "수집함", "tray", count: model.listCounts[""])
                ForEach(model.lists.filter { $0.folderID == nil }) { listLink($0) }
            }
            ForEach(model.folders) { folder in
                Section(folder.name) {
                    ForEach(model.lists.filter { $0.folderID == folder.id }) { listLink($0) }
                }
            }
            if !model.tags.isEmpty {
                Section("태그") {
                    ForEach(model.tags) { link(.tag($0.id), $0.name, "number") }
                }
            }
            Section {
                link(.completed, "완료", "checkmark.circle")
                link(.trash, "휴지통", "trash")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.bgWindow)
        .navigationTitle("목록")
        .toolbar {
            Menu("새 목록이나 가져오기", systemImage: "plus") {
                Button("새 목록", systemImage: "list.bullet") { name = ""; naming = true }
                Button("할 일 백업(CSV) 가져오기…", systemImage: "square.and.arrow.down") { importing = true }
            }
            .tint(Theme.Colors.textPrimary)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            if case .success(let url) = result { model.importTaskBackup(from: url) }
        }
        .alert("새 목록", isPresented: $naming) {
            TextField("이름", text: $name)
            Button("취소", role: .cancel) {}
            Button("만들기") {
                let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                model.createList(text)
                if case .list = model.place { onGo(model.place) }
            }
        }
    }

    private func listLink(_ list: TaskList) -> some View {
        link(.list(list.id), list.name, "circle.fill", count: model.listCounts[list.id], color: Theme.Colors.label(list.color))
            .contextMenu {
                LabelColorMenu(color: list.color) { model.setListColor(list.id, to: $0) }
                Button("목록 지우기", systemImage: "trash", role: .destructive) { model.deleteList(list.id) }
            }
            .swipeActions {
                Button("지우기", systemImage: "trash", role: .destructive) { model.deleteList(list.id) }
            }
    }

    private func link(_ place: Place, _ title: String, _ icon: String, count: Int? = nil, color: Color = Theme.Colors.textSecondary) -> some View {
        NavigationLink(value: place) {
            Label {
                Text(title).lineLimit(1)
            } icon: {
                Image(systemName: icon)
                    .font(.system(size: icon == "circle.fill" ? Theme.Size.nowDot : Theme.Icon.row))
                    .foregroundStyle(color)
            }
            .badge(count ?? 0)
        }
    }
}

extension ItemID: Identifiable {
    var id: Self { self }
}
