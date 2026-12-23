import SwiftUI
#if os(iOS)
import CoreMotion
#endif

/// 기기를 기울인 정도(-1~1). 탑승권의 박이 이 값으로 반짝인다. Mac에서는 늘 0이다.
@MainActor
@Observable
final class Tilt {
    private(set) var value = CGPoint.zero
    #if os(iOS)
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var rest: CGPoint?

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive, !UIAccessibility.isReduceMotionEnabled else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let gravity = data?.gravity else { return }
            let point = CGPoint(x: gravity.x, y: gravity.y)
            MainActor.assumeIsolated { self?.follow(point) }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        rest = nil
    }

    /// 들고 있던 자세를 0으로 삼고 천천히 따라간다.
    private func follow(_ gravity: CGPoint) {
        var base = rest ?? gravity
        base.x += (gravity.x - base.x) * 0.01
        base.y += (gravity.y - base.y) * 0.01
        rest = base
        let x = max(-1, min(1, (gravity.x - base.x) * 2.5)), y = max(-1, min(1, (gravity.y - base.y) * 2.5))
        value = CGPoint(x: value.x + (x - value.x) * 0.18, y: value.y + (y - value.y) * 0.18)
    }
    #else
    func start() {}
    func stop() {}
    #endif
}
