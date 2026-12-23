import DoloopCore
import Foundation
import Observation

/// 오늘 화면의 한 줄. 습관과 할 일을 같은 줄기에 놓기 위해 하나로 묶는다.
struct TodayItem: Identifiable, Hashable {
    enum Kind: Hashable {
        case routine(RoutineStatus)
        case task(isDone: Bool, weight: TaskWeight, dueDay: LogicalDay?)
    }

    let id: ItemID
    let kind: Kind
    let title: String
    /// 습관은 상황 글, 할 일은 메모 첫 줄.
    let context: String
    let schedule: Schedule
    let createdAt: Date
    /// 습관만: 하루 횟수와 연속 기록.
    var habit: Habit?

    struct Habit: Hashable {
        var count: Int
        var maxCount: Int
        /// 지금 이어지는 연속 달성 수.
        var streak: Int
    }

    var isComplete: Bool {
        switch kind {
        case .routine(let status): status != .empty
        case .task(let isDone, _, _): isDone
        }
    }
}

enum ItemID: Hashable {
    case routine(String)
    case task(String)
}

/// 사이드바에서 고른 곳.
enum Place: Hashable {
    case today
    /// 목록 없는 할 일.
    case inbox
    case list(String)
    case tag(String)
    case completed
    case trash
    /// 주·월 시간표.
    case calendar
    /// 비행(집중 타이머).
    case flight
    /// 루틴 순서대로 실행.
    case run
    /// 하루 마감.
    case closing
    /// 습관과 비행 통계.
    case stats
}

/// 하루 줄기의 시간대 묶음. 시간을 정하지 않은 항목은 `anytime`.
enum Period: CaseIterable, Hashable {
    case morning, day, evening, anytime

    init(_ schedule: Schedule) {
        switch schedule.band {
        case .morning: self = .morning
        case .day: self = .day
        case .evening: self = .evening
        case nil: self = .anytime
        }
    }

    var title: String {
        switch self {
        case .morning: "아침"
        case .day: "낮"
        case .evening: "저녁"
        case .anytime: "언제든"
        }
    }
}

/// 실행 취소할 수 있는 알림 띠.
struct Toast: Identifiable {
    let id = UUID()
    let message: String
    let undo: (@MainActor () throws -> Void)?
}

/// 오늘 화면의 상태와 동작. Mac과 iPhone이 같이 쓴다.
@MainActor @Observable
final class TodayModel {
    let store: DoloopStore

    private(set) var day: LogicalDay
    private(set) var items: [TodayItem] = []
    private(set) var routines: [String: RoutineOccurrence] = [:]
    private(set) var tasks: [String: DoloopTask] = [:]
    private(set) var now: Date
    /// 화면이 오늘로 알고 있는 날. 새벽 4시를 넘으면 `tick()`이 다음 날로 옮긴다.
    private(set) var today: LogicalDay
    var selection: ItemID?
    private(set) var toast: Toast?
    var errorMessage: String?
    /// 창(또는 장면)의 실행 취소 관리자. 등록하면 ⌘Z와 흔들기로도 되돌린다.
    var undoManager: UndoManager?
    /// 이 기기에서 무언가를 고친 뒤 부른다. 동기화가 잠깐 뒤 보내도록 쓴다.
    var onLocalChange: (() -> Void)?
    /// 다시 읽은 뒤 부른다. 기기 알림을 다시 예약하는 데 쓴다.
    var onReload: (() -> Void)?

