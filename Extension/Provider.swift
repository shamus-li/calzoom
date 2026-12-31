import AppKit
import EventKit

extension EKVirtualConferenceDescriptor: @retroactive @unchecked Sendable {}
extension EKVirtualConferenceRoomTypeDescriptor: @retroactive @unchecked Sendable {}

// Puts Zoom Meeting in the suggestions under an event's Location. The CalZoom app holds the Zoom session and makes the
// meeting, because this extension runs in a sandbox and cannot sign in.
@objc(Provider) final class Provider: EKVirtualConferenceProvider {
    // Calendar asks for this when Location gains focus, which gives the app a head start.
    override func fetchAvailableRoomTypes() async throws -> [EKVirtualConferenceRoomTypeDescriptor] {
        Task { try? await ask(.prepare) }
        return [.init(title: "Zoom Meeting", identifier: "zoom")]
    }

    override func fetchVirtualConference(identifier: EKVirtualConferenceRoomTypeIdentifier) async throws -> EKVirtualConferenceDescriptor {
        let reply = try await ask(.create)
        guard let url = URL(string: String(decoding: reply, as: UTF8.self)) else { throw CocoaError(.featureUnsupported) }
        return .init(title: "Zoom Meeting", urlDescriptors: [.init(title: nil, url: url)], conferenceDetails: nil)
    }
}

// Opens the app if it is not running.
@discardableResult
private func ask(_ request: Request) async throws -> Data {
    let sent = Date().timeIntervalSinceReferenceDate
    for attempt in 0..<50 {
        if let port = CFMessagePortCreateRemote(nil, portName) { return try await send(request, at: sent, to: port) }
        if attempt == 0 { await MainActor.run { _ = NSWorkspace.shared.open(wakeURL) } }
        try await Task.sleep(for: .milliseconds(100))
    }
    throw CocoaError(.featureUnsupported)
}

private func send(_ request: Request, at sent: TimeInterval, to port: CFMessagePort) async throws -> Data {
    nonisolated(unsafe) let port = port
    return try await withCheckedThrowingContinuation { answer in
        DispatchQueue.global().async {
            var reply: Unmanaged<CFData>?
            let sent = withUnsafeBytes(of: sent) { Data($0) }
            let status = CFMessagePortSendRequest(port, request.rawValue, sent as CFData, 5, 600, CFRunLoopMode.defaultMode.rawValue, &reply)
            if status == kCFMessagePortSuccess, let reply {
                answer.resume(returning: reply.takeRetainedValue() as Data)
            } else {
                answer.resume(throwing: CocoaError(.featureUnsupported))
            }
        }
    }
}
