import DoloopCore
import Foundation
import Observation

/// 비행 화면의 상태와 동작. 탑승 준비, 좌석, 탑승권을 거쳐 이륙하고 착륙까지 이어진다.
/// 이륙한 뒤의 상태는 저장소의 사건에서 계산하므로 앱을 껐다 켜도, 다른 기기에서도 이어진다.
@MainActor @Observable
final class FlightModel {
    /// 이륙하기 전의 단계.
    enum Stage: Hashable {
        case booking, seat, pass, takeoff
    }

    enum BookingMode: CaseIterable, Hashable {
        case time, random, search

        var title: String {
            switch self {
            case .time: "시간으로"
            case .random: "무작위"
            case .search: "검색"
            }
        }
    }

    /// 비행에 연결할 수 있는 할 일이나 습관.
    struct Choice: Identifiable, Hashable {
        let link: FlightLink
        let title: String
        let color: Int?
        var id: FlightLink { link }
    }

    static let step = 5
    /// 고른 시간 앞뒤로 이만큼 차이 나는 목적지를 목록에 보인다.
    static let window = 10

    @ObservationIgnored private unowned let today: TodayModel
    @ObservationIgnored let airports: AirportDirectory
    @ObservationIgnored private var names: [FlightLink: Choice] = [:]

    private(set) var stage: Stage = .booking
    private(set) var mode: BookingMode = .time
    private(set) var origin: Airport?
    /// 출발지에서 갈 수 있는 모든 공항. 비행 시간이 짧은 순서다.
    private(set) var reachable: [FlightDestination] = []
    private(set) var minutes = 50
    private(set) var destination: FlightDestination?
    var query = ""
    private(set) var seat: String?
    private(set) var links: [FlightLink] = []
    /// 끝나지 않은 비행.
    private(set) var active: Flight?
    /// 방금 이 기기에서 끝낸 비행. 결과 화면을 닫을 때까지 보여 준다.
    private(set) var finished: Flight?
    /// 방금 착륙하면서 기록하지 못한 연결. 비행 중에 지웠거나 그날 할 일이 아니게 됐다.
    private(set) var missed: [FlightLink] = []

    // 비행 기록
    /// 비행 기록 화면을 보고 있는가. 진행 중 비행이 있으면 비행이 먼저 보인다.
    private(set) var showingLog = false
    /// 끝난 비행. 최근 이륙부터다.
    private(set) var log: [Flight] = []
    private(set) var visits: [AirportVisit] = []
    /// 누적 비행 거리와 열린 카드.
    private(set) var mileage = Mileage(totalKm: 0)
    /// 탑승 준비 화면의 배경으로 고른 카드.
    private(set) var homeCard: MileageCard?
    /// 방금 착륙하면서 새로 열린 카드.
    private(set) var newCards: [MileageCard] = []
    var logFilter: LogFilter = .all
    var logOldestFirst = false

    struct RouteLegendEntry: Hashable {
        let name: String
        let color: Int?
    }

    enum LogFilter: CaseIterable, Hashable {
        case all, done, skipped, abandoned

        var title: String {
            switch self {
            case .all: "모두"
            case .done: "달성"
            case .skipped: "건너뜀"
            case .abandoned: "포기"
            }
        }

        func matches(_ phase: FlightProgress.Phase) -> Bool {
            switch self {
            case .all: true
            case .done: phase == .landed(.done)
            case .skipped: phase == .landed(.skipped)
            case .abandoned: phase == .abandoned
            }
        }
    }

    init(today: TodayModel, airports: AirportDirectory = .shared) {
        self.today = today
        self.airports = airports
    }

    // MARK: 읽기

    /// 저장소에서 진행 중 비행과 지금 공항을 다시 읽는다. `TodayModel.reload()`가 부른다.
    func reload() throws {
        names = [:]
        active = try today.store.activeFlight()
        if active != nil { finished = nil }
        // 목록에서 빠진 공항에 있으면 출발지를 새로 고르게 한다.
        if let code = try today.store.currentAirport(), let airport = airports.airport(code), airport != origin {
            depart(from: airport)
        }
        mileage = try today.store.mileage()
        // 기준이 바뀌어 다시 잠긴 카드는 배경으로 쓰지 않는다.
        homeCard = try today.store.homeCard().flatMap { mileage.unlocked.contains($0) ? $0 : nil }
        if showingLog { try loadLog() }
        // 그 사이 지웠거나 끝낸 항목은 연결에서 뺀다.
        if active == nil, today.isToday {
            let open = Set(choices.map(\.link))
            links.removeAll { !open.contains($0) }
        }
    }

