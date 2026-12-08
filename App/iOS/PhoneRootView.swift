import DoloopCore
import SwiftUI

/// iPhone 오늘 화면. 행을 누르면 아래에서 편집 시트가 올라온다.
struct PhoneRootView: View {
    @Bindable var model: TodayModel
    let sync: SyncController
    @State private var editing: ItemID?
    @State private var showingSync = false
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        TodayView(model: model, onOpen: { editing = $0 }, onEdit: { editing = $0 }, isCompact: true)
            .overlay(alignment: .top) { toast }
            .sheet(item: $editing) { id in
                if let value = model.formValue(for: id) {
                    ItemFormView(value: value, onSave: { model.save(id, $0); editing = nil }, onCancel: { editing = nil })
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                }
            }
            .onAppear { model.undoManager = undoManager }
            .onChange(of: undoManager) { _, manager in model.undoManager = manager }
            .modifier(ErrorAlert(model: model))
            .overlay(alignment: .topTrailing) {
                Button { showingSync = true } label: {
                    SyncStatusLabel(sync: sync)
                        .frame(minHeight: Theme.Size.touch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, Theme.Space.s4)
            }
            .sheet(isPresented: $showingSync) {
                SyncSettingsView(sync: sync) { showingSync = false }
                    .presentationDetents([.medium])
            }
            .modifier(Ticker(model: model, sync: sync))
            .font(Theme.font(.body))
            .foregroundStyle(Theme.Colors.textPrimary)
            .tint(Theme.Colors.accent)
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

extension ItemID: Identifiable {
    var id: Self { self }
}
