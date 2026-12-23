import Foundation
import GRDB

/// 비행: 이륙, 비행 중 조작, 착륙, 기록.
extension DoloopStore {
    /// 비행을 시작한다. 거리와 계획 시간은 두 공항에서 정한다.
    @discardableResult
    public func takeOff(_ plan: FlightPlan, airports: AirportDirectory = .shared) throws -> Flight {
        guard let origin = airports.airport(plan.origin), let destination = airports.airport(plan.destination) else {
            throw DoloopError.invalidAirport
        }
        let distance = FlightRules.distanceKm(from: origin, to: destination)
        guard distance > 0 else { throw DoloopError.invalidAirport }
        let id = newID()
        let day = today()
        return try write { db, log in
            let flights = try Self.fetchFlights(db)
            let now = Date(timeIntervalSince1970: Double(log.now) / 1_000)
            guard !flights.contains(where: { !$0.progress(at: now).isFinished }) else { throw DoloopError.flightInProgress }
            // 지금 있는 공항이 목록에서 빠졌으면(폐항 등) 출발지를 새로 고를 수 있다.
            if let current = Self.currentAirport(flights), airports.airport(current) != nil, current != origin.code { throw DoloopError.wrongDeparture }
            var links: [FlightLink] = []
            for link in plan.links where !links.contains(link) {
                try Self.requireActive(db, table: link.owner.rawValue, id: link.ownerID)
                links.append(link)
            }
            try log.apply(db, .flight, id: id, fields: [
                "origin": origin.code.databaseValue,
                "destination": destination.code.databaseValue,
                "distance_km": distance.databaseValue,
                "planned_minutes": FlightRules.minutes(forKm: distance).databaseValue,
                "day": day.description.databaseValue,
                "seat": plan.seat.fieldValue,
                "note": "".databaseValue,
            ])
            for (index, link) in links.enumerated() {
                try log.apply(db, .flightLink, id: "\(id):\(link.owner.rawValue):\(link.ownerID)", fields: [
                    "flight_id": id.databaseValue,
                    "owner_type": link.owner.rawValue.databaseValue,
                    "owner_id": link.ownerID.databaseValue,
                    "sort_order": Double(index).databaseValue,
                ])
            }
            try addEvent(db, log, flightID: id, kind: "takeoff", at: log.now)
            return try Self.fetchFlight(db, id: id)
        }
    }

    @discardableResult
    public func pauseFlight(id: String) throws -> Flight {
        try record(id: id, kind: "pause") { $0 == .flying }
    }

    @discardableResult
    public func resumeFlight(id: String) throws -> Flight {
        try record(id: id, kind: "resume") { $0 == .paused }
    }

    /// 도착한 뒤 더 난다.
    @discardableResult
    public func extendFlight(id: String, minutes: Int) throws -> Flight {
        guard minutes > 0 else { throw DoloopError.invalidCount }
        return try record(id: id, kind: "extend", minutes: minutes) { $0 == .arrived }
    }

    @discardableResult
    public func abandonFlight(id: String) throws -> Flight {
        try record(id: id, kind: "abandon") { $0 == .flying || $0 == .paused }
    }

    /// 도착한 비행을 달성이나 건너뛰기로 끝내고, 연결한 항목을 이륙한 날에 함께 기록한다.
    /// 달성이면 `done`의 습관은 한 번 한 것으로, 할 일은 끝낸 것으로 남긴다. 건너뛰기면 기록이 없는 습관만 건너뜀으로 남긴다.
    /// - Returns: 끝난 비행과 기록하지 못한 연결. 비행 중에 지웠거나 그날 할 일이 아니게 된 항목이다.
    @discardableResult
    public func landFlight(id: String, _ outcome: FlightOutcome, done: Set<FlightLink> = []) throws -> (flight: Flight, missed: [FlightLink]) {
        try write { db, log in
            let flight = try record(db, log, id: id, kind: outcome.rawValue) { $0 == .arrived }
            var missed: [FlightLink] = []
            for link in flight.links where outcome == .skipped || done.contains(link) {
                do {
                    try recordLink(db, log, link, outcome: outcome, of: flight)
                } catch let error as DoloopError where [.notFound, .deleted, .notScheduled, .beforeStart, .afterFinish].contains(error) {
                    missed.append(link)
                }
            }
            return (flight, missed)
        }
    }

