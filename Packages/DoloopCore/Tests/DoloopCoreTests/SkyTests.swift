import Foundation
import Testing
@testable import DoloopCore

@Suite("하늘빛")
struct SkyTests {
    private let seoul = (latitude: 37.57, longitude: 126.98)

    private func date(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }

    private func journey(_ takeoff: String, _ fraction: Double) throws -> Double {
        SkyRules.journeyElevation(takeoffAt: try date(takeoff), latitude: seoul.latitude, longitude: seoul.longitude, fraction: fraction)
    }

    @Test("서울 동지의 해 높이가 실제와 맞는다")
    func elevation() throws {
        func sun(_ text: String) throws -> Double {
            SkyRules.sunElevation(at: try date(text), latitude: seoul.latitude, longitude: seoul.longitude)
        }
        #expect(abs(try sun("2026-12-23T03:31:00Z") - 29.0) < 0.3)
        #expect(abs(try sun("2026-12-22T22:44:00Z") - -0.85) < 0.3)
        #expect(abs(try sun("2026-12-23T08:18:00Z") - -0.85) < 0.3)
        #expect(SkyRules.isRising(at: try date("2026-12-22T22:44:00Z"), latitude: seoul.latitude, longitude: seoul.longitude))
        #expect(!SkyRules.isRising(at: try date("2026-12-23T08:18:00Z"), latitude: seoul.latitude, longitude: seoul.longitude))
    }

    @Test("비행 한 번에 빛이 한 단계 넘어간다", arguments: [
        ("2026-12-23T05:00:00Z", -4.0),   // 낮 → 노을
        ("2026-12-23T08:18:00Z", -18.0),  // 해 질 녘 → 밤
        ("2026-12-23T12:00:00Z", 1.0),    // 밤 → 동틀 녘
        ("2026-12-22T22:44:00Z", 22.0),   // 동틀 녘 → 아침
    ])
    func journeyEnds(_ takeoff: String, _ arrival: Double) throws {
        #expect(abs(try journey(takeoff, 1) - arrival) < 0.01)
        // 도착 뒤 연장하는 동안은 그 빛에 머문다.
        #expect(try journey(takeoff, 1.4) == journey(takeoff, 1))
    }

    @Test("이륙할 때는 실제 하늘이고, 한 방향으로만 바뀐다")
    func journeyStarts() throws {
        let takeoff = "2026-12-23T05:00:00Z"
        let real = SkyRules.sunElevation(at: try date(takeoff), latitude: seoul.latitude, longitude: seoul.longitude)
        #expect(abs(try journey(takeoff, 0) - real) < 0.01)
        let steps = try stride(from: 0.0, through: 1, by: 0.05).map { try journey(takeoff, $0) }
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 > $1 })
    }

    @Test("고도와 자리는 서로 되돌릴 수 있고, 끝을 넘지 않는다")
    func positions() {
        for elevation in [-18.0, -10, -1, 0, 9, 30, 45] {
            #expect(abs(SkyRules.elevation(at: SkyRules.position(of: elevation)) - elevation) < 1e-9)
        }
        #expect(SkyRules.position(of: -60) == 0)
        #expect(SkyRules.position(of: 80) == 5)
    }

    @Test("위치를 묻지 않고 지역과 시간대로 자리를 짐작한다")
    func home() throws {
        let airports = AirportDirectory.shared.airports
        func place(_ region: String?, _ zone: String, _ day: String) throws -> (latitude: Double, longitude: Double) {
            SkyRules.homePlace(region: region, timeZone: try #require(TimeZone(identifier: zone)), at: try date(day), airports: airports)
        }
        let korea = try place("KR", "Asia/Seoul", "2026-12-23T00:00:00Z")
        #expect((34...38).contains(korea.latitude))
        #expect((126...129).contains(korea.longitude))
        #expect((-135 ... -105).contains(try place("US", "America/Los_Angeles", "2026-12-23T00:00:00Z").longitude))
        #expect(try place(nil, "Asia/Seoul", "2026-12-23T00:00:00Z").longitude == 135)
        // 서머타임이 있어도 같은 자리다.
        let winter = try place("ES", "Europe/Madrid", "2026-12-23T00:00:00Z"), summer = try place("ES", "Europe/Madrid", "2026-07-01T00:00:00Z")
        #expect(winter == summer)
        #expect((-10...5).contains(summer.longitude))
    }
}
