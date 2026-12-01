import DoloopCore
import SwiftUI

/// Mac 3단 창: 사이드바, 오늘, 상세.
struct MacRootView: View {
    @Bindable var model: TodayModel
    let sync: SyncController
    @State private var editing: ItemID?
    @State private var showingSync = false
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(Theme.Size.widthSidebar)
        } content: {
            TodayView(model: model, onOpen: { model.selection = $0 }, onEdit: { editing = $0 })
                .focusable()
                .focusEffectDisabled()
                .onKeyPress(characters: .init(charactersIn: "1230")) { press in
                    statusKey(press.characters)
                }
                .onDeleteCommand { if let id = model.selection { model.delete(id) } }
                .navigationSplitViewColumnWidth(min: Theme.Size.widthForm, ideal: Theme.Size.widthForm + Theme.Size.widthDetail)
        } detail: {
            DetailPane(model: model, onEdit: { editing = $0 })
                .navigationSplitViewColumnWidth(Theme.Size.widthDetail)
        }
        .navigationTitle("")
        .overlay(alignment: .bottom) { toast }
        .sheet(item: $editing) { id in
            if let value = model.formValue(for: id) {
                ItemFormView(value: value, onSave: { model.save(id, $0); editing = nil }, onCancel: { editing = nil })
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

    private var sidebar: some View {
        List {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: "calendar")
                    .font(.system(size: Theme.Icon.row))
                    .foregroundStyle(Theme.Colors.accent)
                Text("오늘").font(Theme.font(.body, .medium))
                Spacer()
                Text("\(model.openCount)")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .accessibilityLabel("남은 항목 \(model.openCount)개")
            }
            .frame(height: Theme.Size.rowSidebar)
            .padding(.horizontal, Theme.Space.s2)
            .background(Theme.Colors.accentSoft, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .onTapGesture { model.show(day: model.today) }
        }
        .listStyle(.sidebar)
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
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.bgWindow)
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
