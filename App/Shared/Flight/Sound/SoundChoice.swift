import DoloopCore
import Foundation

/// 어떤 비행에 어떤 소리를 낼지 정하는 규칙. 재생 장치와 떨어져 있다.
struct SoundChoice: Equatable {
    /// 고른 소리. 끄면 `nil`이다.
    private(set) var selected: CabinSound?
    /// 이 기기에서 소리를 내기로 한 비행: 이 기기에서 이륙했거나 이 기기에서 소리를 고른 비행.
    private(set) var flightID: String?
    /// 고른 소리는 그대로 두고 이번에는 틀지 않는다. 듣던 음악이 있거나 이어폰을 뺐을 때다. 소리를 직접 고르면 풀린다.
    var isHeld = false

    init(selected: CabinSound?, flightID: String?) {
        self.selected = selected
        self.flightID = flightID
    }

    mutating func takeOff(_ id: String) {
        flightID = id
        isHeld = false
    }

    /// 소리를 고른다. 나고 있던 소리를 다시 고르면 끈다.
    mutating func toggle(_ sound: CabinSound, flight id: String) {
        selected = isOn(sound, flight: id) ? nil : sound
        flightID = id
        isHeld = false
    }

    /// 이 비행에서 켜 둔 소리인가. 정지 중에도 참이다.
    func isOn(_ sound: CabinSound, flight id: String?) -> Bool {
        id != nil && id == flightID && !isHeld && selected == sound
    }

    /// 지금 낼 소리. 이 기기의 비행이 나는 동안만 낸다.
    func target(flight id: String?, phase: FlightProgress.Phase?) -> CabinSound? {
        guard let selected, phase == .flying, isOn(selected, flight: id) else { return nil }
        return selected
    }

    /// 앱이 멈춰 있다 늦게 깨어났으면 지난 도착을 알리지 않는다.
    static func shouldChime(due: Date, now: Date) -> Bool {
        abs(now.timeIntervalSince(due)) < 5
    }
}
