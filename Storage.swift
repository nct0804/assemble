import AppKit

// Where the app keeps saved accounts, task links and settings.
enum Storage {
    static let identifier = "io.github.nct0804.contextcrew"
    private static let support = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support")
    private(set) static var folder = support.appendingPathComponent("Contextcrew")

    // Versions up to 0.1.2 used these names. Nothing else needs them.
    static let earlierIdentifier = "local.switchin.prototype"
    static let earlierName = "Switchin"

    // Call before anything reads settings or accounts.
    static func adoptEarlierData() {
        // Only the installed app may move accounts, never a demo or test build.
        guard Bundle.main.bundleIdentifier == identifier else { return }
        // An earlier copy that is still running would write to the old places again.
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: earlierIdentifier).isEmpty
        adoptSettings(from: earlierIdentifier, into: .standard, named: identifier, keep: running)
        folder = adoptFolder(support.appendingPathComponent(earlierName), as: folder, inUse: { running || isOpen($0) })
    }

    // The earlier settings are removed only once the new ones hold the same accounts.
    static func adoptSettings(from earlier: String, into defaults: UserDefaults, named name: String, keep: Bool = false) {
        guard let old = defaults.persistentDomain(forName: earlier),
              defaults.persistentDomain(forName: name)?["profiles"] == nil else { return }
        let position = "NSStatusItem Preferred Position "
        for (key, value) in old {
            defaults.set(value, forKey: key.hasPrefix(position) ? position + "Contextcrew" : key)
        }
        guard defaults.synchronize(), !keep,
              defaults.persistentDomain(forName: name)?["profiles"] as? Data == old["profiles"] as? Data else { return }
        defaults.removePersistentDomain(forName: earlier)
    }

    // Moves the whole folder in one step. If that is not possible now, the accounts stay usable where they are.
    static func adoptFolder(_ earlier: URL, as folder: URL, inUse: (URL) -> Bool) -> URL {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: folder.path), fm.fileExists(atPath: earlier.path) else { return folder }
        guard !inUse(earlier) else { return earlier }
        do {
            try fm.moveItem(at: earlier, to: folder)
        } catch { return earlier }
        updatePaths(from: earlier, to: folder)
        return folder
    }

    // Codex writes full paths to its own folder in config.toml.
    private static func updatePaths(from earlier: URL, to folder: URL) {
        let profiles = folder.appendingPathComponent("Profiles")
        for name in (try? FileManager.default.contentsOfDirectory(atPath: profiles.path)) ?? [] {
            let file = profiles.appendingPathComponent(name).appendingPathComponent("config.toml")
            guard let text = try? String(contentsOf: file, encoding: .utf8), text.contains(earlier.path + "/") else { continue }
            try? text.replacingOccurrences(of: earlier.path + "/", with: folder.path + "/")
                .write(to: file, atomically: true, encoding: .utf8)
        }
    }

    // Claude, Codex or a command in Terminal may be working in a saved account's folder.
    static func isOpen(_ folder: URL) -> Bool {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-nP", "-u", String(getuid()), "-Fn"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return true }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        // lsof escapes accented letters, which a home folder can contain, so compare only the end of the path.
        let path = "/" + folder.pathComponents.suffix(2).joined(separator: "/")
        return String(decoding: output, as: UTF8.self).split(separator: "\n").contains {
            $0.hasSuffix(path) || $0.contains(path + "/")
        }
    }
}