    // 목록과 사이드바
    /// 사이드바에서 고른 곳. 바꿀 때는 `show(place:)`를 쓴다. 아래 값들은 `loadPlaces()`가 채운다.
    var place: Place = .today
    var folders: [ListFolder] = []
    var lists: [TaskList] = []
    var tags: [Tag] = []
    /// 목록 id마다 남은 일 수. 수집함은 `""`.
    var listCounts: [String: Int] = [:]
    /// 고른 목록·태그의 남은 일.
    var placeTasks: [DoloopTask] = []
    var completedTasks: [TaskOccurrence] = []
    var trashTasks: [DoloopTask] = []
    /// 휴지통 화면의 항목: 할 일, 습관, 목록, 폴더, 태그, 모드, 루틴 묶음.
    var trashItems: [TrashItem] = []
    /// 오늘 끝낸 할 일 id. 목록 화면의 체크 표시에 쓴다.
    var doneTodayIDs: Set<String> = []
    /// 할 일 id마다 붙은 태그 id.
    var taskTags: [String: [String]] = [:]
    /// 오늘 화면의 지난 일. 하루 줄기와 따로 위에 모아 보여 준다.
    private(set) var overdueIDs: [String] = []
    /// 목록 화면을 무게로 묶어 보는가.
    var groupByWeight = false
    // 루틴
    /// 주간 띠의 신호등. 오늘 앞뒤 사흘.
    var weekLights: [LogicalDay: TrafficLight] = [:]
    /// 보고 있는 날의 모드. 기본 모드면 `nil`.
    var currentMode: Mode?
    var modes: [Mode] = []
    var routineGroups: [RoutineGroup] = []
    /// 보고 있는 날의 습관마다 지난 기록과 연속 기록.
    var histories: [String: RoutineHistory] = [:]
    var greenThreshold = DoloopStore.defaultGreenThreshold

    /// 다시 읽을 때마다 늘어난다. 저장소에서 바로 읽는 상세 칸이 이 값을 보고 다시 그린다.
    private(set) var revision = 0

    // 캘린더
    /// 캘린더에서 보는 날. 주 보기는 이 날이 든 주를, 월 보기는 이 날이 든 달을, iPhone은 이 날 하루를 보여 준다.
    var calendarFocus: LogicalDay
    var calendarIsMonth = false
    var calendarDays: [CalendarDay] = []
    /// 시간을 안 정한 일: 날짜 없는 일과 보는 기간의 시각 없는 일. 반복하는 일은 날짜를 옮길 수 없어 뺀다.
    var calendarPool: [CalendarPoolItem] = []

    /// 비행 화면의 상태. 오늘 화면과 같은 저장소와 알림을 쓴다.
    @ObservationIgnored private(set) lazy var flights = FlightModel(today: self)
    /// 루틴 순서대로 실행의 상태.
    @ObservationIgnored private(set) lazy var runs = RunModel(today: self, defaults: runDefaults)
    /// 통계 화면의 상태.
    @ObservationIgnored private(set) lazy var stats = StatsModel(today: self, defaults: runDefaults)
    @ObservationIgnored private let runDefaults: UserDefaults
    /// 오늘의 마감.
    var closing: DayClosing
    /// 오늘 비행과 실행에서 잰 시간(초).
    var trackedSeconds = 0.0
    /// 오늘 습관마다 실행에서 잰 시간(초).
    var runSeconds: [String: Double] = [:]

    private let clock: () -> Date
    private let calendar: Calendar
    /// 이미 되돌린 동작. 알림 띠와 ⌘Z로 같은 동작을 두 번 되돌리지 않게 한다.
    private var undone = Set<UUID>()

    init(store: DoloopStore, clock: @escaping () -> Date = Date.init, calendar: Calendar = .current, runDefaults: UserDefaults = .standard) {
        self.store = store
        self.runDefaults = runDefaults
        self.clock = clock
        self.calendar = calendar
        now = clock()
        let current = store.today()
        today = current
        day = current
        calendarFocus = current
        closing = DayClosing(day: current, note: "")
        reload()
    }

    var isToday: Bool { day == today }

    func currentTime() -> Date { clock() }

    // MARK: 읽기

