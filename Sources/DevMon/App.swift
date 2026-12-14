import AppKit
import SwiftUI
import Combine
import Carbon.HIToolbox

@main
enum DevMonMain {
    static func main() {
        // `DevMon --scan-report` prints what the cleanup scan finds and exits; nothing is changed.
        // `DevMon --ports-report` prints the port groups the panel would show, from one real `lsof`, and exits.
        if CommandLine.arguments.contains("--ports-report") {
            let ports = DevSampler.ports()
            let sampler = ProcessSampler()
            let procs = sampler.sample()
            let projects = sampler.groupByProject(procs, ports: ports)
            let scripts = DevSampler.scripts(for: ports, cwds: Dictionary(procs.map { ($0.pid, $0.cwd) }, uniquingKeysWith: { a, _ in a }))
            for g in DevSampler.groups(ports: ports, scripts: scripts, projects: projects) {
                let binds = g.ports.map { ":\($0.port)@\($0.host)\($0.isExposed ? "!" : "")" }.joined(separator: " ")
                print("\(g.isDev ? "dev   " : "system") pid \(g.pid)\t\(g.name)\t[\(g.project.isEmpty ? "-" : g.project)]\t×\(g.ports.count)\t\(binds)")
            }
            exit(0)
        }
        // `DevMon --agents-report` prints the agent sessions and leftovers the Agents card would show, and exits.
        if CommandLine.arguments.contains("--agents-report") {
            let sampler = ProcessSampler()
            _ = sampler.sample()
            Thread.sleep(forTimeInterval: 1)   // CPU% needs two samples
            let procs = sampler.sample()
            let found = AgentCache().sample(procs: procs, ports: DevSampler.ports(), projects: sampler)
            for s in found.sessions {
                print("\(s.harness) pid \(s.pid)\t\(s.title ?? "-")\t[\(s.home)]\t\(s.model ?? "-")\tsince \(Format.duration(Date().timeIntervalSince(s.startTime)))\(s.ephemeral ? " helper" : "")\thost \(s.host ?? "-")\t\(Format.bytes(s.rss)) \(Int(s.cpu))%\t\(s.pids.count) procs\tports \(s.ports)")
                for w in s.work { print("  work  [\(w.project)]\t\(Format.bytes(w.rss))\t\(w.commands.joined(separator: ", "))") }
                for m in s.mcps { print("  mcp   \(m.name)\t\(Format.bytes(m.rss))\t\(m.pids.count) procs") }
            }
            for l in found.leftovers {
                print("leftover \(l.harness) [\(l.worktree)]\t\(l.name) ×\(l.count)\t\(Format.bytes(l.rss))\tsince \(Format.duration(Date().timeIntervalSince(l.oldest)))\tpids \(l.pids)")
            }
            exit(0)
        }
        // `DevMon --apps-report` lists installed apps and their leftovers the Apps tab would show, and exits. Nothing is removed.
        if CommandLine.arguments.contains("--apps-report") {
            for a in Uninstaller.scan() {
                print("\(Format.bytes(a.total))\t\(a.name) \(a.version)\t\(a.bundleID)\(a.running ? " (open)" : "")\(a.brewCask.map { " [brew \($0)]" } ?? "")")
                for l in a.leftovers {
                    print("  \(l.personal ? "[ ]" : "[x]") \(l.kind.rawValue)\t\(Format.bytes(l.size))\t\((l.path as NSString).abbreviatingWithTildeInPath)")
                }
            }
            exit(0)
        }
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
            .combineLatest(UserDefaults.standard.publisher(for: \.theme), store.$cpuHot)
            .receive(on: RunLoop.main)
            .sink { [weak self] system, _, hot in self?.updateLabel(system, cpuHot: hot) }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .devmonShowPopover)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in if self?.popover.isShown == false { self?.showPopover() } }
            .store(in: &cancellables)

        registerHotKey()

        if CommandLine.arguments.contains("--open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.showPopover() }
        }
        // `--window` opens the main window on launch (`-windowPage apps` picks the page); `--cleanup` opens it on Cleanup.
        if CommandLine.arguments.contains("--window") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainWindow.shared.show(store: self.store) }
        }
        if CommandLine.arguments.contains("--cleanup") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainWindow.shared.show(store: self.store, page: .cleanup) }
        }
    }

    // MARK: Menu bar label

    private func updateLabel(_ s: SystemSnapshot, cpuHot: Bool) {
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
        var cpuAttrs = normal
        if cpuHot { cpuAttrs[.foregroundColor] = NSColor.systemOrange }   // over the alert line for the whole window
        title.append(NSAttributedString(string: String(format: "%2d%%", Int(s.cpuUsage * 100)), attributes: cpuAttrs))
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
