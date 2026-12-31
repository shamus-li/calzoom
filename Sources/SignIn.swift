import AppKit
import WebKit

@MainActor private let keychain: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "CalZoom",
                                         kSecAttrAccount: "Zoom session"]

// Zoom's session cookies would otherwise be lost whenever CalZoom quits.
@MainActor func saveSession(_ storage: HTTPCookieStorage) {
    let cookies = (storage.cookies ?? []).compactMap { cookie in
        cookie.properties.map { Dictionary(uniqueKeysWithValues: $0.map { ($0.key.rawValue, $0.value) }) }
    }
    let data = try! NSKeyedArchiver.archivedData(withRootObject: cookies, requiringSecureCoding: false)
    if SecItemUpdate(keychain as CFDictionary, [kSecValueData: data] as CFDictionary) == errSecItemNotFound {
        SecItemAdd(keychain.merging([kSecValueData: data]) { $1 } as CFDictionary, nil)
    }
}

@MainActor func loadSession(into storage: HTTPCookieStorage) {
    var item: CFTypeRef?
    let query = keychain.merging([kSecReturnData: true]) { $1 }
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
          let cookies = try? NSKeyedUnarchiver.unarchivedObject(
            ofClasses: [NSArray.self, NSDictionary.self, NSString.self, NSNumber.self, NSDate.self, NSURL.self],
            from: data) as? [[String: Any]] else { return }
    for properties in cookies {
        let keyed = Dictionary(uniqueKeysWithValues: properties.map { (HTTPCookiePropertyKey($0.key), $0.value) })
        if let cookie = HTTPCookie(properties: keyed) { storage.setCookie(cookie) }
    }
}

// Signs in through Zoom's own page. Cornell usually still recognizes this Mac, so the page finishes by itself
// and stays hidden. The window appears only when Cornell needs a password or two-step login.
@MainActor final class SignIn: NSObject, WKNavigationDelegate, NSWindowDelegate {
    private let zoom: Zoom
    private let storage: HTTPCookieStorage
    private let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 720))
    private var window: NSWindow?
    private var loading = false
    private var mayAsk = false
    private var settling: Task<Void, Error>?
    private var waiting: [CheckedContinuation<Bool, Never>] = []

    init(zoom: Zoom, storage: HTTPCookieStorage) {
        self.zoom = zoom
        self.storage = storage
        super.init()
        page.navigationDelegate = self
    }

    // Returns whether Zoom accepts requests. With mayAsk false, it gives up instead of showing the window.
    @discardableResult
    func renew(mayAsk: Bool) async -> Bool {
        self.mayAsk = self.mayAsk || mayAsk
        if window != nil {
            present()
        } else if !loading {
            loading = true
            page.load(URLRequest(url: URL(string: "https://cornell.zoom.us/signin")!))
        }
        return await withCheckedContinuation { waiting.append($0) }
    }

    func webView(_ page: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { settling?.cancel() }

    func webView(_ page: WKWebView, didFinish navigation: WKNavigation!) {
        settling?.cancel()
        settling = Task {
            if let host = page.url?.host(), host == "zoom.us" || host.hasSuffix(".zoom.us"), await accepted() { return finish(true) }
            // Sign-in pages redirect several times. One that stays put is waiting for a person.
            try await Task.sleep(for: .seconds(1.5))
            if mayAsk { present() } else { finish(false) }
        }
    }

    func webView(_ page: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // A redirect replaces the page it interrupts, which is reported as a cancellation.
        if (error as? URLError)?.code != .cancelled, window == nil { finish(false) }
    }

    func windowWillClose(_ notification: Notification) { finish(false) }

    private func accepted() async -> Bool {
        for cookie in await page.configuration.websiteDataStore.httpCookieStore.allCookies()
        where cookie.domain.hasSuffix("zoom.us") { storage.setCookie(cookie) }
        zoom.forget()
        guard (try? await zoom.prepare().value) != nil else { return false }
        saveSession(storage)
        return true
    }

    private func present() {
        if window == nil {
            let window = NSWindow(contentRect: page.frame, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "Sign in to Zoom"
            window.contentView = page
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.setActivationPolicy(.regular) // Shows the Edit menu, for pasting and AutoFill.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(page)
    }

    private func finish(_ signedIn: Bool) {
        settling?.cancel()
        page.stopLoading()
        loading = false
        mayAsk = false
        if let window {
            self.window = nil
            window.delegate = nil
            window.close()
            window.contentView = nil
            updatePresence()
        }
        waiting.forEach { $0.resume(returning: signedIn) }
        waiting = []
    }
}
