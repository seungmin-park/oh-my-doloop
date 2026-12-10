import Foundation
import Testing
@testable import DoloopCore

/// 오늘은 2026-11-23 월요일 17:40이다.
@Suite("신호등")
struct TrafficLightTests {
    private func store(_ titles: [String], start: String = "2026-11-16") throws -> (DoloopStore, [String]) {
        let store = try makeStore()
        let ids = try titles.map { try store.createRoutine(RoutineDraft(title: $0, repeatRule: try daily()), startDay: day(start)).id }
        return (store, ids)
    }

    private func light(_ store: DoloopStore, _ text: String) throws -> DaySummary {
        try #require(try store.daySummaries(from: day(text), through: day(text)).first)
    }

    @Test("비율 = (달성 + 쉼 × 0.5) ÷ (예정 − 건너뜀)")
    func ratio() throws {
        let (store, ids) = try store(["가", "나", "다", "라", "마"])
        try store.setRoutineStatus(id: ids[0], on: day("2026-11-20"), to: .done)
        try store.setRoutineStatus(id: ids[1], on: day("2026-11-20"), to: .done)
        try store.setRoutineStatus(id: ids[2], on: day("2026-11-20"), to: .rest)
        try store.setRoutineStatus(id: ids[3], on: day("2026-11-20"), to: .skipped)
        let summary = try light(store, "2026-11-20")
        #expect(summary.totalCount == 4)
        #expect(summary.ratio == 2.5 / 4)
        #expect(summary.light == .green)
    }

    @Test("초록 기준과 그 1/3인 노랑 기준")
    func thresholds() throws {
        let (store, ids) = try store(["가", "나", "다", "라", "마", "바"])
        // 6개 중 4개(67%) 초록, 2개(33%) 노랑, 1개(17%) 빨강
        for id in ids.prefix(4) { try store.setRoutineStatus(id: id, on: day("2026-11-17"), to: .done) }
        for id in ids.prefix(2) { try store.setRoutineStatus(id: id, on: day("2026-11-18"), to: .done) }
        try store.setRoutineStatus(id: ids[0], on: day("2026-11-19"), to: .done)
        #expect(try light(store, "2026-11-17").light == .green)
        #expect(try light(store, "2026-11-18").light == .yellow)
        #expect(try light(store, "2026-11-19").light == .red)
        #expect(try light(store, "2026-11-21").light == .red)

        try store.setGreenThreshold(90)
        #expect(try store.greenThreshold() == 90)
        #expect(try light(store, "2026-11-17").light == .yellow)
        #expect(try light(store, "2026-11-18").light == .yellow)
        #expect(throws: DoloopError.invalidCount) { try store.setGreenThreshold(0) }
    }

    @Test("예정이 없거나 모두 건너뛴 날은 색이 없다")
    func emptyDenominator() throws {
        let (store, ids) = try store(["가"])
        try store.setRoutineStatus(id: ids[0], on: day("2026-11-20"), to: .skipped)
        #expect(try light(store, "2026-11-20").light == .empty)
        #expect(try light(store, "2026-11-20").ratio == nil)
        #expect(try light(store, "2026-11-10").light == .empty)
    }

    @Test("모두 쉰 날은 쉼 색이다")
    func restDay() throws {
        let (store, ids) = try store(["가", "나"])
        try store.setRoutineStatus(id: ids[0], on: day("2026-11-20"), to: .rest)
        try store.setRoutineStatus(id: ids[1], on: day("2026-11-20"), to: .rest)
        #expect(try light(store, "2026-11-20").light == .rest)
    }

    @Test("오늘은 끝나지 않아서 빨강을 칠하지 않고, 오지 않은 날은 비운다")
    func todayAndFuture() throws {
        let (store, ids) = try store(["가", "나"])
        #expect(try light(store, "2026-11-23").light == .empty)
        try store.setRoutineStatus(id: ids[0], to: .done)
        try store.setRoutineStatus(id: ids[1], to: .done)
        #expect(try light(store, "2026-11-23").light == .green)
        #expect(try light(store, "2026-11-24").light == .empty)
    }

