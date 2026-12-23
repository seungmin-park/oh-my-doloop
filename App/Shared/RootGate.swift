import DoloopCore
import SwiftUI

/// 저장소를 연 뒤 화면을 보여 준다. 열지 못하면 이유를 보여 준다.
struct RootGate<Content: View>: View {
    @State private var result: Result<(TodayModel, SyncController), Error>?
    @ViewBuilder let content: (TodayModel, SyncController) -> Content

    var body: some View {
        Group {
            switch result {
            case .success(let (model, sync)):
                content(model, sync)
                    .defaultAppStorage(AppSettings.defaults)
                    .task { await sync.runPeriodically() }
            case .failure(let error):
                Text("데이터를 열지 못했습니다: \(error.localizedDescription)")
                    .font(Theme.font(.body))
                    .foregroundStyle(Theme.Colors.statusMissed)
                    .padding(Theme.Space.s5)
            case nil:
                Color.clear
            }
        }
        .task {
            guard result == nil else { return }
            result = Result {
                let store = try AppStore.open()
                let model = TodayModel(store: store, runDefaults: AppSettings.defaults)
                model.onReload = { [weak model] in
                    ReminderScheduler.shared.reschedule(from: store)
                    if let model {
                        ReminderScheduler.shared.scheduleArrival(model.flights)
                        ReminderScheduler.shared.scheduleRunStep(model.runs)
                        FlightSound.shared.follow(model.flights.active, progress: model.flights.progress)
                    }
                }
                ReminderScheduler.shared.reschedule(from: store)
                ReminderScheduler.shared.scheduleArrival(model.flights)
                ReminderScheduler.shared.scheduleRunStep(model.runs)
                FlightSound.shared.follow(model.flights.active, progress: model.flights.progress)
                return (model, SyncController(model: model))
            }
        }
    }
}

/// 오류 알림을 띄운다.
struct ErrorAlert: ViewModifier {
    @Bindable var model: TodayModel

    func body(content: Content) -> some View {
        content.alert(
            model.errorMessage ?? "",
            isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("확인", role: .cancel) {}
        }
    }
}

/// 1분마다 지금 표시를 옮기고, 앱이 앞으로 오면 다시 읽는다.
struct Ticker: ViewModifier {
    let model: TodayModel
    let sync: SyncController
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    model.tick()
                }
            }
            .onChange(of: phase) { _, now in
                if now == .active {
                    model.tick()
                    model.reload()
                    sync.syncNow()
                }
            }
    }
}

/// 편집 폼에 넣을 값을 만든다.
extension TodayModel {
    func formValue(for id: ItemID) -> ItemFormView.Value? {
        switch id {
        case .task(let taskID):
            tasks[taskID].map { .task(TaskForm($0)) }
        case .routine(let routineID):
            latestVersion(ofRoutine: routineID).map { .routine(RoutineForm($0)) }
        }
    }

    func save(_ id: ItemID, _ value: ItemFormView.Value) {
        switch (id, value) {
        case (.task(let taskID), .task(let form)): save(task: taskID, form)
        case (.routine(let routineID), .routine(let form)): save(routine: routineID, form)
        default: break
        }
    }
}
