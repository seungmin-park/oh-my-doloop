import DoloopCore
import SwiftUI

@main
struct DoloopiOSApp: App {
    init() {
        Theme.registerFonts()
    }

    var body: some Scene {
        WindowGroup {
            RootGate { model in
                PhoneRootView(model: model)
            }
        }
    }
}
