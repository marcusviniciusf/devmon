<p align="center">
  <img src="docs/icon.png" width="112" alt="DevMon app icon">
</p>

<h1 align="center">DevMon</h1>

<p align="center">
  <b>Why is my Mac slow? What's on port 3000? Where did my disk go?</b><br>
  A native menu bar app that answers all three, and fixes them in one click.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
  <img src="https://img.shields.io/badge/dependencies-none-brightgreen" alt="No dependencies">
  <img src="https://img.shields.io/badge/network-opt--in-blue" alt="No network unless you opt in">
  <img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license">
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#a-quick-tour">Tour</a> ·
  <a href="#cleanup-safely">Cleanup</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#development">Development</a>
</p>

<p align="center">
  <img src="docs/screenshots/hero.png" alt="DevMon's main window on the Overview page, with the menu bar popover open next to it">
</p>

## Why DevMon

Activity Monitor tells you **what** is running. DevMon tells you **why your Mac feels slow**, and gives you the button that fixes it.

- **It names the culprit.** Not "memory pressure: high", but *"Swap 5.6 GB. Emulator Pixel 9 uses 6.2 GB"*, next to a **Shut down** button.
- **It thinks in projects, not binaries.** Twenty-six `node` processes become `acme-web`, `api-server` and the worktree you forgot about.
- **It keeps an eye on your coding agents.** Every Claude Code, Codex or OpenCode session, the repos it works in, its MCP servers, what it costs today, and what it left running after it finished.
- **It gets your disk back.** DerivedData, simulators, AVDs, Gradle caches and the `node_modules` of projects you haven't touched in months, found and moved to the Trash safely.

All of it in about 17 MB of memory and 0.5% CPU while the popover is closed. No network unless you opt in, no sudo, no dependencies.

## A quick tour

### The menu bar

`CPU 34%  MEM 86%` sits in your menu bar and turns orange, then red, under pressure. Click it for the popover:

<p align="center">
  <img src="docs/screenshots/popover.png" width="330" alt="Popover, Summary tab: four tiles, an out-of-memory alert with a Shut down button, the heaviest apps and a Worth a look list">
  &nbsp;
  <img src="docs/screenshots/popover-dev.png" width="330" alt="Popover, Dev tab: listening ports by project, with a warning on ports open to the network">
</p>

- **Four tiles:** CPU and memory with a two-minute sparkline, free disk, and AI spend today. Click one to jump to what explains it.
- **One alert at a time**, naming the process that causes trouble, with a one-click fix.
- **Four tabs:** Summary, Processes, Agents and Dev. The popover keeps one size and reopens on the last tab.
- **`⌥M` from any app** opens process search.
- **CPU alerts:** a notification when the whole Mac stays above 85% for 30 seconds, or one process stays above 90% of a core for 3 minutes. It names the process, its project and the agent session that started it.

### The main window

For the long lists, open the main window with the window button next to the gear. The sidebar keeps a live count next to each page (processes, AI spend today, ports, space to clean, apps) and CPU and memory at the bottom.

<p align="center">
  <img src="docs/screenshots/processes.png" width="49%" alt="Processes page: apps sorted by memory with a search field">
  <img src="docs/screenshots/settings.png" width="49%" alt="Settings page: language, theme, text size, alerts and general options as grouped rows">
</p>

| Page | What it is for |
|---|---|
| **Overview** | Tiles, Worth a look, the heaviest apps, per-core load, memory breakdown and Health |
| **Processes** | Every app by project, memory, CPU or energy, with search |
| **Agents & AI** | Coding-agent sessions and AI spend |
| **Dev** | Ports, simulators and emulators, orphaned dev processes |
| **Cleanup** | Caches and build artifacts you can safely reclaim |
| **Apps** | Uninstall apps with what they leave in `~/Library` |
| **Settings** | Language, theme, text size, alerts, open at login |

### Agents & AI

<p align="center"><img src="docs/screenshots/agents.png" width="720" alt="Agents & AI page: spend per tool, and a Claude Code session expanded to show its projects, MCP servers and ports"></p>

