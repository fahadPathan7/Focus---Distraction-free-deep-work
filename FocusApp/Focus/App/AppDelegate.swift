import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var environment: AppEnvironment?

    static var isRunningTests: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !Self.isRunningTests else { return }
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--snapshots"), index + 1 < CommandLine.arguments.count {
            SnapshotRunner.run(into: URL(filePath: CommandLine.arguments[index + 1]))
            return
        }
        #endif
        NSApp.setActivationPolicy(.accessory)
        do {
            let environment = try AppEnvironment.open()
            self.environment = environment
            environment.start()
            #if DEBUG
            if CommandLine.arguments.contains("--check-settings") { environment.debugCheckSettingsWindow() }
            #endif
        } catch {
            let backups = Persistence.backupsDirectory
            let alert = NSAlert()
            alert.messageText = "Focus couldn't open its data"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "Quit")
            if FileManager.default.fileExists(atPath: backups.path) { alert.addButton(withTitle: "Show Backups in Finder") }
            NSApp.activate()
            if alert.runModal() == .alertSecondButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([backups])
            }
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        environment?.engine.persistNow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        environment?.showPopover()
        return false
    }
}
