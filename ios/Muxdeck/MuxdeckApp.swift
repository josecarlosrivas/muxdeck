import SwiftUI

@main
struct MuxdeckApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .onOpenURL { model.handle($0) }
        }
    }
}
