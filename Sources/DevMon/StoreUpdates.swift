import AppKit

/// Where one app's `brew upgrade` stands.
enum UpdateJob: Equatable { case queued, quitting, running, failed(String) }

/// Holds the running `brew` so Cancel can stop it from the main thread.
final class ProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    func set(_ p: Process?) { lock.lock(); process = p; lock.unlock() }
    /// SIGINT, like Ctrl-C in Terminal: the stop brew expects, so it can put the old app back.
    func interrupt() { lock.lock(); process?.interrupt(); lock.unlock() }
}

extension Store {
    var brewUpdates: [AppUpdate] { appUpdates.filter { $0.cask != nil } }

    /// Downloads Homebrew's list when the last one is a day old (or now, with `force`), then compares it with the
    /// apps on disk. In between it compares again from the saved index, so an app updated by hand drops off.
    func checkUpdates(force: Bool = false) {
        guard !Self.isDemo else { return }
        guard AppUpdates.enabled else { appUpdates = []; updatesError = nil; return }
        let stale = force || updatesCheckedAt.map { Date().timeIntervalSince($0) > AppUpdates.maxAge } ?? true
        guard stale else { rematchUpdates(); return }
        guard !updatesChecking else { return }
        updatesChecking = true
        updatesError = nil
        Task {
            do {
                caskIndex = try await AppUpdates.download()
                updatesCheckedAt = Date()
                UserDefaults.standard.set(updatesCheckedAt, forKey: "appUpdatesCheckedAt")
            } catch {
                updatesError = L("Could not download Homebrew's app list (%@).", error.localizedDescription)
            }
            updatesChecking = false
            rematchUpdates()
        }
    }

    func rematchUpdates() {
        guard AppUpdates.enabled else { return }
        let index = caskIndex
        DispatchQueue.global(qos: .utility).async {
            guard let index = index ?? AppUpdates.loadIndex() else { return }
            let found = AppUpdates.find(index: index)
            DispatchQueue.main.async {
                self.caskIndex = index
                self.appUpdates = found
            }
        }
    }

    // MARK: brew upgrade

    /// Queues brew apps for `brew upgrade --cask`, one at a time (brew holds a lock). An open app is quit first and
    /// opened again afterwards.
    func update(_ list: [AppUpdate]) {
        guard !Self.isDemo else { return }
        for u in list where u.cask != nil {
            if let job = updateJobs[u.id], !isFailed(job) { continue }
            updateJobs[u.id] = .queued
            updateQueue.append(u)
        }
        runNextUpdate()
    }

    private func isFailed(_ job: UpdateJob) -> Bool { if case .failed = job { true } else { false } }

    func cancelUpdate(_ u: AppUpdate) {
        switch updateJobs[u.id] {
        case .queued:
            updateQueue.removeAll { $0.id == u.id }
            updateJobs[u.id] = nil
        case .quitting, .running:
            updateCancelled.insert(u.id)
            updateProcess.interrupt()
        case .failed:
            updateJobs[u.id] = nil
        case nil:
            break
        }
    }

    private func runNextUpdate() {
        guard !updateRunning else { return }
        guard !updateQueue.isEmpty else { finishUpdateBatch(); return }
        let u = updateQueue.removeFirst()
        guard let cask = u.cask else { runNextUpdate(); return }
        updateRunning = true
        Task {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: u.bundleID).first
            if let running {
                updateJobs[u.id] = .quitting
                running.terminate()
                for _ in 0..<30 where !running.isTerminated { try? await Task.sleep(for: .milliseconds(500)) }
            }
            if updateCancelled.remove(u.id) != nil {
                updateJobs[u.id] = nil
                if running != nil { reopen(u) }
            } else if let running, !running.isTerminated {
                updateJobs[u.id] = .failed(L("%@ did not quit. Quit it and try again.", u.name))
                updateBatch.failed.append(u.name)
            } else {
                updateJobs[u.id] = .running
                let box = updateProcess
                let r = await Task.detached { AppUpdates.upgrade(cask: cask) { box.set($0) } }.value
                box.set(nil)
                let now = AppUpdates.version(at: u.path)
                let cancelled = updateCancelled.remove(u.id) != nil
                if r.status == 0, !now.isEmpty, AppUpdates.compare(installed: now, latest: u.latest) == nil {
                    // Done, even when Cancel came too late to stop it.
                    updateJobs[u.id] = nil
                    appUpdates.removeAll { $0.id == u.id }
                    updateBatch.done.append((u.name, now))
                } else if !FileManager.default.fileExists(atPath: u.path) {
                    updateJobs[u.id] = .failed(L("brew stopped before %@ was back in place. Run brew reinstall --cask %@ in Terminal.", u.name, cask))
                    updateBatch.failed.append(u.name)
                } else if cancelled {
                    updateJobs[u.id] = nil
                } else {
                    let why = r.status == 0 ? L("Homebrew finished, but %@ is still %@.", u.name, now.isEmpty ? u.installed : now)
                                            : AppUpdates.reason(r.output)
                    updateJobs[u.id] = .failed(why)
                    updateBatch.failed.append(u.name)
                }
                if running != nil { reopen(u) }
            }
            updateRunning = false
            runNextUpdate()
        }
    }

    private func reopen(_ u: AppUpdate) {
        guard FileManager.default.fileExists(atPath: u.path) else { return }
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: u.path), configuration: .init(), completionHandler: nil)
    }

    /// One notification for the whole batch, then a fresh look at the apps.
    private func finishUpdateBatch() {
        let (done, failed) = updateBatch
        updateBatch = ([], [])
        guard !done.isEmpty || !failed.isEmpty else { return }
        let title: String
        var body = done.map { "\($0.name) \($0.version)" }.joined(separator: " · ")
        if done.isEmpty {
            title = failed.count == 1 ? L("%@ didn't update", failed[0]) : L("%ld apps didn't update", failed.count)
            body = L("Open DevMon to see why.")
        } else {
            title = done.count == 1 ? L("%@ updated", done[0].name)
                                    : L("%ld apps updated", done.count)
            if !failed.isEmpty { body += "\n" + L("%ld failed. Open DevMon to see why.", failed.count) }
        }
        Notify.post(id: "devmon.updates.\(Date().timeIntervalSince1970)", title: title, body: body, page: .apps)
        if !installedApps.isEmpty { scanApps() }
        rematchUpdates()
    }

    // MARK: Apps that update themselves

    /// Quits the app and opens it again, which is when most self-updating apps install what they downloaded.
    func relaunch(_ u: AppUpdate) {
        guard !Self.isDemo else { return }
        let url = URL(fileURLWithPath: u.path)
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: u.bundleID).first else {
            NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil); return
        }
        running.terminate()
        Task {
            for _ in 0..<30 where !running.isTerminated { try? await Task.sleep(for: .milliseconds(500)) }
            guard running.isTerminated else { return }
            try? await Task.sleep(for: .milliseconds(500))
            NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
        }
    }

    func openUpdateSource(_ u: AppUpdate) {
        guard !Self.isDemo else { return }
        switch u.route {
        case .appStore:
            if let url = URL(string: "macappstore://showUpdatesPage") { NSWorkspace.shared.open(url) }
        case .website:
            if let page = u.homepage, let url = URL(string: page) { NSWorkspace.shared.open(url) }
            else { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: u.path), configuration: .init(), completionHandler: nil) }
        case .selfUpdating, .brew:
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: u.path), configuration: .init(), completionHandler: nil)
        }
    }
}
