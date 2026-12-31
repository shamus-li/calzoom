import SwiftUI

// CalZoom shows a Dock icon and menu bar only while one of its windows is open.
@MainActor var hasOpenWindow: Bool { NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) } }
@MainActor func updatePresence() { NSApp.setActivationPolicy(hasOpenWindow ? .regular : .accessory) }

@MainActor final class Setup: NSObject, ObservableObject, NSWindowDelegate {
    enum State { case signedOut, busy, welcome, signedIn }

    @Published private(set) var state: State
    @Published private(set) var account: Zoom.Account?
    let updater: Updater
    private let zoom: Zoom
    private let signIn: SignIn
    private var window: NSWindow?

    init(zoom: Zoom, signIn: SignIn, updater: Updater) {
        self.zoom = zoom
        self.signIn = signIn
        self.updater = updater
        state = signIn.hasAccount ? .signedIn : .signedOut
    }

    var hasAccount: Bool { signIn.hasAccount }

    func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SetupView(setup: self, updater: updater)))
            window.title = "CalZoom"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // Called whenever Zoom has just accepted or refused the session.
    func session(valid: Bool) {
        guard state != .busy else { return }
        if !valid {
            state = .signedOut
        } else if state == .signedOut {
            state = .signedIn
        }
        if valid, account == nil { Task { account = try? await zoom.account() } }
    }

    func startSignIn() {
        state = .busy
        Task {
            let signedIn = await signIn.renew(mayAsk: true)
            state = signedIn ? .welcome : .signedOut
            session(valid: signedIn)
            show()
        }
    }

    @objc func signOut() {
        account = nil
        let signingOut = signIn.signOut()
        state = .busy
        Task {
            await signingOut.value
            state = .signedOut
        }
    }

    func openCalendar() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
        window?.close()
    }

    func openZoom(_ path: String) { NSWorkspace.shared.open(URL(string: "https://\(zoom.site)\(path)")!) }

    func windowWillClose(_ notification: Notification) {
        window = nil
        if state == .welcome { state = .signedIn }
        DispatchQueue.main.async { updatePresence() }
    }
}

struct SetupView: View {
    @ObservedObject var setup: Setup
    @ObservedObject var updater: Updater

    var body: some View {
        switch setup.state {
        case .signedOut, .busy: signIn
        case .welcome: welcome
        case .signedIn: settings
        }
    }

    private var signIn: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96).padding(.bottom, 12)
            Text("Zoom Meetings in Calendar").font(.title.bold())
            Text("Sign in to your Zoom account.").foregroundStyle(.secondary).padding(.top, 6)
            Spacer()
            mainButton(setup.state == .busy ? nil : "Sign In", action: setup.startSignIn)
            // An expired session goes back to the same organization's sign-in page.
            if setup.hasAccount {
                Button("Use Another Account", action: setup.signOut).buttonStyle(.link).padding(.top, 10)
                    .disabled(setup.state == .busy)
            }
        }
        .padding(.top, 24)
        .padding([.horizontal, .bottom], 32)
        .frame(width: 440, height: 340)
    }

    private var welcome: some View {
        VStack(spacing: 0) {
            Example().padding(.bottom, 24)
            Text("You’re All Set").font(.title.bold())
            Text("In an event’s Location, type **zoom** and choose **Zoom Meeting**.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.top, 6)
            Spacer()
            mainButton("Open Calendar", action: setup.openCalendar)
        }
        .padding(.top, 24)
        .padding([.horizontal, .bottom], 32)
        .frame(width: 440, height: 340)
    }

    private var settings: some View {
        Form {
            Section("Zoom Account") {
                HStack(spacing: 10) {
                    AsyncImage(url: setup.account?.picture) { picture in
                        picture.resizable().scaledToFill()
                    } placeholder: {
                        Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.secondary)
                    }
                    .frame(width: 32, height: 32)
                    .clipShape(.circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(setup.account?.name ?? "Signed in")
                        if let email = setup.account?.email { Text(email).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Button("Sign Out", action: setup.signOut)
                }
                LabeledContent("Meetings") { Button("Open in Zoom") { setup.openZoom("/meeting") } }
                LabeledContent("Meeting settings") { Button("Open in Zoom") { setup.openZoom("/profile/setting") } }
            }
            Section("Updates") {
                Toggle("Update automatically", isOn: $updater.automatic)
                LabeledContent("Version \(updater.version)") {
                    if let install = updater.install {
                        Button("Restart to Update", action: install)
                    } else {
                        Button("Check Now", action: updater.check)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 440)
    }

    // Shows a spinner in place of a missing title.
    private func mainButton(_ title: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Text(title ?? " ")
                if title == nil { ProgressView().controlSize(.small) }
            }
            .frame(width: 180)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.extraLarge)
        .keyboardShortcut(.defaultAction)
        .disabled(title == nil)
    }
}

// Shows what to look for in Calendar.
private struct Example: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("zoom")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.quaternary, in: .rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text("Video Call").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
                HStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 18, height: 18)
                    Text("Zoom Meeting")
                    Spacer()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(Color.accentColor, in: .rect(cornerRadius: 6))
            }
            .padding(6)
            .background(.background.secondary, in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
        }
        .frame(width: 260)
        .accessibilityHidden(true)
    }
}
