import SwiftUI
import AppKit

/// Standalone window: the popover is too narrow for a checklist with dozens of items.
@MainActor
final class CleanupWindow {
    static let shared = CleanupWindow()
    private var window: NSWindow?

    func show(store: Store) {
        if window == nil {
            let host = NSHostingController(rootView: CleanupView().environmentObject(store))
            let w = NSWindow(contentViewController: host)
            w.title = L("Cleanup")
            w.styleMask = [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            let zoom = TextSize(rawValue: UserDefaults.standard.string(forKey: "textSize") ?? "")?.factor ?? 1
            w.setContentSize(NSSize(width: 680 * zoom, height: 620 * zoom))
            w.minSize = NSSize(width: 560, height: 420)
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        let dark = ["grafite", "meiaNoite", "oled", "musgo"].contains(UserDefaults.standard.string(forKey: "theme") ?? "grafite")
        window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        store.scanCleanup()
    }
}

struct CleanupView: View {
    @EnvironmentObject var store: Store
    @AppStorage("theme") private var themeID: ThemeID = .grafite
    @AppStorage("language") private var language = AppLanguage.system.rawValue
    @AppStorage("textSize") private var textSize: TextSize = .standard
    private var zoom: CGFloat { textSize.factor }
    @Environment(\.colorScheme) private var scheme
    @State private var collapsed: Set<CleanCategory> = []
    enum Tab: Hashable { case cleanup, apps }
    // `-cleanupTab apps` opens on the Apps tab (screenshots).
    @State private var tab: Tab = UserDefaults.standard.string(forKey: "cleanupTab") == "apps" ? .apps : .cleanup
    private var t: Theme { Theme.resolve(themeID, systemDark: scheme == .dark) }

    var body: some View {
        VStack(spacing: 0 * zoom) {
            header
            Divider().overlay(t.line)
            if let msg = store.cleanResult { resultBanner(msg) }
            ScrollView {
                if tab == .apps { AppsView().padding(16 * zoom) } else {
                VStack(spacing: 10 * zoom) {
                    if store.cleanItems.isEmpty {
                        Text(store.cleanScanning ? L("Looking for what can be cleaned…") : L("Nothing to clean."))
                            .foregroundStyle(t.muted).padding(.top, 40 * zoom)
                    }
                    ForEach(CleanCategory.allCases) { cat in
                        let items = store.cleanItems.filter { $0.category == cat }
                        if !items.isEmpty { section(cat, items) }
                    }
                    footnote
                }
                .padding(16 * zoom)
                }
            }
        }
        .frame(minWidth: 560 * zoom, minHeight: 420 * zoom)
        .background(t.bg)
        .foregroundStyle(t.text)
        .font(.system(size: 12 * zoom))
        .environment(\.theme, t)
        .environment(\.zoom, zoom)
        .id(language)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12 * zoom) {
            VStack(alignment: .leading, spacing: 4 * zoom) {
                Segmented(options: [(Tab.cleanup, L("Cleanup")), (Tab.apps, L("Apps"))], selection: $tab)
                HStack(spacing: 4 * zoom) {
                    if tab == .cleanup && store.cleanScanning { ProgressView().controlSize(.small).scaleEffect(0.7) }
                    Text(tab == .cleanup ? summary : appsSummary).foregroundStyle(t.muted)
                }
            }
            Spacer()
            if tab == .cleanup {
                Button { store.scanCleanup() } label: { Label(L("Rescan"), systemImage: "arrow.clockwise") }
                    .buttonStyle(.plain).foregroundStyle(t.muted).disabled(store.cleanScanning)
                primaryButton
            } else {
                Button { store.scanApps() } label: { Label(L("Rescan"), systemImage: "arrow.clockwise") }
                    .buttonStyle(.plain).foregroundStyle(t.muted).disabled(store.appsScanning)
            }
        }
        .padding(.horizontal, 16 * zoom).padding(.top, 30 * zoom).padding(.bottom, 12 * zoom)
    }

    private var appsSummary: String {
        let apps = store.installedApps
        if apps.isEmpty { return store.appsScanning ? L("Measuring apps…") : "" }
        return L("%ld apps · %@", apps.count, Format.bytes(apps.reduce(0) { $0 + $1.total }))
    }

    private var summary: String {
        let found = Format.bytes(store.cleanTotal)
        let free = Format.bytes(store.system.diskFree)
        return store.cleanScanning && store.cleanItems.isEmpty ? L("Measuring folders…") : L("%@ found · %@ free on disk", found, free)
    }

    @State private var armed = false
    private var primaryButton: some View {
        let total = store.cleanSelectedTotal
        let n = store.cleanSelection.count
        return Button {
            if armed { armed = false; store.runCleanup() } else {
                armed = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { armed = false }
            }
        } label: {
            Text(store.cleanRunning ? L("Cleaning…") : armed ? L("Confirm: %ld items to the Trash", n) : L("Clean %@", Format.bytes(total)))
                .font(.system(size: 12 * zoom, weight: .semibold))
                .padding(.horizontal, 14 * zoom).padding(.vertical, 7 * zoom)
                .foregroundStyle(.white)
                .background(armed ? t.danger : t.accent, in: RoundedRectangle(cornerRadius: 8 * zoom))
        }
        .buttonStyle(.plain)
        .disabled(n == 0 || store.cleanRunning)
        .opacity(n == 0 ? 0.5 : 1)
    }

    private func resultBanner(_ msg: String) -> some View {
        HStack(spacing: 8 * zoom) {
            Image(systemName: store.cleanFailed ? "exclamationmark.triangle" : "checkmark.circle")
                .foregroundStyle(store.cleanFailed ? t.warn : t.ok)
            Text(msg).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if let trash = store.trashSize, trash > 0 {
                ConfirmPill(label: L("Empty Trash (%@)", Format.bytes(trash))) { store.emptyTrash() }
                    .help(L("Permanently deletes everything in the Trash, not only what DevMon moved."))
            } else if store.trashSize == nil {
                ConfirmPill(label: L("Empty Trash")) { store.emptyTrash() }
                    .help(L("Permanently deletes everything in the Trash, not only what DevMon moved."))
            }
            Button { store.cleanResult = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.plain).foregroundStyle(t.muted)
        }
        .padding(10 * zoom)
        .background(t.ok.opacity(0.12))
    }

    // MARK: Sections

    private func section(_ cat: CleanCategory, _ items: [CleanItem]) -> some View {
        let ids = Set(items.map(\.id))
        let picked = ids.intersection(store.cleanSelection)
        let subtotal = items.reduce(0) { $0 + $1.size }
        let open = !collapsed.contains(cat)
        return Card(padding: 0) {
            HStack(spacing: 8 * zoom) {
                checkbox(picked.isEmpty ? .off : picked.count == ids.count ? .on : .mixed) {
                    let selectable = Set(items.filter { $0.inUse == nil }.map(\.id))
                    if picked.isEmpty { store.cleanSelection.formUnion(selectable) } else { store.cleanSelection.subtract(ids) }
                }
                Image(systemName: cat.icon).foregroundStyle(t.muted).frame(width: 16 * zoom)
                VStack(alignment: .leading, spacing: 1 * zoom) {
                    Text(cat.title).font(.system(size: 13 * zoom, weight: .medium))
                    Text(cat.blurb).font(.system(size: 11 * zoom)).foregroundStyle(t.muted)
                }
                Spacer()
                Text(Format.bytes(subtotal)).monospacedDigit().foregroundStyle(t.muted)
                Image(systemName: "chevron.right").font(.system(size: 9 * zoom, weight: .bold)).foregroundStyle(t.muted)
                    .rotationEffect(.degrees(open ? 90 : 0))
            }
            .padding(12 * zoom)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { if open { collapsed.insert(cat) } else { collapsed.remove(cat) } } }

            if open {
                ForEach(items) { item in
                    Divider().overlay(t.line)
                    row(item)
                }
            }
        }
    }