    /// 좌석을 고르는 중부터 이륙 직전까지.
    var isPreparing: Bool { active == nil && finished == nil && !showingLog && stage != .booking }

    func city(_ code: String) -> String { airports.airport(code)?.city ?? code }

    var store: DoloopStore { today.store }

    var progress: FlightProgress? { active?.progress(at: today.currentTime()) }

    /// 첫 출발지는 사용자가 고른다.
    func depart(from airport: Airport) {
        origin = airport
        reachable = airports.destinations(from: airport)
        destination = nil
        stage = .booking
        query = ""
        setMinutes(minutes)
    }

    // MARK: 목적지

    var minimumMinutes: Int { Self.roundedUp(reachable.first?.minutes ?? FlightRules.minimumMinutes) }
    var maximumMinutes: Int { Self.roundedUp(reachable.last?.minutes ?? FlightRules.minimumMinutes) }

    private static func roundedUp(_ minutes: Int) -> Int { (minutes + step - 1) / step * step }

    var nearby: [FlightDestination] {
        reachable.filter { abs($0.minutes - minutes) <= Self.window }
    }

    var found: [FlightDestination] {
        let order = Dictionary(uniqueKeysWithValues: airports.search(query).enumerated().map { ($1.code, $0) })
        return reachable.filter { order[$0.id] != nil }.sorted { order[$0.id]! < order[$1.id]! }
    }

    /// 시간을 바꾼다. 고른 목적지가 그 시간대에서 벗어나면 가장 가까운 곳으로 바꾼다.
    func setMinutes(_ value: Int) {
        minutes = min(maximumMinutes, max(minimumMinutes, value))
        let near = nearby
        if let destination, near.contains(destination) { return }
        destination = near.min { (abs($0.minutes - minutes), $0.distanceKm) < (abs($1.minutes - minutes), $1.distanceKm) }
    }

    func setMode(_ new: BookingMode) {
        mode = new
    }

    /// 목적지를 고른다. 검색이나 지도에서 골랐으면 시간도 그 공항에 맞춘다.
    func choose(_ new: FlightDestination) {
        destination = new
        if abs(new.minutes - minutes) > Self.window {
            minutes = min(maximumMinutes, max(minimumMinutes, Self.roundedUp(new.minutes)))
        }
    }

    func draw() {
        guard let origin else { return }
        var generator = SystemRandomNumberGenerator()
        if let drawn = airports.randomDestination(from: origin, near: minutes, tolerance: Self.window, excluding: destination?.id, using: &generator) {
            choose(drawn)
        }
    }

    // MARK: 좌석과 연결

    /// 오늘 아직 안 한 할 일과 습관.
    var choices: [Choice] {
        today.items.filter { !$0.isComplete }.compactMap { item in
            switch item.id {
            case .task(let id): choice(FlightLink(.task, id: id))
            case .routine(let id): choice(FlightLink(.routine, id: id))
            }
        }
    }

    func pick(seat new: String) {
        seat = new
    }

    func toggle(_ link: FlightLink) {
        if let index = links.firstIndex(of: link) { links.remove(at: index) } else { links.append(link) }
    }

    /// 연결한 항목의 이름과 색. 할 일은 목록의, 습관은 묶음의 색을 따른다.
    func choice(_ link: FlightLink) -> Choice {
        if let known = names[link] { return known }
        var title: String?
        var color: Int?
        switch link.owner {
        case .task:
            if let task = try? today.store.task(id: link.ownerID) {
                title = task.title
                color = today.lists.first { $0.id == task.listID }?.color
            }
        case .routine:
            if let version = today.latestVersion(ofRoutine: link.ownerID) {
                title = version.title
                color = today.routineGroups.first { $0.id == version.groupID }?.color
            }
        }
        let made = Choice(link: link, title: title ?? "지운 일", color: color)
        names[link] = made
        return made
    }

    /// 여러 개를 연결했으면 첫 항목의 색을 쓴다.
    func color(of links: [FlightLink]) -> Int? {
        links.first.flatMap { choice($0).color }
    }

    func summary(of links: [FlightLink]) -> String {
        guard let first = links.first else { return "연결한 일 없음" }
        return choice(first).title + (links.count > 1 ? " 외 \(links.count - 1)개" : "")
    }

    // MARK: 비행 기록

    /// 고르던 좌석과 연결은 그대로 둔다.
    func openLog() {
        finished = nil
        missed = []
        showingLog = true
        do { try loadLog() } catch { today.errorMessage = TodayModel.message(for: error) }
    }

    func closeLog() {
        showingLog = false
    }

    private func loadLog() throws {
        log = try today.store.flightLog()
        visits = try today.store.airportVisits()
    }

