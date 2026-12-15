import AppKit
import UserNotifications

/// Sends `CPUWatch` alerts as macOS notifications with a Quit button.
/// Settings live in UserDefaults: `cpuAlerts` (on by default) and `cpuAlertLine` (percent, default 85).
@MainActor
final class CPUAlerts: NSObject, UNUserNotificationCenterDelegate {
    static let lines = [70, 85, 95]
    private static let category = "devmon.cpu"
    private static let quitAction = "devmon.cpu.quit"

    var watch = CPUWatch()
    var onQuit: (([pid_t]) -> Void)?
    var onOpen: (() -> Void)?
    /// A notification that names a page (app updates) opens the main window there instead of the popover.
    var onOpenPage: ((MainPage) -> Void)?

    static var enabled: Bool { UserDefaults.standard.object(forKey: "cpuAlerts") as? Bool ?? true }
    static var line: Int { UserDefaults.standard.object(forKey: "cpuAlertLine") as? Int ?? 85 }

    /// UNUserNotificationCenter needs a real app bundle; `swift run` and tests have none.
    static var canNotify: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    override init() {
        super.init()
        guard Self.canNotify else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let quit = UNNotificationAction(identifier: Self.quitAction, title: L("Quit"), options: [.destructive])
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [quit],
                                                                 intentIdentifiers: [])])
        if Self.enabled { requestPermission() }
    }

    func requestPermission() {
        guard Self.canNotify else { return }
        // macOS asks once; after that it answers from the saved choice and drops notifications it was told to block.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, err in
            NSLog("DevMon notifications allowed: %d %@", ok ? 1 : 0, err?.localizedDescription ?? "")
        }
    }

    /// Runs on every process sample. Returns whether the whole Mac is running hot (for the menu bar color).
    func check(total: Double, procs: [ProcInfo], culprits: [(name: String, pids: [pid_t], cpu: Double)],
               describe: (CPUAlert) -> (title: String, body: String)) -> Bool {
        watch.settings.systemLine = Double(Self.line) / 100
        let samples = procs.filter { $0.pid != getpid() }.map { CPUWatch.Sample(pid: $0.pid, name: $0.name, start: $0.startTime, cpu: $0.cpu) }
        let alerts = watch.update(total: total, procs: samples, culprits: culprits)
        guard Self.enabled, Self.canNotify else { return watch.systemHot }
        for a in alerts {
            let text = describe(a)
            let content = UNMutableNotificationContent()
            content.title = text.title
            content.body = text.body
            content.categoryIdentifier = Self.category
            content.userInfo = ["pids": a.pids.map(Int.init)]
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: a.key, content: content, trigger: nil)) { err in
                if let err { NSLog("DevMon CPU alert failed: %@", err.localizedDescription) }
            }
        }
        return watch.systemHot
    }

    // MARK: UNUserNotificationCenterDelegate

    /// DevMon is a menu bar app, so it is often "in front"; show the banner anyway.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let pids = (info["pids"] as? [Int] ?? []).map { pid_t($0) }
        let page = (info["page"] as? String).flatMap(MainPage.init(rawValue:))
        let action = response.actionIdentifier
        Task { @MainActor in
            if action == Self.quitAction { self.onQuit?(pids) }
            else if action == UNNotificationDefaultActionIdentifier {
                if let page { self.onOpenPage?(page) } else { self.onOpen?() }
            }
        }
        completionHandler()
    }
}

/// One-off notifications outside CPU alerts (app updates). `CPUAlerts` is the delegate that handles the click.
@MainActor
enum Notify {
    static func post(id: String, title: String, body: String, page: MainPage? = nil) {
        guard CPUAlerts.canNotify else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let page { content.userInfo = ["page": page.rawValue] }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { err in
            if let err { NSLog("DevMon notification failed: %@", err.localizedDescription) }
        }
    }
}
