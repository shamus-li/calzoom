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

@MainActor func deleteSession() { SecItemDelete(keychain as CFDictionary) }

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

// Signs in through Zoom's own page. An organization usually still recognizes this Mac, so the page finishes by itself
// and stays hidden. The window appears only when it needs a password or two-step login.
@MainActor final class SignIn: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    private let zoom: Zoom
    private let storage: HTTPCookieStorage
    private let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 720))
    private var window: NSWindow?
    private var loading = false
    private var organization: String?
    private var mayAsk = false
    private var settling: Task<Void, Error>?
    private var waiting: [CheckedContinuation<Bool, Never>] = []

    init(zoom: Zoom, storage: HTTPCookieStorage) {
        self.zoom = zoom
        self.storage = storage
        super.init()
        page.navigationDelegate = self
        page.uiDelegate = self
        if let site { zoom.site = site }
    }

    // The address of the account that signed in. It is kept when the session expires, and removed by signing out.
    private var site: String? {
        get { UserDefaults.standard.string(forKey: "site") }
        set { UserDefaults.standard.set(newValue, forKey: "site") }
    }

    var hasAccount: Bool { site != nil }

    func signOut() -> Task<Void, Never> {
        site = nil
        return Task {
            await zoom.signOut()
            zoom.site = "zoom.us"
            storage.removeCookies(since: .distantPast)
            deleteSession()
            // Also removes the organization's sign-in, which would otherwise sign the same person in again.
            await page.configuration.websiteDataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        }
    }

    // Returns whether Zoom accepts requests. With mayAsk false, it gives up instead of showing the window.
    @discardableResult
    func renew(mayAsk: Bool) async -> Bool {
        self.mayAsk = self.mayAsk || mayAsk
        if window != nil {
            present()
        } else if !loading {
            loading = true
            organization = site
            page.load(URLRequest(url: URL(string: "https://\(zoom.site)/signin")!))
        }
        return await withCheckedContinuation { waiting.append($0) }
    }

    // An organization's sign-in returns to its own Zoom address, but may then continue to a general one.
    func webView(_ page: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.targetFrame?.isMainFrame == true, let url = action.request.url, isZoom(url), url.path().hasPrefix("/saml") {
            organization = url.host()
        }
        return .allow
    }

    func webView(_ page: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { settling?.cancel() }

    func webView(_ page: WKWebView, didFinish navigation: WKNavigation!) {
        settling?.cancel()
        settling = Task {
            if let url = page.url, isZoom(url), await accepted(on: url.host()!) { return finish(true) }
            // Sign-in pages redirect several times. One that stays put is waiting for a person.
            try await Task.sleep(for: .seconds(1.5))
            if mayAsk { present() } else { finish(false) }
        }
    }

    func webView(_ page: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // A redirect replaces the page it interrupts, which is reported as a cancellation.
        if (error as? URLError)?.code != .cancelled, window == nil { finish(false) }
    }

    // Sign-in buttons that open a new window continue in this one.
    func webView(_ page: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        page.load(action.request)
        return nil
    }

    func windowWillClose(_ notification: Notification) { finish(false) }

    private func accepted(on host: String) async -> Bool {
        for cookie in await page.configuration.websiteDataStore.httpCookieStore.allCookies()
        where cookie.domain.hasSuffix("zoom.us") { storage.setCookie(cookie) }
        let previous = zoom.site
        for candidate in [organization, host == "app.zoom.us" ? "zoom.us" : host].compactMap(\.self) {
            zoom.forget()
            zoom.site = candidate
            guard (try? await zoom.prepare().value) != nil else { continue }
            site = candidate
            saveSession(storage)
            return true
        }
        zoom.site = previous
        return false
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
