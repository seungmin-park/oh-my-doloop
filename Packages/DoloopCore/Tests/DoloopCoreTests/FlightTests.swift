import Foundation
import Testing
@testable import DoloopCore

private let airports = AirportDirectory.shared
private func airport(_ code: String) -> Airport { airports.airport(code)! }

@Suite("공항과 거리")
struct AirportTests {
    @Test("공항 목록을 읽고 한국어·영어·코드로 찾는다")
    func directory() {
        #expect(airports.airports.count > 2_000)
        #expect(airport("GMP").city == "서울")
        #expect(airports.search("김포").map(\.code) == ["GMP"])
        #expect(airports.search("gimpo").map(\.code).contains("GMP"))
        #expect(airports.search("sin").first?.code == "SIN")
        #expect(airports.search("도쿄 하네다").map(\.code) == ["HND"])
        #expect(airports.search("  ").isEmpty)
        #expect(airports.nearest(latitude: 33.5, longitude: 126.5, within: 50)?.code == "CJU")
        #expect(airports.nearest(latitude: 30, longitude: -160, within: 300) == nil)
    }

    @Test("대권 거리와 비행 시간")
    func distance() {
        let km = FlightRules.distanceKm(from: airport("GMP"), to: airport("CJU"))
        #expect(abs(km - 451) < 5)
        #expect(FlightRules.minutes(forKm: km) == 49)
        #expect(FlightRules.minutes(forKm: 10) == 20)
        #expect(FlightRules.radiusKm(forMinutes: 15) == 0)
        #expect(abs(FlightRules.radiusKm(forMinutes: 75) - 800) < 0.001)
        // 날짜 변경선을 넘어도 짧은 쪽으로 잰다.
        #expect(abs(FlightRules.distanceKm(from: airport("ICN"), to: airport("LAX")) - 9_640) < 60)
    }

    @Test("항로 위의 점은 두 공항에서 시작하고 끝난다")
    func position() {
        let (a, b) = (airport("ICN"), airport("LAX"))
        #expect(abs(FlightRules.position(from: a, to: b, fraction: 0).latitude - a.latitude) < 0.001)
        #expect(abs(FlightRules.position(from: a, to: b, fraction: 1).longitude - b.longitude) < 0.001)
        // 태평양 항로의 가운데는 두 공항보다 북쪽이다.
        #expect(FlightRules.position(from: a, to: b, fraction: 0.5).latitude > 45)
    }

    @Test("지구본 항로는 두 공항에서 지표에 닿고 가운데가 솟는다")
    func globePath() {
        let (a, b) = (airport("ICN"), airport("LAX"))
        func length(_ v: SIMD3<Double>) -> Double { (v * v).sum().squareRoot() }
        let arc = FlightRules.globePath(from: a, to: b, lifted: true, steps: 10)
        #expect(arc.count == 11)
        #expect(abs(length(arc[0]) - 1) < 1e-9 && abs(length(arc[10]) - 1) < 1e-9)
        #expect(length(arc[5]) > 1.2)
        #expect(abs(arc[0].y - sin(a.latitude * .pi / 180)) < 1e-9)
        #expect(FlightRules.globePath(from: a, to: b, lifted: false).allSatisfy { abs(length($0) - 1) < 1e-9 })
    }

    @Test("계획 시간 안의 목적지만 시간순으로 나온다")
    func destinations() {
        let list = airports.destinations(from: airport("GMP"), within: 60)
        #expect(list.contains { $0.id == "CJU" })
        #expect(!list.contains { $0.id == "HND" || $0.id == "GMP" })
        #expect(list.map(\.minutes) == list.map(\.minutes).sorted())
        #expect(airports.minimumMinutes(from: airport("GMP")) == 20)
    }

    @Test("외딴 공항은 가장 가까운 공항까지가 최소 시간이다")
    func remote() {
        let lone = AirportDirectory(tsv: "AAA\tA\tA\tXX\t0\t0\t\t\nBBB\tB\tB\tXX\t0\t10\t\t\n")
        #expect(lone.minimumMinutes(from: lone.airport("AAA")!) == 98)
        var generator = SystemRandomNumberGenerator()
        #expect(lone.randomDestination(from: lone.airport("AAA")!, near: 20, using: &generator)?.id == "BBB")
        #expect(lone.randomDestination(from: lone.airport("AAA")!, near: 20, excluding: "BBB", using: &generator) == nil)
    }
}

