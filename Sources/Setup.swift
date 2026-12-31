import SwiftUI

// CalZoom shows a Dock icon and menu bar only while one of its windows is open.
@MainActor func updatePresence() {
    let open = NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
    NSApp.setActivationPolicy(open ? .regular : .accessory)
}

@MainActor final class Setup: NSObject, ObservableObject, NSWindowDelegate {
    enum State { case checking, signedOut, ready }

    @Published var state = State.checking
    private let signIn: SignIn
    private var window: NSWindow?

    init(signIn: SignIn) { self.signIn = signIn }

    func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SetupView(setup: self)))
            window.title = "CalZoom"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask = [.titled, .closable, .fullSizeContentView]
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

    func startSignIn() {
        state = .checking
        Task {
            state = await signIn.renew(mayAsk: true) ? .ready : .signedOut
            show()
        }
    }

    func openCalendar() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        DispatchQueue.main.async { updatePresence() }
    }
}

struct SetupView: View {
    @ObservedObject var setup: Setup

    var body: some View {
        VStack(spacing: 0) {
            if setup.state == .ready {
                Example().padding(.bottom, 24)
                Text("You’re All Set").font(.title.bold())
                Text("In an event’s Location, type **zoom** and choose **Zoom Meeting**.")
                    .foregroundStyle(.secondary).padding(.top, 6)
            } else {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96).padding(.bottom, 12)
                Text("Zoom Meetings in Calendar").font(.title.bold())
                Text("Sign in with your Cornell account.").foregroundStyle(.secondary).padding(.top, 6)
            }
            Spacer()
            Button {
                if setup.state == .ready { setup.openCalendar() } else { setup.startSignIn() }
            } label: {
                ZStack {
                    Text(setup.state == .ready ? "Open Calendar" : "Sign In").opacity(setup.state == .checking ? 0 : 1)
                    if setup.state == .checking { ProgressView().controlSize(.small) }
                }
                .frame(width: 180)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.extraLarge)
            .keyboardShortcut(.defaultAction)
            .disabled(setup.state == .checking)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 24)
        .padding([.horizontal, .bottom], 32)
        .frame(width: 440, height: 340)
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
