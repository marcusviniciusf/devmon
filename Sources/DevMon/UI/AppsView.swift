import SwiftUI
import AppKit

/// The cleanup window's Apps tab: each installed app with what it keeps in ~/Library, removed together.
struct AppsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.zoom) private var zoom
    @Environment(\.theme) private var t
    @State private var search = ""
    @State private var expanded: String?
    /// Leftovers the user unticked or ticked, per app; everything else follows its default (personal data off).
    @State private var picks: [String: Set<String>] = [:]
    @State private var armed: String?
    @AppStorage("appsTab") private var tab: AppsTab = .all
    @AppStorage("appUpdates") private var updatesOn = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * zoom) {
            // Updates is opt-in; until it is on, the tab only shows how to turn it on.
            Segmented(options: [(.all, L("All")), (.updates, store.appUpdates.isEmpty ? L("Updates") : L("Updates %ld", store.appUpdates.count))],
                      selection: $tab)
            if tab == .updates { UpdatesView() } else { allApps }
        }
        .onAppear { if updatesOn { store.checkUpdates() } }
    }

    private var allApps: some View {
        let q = search.lowercased()
        let apps = store.installedApps.filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q) }
        return VStack(spacing: 10 * zoom) {
            HStack(spacing: 6 * zoom) {
                Image(systemName: "magnifyingglass").foregroundStyle(t.muted)
                TextField(L("Search apps"), text: $search).textFieldStyle(.plain)
                if store.appsScanning { ProgressView().controlSize(.small).scaleEffect(0.7) }
            }
            .padding(8 * zoom)
            .background(t.card, in: RoundedRectangle(cornerRadius: 8 * zoom))
            if apps.isEmpty {
                Text(store.appsScanning ? L("Looking for installed apps…") : L("No apps found."))
                    .foregroundStyle(t.muted).padding(.top, 40 * zoom)
            }
            Card(padding: 0) {
                ForEach(Array(apps.enumerated()), id: \.element.id) { i, app in
                    if i > 0 { Divider().overlay(t.line) }
                    row(app)
                }
            }
            .opacity(apps.isEmpty ? 0 : 1)
            Text(L("Apps go to the Trash with their caches, logs and window state. Settings and app data are listed but not selected: tick them to remove everything. Apps marked Homebrew are removed with brew uninstall --cask, which deletes the app right away instead of using the Trash. Apple's apps are not listed."))
                .font(.system(size: 11 * zoom)).foregroundStyle(t.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { if store.installedApps.isEmpty { store.scanApps() } }
        // Screenshot hook: `-expandApp <name>` opens that app's row once the scan lists it.
        .onAppear(perform: expandFromLaunchArgument)
        .onChange(of: store.installedApps.count) { expandFromLaunchArgument() }
    }

    private func expandFromLaunchArgument() {
        guard expanded == nil, let name = UserDefaults.standard.string(forKey: "expandApp") else { return }
        expanded = store.installedApps.first { $0.name == name }?.id
    }

    private func selected(_ app: InstalledApp) -> Set<String> {
        picks[app.id] ?? Set(app.leftovers.filter { !$0.personal }.map(\.id))
    }

    /// Read live: the scan's snapshot goes stale as soon as the user quits the app.
    private func isRunning(_ app: InstalledApp) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == app.bundleID }
    }

    private func row(_ app: InstalledApp) -> some View {
        let open = expanded == app.id
        let running = open ? isRunning(app) : app.running
        let chosen = selected(app)
        let size = app.appSize + app.leftovers.filter { chosen.contains($0.id) }.reduce(0) { $0 + $1.size }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10 * zoom) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                    .resizable().frame(width: 28 * zoom, height: 28 * zoom)
                VStack(alignment: .leading, spacing: 1 * zoom) {
                    HStack(spacing: 6 * zoom) {
                        Text(app.name).lineLimit(1)
                        if running { tag(L("open"), t.warn) }
                        if let cask = app.brewCask {
                            tag("Homebrew", t.accent).help(L("Installed with Homebrew (cask %@). DevMon uninstalls it with brew.", cask))
                        }
                    }
                    Text(meta(app)).font(.system(size: 11 * zoom)).foregroundStyle(t.muted).lineLimit(1)
                }
                Spacer(minLength: 8 * zoom)
                Text(Format.bytes(app.total)).monospacedDigit()
                Image(systemName: "chevron.right").font(.system(size: 9 * zoom, weight: .bold)).foregroundStyle(t.muted)
                    .rotationEffect(.degrees(open ? 90 : 0))
            }
            .padding(.horizontal, 12 * zoom).padding(.vertical, 8 * zoom)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { expanded = open ? nil : app.id } }

            if open {
                VStack(alignment: .leading, spacing: 4 * zoom) {
                    if let cask = app.brewCask { brewNote(cask) }
                    leftoverRow(path: app.path, label: L("app"), size: app.appSize, on: true, personal: false, toggle: nil)
                    ForEach(app.leftovers) { l in
                        leftoverRow(path: l.path, label: l.label, size: l.size, on: chosen.contains(l.id), personal: l.personal) {
                            var s = chosen
                            if s.contains(l.id) { s.remove(l.id) } else { s.insert(l.id) }
                            picks[app.id] = s
                        }
                    }
                    HStack {
                        Spacer()
                        if running {
                            Text(L("Quit the app first")).font(.system(size: 11 * zoom)).foregroundStyle(t.warn)
                        }
                        uninstallButton(app, size: size, chosen: chosen, running: running)
                    }
                    .padding(.top, 4 * zoom)
                }
                .padding(.leading, 50 * zoom).padding(.trailing, 12 * zoom).padding(.bottom, 10 * zoom)
            }
        }
    }

    /// Says up front that brew, not the Trash, removes this one, and the exact command DevMon runs.
    private func brewNote(_ cask: String) -> some View {
        HStack(alignment: .top, spacing: 8 * zoom) {
            Image(systemName: "terminal").foregroundStyle(t.accent)
            VStack(alignment: .leading, spacing: 2 * zoom) {
                Text(L("Installed with Homebrew. DevMon runs:"))
                Text("brew uninstall --cask \(cask)").font(.system(size: 11 * zoom, design: .monospaced)).textSelection(.enabled)
                Text(L("brew deletes the app right away (it does not go to the Trash) and removes it from brew list. The items ticked below go to the Trash. If brew asks for the admin password, DevMon stops and touches nothing."))
                    .foregroundStyle(t.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 11 * zoom))
        .padding(8 * zoom)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(t.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 6 * zoom))
        .padding(.bottom, 4 * zoom)
    }

    private func meta(_ app: InstalledApp) -> String {
        var parts: [String] = []
        if !app.version.isEmpty { parts.append(app.version) }
        // Spotlight often has no last-used date for apps it did not watch open; say nothing rather than "never".
        if let used = app.lastUsed {
            let days = Int(Date().timeIntervalSince(used) / 86_400)
            parts.append(days < 1 ? L("used today") : L("used %ld days ago", days))
        }
        let left = app.leftovers.reduce(0) { $0 + $1.size }
        if left > 0 { parts.append(L("%@ in ~/Library", Format.bytes(left))) }
        return parts.joined(separator: " · ")
    }

    private func leftoverRow(path: String, label: String, size: Double, on: Bool, personal: Bool,
                             toggle: (() -> Void)?) -> some View {
        HStack(spacing: 8 * zoom) {
            Button { toggle?() } label: {
                Image(systemName: on ? "checkmark.square.fill" : "square")
                    .foregroundStyle(on ? t.accent : t.muted)
            }
            .buttonStyle(.plain).disabled(toggle == nil)
            Text(label).frame(width: 90 * zoom, alignment: .leading)
            Text((path as NSString).abbreviatingWithTildeInPath).foregroundStyle(t.muted)
                .lineLimit(1).truncationMode(.middle)
            if personal { tag(L("personal data"), t.warn) }
            Spacer(minLength: 6 * zoom)
            Text(Format.bytes(size)).monospacedDigit().foregroundStyle(t.muted)
            Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.plain).foregroundStyle(t.muted).help(L("Show in Finder"))
        }
        .font(.system(size: 11 * zoom))
    }

    private func uninstallButton(_ app: InstalledApp, size: Double, chosen: Set<String>, running: Bool) -> some View {
        let isArmed = armed == app.id
        let busy = store.uninstalling == app.path
        return Button {
            if isArmed {
                armed = nil
                store.uninstall(app, leftovers: app.leftovers.filter { chosen.contains($0.id) })
            } else {
                armed = app.id
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if armed == app.id { armed = nil } }
            }
        } label: {
            Text(busy ? L("Uninstalling…")
                 : isArmed ? (app.brewCask != nil ? L("Confirm: brew uninstall") : L("Confirm: move to the Trash"))
                 : app.brewCask != nil ? L("Uninstall with Homebrew (%@)", Format.bytes(size)) : L("Uninstall (%@)", Format.bytes(size)))
                .font(.system(size: 12 * zoom, weight: .semibold))
                .padding(.horizontal, 12 * zoom).padding(.vertical, 6 * zoom)
                .foregroundStyle(.white)
                .background(isArmed ? t.danger : t.accent, in: RoundedRectangle(cornerRadius: 8 * zoom))
        }
        .buttonStyle(.plain)
        .disabled(running || store.uninstalling != nil)
        .opacity(running ? 0.5 : 1)
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 10 * zoom, weight: .medium))
            .padding(.horizontal, 5 * zoom).padding(.vertical, 1 * zoom)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 4 * zoom))
    }
}