    @Test("주 n회는 기록한 날만 센다")
    func weeklyCountsOnlyRecorded() throws {
        let store = try makeStore()
        let daily = try store.createRoutine(RoutineDraft(title: "매일", repeatRule: try daily()), startDay: day("2026-11-16"))
        let weekly = try store.createRoutine(RoutineDraft(title: "주 2회", repeatRule: try RepeatRule(.timesPerWeek(2))), startDay: day("2026-11-16"))
        try store.setRoutineStatus(id: daily.id, on: day("2026-11-17"), to: .done)
        #expect(try light(store, "2026-11-17").totalCount == 1)
        try store.setRoutineStatus(id: weekly.id, on: day("2026-11-18"), to: .done)
        try store.setRoutineStatus(id: daily.id, on: day("2026-11-18"), to: .done)
        #expect(try light(store, "2026-11-18").totalCount == 2)
        #expect(try light(store, "2026-11-18").light == .green)
    }

    @Test("습관을 고쳐도 지난 날의 신호등은 그대로다")
    func versionsKeepPast() throws {
        let clock = TestClock("2026-11-20 20:00")
        let store = try makeStore(clock: clock)
        let a = try store.createRoutine(RoutineDraft(title: "가", repeatRule: try daily()), startDay: day("2026-11-16"))
        _ = try store.createRoutine(RoutineDraft(title: "나", repeatRule: try daily()), startDay: day("2026-11-16"))
        try store.setRoutineStatus(id: a.id, on: day("2026-11-18"), to: .done)
        let before = try store.daySummaries(from: day("2026-11-16"), through: day("2026-11-19"))
        try store.updateRoutine(id: a.id, RoutinePatch(repeatRule: try RepeatRule(.everyWeeks(1, on: [.saturday]))))
        clock.set("2026-11-23 17:40")
        #expect(try store.daySummaries(from: day("2026-11-16"), through: day("2026-11-19")) == before)
    }
}

@Suite("연속 기록")
struct StreakTests {
    private func routine(_ store: DoloopStore, start: String = "2026-11-10", rule: RepeatRule? = nil) throws -> String {
        try store.createRoutine(RoutineDraft(title: "습관", repeatRule: try rule ?? daily()), startDay: day(start)).id
    }

    private func mark(_ store: DoloopStore, _ id: String, _ days: ClosedRange<Int>, _ status: RoutineStatus) throws {
        for value in days {
            try store.setRoutineStatus(id: id, on: day(String(format: "2026-11-%02d", value)), to: status)
        }
    }

    @Test("달성을 세고, 쉼과 건너뜀은 끊지 않는다")
    func restKeeps() throws {
        let store = try makeStore()
        let id = try routine(store, start: "2026-11-18")
        try mark(store, id, 18...19, .done)
        try mark(store, id, 20...20, .rest)
        try mark(store, id, 21...21, .skipped)
        try mark(store, id, 22...22, .done)
        let streak = try store.routineHistory(id: id).streak
        #expect(streak.count == 3)
        #expect(streak.startDay == day("2026-11-18"))
        #expect(streak.brokenCount == nil)
    }

    @Test("오늘 비어 있어도 끊기지 않는다")
    func todayOpen() throws {
        let store = try makeStore()
        let id = try routine(store, start: "2026-11-21")
        try mark(store, id, 21...22, .done)
        #expect(try store.routineHistory(id: id).streak.count == 2)
        try store.setRoutineStatus(id: id, to: .done)
        #expect(try store.routineHistory(id: id).streak.count == 3)
    }

    @Test("빠진 날에 방패가 없으면 끊기고 끊긴 기록이 남는다")
    func breaks() throws {
        let store = try makeStore()
        let id = try routine(store, start: "2026-11-19")
        try mark(store, id, 19...20, .done)
        try mark(store, id, 22...22, .done)
        let history = try store.routineHistory(id: id)
        #expect(history.streak.count == 1)
        #expect(history.streak.brokenCount == 2)
        #expect(history.streak.brokenDay == day("2026-11-21"))
        #expect(history.streak.best == 2)
        #expect(history.marks[day("2026-11-21")] == .missed)
    }

    @Test("3일 연속마다 방패를 얻고(최대 2개) 빠진 하루를 막는다")
    func shields() throws {
        let clock = TestClock("2026-11-19 10:00")
        let store = try makeStore(clock: clock)
        let id = try routine(store, start: "2026-11-10")
        try mark(store, id, 10...18, .done)
        var streak = try store.routineHistory(id: id).streak
        #expect(streak.count == 9)
        #expect(streak.shields == 2)
        clock.set("2026-11-23 17:40")

        // 19, 20을 비우면 방패 둘로 막고, 21도 비우면 끊긴다.
        try mark(store, id, 22...22, .done)
        let history = try store.routineHistory(id: id)
        streak = history.streak
        #expect(history.marks[day("2026-11-19")] == .shielded)
        #expect(history.marks[day("2026-11-20")] == .shielded)
        #expect(history.marks[day("2026-11-21")] == .missed)
        #expect(streak.count == 1)
        #expect(streak.brokenCount == 9)
        #expect(streak.shields == 0)
    }

