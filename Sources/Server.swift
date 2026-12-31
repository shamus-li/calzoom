import Foundation

// Answers the Calendar extension. The port closes when it is released, so the caller keeps it.
func startServer() -> CFMessagePort {
    let port = CFMessagePortCreateLocal(nil, portName, { _, id, _, _ in
        guard let request = Request(rawValue: id) else { return nil }
        guard request == .create else {
            Task { await prepare() }
            return Unmanaged.passRetained(Data() as CFData)
        }
        // This queue serves only the extension, so it can wait here while the main thread works.
        nonisolated(unsafe) var link: String?
        let done = DispatchSemaphore(value: 0)
        Task { @MainActor in
            link = await create(before: Date() + 15) // Calendar gives up after 20 seconds.
            done.signal()
        }
        done.wait()
        return Unmanaged.passRetained(Data((link ?? "").utf8) as CFData)
    }, nil, nil)!
    CFMessagePortSetDispatchQueue(port, DispatchQueue(label: "Calendar requests"))
    return port
}
