import Foundation

// Stands in for zoom.us.
final class FakeZoom: URLProtocol {
    nonisolated(unsafe) static var replies: [String: () throws -> (Int, Any)] = [:]
    nonisolated(unsafe) static var calls: [(path: String, body: Data)] = []
    static let lock = NSLock()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.lock.lock(); defer { Self.lock.unlock() }
        let path = request.url!.path()
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var bytes = [UInt8](repeating: 0, count: 65536)
            while case let n = stream.read(&bytes, maxLength: bytes.count), n > 0 { body.append(contentsOf: bytes[..<n]) }
        }
        Self.calls.append((path, body))
        do {
            let (status, reply) = try Self.replies[path]!()
            let data = try (reply as? String).map { Data($0.utf8) } ?? JSONSerialization.data(withJSONObject: reply)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
}

let form = "/rest/meeting/schedule", save = "/rest/meeting/save"
func field(_ value: Any, _ extra: [String: Any] = [:]) -> [String: Any] {
    ["value": value, "show": true, "disabled": false, "dataOptions": [1], "childParams": NSNull(), "labeled": false].merging(extra) { $1 }
}
func ok(_ result: Any) -> (Int, Any) { (200, ["status": true, "result": result]) }
@MainActor func setup(_ changes: [String: () throws -> (Int, Any)] = [:], fields: [String: Any] = [:]) -> Zoom {
    let defaults: [String: Any] = ["topic": field(NSNull()), "invitee": field(NSNull()), "recurring": field(NSNull(), ["childParams": ["a": 1]]),
        "recurringType": field("DAILY", ["show": false]), "meetingId": field(false), "focusMode": field(true, ["show": false])].merging(fields) { $1 }
    var number = 90000000000
    FakeZoom.calls = []
    FakeZoom.replies = ["/csrf_js": { (200, "ZOOM-CSRFTOKEN:abc\n") }, form: { ok(["meeting": defaults]) },
        save: { number += 1; return ok(["mn": number, "joinLink": "https://zoom.us/j/\(number)?pwd=x"]) }].merging(changes) { $1 }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [FakeZoom.self]
    return Zoom(configuration)
}
func count(_ path: String) -> Int { FakeZoom.calls.filter { $0.path == path }.count }
@MainActor func failure(_ zoom: Zoom) async -> ZoomError? {
    do { _ = try await zoom.save(zoom.prepare().value); return nil } catch { return error as? ZoomError }
}
@MainActor func check(_ passed: Bool, _ what: String) { if !passed { print("FAILED: \(what)"); exit(1) } }

var zoom = setup()
_ = zoom.prepare(); _ = zoom.prepare()
let first = try await zoom.prepare().value
check(count(form) == 1 && count(save) == 0, "preparing reads once and creates nothing")
check(try await zoom.save(first) == .init(link: "https://zoom.us/j/90000000001?pwd=x", number: "90000000001"), "link")
let body = try JSONSerialization.jsonObject(with: FakeZoom.calls.last!.body) as! [String: NSDictionary]
check(body["recurring"] == ["value": true, "labeled": false, "childParams": ["a": 1]], "recurring")
check(body["recurringType"]?["value"] as? String == "CLASSIC" && body["topic"]?["value"] as? String == "My Meeting", "defaults")
check(body["invitee"]?["value"] is NSNull && body["focusMode"] == ["value": NSNull()], "hidden fields and invitees")
_ = try await zoom.save(zoom.prepare().value)
check(count(form) == 2, "each meeting needs its own form")

let lost: () throws -> (Int, Any) = { throw URLError(.networkConnectionLost) }
check(await failure(setup([form: { (302, "") }])) == .signedOut && count(save) == 0, "redirect")
check(await failure(setup([form: { (200, ["status": false, "errorCode": 201]) }])) == .signedOut && count(save) == 0, "code 201")
check(await failure(setup([save: { (302, "") }])) == .signedOut && count(save) == 1, "signed out after preparing")
check(await failure(setup([form: lost])) == .unreachable && count(save) == 0, "offline")
check(await failure(setup([save: { (200, ["status": false, "errorMessage": "No."]) }])) == .refused("No."), "refusal")
check(await failure(setup([save: { throw URLError(.notConnectedToInternet) }])) == .unreachable, "offline at save")
check(await failure(setup([save: lost])) == .unconfirmed && count(save) == 1, "an uncertain save is never retried")
check(await failure(setup([save: { (502, "<html>") }])) == .unconfirmed, "server error at save")
@MainActor func link(_ join: String, site: String) async throws -> String {
    let zoom = setup([save: { ok(["mn": 1, "joinLink": join]) }])
    zoom.site = site
    return try await zoom.save(zoom.prepare().value).link
}
check(try await link("https://zoom.us/j/1?pwd=x", site: "school.zoom.us") == "https://school.zoom.us/j/1?pwd=x", "organization link")
check(try await link("https://us05web.zoom.us/j/1?pwd=x", site: "us05web.zoom.us") == "https://us05web.zoom.us/j/1?pwd=x", "personal link")
check(try await link("https://zoom.us/j/1", site: "zoom.us") == "https://zoom.us/j/1", "link without passcode")
check(await failure(setup([save: { ok(["mn": 1, "joinLink": "https://notzoom.us/j/1"]) }])) == .unconfirmed, "link to another website")
let people: [[String: Any]] = [["userName": "Pat", "email": "pat@example.com", "picUrl": "https://zoom.us/p/pat.png"]]
check(try await setup(["/multi_account/list": { ok(people) }]).account() == .init(name: "Pat", email: "pat@example.com", picture: URL(string: "https://zoom.us/p/pat.png")), "account")
let plain: [[String: Any]] = [["userName": "Pat", "email": "pat@example.com", "picUrl": ""]]
check(try await setup(["/multi_account/list": { ok(plain) }]).account().picture == nil, "account without a picture")
check(await failure(setup([save: { ok(["mn": 1, "joinLink": "https://zoom.us/j/2?pwd=x"]) }])) == .unconfirmed, "wrong link")
for bad in [["meetingId": field(true)], ["invitee": field([["email": "x"]])]] {
    guard case .refused = await failure(setup(fields: bad)) else { print("FAILED: \(bad.keys)"); exit(1) }
    check(count(save) == 0, "unsafe defaults")
}
var tries = 0
zoom = setup([form: { tries += 1; return tries == 1 ? (302, "") : ok(["meeting": ["meetingId": field(false)]]) }])
check(await failure(zoom) == .signedOut, "first try"); check(await failure(zoom) == nil, "works after signing in")
print("Zoom tests passed")