    /// 지구본에 그리는 비행. 포기한 비행은 도착하지 않았으므로 뺀다.
    var flownRoutes: [Flight] {
        let now = today.currentTime()
        return log.filter { $0.progress(at: now).phase != .abandoned }
    }

    /// 지구본의 항로. 같은 두 공항 사이는 왕복이나 여러 번 난 비행도 한 줄이고, 가장 최근 비행의 색을 쓴다.
    var globeRoutes: [Flight] {
        Self.routes(of: flownRoutes)
    }

    static func routes(of flights: [Flight]) -> [Flight] {
        var seen: Set<Set<String>> = []
        return flights.sorted { $0.takeoffAt > $1.takeoffAt }.filter { seen.insert([$0.origin, $0.destination]).inserted }
    }

    func setHomeCard(_ card: MileageCard?) {
        change { try today.store.setHomeCard(card) }
    }

    /// 항로 색의 범례: 목록·묶음 이름과 색. 첫 연결 항목의 색을 쓰므로 그 항목이 속한 곳이다.
    /// 이름이 같아도 색이 다르면 따로 보인다.
    var routeLegend: [RouteLegendEntry] { legend(of: globeRoutes) }

    func legend(of routes: [Flight]) -> [RouteLegendEntry] {
        var seen: Set<RouteLegendEntry> = []
        return routes.compactMap { flight in
            let entry = flight.links.first.map { RouteLegendEntry(name: place(of: $0) ?? "그 밖", color: choice($0).color) } ?? RouteLegendEntry(name: "그 밖", color: nil)
            return seen.insert(entry).inserted ? entry : nil
        }
    }

    private func place(of link: FlightLink) -> String? {
        switch link.owner {
        case .task:
            let list = (try? today.store.task(id: link.ownerID))?.listID
            return today.lists.first { $0.id == list }?.name
        case .routine:
            let group = today.latestVersion(ofRoutine: link.ownerID)?.groupID
            return today.routineGroups.first { $0.id == group }?.title
        }
    }

    /// 걸러 내고 정렬한 비행 기록.
    var shownLog: [Flight] {
        let now = today.currentTime()
        let matching = log.filter { logFilter.matches($0.progress(at: now).phase) }
        return logOldestFirst ? matching.reversed() : matching
    }

    /// 메모를 고친다. 바뀌지 않았으면 저장하지 않는다.
    func saveNote(_ note: String, for id: String) {
        guard let flight = log.first(where: { $0.id == id }), flight.note != note else { return }
        change { try today.store.updateFlightNote(id: id, note) }
    }

    // MARK: 단계

    func go(_ new: Stage) {
        switch new {
        case .booking: break
        case .seat:
            guard destination != nil else { return }
            // 지난 날을 보고 있었으면 오늘 할 일을 고를 수 있게 돌아온다.
            if !today.isToday { today.show(day: today.today) }
        case .pass, .takeoff:
            guard destination != nil, seat != nil else { return }
        }
        stage = new
    }

    /// 결과 화면을 닫고 다음 비행을 준비한다.
    func prepareNext() {
        showingLog = false
        finished = nil
        missed = []
        newCards = []
        resetPlan()
    }

    private func resetPlan() {
        stage = .booking
        seat = nil
        links = []
    }

    // MARK: 비행

    func takeOff() {
        guard let origin, let destination, active == nil else { return }
        change {
            _ = try today.store.takeOff(FlightPlan(origin: origin.code, destination: destination.id, seat: seat, links: links), airports: airports)
            resetPlan()
        }
    }

    func pause() { change { if let active { _ = try today.store.pauseFlight(id: active.id) } } }
    func resume() { change { if let active { _ = try today.store.resumeFlight(id: active.id) } } }
    func extend(by minutes: Int) { change { if let active { _ = try today.store.extendFlight(id: active.id, minutes: minutes) } } }

    func abandon() {
        guard let active else { return }
        change {
            finished = try today.store.abandonFlight(id: active.id)
            missed = []
            newCards = []
        }
    }

    /// 착륙한다. 달성이면 고른 습관은 한 번 한 것으로, 고른 할 일은 끝낸 것으로 기록한다.
    func land(_ outcome: FlightOutcome, done: Set<FlightLink>) {
        guard let active else { return }
        change {
            let landed = try today.store.landFlight(id: active.id, outcome, done: done)
            finished = landed.flight
            missed = landed.missed
            let before = mileage.unlocked
            newCards = try today.store.mileage().unlocked.filter { !before.contains($0) }
        }
    }

    private func change(_ body: () throws -> Void) {
        do {
            try body()
            today.onLocalChange?()
        } catch {
            today.errorMessage = TodayModel.message(for: error)
        }
        today.reload()
    }
}