    private func recordLink(_ db: Database, _ log: ChangeWriter, _ link: FlightLink, outcome: FlightOutcome, of flight: Flight) throws {
        let day = flight.day
        switch link.owner {
        case .task:
            if outcome == .done { try completeTask(db, log, id: link.ownerID, day: day) }
        case .routine:
            // 이미 달성·쉼·건너뜀으로 고른 습관은 바꾸지 않는다.
            let existing = try Self.fetchRecord(db, routineID: link.ownerID, day: day)
            guard existing == nil || existing?.status == .empty else { return }
            if outcome == .done {
                _ = try addRoutineCount(db, log, id: link.ownerID, day: day)
            } else {
                // 다른 기기에서 같은 비행을 달성으로 착륙했으면 그 달성이 남도록, 이륙할 때 적은 것처럼 앞당겨 남긴다.
                let early = log.backdated(to: flight.events[0].recordedAt)
                _ = try setRoutineStatus(db, early, id: link.ownerID, day: day, to: .skipped)
            }
        }
    }

    public func updateFlightNote(id: String, _ note: String) throws {
        try write { db, log in
            _ = try Self.fetchFlight(db, id: id)
            try log.apply(db, .flight, id: id, fields: ["note": note.databaseValue])
        }
    }

    public func flight(id: String) throws -> Flight? {
        try dbQueue.read { db in try Self.fetchFlights(db, id: id).first }
    }

    /// 끝나지 않은 비행. 두 기기에서 따로 이륙해 둘이면 나중에 이륙한 것이고, 그것을 끝내면 남은 것이 나온다.
    public func activeFlight() throws -> Flight? {
        let now = clock()
        return try dbQueue.read { db in try Self.fetchFlights(db).last { !$0.progress(at: now).isFinished } }
    }

    /// 끝난 비행을 최근 이륙부터. 잠깐 날다 포기한 비행은 뺀다.
    public func flightLog() throws -> [Flight] {
        let now = clock()
        return try dbQueue.read { db in
            try Self.fetchFlights(db).reversed().filter { flight in
                let progress = flight.progress(at: now)
                guard progress.isFinished else { return false }
                return progress.phase != .abandoned || progress.flownSeconds >= FlightRules.minimumLoggedSeconds
            }
        }
    }

    /// 방문한 공항들. 가장 최근에 들른 곳부터다. 첫 출발지도 넣고, 포기한 비행은 떠난 것으로 치지 않는다.
    public func airportVisits() throws -> [AirportVisit] {
        let now = clock()
        let flights = try dbQueue.read { db in try Self.fetchFlights(db) }
        // 지금 나는 중이면 마지막 공항에는 그 비행이 이륙할 때까지만 머물렀다.
        let leaving = flights.last { !$0.progress(at: now).isFinished }?.takeoffAt ?? now
        let landed = flights
            .compactMap { flight in flight.landingOrder.map { (order: $0, flight: flight) } }
            .sorted { ($0.order, $0.flight.id) < ($1.order, $1.flight.id) }
            .map(\.flight)
        var visits: [String: AirportVisit] = [:]
        var recent: [String] = []
        func visit(_ code: String, on day: LogicalDay, staying seconds: Double) {
            let known = visits[code]
            visits[code] = AirportVisit(
                code: code,
                firstDay: known.map { min($0.firstDay, day) } ?? day,
                count: (known?.count ?? 0) + 1,
                staySeconds: (known?.staySeconds ?? 0) + max(0, seconds)
            )
            recent.removeAll { $0 == code }
            recent.append(code)
        }
        for (index, flight) in landed.enumerated() {
            // 첫 출발지처럼 비행으로 도착하지 않은 곳도 들른 것으로 친다. 언제부터 있었는지 모르므로 머문 시간은 0이다.
            if index == 0 || landed[index - 1].destination != flight.origin {
                visit(flight.origin, on: flight.day, staying: 0)
            }
            let arrived = flight.progress(at: now).endedAt ?? flight.takeoffAt
            let left = index + 1 < landed.count ? landed[index + 1].takeoffAt : leaving
            visit(flight.destination, on: flight.day, staying: left.timeIntervalSince(arrived))
        }
        return recent.reversed().compactMap { visits[$0] }
    }

