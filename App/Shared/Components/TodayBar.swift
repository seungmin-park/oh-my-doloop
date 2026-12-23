import DoloopCore
import SwiftUI

/// 오늘 화면의 제목과 도구. 큰 제목은 하늘 위에 있고, 하늘을 지나면 막대에 작은 제목이 나온다.
struct TodayBar<ModeItems: View, MonthPicker: View>: ViewModifier {
    let model: TodayModel
    @Binding var adding: Bool
    @Binding var showingMonth: Bool
    let onGo: (Place) -> Void
    let onMonth: () -> Void
    let onSync: () -> Void
    let syncStatus: SyncController.Status
    @ViewBuilder let modeItems: () -> ModeItems
    @ViewBuilder let monthPicker: () -> MonthPicker
    @State private var isPastSky = false

    func body(content: Content) -> some View {
        content
            .navigationTitle(!isPastSky ? "" : model.isToday ? "오늘" : DayText.short(model.day))
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > Theme.Size.heightSky / 2 } action: { _, now in
                withAnimation(.easeOut(duration: Theme.Motion.fast)) { isPastSky = now }
            }
            .scrollEdgeEffectHidden(!isPastSky, for: .top)
            .toolbar { tools }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(isPastSky ? nil : .dark, for: .navigationBar)
            .sheet(isPresented: $adding) { QuickAddSheet { model.add($0) } }
            .sheet(isPresented: $showingMonth) {
                monthPicker()
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, Theme.Space.s4)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
            #else
            .toolbarBackgroundVisibility(isPastSky ? .automatic : .hidden, for: .windowToolbar)
            #endif
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        #if os(iOS)
        // 동기화는 잘 되면 메뉴 안에 두고, 막히면 밖으로 꺼내 보인다.
        if case .failed = syncStatus {
            ToolbarItem(placement: .topBarLeading) {
                Button("동기화 오류", systemImage: "exclamationmark.icloud", action: onSync).tint(Theme.Colors.statusMissed)
            }
        }
        #endif
        if model.isToday {
            ToolbarItem(placement: .primaryAction) {
                Button("루틴 순서대로 실행", systemImage: model.runs.run == nil ? "play" : "play.fill") { onGo(.run) }
                    .tint(Theme.Colors.textPrimary)
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            #if os(iOS)
            Button("추가", systemImage: "plus") { adding = true }
                .tint(Theme.Colors.textPrimary)
            #else
            Button("지난 날 보기", systemImage: "calendar", action: onMonth)
                .popover(isPresented: $showingMonth) { monthPicker() }
            #endif
            Menu("더 보기", systemImage: "ellipsis") {
                if model.isToday {
                    Button(model.closing.isClosed ? "마감한 하루 보기" : "하루 마감", systemImage: "moon") { onGo(.closing) }
                } else {
                    Button("오늘로 돌아가기", systemImage: "sun.max") { model.show(day: model.today) }
                }
                #if os(iOS)
                Button("지난 날 보기", systemImage: "calendar", action: onMonth)
                Button("통계", systemImage: "chart.bar") { onGo(.stats) }
                Button(SyncStatusLabel.text(syncStatus), systemImage: SyncStatusLabel.icon(syncStatus), action: onSync)
                #endif
                Menu("\(model.currentMode?.name ?? "기본") 모드", systemImage: "square.stack") { modeItems() }
            }
            .tint(Theme.Colors.textPrimary)
        }
    }
}
