import SwiftUI

@main
struct Mp3DuBloaderApp: App {
    @StateObject private var model = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
        .defaultSize(width: 520, height: 640)
    }
}
