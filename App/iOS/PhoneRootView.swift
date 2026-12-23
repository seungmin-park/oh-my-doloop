import DoloopCore
import SwiftUI
import UniformTypeIdentifiers

/// iPhone 오늘 화면. 왼쪽 위 버튼으로 목록 화면에 들어간다.
/// 할 일을 누르면 할 일 상세 시트가, 습관을 누르면 연속 기록과 월 달력이 있는 습관 상세 시트가 올라온다.
struct PhoneRootView: View {
    @Bindable var model: TodayModel
    let sync: SyncController
    @State private var editing: ItemID?
    @State private var detail: String?
    @State private var routineDetail: String?
    @State private var showingSync = false
    @State private var path: [Place] = []
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        NavigationStack(path: $path) {
            TodayView(model: model, onOpen: open, onEdit: open, isCompact: true, onGo: { path = [$0] })
                .toolbar(.hidden, for: .navigationBar)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        Button {
                            path = [.inbox]
                        } label: {
                            Image(systemName: "sidebar.left")
                                .font(.system(size: Theme.Icon.sidebar))
                                .frame(minWidth: Theme.Size.touch, minHeight: Theme.Size.touch)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("목록 보기")
                        Button {
                            path = [.calendar]
                        } label: {
                            Image(systemName: "calendar")
                                .font(.system(size: Theme.Icon.sidebar))
                                .frame(minWidth: Theme.Size.touch, minHeight: Theme.Size.touch)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("캘린더")
                        Button {
                            path = [.flight]
                        } label: {
                            Image(systemName: "airplane")
                                .font(.system(size: Theme.Icon.sidebar))
                                .frame(minWidth: Theme.Size.touch, minHeight: Theme.Size.touch)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("비행")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.Colors.textSecondary)
                }
                .overlay(alignment: .topTrailing) {
                    Button { showingSync = true } label: {
                        SyncStatusLabel(sync: sync)
                            .frame(minHeight: Theme.Size.touch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, Theme.Space.s4)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let flight = model.flights.active {
                        FlyingBar(model: model.flights, flight: flight) { path = [.flight] }
                    }
                }
                .navigationDestination(for: Place.self) { place in
                    if place == .flight {
                        FlightView(model: model.flights)
                            .navigationTitle("")
                            .navigationBarTitleDisplayMode(.inline)
                            // 좌석·탑승권 단계와 비행 기록은 화면 안의 뒤로 버튼으로 한 단계씩 돌아간다.
                            .navigationBarBackButtonHidden(model.flights.isPreparing || (model.flights.showingLog && model.flights.active == nil))
                            .onAppear { if model.place != .flight { model.show(place: .flight) } }
                            .onAppear { Orientation.allowLandscape(model.flights.active != nil) }
                            .onChange(of: model.flights.active != nil) { _, flying in Orientation.allowLandscape(flying) }
                            .onDisappear { Orientation.allowLandscape(false) }
                    } else if place == .run {
                        RunView(model: model.runs)
                            .navigationTitle("")
                            .navigationBarTitleDisplayMode(.inline)
                            .onAppear { if model.place != .run { model.show(place: .run) } }
                    } else if place == .closing {
                        ClosingView(model: model, onDone: { path = [] })
                            .navigationTitle("")
                            .navigationBarTitleDisplayMode(.inline)
                            .onAppear { if model.place != .closing { model.show(place: .closing) } }
                    } else if place == .calendar {
                        CalendarView(model: model, isCompact: true, onOpenTask: { model.selection = .task($0); detail = $0 })
                            .navigationTitle("")
                            .navigationBarTitleDisplayMode(.inline)
                            .onAppear { if model.place != .calendar { model.show(place: .calendar) } }
                    } else {
                        PhonePlaces(model: model, start: place, onOpen: { detail = $0 })
                    }
                }
                .onChange(of: path) { _, now in
                    if now.isEmpty { model.show(place: .today) }
                }
        }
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
                .presentationDetents([.medium])
        }
        .modifier(Ticker(model: model, sync: sync))
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
        .tint(Theme.Colors.accent)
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

/// iPhone 목록 화면: 위쪽 가로 칩으로 수집함·목록·태그·완료·휴지통을 고르고 아래에 그곳의 일을 보여 준다.
struct PhonePlaces: View {
    @Bindable var model: TodayModel
    let start: Place
    let onOpen: (String) -> Void
    @State private var naming = false
    @State private var name = ""
    @State private var importing = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Space.s2) {
                    chip(.inbox, "수집함", count: model.listCounts[""])
                    ForEach(model.folders) { folder in
                        Menu {
                            ForEach(model.lists.filter { $0.folderID == folder.id }) { list in
                                Button(list.name) { model.show(place: .list(list.id)) }
                            }
                        } label: {
                            Chip(title: folder.name + " ▾", isOn: isInFolder(folder.id)) {}
                                .allowsHitTesting(false)
                        }
                    }
                    ForEach(model.lists.filter { $0.folderID == nil }) { list in
                        chip(.list(list.id), list.name, count: model.listCounts[list.id])
                            .contextMenu {
                                LabelColorMenu(color: list.color) { model.setListColor(list.id, to: $0) }
                                Button("목록 지우기", role: .destructive) { model.deleteList(list.id) }
                            }
                    }
                    ForEach(model.tags) { tag in
                        chip(.tag(tag.id), "#" + tag.name, count: nil)
                    }
                    chip(.completed, "완료", count: nil)
                    chip(.trash, "휴지통", count: nil)
                    Menu {
                        Button("새 목록") { name = ""; naming = true }
                        Button("할 일 백업(CSV) 가져오기…") { importing = true }
                    } label: {
                        Image(systemName: "plus")
                            .frame(minWidth: Theme.Size.touch, minHeight: Theme.Size.touch)
                    }
                    .foregroundStyle(Theme.Colors.accent)
                    .accessibilityLabel("새 목록이나 가져오기")
                }
                .padding(.horizontal, Theme.Space.s4)
            }
            .padding(.vertical, Theme.Space.s2)
            TaskListView(model: model, onOpen: onOpen, isCompact: true)
        }
        .background(Theme.Colors.bgPane)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if model.place == .today { model.show(place: start) } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            if case .success(let url) = result { model.importTaskBackup(from: url) }
        }
        .alert("새 목록", isPresented: $naming) {
            TextField("이름", text: $name)
            Button("취소", role: .cancel) {}
            Button("만들기") {
                let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { model.createList(text) }
            }
        }
    }

    private func chip(_ place: Place, _ title: String, count: Int?) -> some View {
        Chip(title: count.map { $0 > 0 ? "\(title) \($0)" : title } ?? title, isOn: model.place == place) {
            model.show(place: place)
        }
    }

    private func isInFolder(_ folderID: String) -> Bool {
        guard case .list(let id) = model.place else { return false }
        return model.lists.first { $0.id == id }?.folderID == folderID
    }
}

extension ItemID: Identifiable {
    var id: Self { self }
}
