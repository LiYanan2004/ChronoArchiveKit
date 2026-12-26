import SwiftUI

@main
struct ExampleApp: App {
    @State private var library = WidgetLibrary()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            GalleryView()
                .environment(library)
                .onOpenURL { library.handle($0) }
                .onChange(of: scenePhase, initial: true) {
                    if scenePhase == .active {
                        library.refresh()
                    }
                }
        }
    }
}