@Suite("비행")
struct FlightTests {
    /// 김포 → 제주. 계획 49분.
    private let jeju = FlightPlan(origin: "GMP", destination: "CJU", seat: "3A")

    private func at(_ time: String) -> Date { instant("2026-11-23 \(time)") }

    @Test("이륙하면 시간과 거리가 사건에서 계산된다")
    func flying() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        #expect(try store.currentAirport() == nil)
        let flight = try store.takeOff(jeju)
        #expect(flight.plannedMinutes == 49)
        #expect(flight.day == day("2026-11-23"))
        let half = flight.progress(at: at("10:20"))
        #expect(half.phase == .flying)
        #expect(half.flownSeconds == 1_200)
        #expect(half.remainingSeconds == 29 * 60)
        #expect(abs(half.flownKm - flight.distanceKm * 20 / 49) < 0.001)
        #expect(try store.activeFlight()?.id == flight.id)
        #expect(throws: DoloopError.flightInProgress) { try store.takeOff(jeju) }
    }

    @Test("정지한 시간은 세지 않고 지연으로 남는다")
    func pause() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        let id = try store.takeOff(jeju).id
        clock.set("2026-11-23 10:10")
        try store.pauseFlight(id: id)
        #expect(throws: DoloopError.flightState) { try store.pauseFlight(id: id) }
        clock.set("2026-11-23 10:25")
        #expect(try store.flight(id: id)!.progress(at: clock.now).phase == .paused)
        let flight = try store.resumeFlight(id: id)
        let progress = flight.progress(at: at("10:30"))
        #expect(progress.flownSeconds == 900)
        #expect(progress.pausedSeconds == 900)
        let end = flight.progress(at: at("12:00"))
        #expect(end.phase == .arrived)
        #expect(end.endedAt == at("11:04"))
        #expect(end.delaySeconds == 900)
    }

    @Test("도착해도 스스로 끝나지 않고, 늦게 연장해도 연장한 시간이 그대로 남는다")
    func extend() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        let id = try store.takeOff(jeju).id
        #expect(throws: DoloopError.flightState) { try store.extendFlight(id: id, minutes: 5) }
        #expect(throws: DoloopError.flightState) { try store.landFlight(id: id, .done) }
        clock.set("2026-11-23 11:30")
        #expect(try store.activeFlight()?.progress(at: clock.now).phase == .arrived)
        #expect(throws: DoloopError.flightState) { try store.abandonFlight(id: id) }
        #expect(throws: DoloopError.invalidCount) { try store.extendFlight(id: id, minutes: 0) }
        let extended = try store.extendFlight(id: id, minutes: 10)
        let progress = extended.progress(at: at("11:34"))
        #expect(progress.phase == .flying)
        #expect(progress.remainingSeconds == 360)
        #expect(progress.fraction == 1)
        #expect(progress.flownKm == extended.distanceKm)
        clock.set("2026-11-23 12:00")
        let landed = try store.landFlight(id: id, .done).flight.progress(at: at("15:00"))
        #expect(landed.phase == .landed(.done))
        #expect(landed.flownSeconds == 59 * 60)
        #expect(landed.endedAt == at("11:40"))
        #expect(throws: DoloopError.flightState) { try store.extendFlight(id: id, minutes: 5) }
    }

    @Test("착륙하면 도착지에서, 포기하면 출발지에서 다음 비행을 한다")
    func nextOrigin() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        let first = try store.takeOff(jeju).id
        clock.set("2026-11-23 10:10")
        try store.abandonFlight(id: first)
        #expect(try store.currentAirport() == "GMP")
        let second = try store.takeOff(jeju).id
        clock.set("2026-11-23 11:10")
        try store.landFlight(id: second, .skipped)
        #expect(try store.currentAirport() == "CJU")
        #expect(throws: DoloopError.wrongDeparture) { try store.takeOff(jeju) }
        let third = try store.takeOff(FlightPlan(origin: "CJU", destination: "FUK")).id
        clock.set("2026-11-23 11:20")
        try store.abandonFlight(id: third)
        #expect(try store.currentAirport() == "CJU")
        #expect(throws: DoloopError.invalidAirport) { try store.takeOff(FlightPlan(origin: "CJU", destination: "CJU")) }
        #expect(throws: DoloopError.invalidAirport) { try store.takeOff(FlightPlan(origin: "CJU", destination: "???")) }
    }

    @Test("방문한 공항의 첫 방문일, 횟수, 머문 시간을 센다")
    func visits() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        #expect(try store.airportVisits().isEmpty)
        /// 이륙하고 한 시간 뒤 착륙한다.
        func fly(_ from: String, _ to: String, _ start: String, _ end: String) throws {
            clock.set(start)
            let id = try store.takeOff(FlightPlan(origin: from, destination: to)).id
            clock.set(end)
            try store.landFlight(id: id, .done)
        }
        try fly("GMP", "CJU", "2026-11-23 10:00", "2026-11-23 11:00")
        // 첫 출발지는 도착한 적이 없어도 한 번 들른 곳이다.
        #expect(try store.airportVisits().last == AirportVisit(code: "GMP", firstDay: day("2026-11-23"), count: 1, staySeconds: 0))
        // 포기한 비행은 떠난 것이 아니다.
        clock.set("2026-11-23 12:00")
        let given = try store.takeOff(FlightPlan(origin: "CJU", destination: "GMP")).id
        clock.set("2026-11-23 12:20")
        try store.abandonFlight(id: given)
        try fly("CJU", "GMP", "2026-11-24 10:49", "2026-11-24 12:00")
        try fly("GMP", "CJU", "2026-11-25 10:00", "2026-11-25 11:00")
        clock.set("2026-11-25 11:49")
        let list = try store.airportVisits()
        #expect(list.map(\.code) == ["CJU", "GMP"])
        #expect(list.map(\.count) == [2, 2])
        #expect(list[0].firstDay == day("2026-11-23"))
        // 10:49에 닿아 다음 날 10:49에 떠났고, 두 번째는 10:49부터 지금까지 한 시간이다.
        #expect(list[0].staySeconds == 25 * 3_600)
        // 나는 동안에는 늘지 않는다.
        try store.takeOff(FlightPlan(origin: "CJU", destination: "GMP"))
        clock.set("2026-11-25 12:10")
        #expect(try store.airportVisits()[0].staySeconds == 25 * 3_600)
    }

    @Test("착륙한 비행만 거리에 더하고, 배경 카드는 다른 기기로 간다")
    func mileage() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(device: "mac", clock: clock)
        #expect(try store.mileage().unlocked.isEmpty)
        let given = try store.takeOff(jeju).id
        clock.set("2026-11-23 10:30")
        try store.abandonFlight(id: given)
        #expect(try store.mileage().totalKm == 0)
        let flight = try store.takeOff(jeju)
        clock.set("2026-11-23 11:30")
        try store.landFlight(id: flight.id, .skipped)
        #expect(try store.mileage().totalKm == flight.distanceKm)
        #expect(try store.mileage().unlocked == [.firstFlight])
        #expect(try store.homeCard() == nil)
        try store.setHomeCard(.firstFlight)
        let other = try makeStore(device: "iphone")
        try other.importBatch(name: "1", entries: try store.changeLog())
        #expect(try other.homeCard() == .firstFlight)
        try store.setHomeCard(nil)
        #expect(try store.homeCard() == nil)
    }

    @Test("카드 기준에 닿으면 열리고 다음 카드까지 남은 거리를 센다")
    func cards() {
        let close = Mileage(totalKm: 4_626)
        #expect(close.unlocked == [.firstFlight])
        #expect(close.next == .singapore)
        #expect(close.remainingKm == 1)
        #expect(Mileage(totalKm: 4_627).unlocked == [.firstFlight, .singapore])
        #expect(Mileage(totalKm: 4_627).progress == 0)
        let all = Mileage(totalKm: 900_000)
        #expect(all.unlocked.count == MileageCard.allCases.count)
        #expect(all.next == nil && all.remainingKm == nil && all.progress == 1)
    }

    @Test("도시 카드의 기준은 두 도시 공항 사이의 가장 짧은 거리라서, 어느 공항으로 날아도 직항 한 편이면 열린다")
    func cityCards() throws {
        for (card, codes) in [(MileageCard.singapore, ["SIN"]), (.newYork, ["JFK", "LGA"])] {
            let distances = ["GMP", "ICN"].flatMap { seoul in
                codes.map { FlightRules.distanceKm(from: airport(seoul), to: airport($0)) }
            }
            #expect(card.thresholdKm == (try #require(distances.min())).rounded(.down))
            #expect(distances.allSatisfy { Mileage(totalKm: $0).unlocked.contains(card) })
        }
    }

    @Test("먼 카드의 기준은 적도 둘레와 지구–달 평균 거리의 배수다")
    func globeCards() {
        #expect(MileageCard.threeLaps.thresholdKm == MileageCard.equator.thresholdKm * 3)
        #expect(MileageCard.moonRoundTrip.thresholdKm == MileageCard.moon.thresholdKm * 2)
        #expect(MileageCard.allCases.map(\.thresholdKm) == MileageCard.allCases.map(\.thresholdKm).sorted())
    }

    @Test("5분이 안 돼 포기한 비행은 기록 목록에서 빠지고 사건은 남는다")
    func shortFlight() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        let short = try store.takeOff(jeju).id
        clock.set("2026-11-23 10:04")
        try store.pauseFlight(id: short)
        clock.set("2026-11-23 10:30")
        try store.abandonFlight(id: short)
        #expect(try store.flightLog().isEmpty)
        #expect(try store.flight(id: short)?.events.count == 3)
        #expect(try store.activeFlight() == nil)
        let long = try store.takeOff(jeju).id
        clock.set("2026-11-23 10:35")
        try store.abandonFlight(id: long)
        #expect(try store.flightLog().map(\.id) == [long])
    }

    @Test("자정을 넘긴 새벽 이륙은 전날 비행이다")
    func lateNight() throws {
        let store = try makeStore(clock: TestClock("2026-11-24 03:50"))
        #expect(try store.takeOff(jeju).day == day("2026-11-23"))
    }

    @Test("할 일과 습관을 여러 개 연결하고 메모를 고친다")
    func links() throws {
        let store = try makeStore()
        let task = try store.createTask(TaskDraft(title: "보고서")).id
        let routine = try store.createRoutine(RoutineDraft(title: "읽기", repeatRule: try daily()), startDay: day("2026-11-20")).id
        var plan = jeju
        plan.links = [FlightLink(.routine, id: routine), FlightLink(.task, id: task), FlightLink(.routine, id: routine)]
        let flight = try store.takeOff(plan)
        #expect(flight.links == [FlightLink(.routine, id: routine), FlightLink(.task, id: task)])
        #expect(flight.seat == "3A")
        try store.updateFlightNote(id: flight.id, "조용했다")
        #expect(try store.flight(id: flight.id)?.note == "조용했다")
        let other = try makeStore()
        var missing = jeju
        missing.links = [FlightLink(.task, id: "없음")]
        #expect(throws: DoloopError.notFound) { try other.takeOff(missing) }
        #expect(try other.activeFlight() == nil)
    }

    @Test("착륙과 연결 기록을 함께 남기고, 못 남긴 항목을 돌려준다")
    func landingRecords() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        let routine = try store.createRoutine(RoutineDraft(title: "읽기", repeatRule: try daily()), startDay: day("2026-11-20")).id
        let task = try store.createTask(TaskDraft(title: "보고서")).id
        let gone = try store.createTask(TaskDraft(title: "지울 일")).id
        var plan = jeju
        plan.links = [FlightLink(.routine, id: routine), FlightLink(.task, id: task), FlightLink(.task, id: gone)]
        let id = try store.takeOff(plan).id
        try store.deleteTask(id: gone)
        clock.set("2026-11-23 11:00")
        let landed = try store.landFlight(id: id, .done, done: Set(plan.links))
        #expect(landed.missed == [FlightLink(.task, id: gone)])
        #expect(try store.record(ofRoutine: routine, on: day("2026-11-23"))?.status == .done)
        #expect(try store.task(id: task)?.completedDay == day("2026-11-23"))
        #expect(throws: DoloopError.flightState) { try store.landFlight(id: id, .done, done: Set(plan.links)) }
    }

    @Test("시계가 뒤로 가도 사건 순서가 지켜진다")
    func clockBack() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        let id = try store.takeOff(jeju).id
        clock.set("2026-11-23 09:00")
        #expect(try store.pauseFlight(id: id).progress(at: clock.now).phase == .paused)
        #expect(try store.resumeFlight(id: id).progress(at: clock.now).phase == .flying)
    }

    @Test("시계가 미래로 갔다 돌아와도 나중에 착륙한 곳에서 출발한다")
    func clockFromFuture() throws {
        let clock = TestClock("2027-11-23 10:00")
        let store = try makeStore(clock: clock)
        let first = try store.takeOff(jeju).id
        clock.set("2027-11-23 11:00")
        try store.landFlight(id: first, .done)
        clock.set("2026-11-23 10:00")
        let second = try store.takeOff(FlightPlan(origin: "CJU", destination: "FUK")).id
        clock.set("2026-11-23 11:00")
        try store.landFlight(id: second, .done)
        #expect(try store.currentAirport() == "FUK")
    }

    @Test("지금 있는 공항이 목록에서 빠지면 출발지를 새로 고른다")
    func closedAirport() throws {
        let clock = TestClock("2026-11-23 10:00")
        let store = try makeStore(clock: clock)
        let id = try store.takeOff(jeju).id
        clock.set("2026-11-23 11:00")
        try store.landFlight(id: id, .done)
        let later = AirportDirectory(tsv: "AAA\tA\tA\tXX\t0\t0\t\t\nBBB\tB\tB\tXX\t0\t1\t\t\n")
        #expect(try store.takeOff(FlightPlan(origin: "AAA", destination: "BBB"), airports: later).origin == "AAA")
    }

    @Test("두 기기에서 겹쳐 연장하면 한 번만 더한다")
    func mergeExtend() throws {
        let (clockA, clockB) = (TestClock("2026-11-23 10:00"), TestClock("2026-11-23 10:00"))
        let a = try makeStore(device: "mac", clock: clockA)
        let b = try makeStore(device: "iphone", clock: clockB)
        let id = try a.takeOff(jeju).id
        try exchange(a, b, 1)
        clockA.set("2026-11-23 10:50")
        try a.extendFlight(id: id, minutes: 10)
        clockB.set("2026-11-23 10:51")
        try b.extendFlight(id: id, minutes: 10)
        try exchange(a, b, 2)
        #expect(try a.flight(id: id) == b.flight(id: id))
        #expect(try a.flight(id: id)?.progress(at: at("11:00")).phase == .arrived)
        #expect(try a.flight(id: id)?.progress(at: at("11:00")).totalSeconds == 59 * 60)
    }

    /// 두 저장소의 기록을 서로 넣는다.
    private func exchange(_ a: DoloopStore, _ b: DoloopStore, _ round: Int) throws {
        let (fromA, fromB) = (try a.changeLog(), try b.changeLog())
        try b.importBatch(name: "a\(round)", entries: fromA)
        // 순서가 뒤집혀 와도 결과가 같다.
        try a.importBatch(name: "b\(round)", entries: fromB.reversed())
    }

    @Test("두 기기의 사건을 합쳐도 정지 시간이 남고 결과가 같다")
    func merge() throws {
        let (clockA, clockB) = (TestClock("2026-11-23 10:00"), TestClock("2026-11-23 10:00"))
        let a = try makeStore(device: "mac", clock: clockA)
        let b = try makeStore(device: "iphone", clock: clockB)
        let id = try a.takeOff(jeju).id
        try exchange(a, b, 1)
        // 오프라인에서 양쪽이 겹쳐 정지하고 재개한다.
        clockA.set("2026-11-23 10:10")
        try a.pauseFlight(id: id)
        clockB.set("2026-11-23 10:12")
        try b.pauseFlight(id: id)
        clockB.set("2026-11-23 10:20")
        try b.resumeFlight(id: id)
        try exchange(a, b, 2)
        let (left, right) = (try a.flight(id: id)!, try b.flight(id: id)!)
        #expect(left == right)
        let progress = left.progress(at: at("10:30"))
        #expect(progress.phase == .flying)
        #expect(progress.flownSeconds == 1_200)
        #expect(progress.pausedSeconds == 600)
    }

    @Test("한쪽은 달성, 다른 쪽은 나중에 건너뛰기로 착륙해도 습관의 달성이 남는다")
    func mergeOutcomes() throws {
        let (clockA, clockB) = (TestClock("2026-11-23 10:00"), TestClock("2026-11-23 10:00"))
        let a = try makeStore(device: "mac", clock: clockA)
        let b = try makeStore(device: "iphone", clock: clockB)
        let routine = try a.createRoutine(RoutineDraft(title: "읽기", repeatRule: try daily()), startDay: day("2026-11-20")).id
        var plan = jeju
        plan.links = [FlightLink(.routine, id: routine)]
        let id = try a.takeOff(plan).id
        try exchange(a, b, 1)
        clockA.set("2026-11-23 10:50")
        try a.landFlight(id: id, .done, done: Set(plan.links))
        clockB.set("2026-11-23 10:55")
        try b.landFlight(id: id, .skipped)
        #expect(try b.record(ofRoutine: routine, on: day("2026-11-23"))?.status == .skipped)
        try exchange(a, b, 2)
        for store in [a, b] {
            #expect(try store.flight(id: id)?.progress(at: at("12:00")).phase == .landed(.done))
            #expect(try store.record(ofRoutine: routine, on: day("2026-11-23"))?.status == .done)
        }
    }

    @Test("한쪽에서 정지한 비행을 다른 쪽에서 착륙하면 거리는 전부, 시간은 정지를 빼고 센다")
    func mergePauseAndLand() throws {
        let (clockA, clockB) = (TestClock("2026-11-23 10:00"), TestClock("2026-11-23 10:00"))
        let a = try makeStore(device: "mac", clock: clockA)
        let b = try makeStore(device: "iphone", clock: clockB)
        let id = try a.takeOff(jeju).id
        try exchange(a, b, 1)
        clockA.set("2026-11-23 10:10")
        try a.pauseFlight(id: id)
        clockB.set("2026-11-23 10:50")
        try b.landFlight(id: id, .done)
        try exchange(a, b, 2)
        for store in [a, b] {
            let flight = try store.flight(id: id)!
            let progress = flight.progress(at: at("12:00"))
            #expect(progress.phase == .landed(.done))
            #expect(progress.flownKm == flight.distanceKm)
            #expect(progress.fraction == 1)
            #expect(progress.flownSeconds == 600)
            #expect(progress.pausedSeconds == 2_400)
        }
    }

    @Test("한쪽은 포기하고 한쪽은 착륙하면 먼저 끝낸 쪽으로 두 기기가 같아진다")
    func mergeEnd() throws {
        let (clockA, clockB) = (TestClock("2026-11-23 10:00"), TestClock("2026-11-23 10:00"))
        let a = try makeStore(device: "mac", clock: clockA)
        let b = try makeStore(device: "iphone", clock: clockB)
        let id = try a.takeOff(jeju).id
        try exchange(a, b, 1)
        clockA.set("2026-11-23 11:00")
        try a.landFlight(id: id, .done)
        clockB.set("2026-11-23 10:20")
        try b.abandonFlight(id: id)
        try exchange(a, b, 2)
        for store in [a, b] {
            #expect(try store.flight(id: id)?.progress(at: at("12:00")).phase == .abandoned)
            #expect(try store.currentAirport() == "GMP")
        }
    }

    @Test("오프라인에서 따로 이륙한 두 비행이 모두 남고 하나씩 끝낼 수 있다")
    func twoActive() throws {
        let (clockA, clockB) = (TestClock("2026-11-23 10:00"), TestClock("2026-11-23 10:05"))
        let a = try makeStore(device: "mac", clock: clockA)
        let b = try makeStore(device: "iphone", clock: clockB)
        let first = try a.takeOff(jeju).id
        let second = try b.takeOff(FlightPlan(origin: "GMP", destination: "PUS")).id
        try exchange(a, b, 1)
        clockA.set("2026-11-23 10:15")
        #expect(try a.activeFlight()?.id == second)
        try a.abandonFlight(id: second)
        #expect(try a.activeFlight()?.id == first)
    }

    @Test("이륙 사건이 아직 오지 않은 비행은 건너뛴다")
    func partial() throws {
        let a = try makeStore(device: "mac")
        let b = try makeStore(device: "iphone")
        _ = try a.takeOff(jeju)
        let entries = try a.changeLog()
        try b.importBatch(name: "1", entries: entries.filter { $0.entity == "flight" })
        #expect(try b.activeFlight() == nil)
        #expect(try b.currentAirport() == nil)
        try b.importBatch(name: "2", entries: entries.filter { $0.entity != "flight" })
        #expect(try b.activeFlight() == a.activeFlight())
    }
}
