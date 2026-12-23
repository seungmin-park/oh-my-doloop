import DoloopCore
import SwiftUI

/// Mac 창: 사이드바와 본문. 항목을 고르면 오른쪽에 상세 칸이 열린다.
struct MacRootView: View {
    @Bindable var model: TodayModel
    let sync: SyncController
    @State private var editing: ItemID?
    @State private var showingSync = false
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

    /// 비행·실행·마감 화면은 상세 칸 없이 넓게 쓴다.
    private var hasDetail: Bool { ![.flight, .run, .closing].contains(model.place) }

    private var isShowingDetail: Binding<Bool> {
        Binding(get: { hasDetail && model.selection != nil }, set: { if !$0, hasDetail { model.selection = nil } })
    }

    @ViewBuilder private var content: some View {
        switch model.place {
        case .flight: FlightView(model: model.flights)
        case .run: RunView(model: model.runs)
        case .closing: ClosingView(model: model, onDone: { model.show(place: .today) })
        default:
            items
                .focusable()
                .focusEffectDisabled()
                .onKeyPress(characters: .init(charactersIn: "1230")) { press in
                    statusKey(press.characters)
                }
                .onKeyPress(.escape) {
                    guard model.selection != nil else { return .ignored }
                    model.selection = nil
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
            TodayView(model: model, onOpen: { model.selection = $0 }, onEdit: { editing = $0 }, onGo: { model.show(place: $0) })
        } else if model.place == .calendar {
            CalendarView(model: model, onOpenTask: { model.selection = .task($0) })
        } else {
            TaskListView(model: model, onOpen: { model.selection = .task($0) })
        }
    }

    @ViewBuilder private var toast: some View {
        if let toast = model.toast {
            ToastView(toast: toast, onUndo: { model.undo() }, onDismiss: { model.dismissToast(toast.id) })
                .padding(.bottom, Theme.Size.rowList + Theme.Space.s5)
                .transition(.opacity)
        }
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
