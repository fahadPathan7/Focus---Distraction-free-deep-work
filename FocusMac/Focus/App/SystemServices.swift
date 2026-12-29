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

    /// Converts an AppKit key event into a combo. It needs at least two of ⌘, ⌥ and ⌃: a hotkey takes its
    /// keys over in every app, so a single modifier (⌘Q, ⌥F, ⌃C) would break typing and other apps' shortcuts.
    static func combo(from event: NSEvent) -> HotKeyCombo? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let primaryCount = [NSEvent.ModifierFlags.control, .option, .command].filter { flags.contains($0) }.count
        guard primaryCount >= 2 else { return nil }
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
    /// The file `writeToken` fills in. It is empty in the bundled copy.
    static let tokenFile = "token.js"

    /// Keeps the copy Edge loads in step with the app. Does nothing until the extension has been set up once.
    static func refreshIfInstalled(token: String) {
        guard let source = Bundle.main.url(forResource: "extension", withExtension: nil),
              FileManager.default.fileExists(atPath: installedURL.path) else { return }
        let fm = FileManager.default
        do {
            if !sameContents(source, installedURL) {
                try fm.removeItem(at: installedURL)
                try fm.copyItem(at: source, to: installedURL)
            }
            let expected = try tokenScript(for: token)
            let tokenURL = installedURL.appending(path: tokenFile)
            if (try? String(contentsOf: tokenURL, encoding: .utf8)) != expected {
                try expected.write(to: tokenURL, atomically: true, encoding: .utf8)
            }
        } catch {
            Log.app.error("Extension refresh failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func sameContents(_ a: URL, _ b: URL) -> Bool {
        let fm = FileManager.default
        func files(_ root: URL) -> [String: Data] {
            var result: [String: Data] = [:]
            for case let url as URL in fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) ?? NSEnumerator() {
                guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                let path = String(url.path.dropFirst(root.path.count))
                // The installed copy's token is its own; the bundled one is empty by design.
                guard path != "/" + tokenFile else { continue }
                result[path] = try? Data(contentsOf: url)
            }
            return result
        }
        return files(a) == files(b)
    }

    /// Fills in the installed copy's token. Only that copy ever holds it, never the app bundle.
    static func writeToken(_ token: String, to folder: URL = installedURL) throws {
        try tokenScript(for: token).write(to: folder.appending(path: tokenFile), atomically: true, encoding: .utf8)
    }

    private static func tokenScript(for token: String) throws -> String {
        let literal = String(data: try JSONEncoder().encode(token), encoding: .utf8) ?? "\"\""
        return "globalThis.FocusToken = \(literal);\n"
    }

    /// Copies the bundled extension to Application Support and shows it in Finder.
    static func revealInFinder(token: String) {
        guard let source = Bundle.main.url(forResource: "extension", withExtension: nil) else { return }
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: installedURL.path) { try fm.removeItem(at: installedURL) }
            try fm.copyItem(at: source, to: installedURL)
            try writeToken(token)
            // The folder is inside the hidden Library folder; the path lets Edge's file picker jump there.
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(installedURL.path, forType: .string)
            NSWorkspace.shared.activateFileViewerSelecting([installedURL])
        } catch {
            Log.app.error("Extension copy failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
