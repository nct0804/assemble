import Foundation

enum StorageTests {
    private static let fm = FileManager.default

    static func run(at root: URL) throws {
        try movesAccounts(at: root.appendingPathComponent("moves"))
        try leavesAccountsInUse(at: root.appendingPathComponent("in-use"))
        try keepsNewerData(at: root.appendingPathComponent("newer"))
        movesSettings()
        try recognizesEarlierMarkers()
        print("Earlier accounts, settings and task markers passed")
    }

    // A saved account as it looks on disk, with a link to the shared projects folder.
    private static func earlierFolder(at root: URL) throws -> URL {
        let folder = root.appendingPathComponent("Earlier"), profile = folder.appendingPathComponent("Profiles/one")
        try fm.createDirectory(at: profile, withIntermediateDirectories: true)
        try Data("secret".utf8).write(to: profile.appendingPathComponent("auth.json"))
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: profile.appendingPathComponent("auth.json").path)
        try Data("tasks".utf8).write(to: folder.appendingPathComponent("tasks.json"))
        let config = profile.appendingPathComponent("config.toml")
        try "CODEX_HOME = \"\(profile.path)\"\nmodel = \"x\"\n".write(to: config, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: config.path)
        try fm.createSymbolicLink(at: profile.appendingPathComponent("projects"), withDestinationURL: root.appendingPathComponent("shared"))
        return folder
    }

    private static func mode(_ file: URL) throws -> Int? {
        try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
    }

    private static func movesAccounts(at root: URL) throws {
        let earlier = try earlierFolder(at: root), folder = root.appendingPathComponent("Contextcrew")
        precondition(Storage.adoptFolder(earlier, as: folder, inUse: { _ in false }) == folder)
        let profile = folder.appendingPathComponent("Profiles/one"), auth = profile.appendingPathComponent("auth.json")
        let config = profile.appendingPathComponent("config.toml")
        precondition(!fm.fileExists(atPath: earlier.path))
        let savedAuth = try Data(contentsOf: auth), authMode = try mode(auth), configMode = try mode(config)
        precondition(savedAuth == Data("secret".utf8) && authMode == 0o600 && configMode == 0o600)
        let tasks = try Data(contentsOf: folder.appendingPathComponent("tasks.json"))
        precondition(tasks == Data("tasks".utf8))
        let link = try fm.destinationOfSymbolicLink(atPath: profile.appendingPathComponent("projects").path)
        precondition(link == root.appendingPathComponent("shared").path)
        let text = try String(contentsOf: config, encoding: .utf8)
        precondition(text == "CODEX_HOME = \"\(profile.path)\"\nmodel = \"x\"\n", text)
        // The next launch finds nothing left to move.
        precondition(Storage.adoptFolder(earlier, as: folder, inUse: { _ in preconditionFailure() }) == folder)
    }

    private static func leavesAccountsInUse(at root: URL) throws {
        let earlier = try earlierFolder(at: root), folder = root.appendingPathComponent("Contextcrew")
        precondition(!Storage.isOpen(earlier))
        let handle = try FileHandle(forReadingFrom: earlier.appendingPathComponent("Profiles/one/auth.json"))
        precondition(Storage.isOpen(earlier))
        precondition(Storage.adoptFolder(earlier, as: folder, inUse: Storage.isOpen) == earlier)
        precondition(!fm.fileExists(atPath: folder.path) && fm.fileExists(atPath: earlier.path))
        try handle.close()
        precondition(Storage.adoptFolder(earlier, as: folder, inUse: Storage.isOpen) == folder)

        // A move that fails leaves the accounts where they were.
        let other = try earlierFolder(at: root.appendingPathComponent("blocked"))
        let unreachable = root.appendingPathComponent("missing/Contextcrew")
        precondition(Storage.adoptFolder(other, as: unreachable, inUse: { _ in false }) == other)
        precondition(fm.fileExists(atPath: other.appendingPathComponent("Profiles/one/auth.json").path))
    }

    private static func keepsNewerData(at root: URL) throws {
        let earlier = try earlierFolder(at: root), folder = root.appendingPathComponent("Contextcrew")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        precondition(Storage.adoptFolder(earlier, as: folder, inUse: { _ in false }) == folder)
        precondition(fm.fileExists(atPath: earlier.appendingPathComponent("tasks.json").path), "Never replaces a newer folder.")
    }

    private static func movesSettings() {
        let old = "contextcrew.test.old", new = "contextcrew.test.new"
        let defaults = UserDefaults(suiteName: new)!, position = "NSStatusItem Preferred Position "
        let clear = { for name in [old, new] { defaults.removePersistentDomain(forName: name) } }
        clear()
        defer { clear() }
        let accounts = Data("accounts".utf8)
        defaults.setPersistentDomain(["profiles": accounts, "maskEmails": true, position + "Earlier": 5], forName: old)

        // While an earlier copy runs, its settings stay.
        Storage.adoptSettings(from: old, into: defaults, named: new, keep: true)
        precondition(defaults.data(forKey: "profiles") == accounts && defaults.persistentDomain(forName: old)?["profiles"] != nil)
        defaults.removePersistentDomain(forName: new)

        Storage.adoptSettings(from: old, into: defaults, named: new)
        precondition(defaults.data(forKey: "profiles") == accounts && defaults.bool(forKey: "maskEmails"))
        precondition(defaults.integer(forKey: position + "Contextcrew") == 5)
        precondition(defaults.persistentDomain(forName: old)?["profiles"] == nil)

        // Settings the new version already has are never replaced.
        defaults.setPersistentDomain(["profiles": Data("stale".utf8)], forName: old)
        Storage.adoptSettings(from: old, into: defaults, named: new)
        precondition(defaults.data(forKey: "profiles") == accounts)
    }

    // Conversations handed over by earlier versions still belong to their task.
    private static func recognizesEarlierMarkers() throws {
        let id = UUID(), text = id.uuidString.lowercased()
        for line in ["End of excerpts. \(Storage.earlierName) task reference: \(text)", "\(Storage.earlierName) task reference: \(text)",
                     TaskStore.marker(id), TaskStore.reference(id)] {
            precondition(TaskStore.task(inMarker: line) == id, line)
            precondition(HandoffPrompt.withoutMarkers("Before\n" + line) == "Before", line)
        }
        let long = String(repeating: "x", count: 1_000_000), started = Date()
        precondition(HandoffPrompt.withoutMarkers(long + "\n" + TaskStore.marker(id)) == long)
        precondition(Date().timeIntervalSince(started) < 5, "Long unbroken text must not stall a handoff.")
        for line in ["My own task reference: \(text)", " task reference: \(text)", TaskStore.marker(id) + "0"] {
            precondition(TaskStore.task(inMarker: line) == nil, line)
        }
    }
}
