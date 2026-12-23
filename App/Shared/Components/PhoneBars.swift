#if os(iOS)
import DoloopCore
import SwiftUI

/// iPhone 오늘 화면의 제목과 도구: 순서대로 실행, 추가, 더 보기.
struct TodayPhoneBar<ModeItems: View, MonthPicker: View>: ViewModifier {
    let model: TodayModel
    @Binding var adding: Bool
    let onGo: (Place) -> Void
    let onMonth: () -> Void
    let onSync: () -> Void
    let syncStatus: SyncController.Status
    @ViewBuilder let modeItems: () -> ModeItems
    @ViewBuilder let monthPicker: () -> MonthPicker
    @Binding var showingMonth: Bool
    @State private var isPastSky = false

    func body(content: Content) -> some View {
        content
            // 큰 제목은 하늘 위에 있다. 하늘을 지나면 막대에 작은 제목이 나온다.
            .navigationTitle(!isPastSky ? "" : model.isToday ? "오늘" : DayText.short(model.day))
            .navigationBarTitleDisplayMode(.inline)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > Theme.Size.heightSky / 2 } action: { _, now in
                withAnimation(.easeOut(duration: Theme.Motion.fast)) { isPastSky = now }
            }
            .scrollEdgeEffectHidden(!isPastSky, for: .top)
            .toolbarColorScheme(isPastSky ? nil : .dark, for: .navigationBar)
            .toolbar {
                // 동기화는 잘 되면 메뉴 안에 두고, 막히면 밖으로 꺼내 보인다.
                if case .failed = syncStatus {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("동기화 오류", systemImage: "exclamationmark.icloud", action: onSync).tint(Theme.Colors.statusMissed)
                    }
                }
                if model.isToday {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("루틴 순서대로 실행", systemImage: model.runs.run == nil ? "play" : "play.fill") { onGo(.run) }
                            .tint(Theme.Colors.textPrimary)
                    }
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("추가", systemImage: "plus") { adding = true }
                        .tint(Theme.Colors.textPrimary)
                    Menu("더 보기", systemImage: "ellipsis") {
                        if model.isToday {
                            Button(model.closing.isClosed ? "마감한 하루 보기" : "하루 마감", systemImage: "moon") { onGo(.closing) }
                        } else {
                            Button("오늘로 돌아가기", systemImage: "sun.max") { model.show(day: model.today) }
                        }
                        Button("지난 날 보기", systemImage: "calendar", action: onMonth)
                        Button(SyncStatusLabel.text(syncStatus), systemImage: SyncStatusLabel.icon(syncStatus), action: onSync)
                        Menu("\(model.currentMode?.name ?? "기본") 모드", systemImage: "square.stack") { modeItems() }
                    }
                    .tint(Theme.Colors.textPrimary)
                }
            }
            .sheet(isPresented: $adding) { QuickAddSheet { model.add($0) } }
            .sheet(isPresented: $showingMonth) {
                monthPicker()
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, Theme.Space.s4)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
    }
}

/// 키보드와 함께 올라오는 입력 시트. 더한 뒤에도 열려 있어 이어서 적을 수 있다.
struct QuickAddSheet: View {
    var prompt = "할 일 추가"
    var hint = "~로 시작하면 습관이 됩니다."
    let onSubmit: (String) -> Bool
    @State private var text = ""
    @FocusState private var focused: Bool

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s3) {
                TextField(prompt, text: $text)
                    .font(Theme.font(.popoverTitle))
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(submit)
                Button("추가", systemImage: "arrow.up", action: submit)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .disabled(isEmpty)
            }
            Text(hint)
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .padding(.horizontal, Theme.Space.s5)
        .frame(maxHeight: .infinity)
        .onAppear { focused = true }
        .presentationDetents([.height(Theme.Size.sheetAdd)])
        .presentationDragIndicator(.visible)
    }

    private func submit() {
        if onSubmit(text) { text = "" }
        focused = true
    }
}
#endif