    func reload() {
        do {
            let occurrences = try store.routines(on: day)
            var taskRows = try store.tasks(on: day).map { ($0.task, $0.isCompleted) }
            var overdue: [DoloopTask] = []
            if isToday {
                // 마감이 지난 일과 날짜 없는 일도 끝낼 때까지 오늘에 남긴다.
                let shown = Set(taskRows.map(\.0.id))
                overdue = try store.overdueTasks(before: day).filter { !shown.contains($0.id) }
                let undated = try store.undatedTasks().filter { !shown.contains($0.id) }
                taskRows += (overdue + undated).map { ($0, false) }
            }
            overdueIDs = overdue.map(\.id)
            routines = Dictionary(uniqueKeysWithValues: occurrences.map { ($0.routine.id, $0) })
            try loadRoutinePlans(occurrences)
            try loadPlaces()
            var known = Dictionary(taskRows.map { ($0.0.id, $0.0) }, uniquingKeysWith: { first, _ in first })
            for task in placeTasks + trashTasks + completedTasks.map(\.task) where known[task.id] == nil {
                known[task.id] = task
            }
            if case .task(let id)? = selection, known[id] == nil, let task = try store.task(id: id) {
                known[id] = task
            }
            tasks = known
            taskTags = try store.tagIDs(forTasks: Array(known.keys))
            let routineItems = occurrences.map { occurrence in
                TodayItem(
                    id: .routine(occurrence.routine.id),
                    kind: .routine(occurrence.status),
                    title: occurrence.version.title,
                    context: Self.habitContext(occurrence.version),
                    schedule: occurrence.version.schedule,
                    createdAt: occurrence.routine.createdAt,
                    habit: TodayItem.Habit(
                        count: occurrence.record?.count ?? 0,
                        maxCount: occurrence.version.maxCountPerDay,
                        streak: histories[occurrence.routine.id]?.streak.count ?? 0
                    )
                )
            }
            let taskItems = taskRows.map { task, isDone in
                TodayItem(
                    id: .task(task.id),
                    kind: .task(isDone: isDone, weight: task.weight, dueDay: task.dueDay),
                    title: task.title,
                    context: task.note.split(separator: "\n").first.map(String.init) ?? "",
                    schedule: task.schedule,
                    createdAt: task.createdAt
                )
            }
            items = (routineItems + taskItems).sorted(by: Self.order)
            switch selection {
            case .routine?:
                if !items.contains(where: { $0.id == selection }) { selection = nil }
            case .task(let id)?:
                if tasks[id] == nil { selection = nil }
            case nil:
                break
            }
            try flights.reload()
            try loadClosing()
            runs.reload()
            try stats.reload()
            revision += 1
            onReload?()
        } catch {
            errorMessage = "불러오지 못했습니다: \(error.localizedDescription)"
        }
    }

    /// 하루 줄기의 한 시간대. 지난 일은 따로 보여 주므로 뺀다.
    func items(in period: Period) -> [TodayItem] {
        let overdue = Set(overdueIDs)
        return items.filter { item in
            if case .task(let id) = item.id, overdue.contains(id) { return false }
            return Period(item.schedule) == period
        }
    }

    var overdueItems: [TodayItem] {
        overdueIDs.compactMap { id in items.first { $0.id == .task(id) } }
    }

    /// 지금 표시보다 위(이미 지난 쪽)에 놓을 항목인가. 시각이 있으면 시각으로, 시간대만 있으면 그 시간대가 시작됐는지로 본다.
    func isBeforeNow(_ item: TodayItem) -> Bool {
        guard isToday else { return day < today }
        let minutes = minutesFromDayStart(now)
        switch item.schedule {
        case .none: return false
        case .time(let time): return time.minutesFromDayStart <= minutes
        case .band(let band): return Self.bandStart(band) <= minutes
        }
    }

    var routineCount: Int { items.filter { if case .routine = $0.kind { true } else { false } }.count }
    var routineDoneCount: Int { items.filter { if case .routine(.done) = $0.kind { true } else { false } }.count }
    var openCount: Int { items.filter { !$0.isComplete }.count }

    /// 지금 표시를 옮기고, 새벽 4시를 넘었으면 오늘로 넘어간다. 오늘을 보고 있었으면 화면도 새 오늘로 옮긴다.
    func tick() {
        now = clock()
        let current = store.today()
        guard current != today else { return }
        let wasToday = isToday
        today = current
        if wasToday { day = current }
        if day > today { day = today }
        reload()
    }

    func show(day newDay: LogicalDay) {
        guard newDay <= today else { return }
        day = newDay
        selection = nil
        reload()
    }

    // MARK: 쓰기

