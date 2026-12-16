import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct SkanerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var scanner = ScannerManager()

    init() {
        if CommandLine.arguments.contains("--selftest") {
            exit(SelfTest.run() ? 0 : 1)
        }
    }

    var body: some Scene {
        WindowGroup("Сканер") {
            ContentView().environmentObject(scanner)
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
