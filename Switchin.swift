import AppKit
import SwiftUI

enum Client: String, Codable, CaseIterable {
    case codex, claude

    var title: String { self == .codex ? "Codex" : "Claude" }
    var configKey: String { self == .codex ? "CODEX_HOME" : "CLAUDE_CONFIG_DIR" }
}

struct Profile: Codable {
    let id: UUID
    let client: Client

    var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Switchin/Profiles")
            .appendingPathComponent(id.uuidString)
    }
}

final class MenuApp: NSObject, NSApplicationDelegate, ObservableObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let sync = ClaudeSync()
    private let popover = NSPopover()
    @Published private(set) var profiles: [Profile] = []

    var isShowing: Bool { popover.isShown }

    @objc func togglePopover() {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !popover.isShown { togglePopover() }
        return true
    }

    func openDefault(_ client: Client, completion: @escaping (Bool) -> Void = { _ in }) {
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/").appendingPathComponent(client.title)
        DesktopTarget.activate(client: client, data: directory) { result in
            switch result {
            case .success: completion(true)
            case .failure(let error):
                completion(false)
                NSAlert(error: error).runModal()
            }
        }
    }

    private let defaults = UserDefaults.standard

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.title = "Switchin’"
        if let data = defaults.data(forKey: "profiles") {
            do {
                profiles = try JSONDecoder().decode([Profile].self, from: data)
            } catch {
                NSAlert(error: error).runModal()
                NSApp.terminate(nil)
                return
            }
        }
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: AccountsView(owner: self, sync: sync))
        togglePopover()
    }

    private func save(_ updated: [Profile]) throws {
        defaults.set(try JSONEncoder().encode(updated), forKey: "profiles")
        profiles = updated
    }

    func create(_ client: Client) throws -> Profile {
        let id = UUID()
        let profile = Profile(id: id, client: client)
        try FileManager.default.createDirectory(at: profile.directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        try save(profiles + [profile])
        return profile
    }

    func remove(_ profile: Profile) throws {
        try save(profiles.filter { $0.id != profile.id })
    }

    func desktop(_ profile: Profile, completion: @escaping (Bool) -> Void) {
        DesktopTarget(client: profile.client, directory: profile.directory).open { result in
            switch result {
            case .success(let app):
                completion(true)
                app.activate(options: [.activateAllWindows])
            case .failure(let error):
                completion(false)
                NSAlert(error: error).runModal()
            }
        }
    }
}

#if !TESTING
@main
struct Switchin {
    static func main() {
        let app = NSApplication.shared
        let delegate = MenuApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
