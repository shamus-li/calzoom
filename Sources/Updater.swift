import Combine
import Sparkle

// Sparkle checks daily and downloads new releases. CalZoom rarely quits, so it chooses when to install them.
@MainActor final class Updater: NSObject, ObservableObject, SPUUpdaterDelegate {
    // Installs a downloaded update and reopens CalZoom.
    @Published private(set) var install: (() -> Void)?
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    // Whether CalZoom can restart without interrupting anyone.
    var idle: () -> Bool = { true }
    private var controller: SPUStandardUpdaterController!
    private var change: AnyCancellable?

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        // Sparkle's own window can change this setting too.
        change = controller.updater.publisher(for: \.automaticallyDownloadsUpdates).sink { [weak self] _ in self?.objectWillChange.send() }
    }

    var automatic: Bool {
        get { controller.updater.automaticallyDownloadsUpdates }
        set {
            controller.updater.automaticallyChecksForUpdates = newValue
            controller.updater.automaticallyDownloadsUpdates = newValue
        }
    }

    func check() { controller.checkForUpdates(nil) }

    func installIfIdle() { if idle() { install?() } }

    // True when this launch follows an update that was installed with no window open.
    func reopenedQuietly() -> Bool {
        defer { UserDefaults.standard.removeObject(forKey: "updatedQuietly") }
        return UserDefaults.standard.bool(forKey: "updatedQuietly")
    }

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock install: @escaping () -> Void) -> Bool {
        self.install = install
        DispatchQueue.main.async { self.installIfIdle() }
        return true
    }

    func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        UserDefaults.standard.set(!hasOpenWindow, forKey: "updatedQuietly")
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor check: SPUUpdateCheck, error: (any Error)?) {
        DispatchQueue.main.async { updatePresence() }
    }
}