    /// 착륙한 비행의 거리를 모두 더한 값.
    public func mileage() throws -> Mileage {
        let flights = try dbQueue.read { db in try Self.fetchFlights(db) }
        return Mileage(totalKm: flights.reduce(0) { $0 + ($1.landingOrder == nil ? 0 : $1.distanceKm) })
    }

    /// 탑승 준비 화면의 배경으로 고른 카드. 두 기기가 같은 값을 쓰도록 동기화한다.
    public func homeCard() throws -> MileageCard? {
        let text = try dbQueue.read { db in try String.fetchOne(db, sql: "SELECT value FROM setting WHERE id = 'home_card'") }
        return text.flatMap(Int.init).flatMap(MileageCard.init(rawValue:))
    }

    public func setHomeCard(_ card: MileageCard?) throws {
        try write { db, log in
            try log.apply(db, .setting, id: "home_card", fields: ["value": (card.map { String($0.rawValue) } ?? "").databaseValue])
        }
    }

    /// 지금 있는 공항 코드. 비행한 적이 없으면 `nil`이고, 첫 출발지는 사용자가 고른다.
    /// 공항 목록이 바뀌어 목록에 없는 코드일 수도 있다. 그때도 출발지를 새로 고른다.
    public func currentAirport() throws -> String? {
        try dbQueue.read { db in Self.currentAirport(try Self.fetchFlights(db)) }
    }

    /// 가장 나중에 착륙한 비행의 도착지. 착륙한 적이 없으면 마지막으로 출발한 곳에 머문다.
    private static func currentAirport(_ flights: [Flight]) -> String? {
        let landed = flights.compactMap { flight in flight.landingOrder.map { (order: $0, flight: flight) } }
        return landed.max { ($0.order, $0.flight.id) < ($1.order, $1.flight.id) }?.flight.destination ?? flights.last?.origin
    }

    // MARK: 사건

    private func record(id: String, kind: String, minutes: Int = 0, when allowed: (FlightProgress.Phase) -> Bool) throws -> Flight {
        try write { db, log in try record(db, log, id: id, kind: kind, minutes: minutes, when: allowed) }
    }

    private func record(_ db: Database, _ log: ChangeWriter, id: String, kind: String, minutes: Int = 0, when allowed: (FlightProgress.Phase) -> Bool) throws -> Flight {
        let flight = try Self.fetchFlight(db, id: id)
        // 시계가 뒤로 갔거나 다른 기기의 시계가 앞서도 새 사건이 앞선 사건보다 나중에 오게 한다.
        let last = Int64((flight.events[flight.events.count - 1].at.timeIntervalSince1970 * 1_000).rounded())
        let at = max(log.now, last + 1)
        guard allowed(flight.progress(at: Date(timeIntervalSince1970: Double(at) / 1_000)).phase) else {
            throw DoloopError.flightState
        }
        try addEvent(db, log, flightID: id, kind: kind, at: at, minutes: minutes)
        return try Self.fetchFlight(db, id: id)
    }

