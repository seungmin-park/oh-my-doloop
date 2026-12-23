import DoloopCore
import SwiftUI

/// Mac 창: 사이드바와 본문. 항목을 고르면 오른쪽에 상세 칸이 열린다.
struct MacRootView: View {
    @Bindable var model: TodayModel
    let sync: SyncController
    @State private var editing: ItemID?
    @State private var showingSync = false
    /// 항목을 눌렀을 때만 연다. 체크하거나 더하는 것만으로는 열리지 않는다.
    @State private var showingDetail = false
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        columns
        .overlay(alignment: .bottom) { toast }
        .sheet(item: $editing) { id in
            if let value = model.formValue(for: id) {
                ItemFormView(value: value, groups: model.routineGroups, modes: model.modes, onSave: { model.save(id, $0); editing = nil }, onCancel: { editing = nil })
                    .frame(width: Theme.Size.widthForm)
                    .frame(minHeight: Theme.Size.heightWindowMin)
            }
        }
        // 지우거나 다른 날·다른 곳으로 가서 닫혔으면, 다음에 항목을 누를 때까지 닫아 둔다.
        .onChange(of: model.selection) { _, now in if now == nil { showingDetail = false } }
        .onChange(of: model.place) { showingDetail = false }
        .onAppear { model.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in model.undoManager = manager }
        .modifier(ErrorAlert(model: model))
        .sheet(isPresented: $showingSync) {
            SyncSettingsView(sync: sync) { showingSync = false }
                .frame(width: Theme.Size.widthForm)
        }
        .modifier(Ticker(model: model, sync: sync))
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
        .tint(Theme.Colors.accent)
    }

    private var columns: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(Theme.Size.widthSidebar)
        } detail: {
            content
                .inspector(isPresented: isShowingDetail) {
                    DetailPane(model: model, onEdit: { editing = $0 })
                        .inspectorColumnWidth(min: Theme.Size.widthDetail, ideal: Theme.Size.widthDetail, max: Theme.Size.widthPass)
                }
        }
    }

    /// 비행·실행·마감·통계 화면은 상세 칸 없이 넓게 쓴다.
    private var hasDetail: Bool { ![.flight, .run, .closing, .stats].contains(model.place) }

    private var isShowingDetail: Binding<Bool> {
        Binding(get: { hasDetail && showingDetail && model.selection != nil }, set: { if hasDetail { showingDetail = $0 } })
    }

    @ViewBuilder private var content: some View {
        switch model.place {
        case .flight: FlightView(model: model.flights)
        case .run: RunView(model: model.runs)
        case .closing: ClosingView(model: model, onDone: { model.show(place: .today) })
        case .stats: StatsView(model: model.stats)
        default:
            items
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button(isShowingDetail.wrappedValue ? "상세 칸 닫기" : "상세 칸 열기", systemImage: "sidebar.trailing") { isShowingDetail.wrappedValue.toggle() }
                            .disabled(model.selection == nil)
                            .keyboardShortcut("i", modifiers: [.command, .option])
                    }
                }
                .focusable()
                .focusEffectDisabled()
                .onKeyPress(characters: .init(charactersIn: "1230")) { press in
                    statusKey(press.characters)
                }
                .onKeyPress(.escape) {
                    guard isShowingDetail.wrappedValue else { return .ignored }
                    showingDetail = false
                    return .handled
                }
                .onDeleteCommand {
                    switch model.selection {
                    case .task(let id)? where model.place != .today: model.deleteTask(id)
                    case let id?: model.delete(id)
                    case nil: break
                    }
                }
        }
    }

    private var sidebar: some View {
        MacSidebar(model: model)
            .safeAreaInset(edge: .bottom) {
                Button { showingSync = true } label: {
                    SyncStatusLabel(sync: sync)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Space.s4)
                        .frame(height: Theme.Size.rowSidebar)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, Theme.Space.s2)
            }
    }

    @ViewBuilder private var items: some View {
        if model.place == .today {
            TodayView(model: model, onOpen: open, onEdit: { editing = $0 }, onGo: { model.show(place: $0) })
        } else if model.place == .calendar {
            CalendarView(model: model, onOpenTask: { open(.task($0)) })
        } else {
            TaskListView(model: model, onOpen: { open(.task($0)) })
        }
    }

    @ViewBuilder private var toast: some View {
        if let toast = model.toast {
            ToastView(toast: toast, onUndo: { model.undo() }, onDismiss: { model.dismissToast(toast.id) })
                .padding(.bottom, Theme.Size.rowList + Theme.Space.s5)
                .transition(.opacity)
        }
    }

    private func open(_ id: ItemID) {
        model.selection = id
        showingDetail = true
    }

    /// 고른 습관을 숫자 키로 기록한다: 1 달성, 2 쉼, 3 건너뛰기, 0 비우기.
    private func statusKey(_ key: String) -> KeyPress.Result {
        guard case .routine(let id) = model.selection else { return .ignored }
        let status: RoutineStatus? = switch key {
        case "1": .done
        case "2": .rest
        case "3": .skipped
        case "0": .empty
        default: nil
        }
        guard let status else { return .ignored }
        model.setStatus(id, to: status)
        return .handled
    }
}

extension ItemID: Identifiable {
    var id: Self { self }
}
