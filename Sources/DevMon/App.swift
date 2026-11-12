import AppKit
import SwiftUI
import Combine
import Carbon.HIToolbox

@main
enum DevMonMain {
    static func main() {
        // `DevMon --scan-report` prints what the cleanup scan finds and exits; nothing is changed.
        if CommandLine.arguments.contains("--scan-report") {
            for i in Cleaner.scan(Cleaner.Context()) {
                let mark = i.preselect && i.inUse == nil ? "[x]" : "[ ]"
                print("\(mark) \(i.category.rawValue)\t\(Format.bytes(i.size))\t\(i.title) · \(i.detail)\(i.inUse.map { " (\($0))" } ?? "")")
            }
            exit(0)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var store: Store!
    private var cancellables = Set<AnyCancellable>()
    private var hotKeyRef: EventHotKeyRef?

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = Store()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)

        let host = NSHostingController(rootView: PopoverView().environmentObject(store))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self

        store.$system
            .combineLatest(UserDefaults.standard.publisher(for: \.theme))
            .receive(on: RunLoop.main)
            .sink { [weak self] system, _ in self?.updateLabel(system) }
            .store(in: &cancellables)

        registerHotKey()

        if CommandLine.arguments.contains("--open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.showPopover() }
        }
        if CommandLine.arguments.contains("--cleanup") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { CleanupWindow.shared.show(store: self.store) }
        }
    }

    // MARK: Menu bar label

    private func updateLabel(_ s: SystemSnapshot) {
        let mono = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        // Full label color: secondaryLabelColor vanishes over tinted menu bars and bright wallpapers.
        let muted: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .semibold),
                                                    .foregroundColor: NSColor.labelColor,
                                                    .baselineOffset: 0.5]
        let normal: [NSAttributedString.Key: Any] = [.font: mono, .foregroundColor: NSColor.labelColor]

        let memDanger = s.memPressureLevel >= 4 || s.swapFraction > 0.6
        let memWarn = s.memPressureLevel == 2 || s.memFraction > 0.8
        var memAttrs = normal
        if memDanger { memAttrs[.foregroundColor] = NSColor.systemRed }
        else if memWarn { memAttrs[.foregroundColor] = NSColor.systemOrange }

        let title = NSMutableAttributedString()
        title.append(NSAttributedString(string: "CPU ", attributes: muted))
        title.append(NSAttributedString(string: String(format: "%2d%%", Int(s.cpuUsage * 100)), attributes: normal))
        title.append(NSAttributedString(string: "  MEM ", attributes: muted))
        title.append(NSAttributedString(string: "\(Int(s.memFraction * 100))%", attributes: memAttrs))
        statusItem.button?.attributedTitle = title
    }

    // MARK: Popover

    @objc private func togglePopover() {
        popover.isShown ? popover.performClose(nil) : showPopover()
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        let dark = ["grafite", "meiaNoite", "oled", "musgo"].contains(UserDefaults.standard.string(forKey: "theme") ?? "grafite")
        popover.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        NSApp.activate(ignoringOtherApps: true)
        store.popoverOpen = true
        store.tickFast(forceProcs: true)
    }

    func popoverDidClose(_ notification: Notification) {
        store.popoverOpen = false
    }

    // MARK: Global hotkey ⌥M (Carbon, no Accessibility permission needed)

    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let me = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { me.openSearch() }
            return noErr
        }, 1, &spec, selfPtr, nil)
        let id = EventHotKeyID(signature: OSType(0x44564D4E), id: 1)  // 'DVMN'
        RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(optionKey), id, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    private func openSearch() {
        if !popover.isShown { showPopover() }
        NotificationCenter.default.post(name: .devmonFocusSearch, object: nil)
    }
}

extension UserDefaults {
    @objc dynamic var theme: String? { string(forKey: "theme") }
}