    @Test("방패로 막으면 연속이 이어진다")
    func shieldKeepsStreak() throws {
        let store = try makeStore()
        let id = try routine(store, start: "2026-11-17")
        try mark(store, id, 17...19, .done)
        try mark(store, id, 21...22, .done)
        let streak = try store.routineHistory(id: id).streak
        #expect(streak.count == 5)
        #expect(streak.startDay == day("2026-11-17"))
        #expect(streak.shields == 0)
    }

    @Test("예정이 없는 날은 빠진 날이 아니다")
    func unscheduledDays() throws {
        let store = try makeStore()
        let id = try routine(store, start: "2026-11-16", rule: try RepeatRule(.everyWeeks(1, on: [.monday, .wednesday, .friday])))
        try mark(store, id, 16...16, .done)
        try mark(store, id, 18...18, .done)
        try mark(store, id, 20...20, .done)
        let history = try store.routineHistory(id: id)
        #expect(history.streak.count == 3)
        #expect(history.marks[day("2026-11-17")] == nil)
    }

    @Test("주 n회는 다 지난 주에 모자라면 한 번 빠진 것이다")
    func weekly() throws {
        let store = try makeStore()
        let id = try routine(store, start: "2026-11-09", rule: try RepeatRule(.timesPerWeek(2)))
        try mark(store, id, 10...10, .done)
        try mark(store, id, 12...12, .done)
        let history = try store.routineHistory(id: id)
        #expect(history.marks[day("2026-11-15")] == nil)
        #expect(history.marks[day("2026-11-22")] == .missed)
        #expect(history.streak.count == 0)
        #expect(history.streak.brokenCount == 2)
    }

    @Test("고른 지난 날짜에 기록하면 그날로 들어가 연속이 다시 이어진다")
    func backfill() throws {
        let store = try makeStore()
        let id = try routine(store, start: "2026-11-19")
        try mark(store, id, 19...20, .done)
        try mark(store, id, 22...22, .done)
        #expect(try store.routineHistory(id: id).streak.count == 1)
        try mark(store, id, 21...21, .done)
        #expect(try store.routineHistory(id: id).streak.count == 4)
    }
}

@Suite("모드")
struct ModeTests {
    @Test("모드를 고른 습관은 그 모드인 날에만 나온다")
    func filter() throws {
        let store = try makeStore()
        let travel = try store.createMode(name: "여행")
        let always = try store.createRoutine(RoutineDraft(title: "물 마시기", repeatRule: try daily()))
        let home = try store.createRoutine(RoutineDraft(title: "요가", repeatRule: try daily(), modeIDs: [Mode.defaultID]))
        let trip = try store.createRoutine(RoutineDraft(title: "여행 일기", repeatRule: try daily(), modeIDs: [travel.id]))

        #expect(Set(try store.routines(on: day("2026-11-23")).map(\.routine.id)) == [always.id, home.id])
        try store.setMode(travel.id, on: [day("2026-11-23")])
        #expect(try store.mode(on: day("2026-11-23")) == travel)
        #expect(Set(try store.routines(on: day("2026-11-23")).map(\.routine.id)) == [always.id, trip.id])
        #expect(throws: DoloopError.notScheduled) { try store.setRoutineStatus(id: home.id, to: .done) }

        try store.setMode(nil, on: [day("2026-11-23")])
        #expect(try store.mode(on: day("2026-11-23")) == nil)
    }

    @Test("날짜를 예약하고, 지난 날은 바꿀 수 없다")
    func schedule() throws {
        let store = try makeStore()
        let travel = try store.createMode(name: "여행")
        try store.setMode(travel.id, on: [day("2026-11-27"), day("2026-11-28")])
        #expect(try store.modeSchedule(from: day("2026-11-23"), through: day("2026-11-30")).map(\.day) == [day("2026-11-27"), day("2026-11-28")])
        #expect(throws: DoloopError.pastDay) { try store.setMode(travel.id, on: [day("2026-11-22")]) }
    }

