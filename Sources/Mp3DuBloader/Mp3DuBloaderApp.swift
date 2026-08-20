import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    override init() {
        super.init()
        applyAppIcon()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        applyAppIcon()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        applyAppIcon()

        DispatchQueue.main.async {
            for window in NSApp.windows {
                window.title = ""
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.styleMask.insert(.fullSizeContentView)
                window.styleMask.remove(.resizable)
                window.minSize = NSSize(width: 540, height: 640)
                window.maxSize = NSSize(width: 540, height: 640)
                window.isOpaque = false
                window.backgroundColor = NSColor.windowBackgroundColor
            }
        }
    }

    private func applyAppIcon() {
        if let icnsURL = Bundle.module.url(forResource: "AppIcon", withExtension: "icns") ?? Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icnsImage = NSImage(contentsOf: icnsURL) {
            NSApp.applicationIconImage = icnsImage
            NSApp.dockTile.display()
        } else if let pngURL = Bundle.module.url(forResource: "AppIcon", withExtension: "png") ?? Bundle.main.url(forResource: "AppIcon", withExtension: "png"),
                  let pngImage = NSImage(contentsOf: pngURL) {
            NSApp.applicationIconImage = pngImage
            NSApp.dockTile.display()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

@main
struct Mp3DuBloaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultSize(width: 540, height: 640)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    model.showSettings = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
