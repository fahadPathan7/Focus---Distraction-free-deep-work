import AppKit
import Carbon.HIToolbox
import Observation
import ServiceManagement

// MARK: - Global hotkey

/// Registers one system-wide shortcut via Carbon (no third-party dependency needed).
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    var action: (() -> Void)?
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    private init() {}

    func register(_ combo: HotKeyCombo) {
        unregister()
        installHandlerIfNeeded()
        let id = EventHotKeyID(signature: OSType(0x4643_5553), id: 1) // "FCUS"
        let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, id,
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr { Log.app.error("Hotkey registration failed: \(status)") }
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
    }

    fileprivate func fire() { action?() }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { HotKeyCenter.shared.fire() }
            }
            return noErr
        }, 1, &eventType, nil, &handlerRef)
    }

    /// Converts an AppKit key event into a combo. Requires ⌘, ⌥ or ⌃.
    static func combo(from event: NSEvent) -> HotKeyCombo? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.intersection([.command, .option, .control]).isEmpty else { return nil }
        var carbon: UInt32 = 0
        var symbols = ""
        if flags.contains(.control) { carbon |= UInt32(controlKey); symbols += "⌃" }
        if flags.contains(.option) { carbon |= UInt32(optionKey); symbols += "⌥" }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey); symbols += "⇧" }
        if flags.contains(.command) { carbon |= UInt32(cmdKey); symbols += "⌘" }
        let key = (event.charactersIgnoringModifiers ?? "").uppercased()
        guard !key.isEmpty else { return nil }
        let display = key == " " ? "Space" : key
        return HotKeyCombo(keyCode: UInt32(event.keyCode), modifiers: carbon, display: symbols + display)
    }
}

// MARK: - Launch at login

@Observable
final class LaunchAtLogin {
    private(set) var isEnabled = SMAppService.mainApp.status == .enabled
    private(set) var lastError: String?

    func set(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = "Couldn't change this. Move Focus to the Applications folder and try again."
            Log.app.error("Launch at login failed: \(error.localizedDescription, privacy: .public)")
        }
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}

// MARK: - Edge extension

enum ExtensionInstaller {
    /// A stable folder outside the app bundle, so Edge keeps finding it after app updates.
    static var installedURL: URL { Persistence.supportDirectory.appending(path: "Edge Extension") }

    /// Copies the bundled extension to Application Support and shows it in Finder.
    static func revealInFinder() {
        guard let source = Bundle.main.url(forResource: "extension", withExtension: nil) else { return }
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: installedURL.path) { try fm.removeItem(at: installedURL) }
            try fm.copyItem(at: source, to: installedURL)
            // The folder is inside the hidden Library folder; the path lets Edge's file picker jump there.
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(installedURL.path, forType: .string)
            NSWorkspace.shared.activateFileViewerSelecting([installedURL])
        } catch {
            Log.app.error("Extension copy failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
