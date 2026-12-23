import SwiftUI
import UIKit

/// 비행 중에만 가로를 허락한다. 나머지 화면은 세로다.
final class OrientationDelegate: NSObject, UIApplicationDelegate {
    static var allowsLandscape = false

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.allowsLandscape ? [.portrait, .landscapeLeft, .landscapeRight] : .portrait
    }
}

@MainActor
enum Orientation {
    /// 가로를 허락하거나, 거두면서 세로로 돌려놓는다.
    static func allowLandscape(_ allow: Bool) {
        guard OrientationDelegate.allowsLandscape != allow else { return }
        OrientationDelegate.allowsLandscape = allow
        refresh()
        if !allow { request(.portrait) }
    }

    /// 화면 회전을 잠가 둔 사람도 버튼으로 바꿀 수 있게 한다.
    static func toggle() {
        request(scene?.interfaceOrientation.isLandscape == true ? .portrait : .landscapeRight)
    }

    private static var scene: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    private static func refresh() {
        scene?.windows.forEach { $0.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
    }

    private static func request(_ mask: UIInterfaceOrientationMask) {
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
    }
}