    @Test("모드를 지워도 지난 날의 모드는 그대로다")
    func deleteKeepsPast() throws {
        let clock = TestClock("2026-11-21 10:00")
        let store = try makeStore(clock: clock)
        let travel = try store.createMode(name: "여행")
        let trip = try store.createRoutine(RoutineDraft(title: "여행 일기", repeatRule: try daily(), modeIDs: [travel.id]))
        try store.setMode(travel.id, on: [day("2026-11-21"), day("2026-11-22"), day("2026-11-24")])
        clock.set("2026-11-23 17:40")
        let before = try store.routines(on: day("2026-11-22"))
        try store.deleteMode(id: travel.id)
        #expect(try store.routines(on: day("2026-11-22")) == before)
        #expect(before.map(\.routine.id) == [trip.id])
        #expect(try store.mode(on: day("2026-11-24")) == nil)
        #expect(try store.modes().isEmpty)
    }

    @Test("습관의 모드를 바꾸면 내일부터 적용되고 지난 연속 기록은 그대로다")
    func versioned() throws {
        let store = try makeStore()
        let travel = try store.createMode(name: "여행")
        let routine = try store.createRoutine(RoutineDraft(title: "요가", repeatRule: try daily()), startDay: day("2026-11-20"))
        try store.setRoutineStatus(id: routine.id, on: day("2026-11-20"), to: .done)
        let before = try store.routineHistory(id: routine.id)
        try store.updateRoutine(id: routine.id, RoutinePatch(modeIDs: [travel.id]))
        #expect(try store.routines(on: day("2026-11-23")).count == 1)
        #expect(try store.routines(on: day("2026-11-24")).isEmpty)
        #expect(try store.routineHistory(id: routine.id) == before)
    }

    @Test("주 n회는 모드 때문에 나오지 않은 날만큼 덜 요구한다")
    func weeklyRespectsModes() throws {
        let clock = TestClock("2026-11-09 10:00")
        let store = try makeStore(clock: clock)
        let travel = try store.createMode(name: "여행")
        let routine = try store.createRoutine(RoutineDraft(title: "운동", repeatRule: try RepeatRule(.timesPerWeek(2)), modeIDs: [Mode.defaultID]))
        // 11월 9~15일은 내내 여행, 16~21일은 여행이고 22일 하루만 기본 모드다.
        try store.setMode(travel.id, on: (0..<13).map { day("2026-11-09").adding(days: $0) })
        clock.set("2026-11-22 10:00")
        try store.setRoutineStatus(id: routine.id, to: .done)
        clock.set("2026-11-23 17:40")
        let history = try store.routineHistory(id: routine.id)
        #expect(history.marks[day("2026-11-15")] == nil)
        #expect(history.marks[day("2026-11-22")] == .done)
        #expect(history.streak.count == 1)
    }

    @Test("기록을 시작한 날은 모드를 바꿔도 이어서 채운다")
    func recordedDayIgnoresModeChange() throws {
        let store = try makeStore()
        let travel = try store.createMode(name: "여행")
        let routine = try store.createRoutine(RoutineDraft(title: "물", repeatRule: try daily(), maxCountPerDay: 2, modeIDs: [Mode.defaultID]))
        try store.addRoutineCount(id: routine.id)
        try store.setMode(travel.id, on: [day("2026-11-23")])
        #expect(try store.addRoutineCount(id: routine.id)?.status == .done)
    }

    @Test("지운 모드를 담은 습관도 다른 필드를 고칠 수 있다")
    func deletedModeStillSaves() throws {
        let store = try makeStore()
        let travel = try store.createMode(name: "여행")
        let routine = try store.createRoutine(RoutineDraft(title: "일기", repeatRule: try daily(), modeIDs: [travel.id]))
        try store.deleteMode(id: travel.id)
        try store.updateRoutine(id: routine.id, RoutinePatch(modeIDs: [travel.id, Mode.defaultID]))
        #expect(try store.versions(ofRoutine: routine.id).last?.modeIDs == [travel.id, Mode.defaultID])
    }

    @Test("그 모드에만 나오는 습관을 찾는다")
    func onlyInMode() throws {
        let store = try makeStore()
        let travel = try store.createMode(name: "여행")
        let only = try store.createRoutine(RoutineDraft(title: "여행 일기", repeatRule: try daily(), modeIDs: [travel.id]))
        _ = try store.createRoutine(RoutineDraft(title: "물", repeatRule: try daily(), modeIDs: [travel.id, Mode.defaultID]))
        _ = try store.createRoutine(RoutineDraft(title: "요가", repeatRule: try daily()))
        let gone = try store.createRoutine(RoutineDraft(title: "지운 습관", repeatRule: try daily(), modeIDs: [travel.id]))
        try store.deleteRoutine(id: gone.id)
        // 함께 고른 다른 모드가 이미 지워졌으면 이 모드가 마지막이다.
        let camping = try store.createMode(name: "캠핑")
        let last = try store.createRoutine(RoutineDraft(title: "별 보기", repeatRule: try daily(), modeIDs: [travel.id, camping.id]))
        #expect(try store.routinesOnly(inMode: travel.id).map(\.routineID) == [only.id])
        try store.deleteMode(id: camping.id)
        #expect(Set(try store.routinesOnly(inMode: travel.id).map(\.routineID)) == [only.id, last.id])
    }

