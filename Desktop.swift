import AppKit

extension Client {
    var bundleID: String {
        self == .codex ? "com.openai.codex" : "com.anthropic.claudefordesktop"
    }
    var dataKey: String {
        self == .codex ? "CODEX_ELECTRON_USER_DATA_PATH" : "CLAUDE_USER_DATA_DIR"
    }
}

struct DesktopFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct DesktopTarget {
    let client: Client
    let directory: URL
    var data: URL { directory.appendingPathComponent("DesktopData") }

    var environment: [String:String] {
        [client.configKey: directory.path, client.dataKey: data.path]
    }

    // Verify the live process has files open under this exact profile. A bundle ID
    // alone may identify several accounts. Never read file contents or CLI tokens.
    func owns(_ app: NSRunningApplication) -> Bool {
        Self.owns(app, client: client, data: data)
    }

    static func owns(_ app: NSRunningApplication, client: Client, data: URL) -> Bool {
        guard app.bundleIdentifier == client.bundleID, !app.isTerminated else { return false }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-nP", "-a", "-p", String(app.processIdentifier), "-Fn"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        // Foundation abbreviates /private/tmp to /tmp, whereas lsof prints physical paths.
        guard let physical = realpath(data.path, nil) else { return false }
        defer { free(physical) }
        let prefix = "n" + String(cString: physical) + "/"
        return String(decoding: output, as: UTF8.self).split(separator: "\n").contains {
            $0.hasPrefix(prefix)
        }
    }

    func open(completion: @escaping (Result<NSRunningApplication, Error>) -> Void) {
        do {
            for folder in [directory, data] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                guard try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false
                else { throw DesktopFailure("Refusing a linked profile folder.") }
            }
        } catch { completion(.failure(error)); return }
        Self.activate(client: client, data: data, environment: environment, completion: completion)
    }

    static func activate(client: Client, data: URL, environment: [String:String]? = nil,
                         completion: @escaping (Result<NSRunningApplication, Error>) -> Void) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: client.bundleID)
        else { completion(.failure(DesktopFailure("Install the desktop app first."))); return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: client.bundleID)
        DispatchQueue.global(qos: .userInitiated).async {
            let existing = running.first { owns($0, client: client, data: data) }
            DispatchQueue.main.async {
                if let existing, !existing.isTerminated {
                    existing.activate(options: [.activateAllWindows])
                    completion(.success(existing))
                    return
                }
                let config = NSWorkspace.OpenConfiguration()
                config.createsNewApplicationInstance = true
                if let environment {
                    config.environment = environment
                    config.arguments = ["--user-data-dir=" + data.path]
                }
                NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
                    guard let app, !running.contains(app) else {
                        DispatchQueue.main.async {
                            completion(.failure(error ?? DesktopFailure("No isolated window opened. Check your account before working.")))
                        }
                        return
                    }
                    DispatchQueue.global(qos: .userInitiated).async {
                        for _ in 0..<24 {
                            if owns(app, client: client, data: data) {
                                DispatchQueue.main.async { completion(.success(app)) }
                                return
                            }
                            if app.isTerminated { break }
                            Thread.sleep(forTimeInterval: 0.4)
                        }
                        DispatchQueue.main.async {
                            completion(.failure(DesktopFailure("Could not verify the desktop data folder. Do not sign in until the profile is verified.")))
                        }
                    }
                }
            }
        }
    }
}