    /// 습관은 빈칸과 달성 사이를, 할 일은 완료와 남음 사이를 오간다.
    /// 하루 여러 번 하는 습관은 빈칸일 때 누를 때마다 한 번씩 센다.
    func toggle(_ id: ItemID) {
        tick()
        switch id {
        case .routine(let routineID):
            guard let occurrence = routines[routineID] else { return }
            if occurrence.status == .empty, occurrence.version.maxCountPerDay > 1 {
                addCount(routineID)
            } else {
                setStatus(routineID, to: occurrence.status == .empty ? .done : .empty)
            }
        case .task(let taskID):
            guard let item = items.first(where: { $0.id == id }), case .task(let isDone, _, _) = item.kind else { return }
            let day = day
            perform {
                if isDone { try store.reopenTask(id: taskID, on: day) } else { try store.completeTask(id: taskID, on: day) }
            } toast: {
                Toast(message: "\(item.title): \(isDone ? "되돌렸습니다" : "완료했습니다")") { [store] in
                    if isDone { try store.completeTask(id: taskID, on: day) } else { try store.reopenTask(id: taskID, on: day) }
                }
            }
        }
    }

    func setStatus(_ routineID: String, to status: RoutineStatus) {
        tick()
        guard let occurrence = routines[routineID], occurrence.status != status else { return }
        let before = occurrence.status
        let beforeCount = occurrence.record?.count ?? 0
        let day = day
        selection = .routine(routineID)
        perform {
            try store.setRoutineStatus(id: routineID, on: day, to: status)
        } toast: {
            Toast(message: "\(occurrence.version.title): \(Self.statusDone(status))") { [store] in
                try store.setRoutineStatus(id: routineID, on: day, to: before, count: beforeCount)
            }
        }
    }

    /// 입력창의 한 줄을 더한다. `~`로 시작하면 습관, 아니면 오늘 할 일.
    @discardableResult
    func add(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let isHabit = text.hasPrefix("~")
        let title = isHabit ? String(text.dropFirst()).trimmingCharacters(in: .whitespaces) : text
        guard !title.isEmpty else { return false }
        tick()
        if !isToday { show(day: today) }
        var created: ItemID?
        perform {
            if isHabit {
                let routine = try store.createRoutine(RoutineDraft(title: title, repeatRule: try RepeatRule(.everyDays(1))))
                created = .routine(routine.id)
            } else {
                let task = try store.createTask(TaskDraft(title: title, dueDay: today))
                created = .task(task.id)
            }
        } toast: {
            Toast(message: "\(Josa.eulReul(title)) 추가했습니다") { [store] in
                switch created {
                case .routine(let id): try store.deleteRoutine(id: id)
                case .task(let id): try store.deleteTask(id: id)
                case nil: break
                }
            }
        }
        if let created { selection = created }
        return created != nil
    }

    func delete(_ id: ItemID) {
        tick()
        guard let item = items.first(where: { $0.id == id }) else { return }
        // 습관은 오늘부터 사라지고 지난날 기록은 남으므로, 지난날 화면에서 지우면 행이 그대로 보인다.
        if case .routine = id, !isToday {
            errorMessage = "습관은 오늘 화면에서 지울 수 있습니다"
            return
        }
        var previous: Routine?
        perform {
            switch id {
            case .routine(let routineID): previous = try store.deleteRoutine(id: routineID)
            case .task(let taskID): try store.deleteTask(id: taskID)
            }
        } toast: {
            Toast(message: "\(Josa.eulReul(item.title)) 지웠습니다") { [store] in
                switch id {
                case .routine: if let previous { try store.restoreRoutine(id: previous.id) }
                case .task(let taskID): try store.restoreTask(id: taskID)
                }
            }
        }
    }

    /// 할 일을 고친다. 폼을 열 때와 비교해 사용자가 바꾼 필드만 저장하고, 되돌릴 때도 그 필드만 되돌린다.
    /// 그 사이 다른 창이나 기기가 고친 필드는 건드리지 않는다.
    func save(task id: String, _ form: TaskForm) {
        let patch = form.patch()
        guard patch != TaskPatch() else { return }
        let undo = form.revert()
        perform {
            try store.updateTask(id: id, patch)
        } toast: {
            Toast(message: "저장했습니다") { [store] in
                try store.updateTask(id: id, undo)
            }
        }
    }

