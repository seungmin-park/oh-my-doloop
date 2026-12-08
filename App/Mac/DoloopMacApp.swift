import DoloopCore
import SwiftUI

@main
struct DoloopMacApp: App {
    init() {
        Theme.registerFonts()
    }

    var body: some Scene {
        WindowGroup {
            RootGate { model, sync in
                MacRootView(model: model, sync: sync)
            }
            .frame(
                minWidth: Theme.Size.widthSidebar + Theme.Size.widthForm + Theme.Size.widthDetail,
                idealWidth: Theme.Size.macWindowWidth,
                minHeight: Theme.Size.heightWindowMin,
                idealHeight: Theme.Size.macWindowHeight
            )
        }
        .defaultSize(width: Theme.Size.macWindowWidth, height: Theme.Size.macWindowHeight)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
    }
}
