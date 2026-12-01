import DoloopCore
import SwiftUI

@main
struct DoloopiOSApp: App {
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