- **One row per session:** Claude Code, Codex, OpenCode, Cursor Agent, Gemini CLI and Aider. Each row shows its name, model, the app that started it (T3 Code, Terminal, Cursor), how long it has run, and the memory of its whole process tree.
- **Where it really works:** `acme-web → api-server` means the session opened in one repo and now runs commands in another.
- **Expand a session** to see its commands by project, its MCP servers with their memory, and its ports. Stop the whole session, or one MCP server.
- **Left behind by agents:** processes still running in an agent's worktree after the session ended, like a `jest-worker` holding 375 MB for five days.
- **AI spend** (needs [AI Usage](#ai-spend)): what each tool costs today and this month against your daily budget, plus Codex's 5-hour and weekly quotas.

### Dev

<p align="center"><img src="docs/screenshots/dev.png" width="720" alt="Dev page: ports by project, an app with two ports expanded, two emulators and an orphaned node process"></p>

- **Listening ports, one row per process.** An app with ten sockets shows as `OpenCode ×10 ports`. Dev runtimes (`node`, `bun`, `python`, `postgres`…) come first; everything else folds into **System and apps**.
- **⚠ marks ports other machines can reach** (bound to `*`, `0.0.0.0`, `::` or a LAN address). Loopback ports stay quiet.
- **Simulators and emulators** with their memory and a **Shut down** button.
- **Orphans:** a `node` whose folder was deleted, or one running for hours with no parent and no port.
- Every Stop, Quit and Shut down takes two clicks: the first arms the button, the second runs it.

### Cleanup

<p align="center"><img src="docs/screenshots/cleanup.png" width="720" alt="Cleanup page: Xcode, Android and package caches grouped by category, with safe items pre-selected"></p>

- **Xcode and iOS:** DerivedData, the Clang module cache, old DeviceSupport, unavailable simulators, archives, previews.
- **Android:** AVDs, unused system images, old Gradle versions, old NDKs.
- **Package managers:** npm, pnpm, Yarn, Bun, CocoaPods, Homebrew, pip, Cargo, Metro and Jest caches.
- **Stale projects:** `node_modules`, `Pods`, `build`, `.next`, `.expo` and `.turbo` in repos with no commit for 30 days.
- **Closed apps:** caches (including the web caches Electron apps keep in Application Support), logs, large old downloads.

How it decides what is safe: [Cleanup, safely](#cleanup-safely).

### Apps: uninstall everything an app leaves behind

<p align="center"><img src="docs/screenshots/apps.png" width="720" alt="Apps page: installed apps by size, with a Homebrew app expanded to show the brew command DevMon runs and its leftovers"></p>

- Every app in `/Applications` and `~/Applications`, with its size, last use, and what it keeps in `~/Library`.
- **Caches, logs, window state and login items go with the app.** Settings and app data are listed but left unticked, so you decide.
- **Regular apps go to the Trash**, nothing is deleted outright.
- **Homebrew apps are uninstalled with Homebrew.** The row says so and shows the exact command, `brew uninstall --cask <name>`. brew deletes the app right away (no Trash) and keeps `brew list` right; the leftovers you ticked still go to the Trash. If brew fails, for example because a cask needs the admin password, DevMon stops, touches nothing and shows brew's error.
- Open apps and Apple's apps can't be removed. `DevMon --apps-report` prints the list without removing anything.

### App updates (opt-in)

<p align="center"><img src="docs/screenshots/updates.png" width="720" alt="Apps page, Updates tab: five apps with newer versions, three updated with Homebrew and two that update themselves"></p>

Turn on **Check for app updates** in Settings, or on the Updates tab. It is off by default because it is the one feature that goes online.

- **Where the versions come from:** Homebrew's public app list, [`formulae.brew.sh/api/cask.json`](https://formulae.brew.sh/api/cask.json). It is one file, the same for everyone, so nobody learns which apps you have. DevMon downloads it at most once a day (about 2 MB compressed). When the file has not changed, the server says so and nothing is downloaded.
- **Which apps:** the ones in `/Applications` and `~/Applications` whose `.app` name is in that list. Apps installed with a `.pkg` (Zoom, for example) can't be matched by name, so they are not checked.
- **Version check:** only the parts both versions have are compared. `2026.1` against `2026.1.2` counts as the same version, so a version written shorter never shows up as an update.
- **Apps you installed with Homebrew** are updated by DevMon with `brew upgrade --cask --greedy <name>`, one at a time. `--greedy` is needed because brew skips apps that update themselves unless you ask. Tick several and click **Update N with Homebrew**, or update one row at a time. An open app is left unticked; **Quit & update** quits it, updates it and opens it again.
- **Other apps** show how they update: **Relaunch** or **Open app** for apps that update themselves, **Open App Store**, or the developer's download page.
- **When a batch finishes**, a notification lists what was updated. A failed update stays in the list with brew's error and the command to run in Terminal, for example when a cask needs the admin password.

### Health

The popover's footer reads `SSD ok · thermal ok`. Hover either one for what it means, or see the whole story on the Overview page:

<p align="center"><img src="docs/screenshots/health.png" width="720" alt="Health card: internal SSD, battery, temperature and uptime, each with a status and a plain-language explanation"></p>

| | What DevMon shows | Where it comes from |
|---|---|---|
| **SSD** | Whether the drive passed its SMART self-test, plus free space. With [smartmontools](https://www.smartmontools.org) installed, also wear, total data written and hours on | `diskutil info /`, and `smartctl` if present |
| **Battery** | How much of its original charge it still holds (in mAh), and charge cycles. Apple recommends a service below 80% | IOKit `AppleSmartBattery` |
| **Temperature** | macOS's thermal level: **Normal**, **Warm** (fans may speed up), **Hot** (the processor is slowed down) or **Critical**. macOS reports a level, not degrees | `ProcessInfo.thermalState` |
| **Uptime** | Since when the Mac has been running. After two weeks, DevMon suggests a restart | `kern.boottime` |

Apps that keep your Mac awake, and AirPods, keyboards or mice at 15% or less, show up under **Worth a look**. The footer also has a **Keep awake** switch (caffeinate).

### Make it yours

<p align="center"><img src="docs/screenshots/themes.png" alt="The popover in five themes: Graphite, Midnight, OLED, Moss and Light"></p>

- **Six themes:** Graphite, Midnight, OLED, Moss, Light and Automatic.
- **Four text sizes.** The whole layout scales with the text and keeps its proportions.
- **English, Português (Brasil) and Español.** DevMon follows your Mac's language; change it in Settings.

## Install

### Homebrew

```bash
brew tap marcusviniciusf/devmon https://github.com/marcusviniciusf/devmon
brew install --cask devmon
```

`brew upgrade` picks up new releases. The cask clears the quarantine flag, so the first launch isn't blocked.

### Disk image

1. Download `DevMon.dmg` from the [latest release](../../releases/latest).
2. Open it and drag **DevMon** to **Applications**.
3. DevMon is not notarized, so macOS blocks the first launch. Open **System Settings → Privacy & Security** and click **Open Anyway**, or clear the quarantine flag:
   ```bash
   xattr -dr com.apple.quarantine /Applications/DevMon.app
   ```

Releases are built for Apple silicon. On an Intel Mac, [build from source](#build-from-source). On macOS 26 and later, if the icon doesn't appear, allow DevMon in **System Settings → Menu Bar**.

### Build from source

You need Xcode 16 or later, or a Swift 6 toolchain. There are no dependencies.

```bash
git clone https://github.com/marcusviniciusf/devmon.git
cd devmon
./build.sh --install          # builds DevMon.app and copies it to ~/Applications
open ~/Applications/DevMon.app
```

### Uninstall DevMon

- **Homebrew:** `brew uninstall --cask devmon` quits DevMon and removes it. Add `--zap` to also delete its settings (`~/Library/Preferences/dev.local.devmon.plist`) and the app-update list (`~/Library/Application Support/DevMon`).
- **Disk image or source:** turn off **Open at login** in Settings, quit DevMon from the gear menu, and drag DevMon.app to the Trash. To remove its settings too, run `defaults delete dev.local.devmon` and delete `~/Library/Application Support/DevMon`.

## Usage

| To | Do this |
|---|---|
| Open DevMon | Click `CPU 34%  MEM 86%` in the menu bar |
| Find and quit a process | Press `⌥M` from any app |
| See the processes behind a row | Click the row |
| Quit a process | Hover the row, click ×, then **Quit** (graceful) or **Force** |
| Stop a port, emulator or orphan | Hover the row, click **Stop** (or **Shut down**, **Quit**), then **Confirm** |
| Open the main window | Click the window button next to the gear |
| Clean up | Click the **Disk** tile, or **Cleanup** in the main window |
| Uninstall an app | **Apps** in the main window |
| Change text size, theme or language | Gear menu, or **Settings** in the main window |
| Share a snapshot for a bug report | **Copy diagnostics** copies plain English text, ready to paste |

## Cleanup, safely

The Cleanup page lists everything it finds. You decide what goes.

- **Nothing is deleted outright.** Items go to the Trash, and the space comes back when you empty it. Emptying the Trash is a separate step with its own confirmation.
- **Only safe items come pre-selected.** Safe means rebuilt automatically, like DerivedData or a package cache. AVDs, archives, old NDKs, Gradle dependencies, Playwright browsers and downloads are marked *review* and never pre-selected.
- **Things in use are protected.** Caches of open apps, running emulators, and repos with a running process are flagged and left unticked.
- **Tools clean themselves where they can:** `pnpm store prune`, `brew cleanup` and `simctl delete`.
- **Stale means stale.** A repo's build artifacts are pre-selected only after 30 days without a commit or checkout.
- **You can opt out.** Right-click an item and choose *Never suggest this item*.

See what a scan would find without changing anything:

```bash
/Applications/DevMon.app/Contents/MacOS/DevMon --scan-report
```

## Privacy

- **No network by default.** No telemetry, no accounts, no analytics. Two features go online. **App updates**, off by default, downloads Homebrew's public app list; nothing about your Mac is sent ([App updates](#app-updates-opt-in)). The **AI spend** card runs the `ai-usage` script, which asks Cursor's dashboard and the Codex CLI for your usage, with the sign-ins those tools already saved. Turn the card off in Settings to stop it.
- **No sudo, no helper, no kernel extension.** Everything runs as your user.
- **No Accessibility permission.** The `⌥M` hotkey uses the Carbon hotkey API.
- **Permissions DevMon can ask for:**
  - **Menu Bar** (macOS 26 and later), to show the icon.
  - **Notifications**, only if you turn on CPU alerts or app updates.
  - **Automation → Finder**, only when you click **Empty Trash**, or remove an app owned by root.
  - **Login Items**, only if you turn on **Open at login**.

<a id="ai-spend"></a>
## How it works

DevMon is about 7,000 lines of Swift: an AppKit status item and window, with SwiftUI views. It reads everything from public macOS interfaces.

<details>
<summary><b>Data sources</b></summary>

| Data | Source |
|---|---|
| CPU and per-core load | `host_processor_info` |
| Memory, pressure, swap | `host_statistics64`, `kern.memorystatus_vm_pressure_level`, `vm.swapusage` |
| GPU | IOKit `IOAccelerator` performance statistics |
| Processes: memory, CPU time, working directory | `libproc` (`proc_listpids`, `proc_pid_rusage`, `proc_pidinfo`) |
| Command lines | `sysctl KERN_PROCARGS2` |
| Ports | `lsof -iTCP -sTCP:LISTEN` |
| Agent sessions | The process sample above (parent, command line, working directory), plus session names from `~/.claude/projects/*.jsonl` |
| Simulators | `xcrun simctl` |
| Energy | `top -stats power` |
| Sleep blockers | `pmset -g assertions` |
| Battery | IOKit `AppleSmartBattery`, IOPowerSources |
| Bluetooth | `system_profiler SPBluetoothDataType` |
| SSD | `diskutil info` (SMART status), `smartctl -a -j` when smartmontools is installed |
| Thermal level | `ProcessInfo.thermalState` |
| Installed apps | `/Applications`, `~/Applications`, Spotlight's last-used date, `brew info --installed --cask` |
| App updates (opt-in) | Homebrew's public `cask.json`, cached as a small index in `~/Library/Application Support/DevMon`; `brew upgrade --cask --greedy` |
| AI spend | The `ai-usage` script bundled in AI Usage.app (or `~/.local/bin/ai-usage`, or `DEVMON_AI_USAGE`), which prints JSON |

</details>

<details>
<summary><b>What it costs to run</b></summary>

DevMon uses about 0.5% CPU and 17 MB while closed, and about 14% CPU and 31 MB with the popover open. It samples less often while nothing is on screen:

| What | Closed | Popover or window open |
|---|---|---|
| System metrics | every 5 s | every 2 s |
| Processes | every 15 s | every 4 s |
| Ports and emulators (`lsof`) | every 60 s | every 10 s |
| Bluetooth, SSD | every 5 min | every 5 min |
| AI spend (`ai-usage`, about 2 s of CPU) | every 5 min | also when you open it, if older than 2 min |
| Cleanup scan | at launch, then every 2 h | when the main window opens |

</details>

## Development

```bash
swift build                  # debug build
swift test                   # unit tests
./build.sh                   # release build: build/DevMon.app
./build.sh --zip --dmg       # plus build/DevMon.zip and build/DevMon.dmg
open build/DevMon.app --args --demo --window   # made-up data, for screenshots
```

<details>
<summary><b>Project layout</b></summary>

| Path | What it holds |
|---|---|
| `Sources/DevMon/App.swift` | Menu bar item, popover, `⌥M` hotkey, launch flags |
| `Sources/DevMon/Store.swift` | State, sampling cadence, alerts, actions |
| `Sources/DevMon/Metrics/` | System and process samplers |
| `Sources/DevMon/Dev/` | Ports, agent sessions, emulators, orphans, health, cleanup scanner, uninstaller |
| `Sources/DevMon/UI/` | Popover, main window, lists shared by both, components, themes |
| `Sources/DevMon/L10n.swift` | `L("…")` lookup and the language override |
| `Tests/DevMonTests/` | Ports, agents, CPU alerts, AI spend, cleanup, uninstaller and health (`swift test`) |
| `scripts/localizations.py` | Translations (the source of truth) |
| `Support/` | `Info.plist`, the app icon and the generated `.lproj` tables |
| `docs/mockups/` | HTML mockups for the main window and widgets |

</details>

<details>
<summary><b>Adding UI text</b></summary>

1. Write the text in English and wrap it: `L("Your text")`.
2. Add its translations to `scripts/localizations.py`.
3. Run `python3 scripts/localizations.py`. It regenerates the `.lproj` tables and fails on missing keys or mismatched `%@` and `%ld` specifiers.

</details>

<details>
<summary><b>Launch flags</b></summary>

- `--demo` shows made-up data. It stops sampling and disables every action.
- `--open` opens the popover at launch.
- `--window` opens the main window at launch; `--cleanup` opens it on Cleanup.
- `--scan-report` prints the cleanup scan and exits.
- `--apps-report` prints installed apps with their size and Homebrew cask, and exits.
- `--agents-report` prints each agent session with its work, MCP servers and leftovers, and exits.
- `--ports-report` prints the port groups from one real `lsof` and exits. A trailing `!` marks a port reachable from the network.

Force any setting for a single run, for example `-language es -popoverTab dev -textSize large -theme oled`. For screenshots:

- `-popoverTab summary|processes|agents|dev` opens that tab.
- `-windowPage overview|processes|agents|dev|cleanup|apps|settings` picks the main window's page.
- `-appsTab all|updates` picks the Apps page's tab.
- `-expandPort <name>`, `-expandAgent <session name>` and `-expandApp <name>` open that row.
- `-showSystemPorts YES` opens System and apps; `-showLeftovers YES` opens Left behind by agents.

</details>

**Releases:** push a tag such as `v0.1.0`. The release workflow builds the app, attaches `DevMon.dmg` and `DevMon.zip` to a GitHub release, and updates `Casks/devmon.rb` with the new version and checksum.

## Contributing

Issues and pull requests are welcome. Keep DevMon native, dependency-free and cheap to run. If your change adds sampling, say how often it runs and what it costs. What's planned next is in [ROADMAP.md](ROADMAP.md).

## License

[MIT](LICENSE)
