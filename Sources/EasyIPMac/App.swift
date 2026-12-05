import SwiftUI
import AppKit
import EasyIPCore

@main
struct EasyIPMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model()

    init() {
        if CommandLine.arguments.contains("--selftest") { exit(SelfTest.run()) }
        if CommandLine.arguments.contains("--integration-test") { exit(IntegrationTest.run()) }
    }

    var body: some Scene {
        WindowGroup("EasyIP Mac") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 1080, minHeight: 720)
                .tint(Brand.accent)
                .id(model.lang) // reconstruit l'interface quand on change de langue
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu(tr("Caméras", "Cameras")) {
                Button(tr("Rechercher", "Scan")) { model.scan() }
                    .keyboardShortcut("r")
                Button(tr("Ouvrir l'interface web", "Open web interface")) {
                    if let c = model.selectedCamera { model.openWeb(c) }
                }
                .keyboardShortcut("o")
                .disabled(model.selectedCamera == nil)
                Divider()
                Button(tr("Copier le journal", "Copy log")) { model.copyLog() }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Utile quand l'app est lancée hors bundle (« swift run ») : fenêtre au premier plan.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
