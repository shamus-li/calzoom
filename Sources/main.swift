import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let configuration = URLSessionConfiguration.ephemeral
let cookies = configuration.httpCookieStorage!
loadSession(into: cookies)
let zoom = Zoom(configuration)
let signIn = SignIn(zoom: zoom, storage: cookies)
let updater = Updater()
let setup = Setup(zoom: zoom, signIn: signIn, updater: updater)
var creating = 0

@MainActor func alert(_ title: String, _ text: String) {
    // Run from the run loop, because a dialog opened inside a task stops every other task until it closes.
    RunLoop.main.perform {
        MainActor.assumeIsolated {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = text
            app.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}

// Reads Zoom's form ahead of time and renews an expired session. Never asks a person to sign in.
@MainActor func prepare() async {
    guard signIn.hasAccount else { return }
    do {
        _ = try await zoom.prepare().value
        saveSession(cookies)
        setup.session(valid: true)
    } catch ZoomError.signedOut {
        setup.session(valid: await signIn.renew(mayAsk: false))
    } catch {} // Offline says nothing about the session.
}

// Makes one meeting and returns its link. Calendar shows its own message with Try Again when there is none.
@MainActor func create(before deadline: Date) async -> String? {
    creating += 1
    defer { creating -= 1 }
    do {
        let meeting = try await zoom.save(try await zoom.prepare().value)
        saveSession(cookies)
        return meeting.link
    } catch ZoomError.signedOut {
        zoom.forget()
        guard await signIn.renew(mayAsk: true) else { return nil }
        setup.session(valid: true)
        // After a longer sign-in Calendar no longer accepts the link, so the meeting would go unused.
        return Date() < deadline ? await create(before: deadline) : nil
    } catch ZoomError.refused(let reason) {
        alert("Zoom couldn’t create the meeting", reason)
        return nil
    } catch {
        return nil
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    private var openedByCalendar = false
    private var server: CFMessagePort?

    // Runs before applicationDidFinishLaunching when the extension opened the app.
    func application(_ application: NSApplication, open urls: [URL]) { openedByCalendar = true }

    func applicationDidFinishLaunching(_ notification: Notification) {
        server = startServer()
        let quiet = updater.reopenedQuietly()
        if !openedByCalendar, !quiet { setup.show() }
        updater.idle = { creating == 0 && !hasOpenWindow }
        Task { await prepare() }
        // Regular use keeps Zoom from ending the session.
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            Task { @MainActor in
                zoom.forget()
                await prepare()
                updater.installIfIdle()
            }
        }
    }

    // Opening CalZoom again shows its window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        setup.show()
        return false
    }

    @MainActor @objc func checkForUpdates() {
        setup.show()
        if updater.install == nil { updater.check() }
    }
}

let delegate = Delegate()
app.delegate = delegate

// The sign-in window needs an Edit menu for Command-V and Passwords AutoFill.
let edit = NSMenu(title: "Edit")
edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
edit.addItem(withTitle: "Copy", action: #selector(NSText.copy), keyEquivalent: "c")
edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
app.mainMenu = NSMenu()
let main = NSMenu()
main.addItem(withTitle: "About CalZoom", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
main.addItem(withTitle: "Check for Updates…", action: #selector(Delegate.checkForUpdates), keyEquivalent: "").target = delegate
main.addItem(.separator())
main.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose), keyEquivalent: "w")
main.addItem(withTitle: "Quit CalZoom", action: #selector(NSApplication.terminate), keyEquivalent: "q")
app.mainMenu!.addItem(withTitle: "CalZoom", action: nil, keyEquivalent: "").submenu = main
app.mainMenu!.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit

app.run()
