import Foundation

/// iPhone의 탭과 들어간 깊이. 지금 보이는 곳(`place`)을 정하고, 모델은 이 값을 따른다.
struct PhoneNavigation: Equatable {
    enum Tab: Hashable {
        case today, calendar, flight, lists
    }

    var tab = Tab.today
    /// 오늘 탭에서 들어간 루틴 실행이나 하루 마감.
    var todayPath: [Place] = []
    var listPath: [Place] = []

    var place: Place {
        switch tab {
        case .today: todayPath.last ?? .today
        case .calendar: .calendar
        case .flight: .flight
        case .lists: listPath.last ?? .inbox
        }
    }
}