    @Test("모드 예약이 다른 기기로 합쳐진다")
    func sync() throws {
        let mac = try makeStore(device: "mac")
        let phone = try makeStore(device: "iphone")
        let travel = try mac.createMode(name: "여행")
        try mac.setMode(travel.id, on: [day("2026-11-25")])
        try mac.setGreenThreshold(75)
        try phone.importBatch(name: "mac/1", entries: try mac.changeLog())
        #expect(try phone.mode(on: day("2026-11-25"))?.name == "여행")
        #expect(try phone.greenThreshold() == 75)
    }
}

@Suite("묶음과 하루 여러 번")
struct RoutineGroupTests {
    @Test("묶음을 만들고 습관을 넣는다. 묶음을 지워도 습관은 남는다")
    func groups() throws {
        let store = try makeStore()
        let morning = try store.createRoutineGroup(title: "아침 루틴")
        let routine = try store.createRoutine(RoutineDraft(title: "스트레칭", repeatRule: try daily(), groupID: morning.id))
        #expect(try store.versions(ofRoutine: routine.id).last?.groupID == morning.id)
        try store.renameRoutineGroup(id: morning.id, to: "아침")
        #expect(try store.routineGroups().map(\.title) == ["아침"])

        let evening = try store.createRoutineGroup(title: "저녁")
        try store.updateRoutine(id: routine.id, RoutinePatch(groupID: .some(evening.id)))
        #expect(try store.versions(ofRoutine: routine.id).last?.groupID == evening.id)
        #expect(try store.routines(on: day("2026-11-23")).first?.version.groupID == morning.id)

        try store.deleteRoutineGroup(id: evening.id)
        #expect(try store.routineGroups().map(\.id) == [morning.id])
        #expect(try store.routine(id: routine.id) != nil)
        #expect(throws: DoloopError.deleted) {
            try store.createRoutine(RoutineDraft(title: "x", repeatRule: try daily(), groupID: evening.id))
        }
    }

    @Test("하루 횟수를 채우면 달성이 된다")
    func counts() throws {
        let store = try makeStore()
        let routine = try store.createRoutine(RoutineDraft(title: "물 한 잔", repeatRule: try daily(), maxCountPerDay: 3))
        var record = try #require(try store.addRoutineCount(id: routine.id))
        #expect(record.status == .empty)
        #expect(record.count == 1)
        #expect(try store.routines(on: day("2026-11-23")).first?.record?.count == 1)
        try store.addRoutineCount(id: routine.id)
        record = try #require(try store.addRoutineCount(id: routine.id))
        #expect(record.status == .done)
        #expect(record.count == 3)
        // 다 채운 뒤에는 그대로다.
        #expect(try store.addRoutineCount(id: routine.id)?.count == 3)

        // 되돌리기는 앞의 횟수로 돌아간다.
        record = try #require(try store.setRoutineStatus(id: routine.id, to: .empty, count: 2))
        #expect(record.status == .empty)
        #expect(record.count == 2)
        let summary = try #require(try store.daySummaries(from: day("2026-11-23"), through: day("2026-11-23")).first)
        #expect(summary.doneCount == 0)
        #expect(summary.totalCount == 1)
    }

    @Test("몇 번 한 날은 습관을 고쳐도 기록할 때의 습관으로 남는다")
    func partialKeepsVersion() throws {
        let clock = TestClock("2026-11-22 12:00")
        let store = try makeStore(clock: clock)
        let routine = try store.createRoutine(RoutineDraft(title: "물", repeatRule: try daily(), maxCountPerDay: 3))
        try store.addRoutineCount(id: routine.id)
        try store.updateRoutine(id: routine.id, RoutinePatch(title: "차", repeatRule: try RepeatRule(.everyWeeks(1, on: [.friday]))))
        clock.set("2026-11-23 12:00")
        #expect(try store.routines(on: day("2026-11-22")).first?.version.title == "물")
        #expect(try store.routines(on: day("2026-11-22")).first?.record?.count == 1)
    }
}
