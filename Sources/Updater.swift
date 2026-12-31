import AppKit
import Security

// Installs new releases from CalZoom's GitHub repository. The repository is private, so this uses the GitHub command line
// tool, which is already signed in on this Mac and keeps its own credentials.
@MainActor final class Updater: ObservableObject {
    @Published var automatic: Bool { didSet { UserDefaults.standard.set(automatic, forKey: "automaticUpdates") } }
    @Published private(set) var checking = false
    @Published private(set) var status: String?
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    // Whether CalZoom can restart without interrupting anyone.
    var idle: () -> Bool = { true }
    private var checked = Date.distantPast

    init() {
        UserDefaults.standard.register(defaults: ["automaticUpdates": true])
        automatic = UserDefaults.standard.bool(forKey: "automaticUpdates")
    }

    func checkIfDue() async {
        guard automatic, !checking, idle(), checked.timeIntervalSinceNow < -86400 else { return }
        await check(waitForIdle: true)
    }

    func check(waitForIdle: Bool = false) async {
        checking = true
        status = "Checking…"
        checked = Date()
        defer { checking = false }
        do {
            let release = try await gh("release", "view", "--json", "tagName", "--jq", ".tagName")
            guard isNewer(release, than: version) else { return status = "Up to date" }
            status = "Installing…"
            let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                     appropriateFor: Bundle.main.bundleURL, create: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            _ = try await gh("release", "download", release, "--pattern", "CalZoom.zip", "--dir", folder.path)
            try await run("/usr/bin/ditto", ["-x", "-k", folder.appending(path: "CalZoom.zip").path, folder.path])
            let new = folder.appending(path: "CalZoom.app")
            try verify(new)
            if waitForIdle, !idle() { return status = nil }
            _ = try FileManager.default.replaceItemAt(Bundle.main.bundleURL, withItemAt: new)
            restart()
        } catch {
            status = "Couldn’t update"
        }
    }

    // Accepts only an app signed by the same developer as this one, and never an older version.
    private func verify(_ app: URL) throws {
        var running: SecCode?, installed: SecStaticCode?, requirement: SecRequirement?, new: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecCodeCopySelf([], &running) == errSecSuccess,
              SecCodeCopyStaticCode(running!, [], &installed) == errSecSuccess,
              SecCodeCopyDesignatedRequirement(installed!, [], &requirement) == errSecSuccess,
              SecStaticCodeCreateWithPath(app as CFURL, [], &new) == errSecSuccess,
              SecStaticCodeCheckValidity(new!, flags, requirement) == errSecSuccess,
              let found = Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              isNewer(found, than: version) else { throw CocoaError(.executableNotLoadable) }
    }

    private func restart() {
        // Opening the address starts CalZoom without its window. macOS needs a moment to notice that this copy has quit,
        // and would otherwise only try to bring it forward.
        let target = hasOpenWindow ? Bundle.main.bundlePath : "calzoom:"
        let wait = Process()
        wait.executableURL = URL(fileURLWithPath: "/bin/sh")
        wait.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.1; done; sleep 1; exec /usr/bin/open \"$0\"", target]
        try? wait.run()
        NSApp.terminate(nil)
    }

    private func gh(_ arguments: String...) async throws -> String {
        let tool = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let tool else { throw CocoaError(.fileNoSuchFile) }
        return try await run(tool, arguments + ["--repo", "shamus-li/calzoom"])
    }

    @discardableResult
    private func run(_ tool: String, _ arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { answer in
            DispatchQueue.global().async {
                let process = Process(), output = Pipe()
                process.executableURL = URL(fileURLWithPath: tool)
                process.arguments = arguments
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    process.waitUntilExit()
                    guard process.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
                    answer.resume(returning: text.trimmingCharacters(in: .whitespacesAndNewlines))
                } catch {
                    answer.resume(throwing: error)
                }
            }
        }
    }
}

private func isNewer(_ version: String, than other: String) -> Bool { version.compare(other, options: .numeric) == .orderedDescending }