    private func row(_ item: CleanItem) -> some View {
        let on = store.cleanSelection.contains(item.id)
        return HStack(spacing: 8 * zoom) {
            checkbox(on ? .on : .off) {
                if on { store.cleanSelection.remove(item.id) } else { store.cleanSelection.insert(item.id) }
            }
            .padding(.leading, 24 * zoom)
            VStack(alignment: .leading, spacing: 1 * zoom) {
                HStack(spacing: 6 * zoom) {
                    Text(item.title).lineLimit(1).truncationMode(.middle)
                    badge(item)
                }
                Text(item.detail).font(.system(size: 11 * zoom)).foregroundStyle(t.muted).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8 * zoom)
            Text(Format.bytes(item.size)).monospacedDigit()
            Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.plain).foregroundStyle(t.muted).help(L("Show in Finder"))
        }
        .padding(.horizontal, 12 * zoom).padding(.vertical, 7 * zoom)
        .contentShape(Rectangle())
        .contextMenu {
            Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) }
            Button(L("Clean only this")) { store.runCleanup([item]) }
            Divider()
            Button(L("Never suggest this item")) { store.ignore(item) }
        }
    }

    @ViewBuilder private func badge(_ item: CleanItem) -> some View {
        if let why = item.inUse {
            tag(why, t.warn)
        } else if item.risk == .review {
            tag(L("review"), t.warn)
        } else if case .command = item.method {
            tag(L("tool command"), t.accent)
        }
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 10 * zoom, weight: .medium))
            .padding(.horizontal, 5 * zoom).padding(.vertical, 1 * zoom)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 4 * zoom))
    }

    private enum CheckState { case on, off, mixed }

    private func checkbox(_ state: CheckState, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: state == .on ? "checkmark.square.fill" : state == .mixed ? "minus.square.fill" : "square")
                .font(.system(size: 14 * zoom))
                .foregroundStyle(state == .off ? t.muted : t.accent)
        }
        .buttonStyle(.plain)
    }

    private var footnote: some View {
        VStack(alignment: .leading, spacing: 4 * zoom) {
            Text(L("How it works")).font(.system(size: 11 * zoom, weight: .medium))
            Text(L("HOW_IT_WORKS"))
            .fixedSize(horizontal: false, vertical: true)
            if !(UserDefaults.standard.stringArray(forKey: "cleanupIgnored") ?? []).isEmpty {
                Button(L("Suggest ignored items again")) { store.resetIgnored() }
                    .buttonStyle(.plain).foregroundStyle(t.accent)
            }
        }
        .font(.system(size: 11 * zoom)).foregroundStyle(t.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4 * zoom)
    }
}
