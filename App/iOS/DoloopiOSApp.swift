import DoloopCore
import SwiftUI

@main
struct DoloopiOSApp: App {
    @UIApplicationDelegateAdaptor(OrientationDelegate.self) private var delegate

    init() {
        Theme.registerFonts()
    }

    var body: some Scene {
        WindowGroup {
            RootGate { model, sync in
                PhoneRootView(model: model, sync: sync)
            }
        }
    }
}
