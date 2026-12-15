import SwiftUI
import AppKit

enum AppsTab: String { case all, updates }

/// The Apps page's Updates tab: apps with a newer version in Homebrew's list, grouped by who installs it.
struct UpdatesView: View {
    @EnvironmentObject var store: Store
    @Environment(\.zoom) private var zoom
    @Environment(\.theme) private var t
    @AppStorage("appUpdates") private var enabled = false
    /// Brew apps the user unticked; the rest of the closed ones are ticked.
    @State private var unticked: Set<String> = []
    @State private var copied: String?

    var body: some View {
        let brew = store.brewUpdates
        let other = store.appUpdates.filter { $0.cask == nil }
        VStack(alignment: .leading, spacing: 10 * zoom) {
            if !enabled && store.appUpdates.isEmpty {
                off
            } else {
                hero(brew: brew, other: other)
                if let err = store.updatesError { note(err, icon: "exclamationmark.triangle", color: t.warn) }
                if !brew.isEmpty {
                    sectionTitle(L("With Homebrew"), "brew upgrade --cask")
                    Card(padding: 0) { rows(brew) }
                }
                if !other.isEmpty {
                    sectionTitle(L("Updates on their own"), L("DevMon can't install these"))
                    Card(padding: 0) { rows(other) }
                }
                Text(L("Latest versions come from Homebrew's public app list, one file downloaded at most once a day. It is the same file for everyone, so nobody learns which apps you have."))
                    .font(.system(size: 11 * zoom)).foregroundStyle(t.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Off and summary

    private var off: some View {
        Card {
            VStack(alignment: .leading, spacing: 8 * zoom) {
                Label(L("Check for app updates"), systemImage: "arrow.down.circle").font(.system(size: 13 * zoom, weight: .semibold))
                Text(L("DevMon can compare your apps with Homebrew's public app list and update the ones you installed with brew. It downloads that list (about 2 MB) at most once a day. This is the only time DevMon goes online, so it is off until you turn it on."))
                    .foregroundStyle(t.muted).fixedSize(horizontal: false, vertical: true)
                Button(L("Turn on")) {
                    enabled = true
                    store.cpuAlerts?.requestPermission()
                    store.checkUpdates(force: true)
                }
            }
        }
    }

    private func hero(brew: [AppUpdate], other: [AppUpdate]) -> some View {
        let total = brew.count + other.count
        let ready = brew.filter { pickable($0) && !unticked.contains($0.id) }
        let waiting = brew.filter(isOpen)
        var parts: [String] = []
        if !brew.isEmpty { parts.append(L("%ld with Homebrew", brew.count)) }
        if !other.isEmpty { parts.append(L("%ld update on their own", other.count)) }
        if waiting.count == 1 { parts.append(L("%@ waits until you quit it", waiting[0].name)) }
        else if waiting.count > 1 { parts.append(L("%ld wait until you quit them", waiting.count)) }
        return Card {
            HStack(alignment: .center, spacing: 12 * zoom) {
                Text("\(total)").font(.system(size: 28 * zoom, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(total > 0 ? t.ok : t.muted)
                VStack(alignment: .leading, spacing: 2 * zoom) {
                    Text(total == 0 ? (store.updatesChecking ? L("Checking…") : L("All apps are up to date"))
                         : total == 1 ? L("update available") : L("updates available"))
                        .font(.system(size: 13 * zoom, weight: .semibold))
                    if !parts.isEmpty {
                        Text(parts.joined(separator: " · ")).font(.system(size: 11 * zoom)).foregroundStyle(t.muted)
                    }
                }
                Spacer(minLength: 8 * zoom)
                VStack(alignment: .trailing, spacing: 6 * zoom) {
                    if !ready.isEmpty {
                        primary(L("Update %ld with Homebrew", ready.count)) { store.update(ready) }
                            .disabled(Store.isDemo)
                    }
                    HStack(spacing: 6 * zoom) {
                        if store.updatesChecking { ProgressView().controlSize(.small).scaleEffect(0.7) }
                        if let at = store.updatesCheckedAt {
                            Text(L("Checked %@", relative(at))).foregroundStyle(t.muted)
                        }
                        Button { store.checkUpdates(force: true) } label: { Label(L("Check now"), systemImage: "arrow.clockwise") }
                            .buttonStyle(.plain).foregroundStyle(t.accent).disabled(store.updatesChecking)
                    }
                    .font(.system(size: 11 * zoom))
                }
            }
        }
    }

    // MARK: Rows

    private func rows(_ list: [AppUpdate]) -> some View {
        ForEach(Array(list.enumerated()), id: \.element.id) { i, u in
            if i > 0 { Divider().overlay(t.line) }
            row(u)
        }
    }

    private func row(_ u: AppUpdate) -> some View {
        let job = store.updateJobs[u.id]
        return HStack(alignment: .center, spacing: 10 * zoom) {
            if u.cask != nil {
                let on = pickable(u) && !unticked.contains(u.id)
                Button { if unticked.contains(u.id) { unticked.remove(u.id) } else { unticked.insert(u.id) } } label: {
                    Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(on ? t.accent : t.muted)
                }
                .buttonStyle(.plain).disabled(!pickable(u))
                .help(isOpen(u) ? L("Open apps are left out: brew would replace the app while it runs.") : "")
            }
            Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 26 * zoom, height: 26 * zoom)
            VStack(alignment: .leading, spacing: 2 * zoom) {
                HStack(spacing: 6 * zoom) {
                    Text(u.name).lineLimit(1)
                    Text("\(u.installed) → \(u.latest)").font(.system(size: 11 * zoom)).foregroundStyle(t.muted).monospacedDigit()
                    sizeChip(u.size)
                }
                detail(u, job)
            }
            Spacer(minLength: 8 * zoom)
            action(u, job)
        }
        .padding(.horizontal, 12 * zoom).padding(.vertical, 8 * zoom)
    }

    @ViewBuilder private func detail(_ u: AppUpdate, _ job: UpdateJob?) -> some View {
        let small = Font.system(size: 11 * zoom)
        switch job {
        case .queued:
            Text(L("Waiting for the update before it…")).font(small).foregroundStyle(t.muted)
        case .quitting:
            Text(L("Quitting %@…", u.name)).font(small).foregroundStyle(t.muted)
        case .running:
            HStack(spacing: 6 * zoom) {
                ProgressView().progressViewStyle(.linear).frame(width: 70 * zoom).controlSize(.small)
                Text(L("Updating…")).foregroundStyle(t.accent)
                Text(AppUpdates.command(u.cask ?? "")).font(.system(size: 10.5 * zoom, design: .monospaced)).foregroundStyle(t.muted)
            }
            .font(small)
        case .failed(let why):
            VStack(alignment: .leading, spacing: 2 * zoom) {
                Text(why).foregroundStyle(t.danger).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6 * zoom) {
                    Text(L("Run in Terminal:")).foregroundStyle(t.muted)
                    Text(AppUpdates.command(u.cask ?? "")).font(.system(size: 10.5 * zoom, design: .monospaced)).textSelection(.enabled)
                    Button(copied == u.id ? L("Copied") : L("Copy")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(AppUpdates.command(u.cask ?? ""), forType: .string)
                        copied = u.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if copied == u.id { copied = nil } }
                    }
                    .buttonStyle(.plain).foregroundStyle(t.accent)
                }
            }
            .font(small)
        case nil:
            HStack(spacing: 4 * zoom) {
                if isOpen(u) { Circle().fill(t.warn).frame(width: 6 * zoom, height: 6 * zoom) }
                Text(idleText(u)).foregroundStyle(isOpen(u) && u.cask != nil ? t.warn : t.muted).lineLimit(1)
                if let page = u.homepage, let url = URL(string: page), u.route != .website {
                    Text("·").foregroundStyle(t.muted)
                    Button(L("Homepage") + " ↗") { NSWorkspace.shared.open(url) }.buttonStyle(.plain).foregroundStyle(t.accent)
                }
            }
            .font(small)
        }
    }

    private func idleText(_ u: AppUpdate) -> String {
        let open = isOpen(u)
        switch u.route {
        case .brew(let cask):
            return open ? L("Open · quit it to update") : L("Homebrew cask %@", cask)
        case .selfUpdating:
            return open ? L("Updates itself · relaunch it to pick up the new version") : L("Updates itself · open it to update")
        case .appStore:
            return L("From the App Store")
        case .website:
            return L("Installed from the website · get it from the developer's page")
        }
    }

    @ViewBuilder private func action(_ u: AppUpdate, _ job: UpdateJob?) -> some View {
        switch job {
        case .queued, .quitting, .running:
            Pill(label: L("Cancel")) { store.cancelUpdate(u) }
        case .failed:
            Pill(label: L("Try again")) { store.update([u]) }.disabled(Store.isDemo)
        case nil:
            switch u.route {
            case .brew:
                primary(isOpen(u) ? L("Quit & update") : L("Update")) { store.update([u]) }.disabled(Store.isDemo)
            case .selfUpdating:
                Pill(label: isOpen(u) ? L("Relaunch") : L("Open app")) {
                    if isOpen(u) { store.relaunch(u) } else { store.openUpdateSource(u) }
                }
                .disabled(Store.isDemo)
            case .appStore:
                Pill(label: L("Open App Store")) { store.openUpdateSource(u) }.disabled(Store.isDemo)
            case .website:
                Pill(label: L("Download page") + " ↗") { store.openUpdateSource(u) }.disabled(Store.isDemo)
            }
        }
    }

    // MARK: Pieces

    /// Read live, like the Apps list: whether the app is open decides what brew can do.
    private func isOpen(_ u: AppUpdate) -> Bool {
        if Store.isDemo { return store.installedApps.first { $0.path == u.path }?.running ?? false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: u.bundleID).isEmpty
    }

    /// Tickable for the batch button: a brew app that is closed and not already in the queue.
    private func pickable(_ u: AppUpdate) -> Bool {
        u.cask != nil && !isOpen(u) && store.updateJobs[u.id] == nil
    }

    private func sizeChip(_ size: AppUpdate.Size) -> some View {
        // Typed steps: as one chain the type checker takes too long (CI has failed on that before).
        let color: Color, label: String, hint: String
        switch size {
        case .major: (color, label, hint) = (t.warn, L("MAJOR"), L("A major version: expect new features and changes."))
        case .minor: (color, label, hint) = (t.accent, L("MINOR"), L("A minor version: new features, nothing removed."))
        case .patch: (color, label, hint) = (t.muted, L("PATCH"), L("A small fix release."))
        }
        let text: Text = Text(label).font(.system(size: 9 * zoom, weight: .semibold)).kerning(0.3 * zoom)
        return text.padding(.horizontal, 4 * zoom).padding(.vertical, 1 * zoom)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 4 * zoom))
            .help(hint)
    }

    private func sectionTitle(_ title: String, _ hint: String) -> some View {
        HStack(spacing: 8 * zoom) {
            Text(title.uppercased()).font(.system(size: 10.5 * zoom, weight: .semibold)).kerning(0.5 * zoom).foregroundStyle(t.muted)
            Text(hint).font(.system(size: 10.5 * zoom, design: hint.hasPrefix("brew") ? .monospaced : .default))
                .foregroundStyle(t.muted.opacity(0.8))
        }
        .padding(.top, 4 * zoom)
    }

    private func note(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon).font(.system(size: 11 * zoom)).foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func primary(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: 12 * zoom, weight: .semibold))
                .padding(.horizontal, 12 * zoom).padding(.vertical, 5 * zoom)
                .foregroundStyle(.white)
                .background(t.accent, in: RoundedRectangle(cornerRadius: 7 * zoom))
        }
        .buttonStyle(.plain)
    }

    private func relative(_ date: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = L10n.locale
        f.unitsStyle = .short
        return Date().timeIntervalSince(date) < 60 ? L("just now") : f.localizedString(for: date, relativeTo: Date())
    }
}
