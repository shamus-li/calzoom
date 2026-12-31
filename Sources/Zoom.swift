import Foundation

enum ZoomError: Error, Equatable {
    case signedOut
    case refused(String) // Nothing was created.
    case unreachable     // Nothing was created.
    case unconfirmed     // A meeting may exist.
}

// Sends the requests that Zoom's scheduling page sends, using the session from the sign-in window.
@MainActor final class Zoom {
    struct Form: Sendable { let token: String, body: Data }
    struct Meeting: Equatable { let link: String, number: String }
    struct Account: Equatable { let name: String, email: String, picture: URL? }

    // An organization has its own address, such as cornell.zoom.us, and some personal accounts are on a regional one.
    var site = "zoom.us"

    // Without this, a signed-out request would follow Zoom's redirect to its sign-in page.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    private let session: URLSession
    private var prepared: (at: Date, task: Task<Form, Error>)?

    init(_ configuration: URLSessionConfiguration) {
        configuration.timeoutIntervalForRequest = 15
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    // Reads only. Nothing exists in Zoom until save().
    func prepare() -> Task<Form, Error> {
        if let prepared, prepared.at.timeIntervalSinceNow > -300 { return prepared.task }
        let task = Task {
            do {
                async let token = self.token()
                async let defaults = self.send("/rest/meeting/schedule")
                guard let fields = try object(await defaults)["meeting"] as? [String: Any] else { throw unexpected }
                return Form(token: try await token, body: try meetingBody(fields))
            } catch {
                self.prepared = nil
                throw error is ZoomError ? error : ZoomError.unreachable
            }
        }
        prepared = (Date(), task)
        return task
    }

    func forget() { prepared = nil }

    func account() async throws -> Account {
        let token = try await prepare().value.token
        let reply = try JSONSerialization.jsonObject(with: await send("/multi_account/list", method: "POST", headers: [
            "ZOOM-CSRFTOKEN": token, "X-Requested-With": "XMLHttpRequest"
        ])) as? [String: Any]
        guard let user = (reply?["result"] as? [[String: Any]])?.first, let email = user["email"] as? String else { throw unexpected }
        let picture = user["picUrl"] as? String ?? ""
        return Account(name: user["userName"] as? String ?? email, email: email,
                       picture: picture.isEmpty ? nil : URL(string: picture, relativeTo: URL(string: "https://\(site)")))
    }

    // Ends the session on Zoom's side.
    func signOut() async {
        prepared?.task.cancel()
        forget()
        _ = try? await send("/logout")
    }

    // Never retried, so one keyword cannot make two meetings.
    func save(_ form: Form) async throws -> Meeting {
        prepared = nil // Each meeting needs its own form and passcode.
        do {
            let result = try object(await send("/rest/meeting/save", method: "POST", headers: [
                "ZOOM-CSRFTOKEN": form.token, "X-Requested-With": "XMLHttpRequest", "Content-Type": "application/json"
            ], body: form.body))
            guard let number = result["mn"].map({ "\($0)" }), let join = result["joinLink"] as? String else {
                throw ZoomError.unconfirmed
            }
            let link = join.replacingOccurrences(of: "https://zoom.us/", with: "https://\(site)/")
            guard let url = URL(string: link), isZoom(url), url.path() == "/j/\(number)" else { throw ZoomError.unconfirmed }
            return Meeting(link: link, number: number)
        } catch let error as ZoomError {
            throw error
        } catch let error as URLError where [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost].contains(error.code) {
            throw ZoomError.unreachable
        } catch {
            throw ZoomError.unconfirmed
        }
    }

    private func token() async throws -> String {
        let reply = String(decoding: try await send("/csrf_js", method: "POST", headers: ["FETCH-CSRF-TOKEN": "1"]), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard reply.hasPrefix("ZOOM-CSRFTOKEN:") else { throw unexpected }
        return String(reply.dropFirst("ZOOM-CSRFTOKEN:".count))
    }

    private func send(_ path: String, method: String = "GET", headers: [String: String] = [:], body: Data? = nil) async throws -> Data {
        var request = URLRequest(url: URL(string: "https://" + site + path)!)
        request.httpMethod = method
        request.httpBody = body
        request.allHTTPHeaderFields = headers
        let (data, response) = try await session.data(for: request)
        if (300..<400).contains((response as! HTTPURLResponse).statusCode) { throw ZoomError.signedOut }
        return data
    }
}

func isZoom(_ url: URL) -> Bool {
    guard url.scheme == "https", let host = url.host() else { return false }
    return host == "zoom.us" || host.hasSuffix(".zoom.us")
}

private let unexpected = ZoomError.refused("Zoom’s website sent an unexpected reply.")

private func object(_ data: Data) throws -> [String: Any] {
    guard let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw unexpected }
    if reply["errorCode"] as? Int == 201 { throw ZoomError.signedOut }
    guard reply["status"] as? Bool == true else {
        throw ZoomError.refused(reply["errorMessage"] as? String ?? "Zoom refused the request.")
    }
    return reply["result"] as? [String: Any] ?? [:]
}

// These fields are sent even when Zoom's scheduling page hides them.
private let always: Set = ["scheduleFor", "startDate", "startTime", "startTime2", "duration", "timezone", "meetingId",
                           "recurring", "recurringType", "recurringRepeat", "recurringOccurs", "recurringEndDate",
                           "publicEventList", "registration"]

// Turns Zoom's defaults into the body its scheduling page sends for a recurring meeting with no fixed time.
private func meetingBody(_ defaults: [String: Any]) throws -> Data {
    var body: [String: [String: Any]] = [:]
    for (name, value) in defaults {
        let field = value as? [String: Any] ?? [:]
        guard field["show"] as? Bool == true || always.contains(name) else {
            body[name] = ["value": NSNull()]
            continue
        }
        body[name] = field.filter { key, value in
            !["show", "disabled", "dataOptions"].contains(key) && !(key == "childParams" && value is NSNull)
        }
    }
    guard body["meetingId"]?["value"] as? Bool == false else {
        throw ZoomError.refused("Zoom is set to use your personal meeting ID.")
    }
    if let invitees = body["invitee"]?["value"] as? [Any], !invitees.isEmpty {
        throw ZoomError.refused("Zoom’s form already has invitees.")
    }
    if (body["topic"]?["value"] as? String ?? "").isEmpty { body["topic", default: [:]]["value"] = "My Meeting" }
    body["recurring", default: [:]]["value"] = true
    body["recurringType", default: [:]]["value"] = "CLASSIC"
    body["frontParam"] = ["targetUserId": NSNull()]
    return try JSONSerialization.data(withJSONObject: body)
}