    private func addEvent(_ db: Database, _ log: ChangeWriter, flightID: String, kind: String, at: Int64, minutes: Int = 0) throws {
        try log.apply(db, .flightEvent, id: newID(), fields: [
            "flight_id": flightID.databaseValue,
            "kind": kind.databaseValue,
            "at": at.databaseValue,
            "minutes": minutes.databaseValue,
        ])
    }

    // MARK: 읽기

    private static func fetchFlight(_ db: Database, id: String) throws -> Flight {
        guard let flight = try fetchFlights(db, id: id).first else { throw DoloopError.notFound }
        return flight
    }

    /// 이륙한 순서. 동기화가 덜 끝나 필드나 이륙 사건이 없는 비행은 건너뛴다.
    private static func fetchFlights(_ db: Database, id: String? = nil) throws -> [Flight] {
        let filter = id == nil ? "" : "AND flight_id = :id"
        let arguments: StatementArguments = id.map { ["id": $0] } ?? StatementArguments()

        var events: [String: [FlightEvent]] = [:]
        for row in try Row.fetchAll(db, sql: """
            SELECT flight_event.*, (
                SELECT MIN(timestamp) FROM change_log
                WHERE entity = 'flight_event' AND entity_id = flight_event.id AND field = 'kind'
            ) AS recorded_at
            FROM flight_event
            WHERE flight_id IS NOT NULL AND kind IS NOT NULL AND at IS NOT NULL AND minutes IS NOT NULL \(filter)
            """, arguments: arguments) {
            guard let kind = eventKind(row["kind"], minutes: row["minutes"]) else { continue }
            events[row["flight_id"], default: []].append(FlightEvent(id: row["id"], kind: kind, at: row.date("at"), recordedAt: row["recorded_at"] ?? 0))
        }

        var links: [String: [FlightLink]] = [:]
        for row in try Row.fetchAll(db, sql: """
            SELECT * FROM flight_link
            WHERE flight_id IS NOT NULL AND owner_type IS NOT NULL AND owner_id IS NOT NULL \(filter)
            ORDER BY sort_order, id
            """, arguments: arguments) {
            guard let owner = FlightLinkOwner(rawValue: row["owner_type"]) else { continue }
            links[row["flight_id"], default: []].append(FlightLink(owner, id: row["owner_id"]))
        }

        return try Row.fetchAll(db, sql: """
            SELECT * FROM flight
            WHERE origin IS NOT NULL AND destination IS NOT NULL AND distance_km IS NOT NULL
              AND planned_minutes IS NOT NULL AND day IS NOT NULL \(id == nil ? "" : "AND id = :id")
            """, arguments: arguments)
            .compactMap { row -> Flight? in
                let flightID: String = row["id"]
                let sorted = (events[flightID] ?? []).sorted(by: FlightEvent.isEarlier)
                // 이륙보다 앞선 사건은 이륙이 아직 도착하지 않은 것이거나 잘못된 값이다.
                guard let start = sorted.firstIndex(where: { $0.kind == .takeoff }) else { return nil }
                let note: String? = row["note"]
                return Flight(
                    id: flightID,
                    origin: row["origin"],
                    destination: row["destination"],
                    distanceKm: row["distance_km"],
                    plannedMinutes: row["planned_minutes"],
                    day: try row.day("day"),
                    seat: row["seat"],
                    note: note ?? "",
                    links: links[flightID] ?? [],
                    events: Array(sorted[start...])
                )
            }
            .sorted { ($0.takeoffAt, $0.id) < ($1.takeoffAt, $1.id) }
    }

    private static func eventKind(_ text: String, minutes: Int) -> FlightEvent.Kind? {
        switch text {
        case "takeoff": .takeoff
        case "pause": .pause
        case "resume": .resume
        case "extend": .extend(minutes: minutes)
        case "abandon": .abandon
        default: FlightOutcome(rawValue: text).map { .land($0) }
        }
    }
}