    /// 습관을 고친다. 고친 내용은 내일부터 적용되어 오늘까지의 기록은 그대로다.
    func save(routine id: String, _ form: RoutineForm) {
        do {
            let patch = try form.patch()
            guard patch != RoutinePatch() else { return }
            perform {
                try store.updateRoutine(id: id, patch)
            } toast: {
                Toast(message: "저장했습니다. 내일부터 적용됩니다", undo: nil)
            }
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    func latestVersion(ofRoutine id: String) -> RoutineVersion? {
        try? store.versions(ofRoutine: id).last
    }

    /// 알림 띠의 "실행 취소". 같은 동작이 ⌘Z 기록 맨 위에 있으면 그쪽으로 되돌려 기록에서도 빠지게 한다.
    func undo() {
        guard let toast, let undo = toast.undo else { return }
        if let undoManager, undoManager.canUndo, undoManager.undoActionName == toast.message {
            undoManager.undo()
        } else {
            apply(undo, id: toast.id)
        }
    }

    private func apply(_ undo: @MainActor () throws -> Void, id: UUID) {
        guard undone.insert(id).inserted else { return }
        if toast?.id == id { toast = nil }
        do {
            try undo()
            onLocalChange?()
        } catch {
            errorMessage = Self.message(for: error)
        }
        reload()
    }

    func dismissToast(_ id: Toast.ID) {
        if toast?.id == id { toast = nil }
    }

    // MARK: 내부

    func perform(_ change: () throws -> Void, toast makeToast: () -> Toast) {
        do {
            try change()
            let made = makeToast()
            toast = made
            if let undo = made.undo {
                undoManager?.registerUndo(withTarget: self) { model in
                    MainActor.assumeIsolated { model.apply(undo, id: made.id) }
                }
                undoManager?.setActionName(made.message)
            }
            onLocalChange?()
        } catch {
            errorMessage = Self.message(for: error)
        }
        reload()
    }

    static func message(for error: Error) -> String {
        switch error as? DoloopError {
        case .emptyTitle: "이름을 입력하세요"
        case .futureDay: "아직 오지 않은 날은 기록할 수 없습니다"
        case .beforeStart: "습관을 만들기 전 날짜입니다"
        case .notScheduled: "그날 할 일이 아닙니다"
        case .repeatNeedsDueDay: "반복하는 일은 마감을 비울 수 없습니다"
        case .deleted, .notFound: "이미 지운 항목입니다"
        case .repeatNeverOccurs: "이 반복은 오는 날이 없습니다"
        case .unsupportedRepeat: "습관에는 쓸 수 없는 반복입니다"
        case .pastDay: "지난 날은 바꿀 수 없습니다"
        case .nameTaken: "같은 이름이 이미 있어 되살리지 않았습니다"
        case .slotTaken: "그 시간에 다른 일정이 있습니다"
        case .flightInProgress: "이미 비행 중입니다. 먼저 착륙하거나 포기하세요"
        case .flightState: "비행 상태가 바뀌어 할 수 없습니다"
        case .invalidAirport: "이 공항으로는 비행할 수 없습니다"
        case .wrongDeparture: "지금 있는 공항에서만 출발할 수 있습니다"
        case .outsideCalendar: "7시부터 23시 사이에만 놓을 수 있습니다"
        default: "저장하지 못했습니다: \(error.localizedDescription)"
        }
    }

    static func statusDone(_ status: RoutineStatus) -> String {
        switch status {
        case .done: "달성했습니다"
        case .rest: "쉬는 날로 표시했습니다"
        case .skipped: "건너뛰었습니다"
        case .empty: "비웠습니다"
        }
    }

    private static func order(_ a: TodayItem, _ b: TodayItem) -> Bool {
        (sortMinutes(a.schedule), a.createdAt, a.title) < (sortMinutes(b.schedule), b.createdAt, b.title)
    }

    /// 시각이 있으면 그 시각, 시간대만 있으면 시간대 시작, 없으면 맨 뒤.
    private static func sortMinutes(_ schedule: Schedule) -> Int {
        switch schedule {
        case .none: Int.max
        case .band(let band): bandStart(band)
        case .time(let time): time.minutesFromDayStart
        }
    }

    /// 새벽 4시부터 센 분. 아침 4시, 낮 12시, 저녁 18시에 시작한다.
    static func bandStart(_ band: TimeBand) -> Int {
        switch band {
        case .morning: 0
        case .day: 8 * 60
        case .evening: 14 * 60
        }
    }

    func minutesFromDayStart(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return (minutes - DayBoundary.startHour * 60 + 24 * 60) % (24 * 60)
    }
}
