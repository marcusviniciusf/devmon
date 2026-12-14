<p align="center">
  <img src="docs/icon.png" width="128" alt="DevMon app icon">
</p>

# DevMon

**Your Mac's vitals, and the mess your dev tools leave behind, one click away in the menu bar.**

DevMon is a small, native macOS menu bar app for developers. It tells you why your Mac is slow, which project is eating memory, what is listening on port 3000, and where your disk went. You can fix all of it from the same place.

<p align="center">
  <img src="docs/screenshots/popover.png" width="320" alt="DevMon popover: CPU, memory, disk and AI spend tiles, an alert, and the Summary tab">
  &nbsp;&nbsp;
  <img src="docs/screenshots/window.png" width="460" alt="DevMon main window: sidebar with Overview, Processes, Agents & AI, Dev, Cleanup, Apps and Settings, and the Overview page">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
  <img src="https://img.shields.io/badge/dependencies-none-brightgreen" alt="No dependencies">
  <img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license">
</p>

## Why

- **Activity Monitor tells you what, not why.** DevMon names the culprit, for example *"Swap 5.6 GB. Emulator Pixel 9 uses 6.2 GB"*, and offers a button to shut it down.
- **Dev work is grouped by project, not by binary.** Twenty-six `node` processes become `acme-web`, `api-server` and the worktree you forgot about.
- **Coding agents spawn a lot and clean up little.** DevMon shows each Claude Code, Codex or OpenCode session, the projects its commands run in, its MCP servers, and what it all costs. It also finds what a finished session left running in its worktree.
- **Dev tools hoard disk.** DerivedData, simulators, AVDs, Gradle caches, and the `node_modules` of projects you haven't touched in months. DevMon finds them and cleans them safely.

## Features

**At a glance**
- CPU and memory in the menu bar. MEM turns orange, then red, under memory pressure.
- A main window for the long lists: Overview, Processes, Agents & AI, Dev, Cleanup, Apps and Settings in a sidebar, with live CPU and memory at the bottom. Open it with the window button in the popover.
- CPU alerts: a notification when the whole Mac stays above 85% CPU for 30 seconds, or one process stays above 90% of a core for 3 minutes. It names the process, its project and the agent session that started it, and has a Quit button. Short spikes never alert, and the same alert waits 10 minutes before it repeats. CPU turns orange in the menu bar while the load lasts. Turn it off, or pick 70%, 85% or 95%, in the gear menu.
- Four tiles at the top: CPU and memory with a two-minute sparkline, free disk space, and AI spend today (GPU when AI Usage is not installed). Click a tile to jump to what explains it.
- One tab at a time, so the popover keeps one size: **Summary** (most memory, and a short "Worth a look" list), **Processes**, **Agents** and **Dev**. It reopens on the last tab.
- An alert that names the process causing trouble, with a one-click fix.

**Processes**
- Top apps by memory, CPU or energy. Expand any row to see each process inside it: `expo start`, `jest --watch`, a browser renderer.
- A thin grey bar under each row shows its share of RAM or of all cores. It turns red above 25%. Hover the bar or the value to see what it measures.
- Processes grouped by git repo or worktree.
- Quit or force quit from the list. Every quit asks for confirmation inline.
- `⌥M` from any app opens process search.

**Agents**
- One row per coding-agent session: Claude Code, Codex, OpenCode, Cursor Agent, Gemini CLI, Aider. Each row shows the session's name, model, the app that started it (T3 Code, Terminal, Cursor), how long it has run, and the memory of its whole process tree.
- The project line shows where the session opened and where its commands run now, for example `veho → devmon`. A session opened in one folder often works in another repo.
- Expand a session to see its commands grouped by project, its MCP servers with their memory, and its ports. Stop the whole session, or one MCP server.
- **Left behind by agents:** parentless processes still running in an agent worktree (`.claude/worktrees`, OpenCode, Cursor, Codex, T3). For example, a `jest-worker` holding 375 MB for 5 days after its session ended.
- Claude Code session names come from its own history in `~/.claude/projects`. DevMon reads only the bytes added since the last check.
- Session age comes from the session's history file, not its process. T3 Code relaunches `claude` every turn, so the process is often seconds old.
- The four heaviest sessions show first; **Show all** lists the rest. Left-behind processes sit at the top of the card. Short-lived helpers with no history (a host app naming a chat, for example) fold into one line.
- The card appears only while an agent is running or left something behind.

**AI spend** (needs [AI Usage](#ai-spend))
- What Claude Code, Cursor, OpenCode and other AI tools cost today and this month, and how much of Codex's 5-hour and weekly quotas is used.
- A bar under the header fills toward the daily budget set in AI Usage. Today's total and any tool over its own budget turn red.
- Expand a tool to see its priciest chats used today, or when each quota window resets. The arrow opens AI Usage for history and budgets.
- Turn the card off from the gear menu. It does not appear when AI Usage is not installed.

**Dev panel**
- Listening ports, one row per process. An app with ten sockets shows as `OpenCode ×10 ports`, and a click lists each one. Stop ends the process, not one port.
- Dev runtimes (`node`, `bun`, `python`, `java`, `adb`, `postgres`…) come first. Everything else folds into **System and apps**, which is collapsed by default.
- A project label appears only when the process runs that project's own code. A global daemon that happens to run inside a repo gets its real name (for example `agent-react-devtools`), not the repo's.
- A warning icon marks ports that other machines on your network can reach (bound to `*`, `0.0.0.0`, `::` or a LAN address). Loopback ports stay quiet.
- Booted iOS simulators and Android emulators, their memory, and a Shut down button.
- Orphaned dev processes: a `node` whose folder was deleted, or one that has run for hours with no parent and no port.
- Stop, Quit and Shut down appear when you hover a row, so the lists stay calm. The first click arms the button and the second runs it.
- The **cleanup** tile shows how much space you can reclaim. It turns amber only when the disk is at least 90% full.

**Cleanup** ([how it stays safe](#cleanup-safely))
- Xcode and iOS: DerivedData, the Clang module cache, old DeviceSupport, unavailable and unused simulators, archives, previews.
- Android: AVDs, unused system images, old Gradle versions, old NDKs.
- Package managers: npm, pnpm (`store prune`), Yarn, Bun, CocoaPods, Homebrew (`brew cleanup`), pip, Cargo, Metro and Jest caches.
- Stale projects: `node_modules`, `Pods`, `build`, `.next`, `.expo` and `.turbo` in repos with no commit for 30 days.
- Caches of closed apps, including the web caches Electron apps (Claude, Slack, Cursor) keep in Application Support, logs, and large old downloads.

**Uninstall apps** (Apps page in the main window)
- Every app in /Applications and ~/Applications with its size, last use, and what it keeps in ~/Library.
- Caches, logs, window state and login items go with the app. Settings and app data are listed but not selected.
- Everything goes to the Trash. Homebrew apps are removed with `brew uninstall --cask`. Open apps and Apple's apps can't be removed.
- `DevMon --apps-report` prints the list without removing anything.

**Health**
- The footer holds a keep-awake toggle (caffeinate), battery, SSD SMART status and thermal state. Hover the battery for cycles and health.
- Apps that prevent sleep, and AirPods, keyboards or mice at 15% or less, show under **Worth a look**.

**Make it yours**
- Four text sizes. The whole layout scales with the text and keeps its proportions.
- Six themes: Graphite, Midnight, OLED, Moss, Light, Automatic.
- English, Português (Brasil) and Español. DevMon follows your Mac's language, and you can change it from the gear menu.

<p align="center">
  <img src="docs/screenshots/popover-light.png" width="300" alt="Summary tab in the Light theme">
  &nbsp;&nbsp;
  <img src="docs/screenshots/popover-agents.png" width="300" alt="Agents tab with AI spend per tool and coding-agent sessions">
</p>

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
3. The app is not notarized, so macOS blocks it the first time you open it. Go to **System Settings → Privacy & Security** and click **Open Anyway**. You can also clear the quarantine flag from Terminal:
   ```bash
   xattr -dr com.apple.quarantine /Applications/DevMon.app
   ```

Releases are built for Apple silicon. On an Intel Mac, [build from source](#build-from-source).

On macOS 26 and later, if the icon doesn't appear, allow DevMon in **System Settings → Menu Bar**.

### Build from source

You need Xcode 16 or later, or a Swift 6 toolchain. DevMon has no dependencies.

```bash
git clone https://github.com/marcusviniciusf/devmon.git
cd devmon
./build.sh --install
open ~/Applications/DevMon.app
```

`./build.sh --install` builds `DevMon.app` and copies it to `~/Applications`.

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
| Change text size, theme or language | Gear menu, or **Settings** in the main window |
| Open DevMon at login | Gear menu |
| Share a snapshot | **Copy diagnostics** copies plain English text, ready to paste |

## Cleanup, safely

The Cleanup page lists everything it finds. You decide what goes.

<p align="center"><img src="docs/screenshots/cleanup.png" width="560" alt="DevMon Cleanup page with Xcode, Android and package caches grouped by category"></p>

- **Nothing is deleted outright.** Items go to the Trash, and the space comes back when you empty it. The window offers that as a separate step with its own confirmation.
- **Only safe items come pre-selected.** Safe means the item is rebuilt automatically, like DerivedData or a package cache. Some items hold data or take a long time to download again: AVDs, archives, old NDKs, Gradle dependencies, Playwright browsers, downloads. Those are marked *review* and never pre-selected.
- **Things in use are protected.** Caches of open apps, running emulators, and repos with a running process are flagged and left unselected.
- **Tools clean themselves where they can.** pnpm, Homebrew and simulators are cleaned with their own commands: `pnpm store prune`, `brew cleanup` and `simctl delete`.
- **Stale means stale.** A repo's build artifacts are pre-selected only after 30 days without a commit or checkout.
- **You can opt out.** Right-click an item and choose *Never suggest this item*.

To see what the scan would find without changing anything:

```bash
/Applications/DevMon.app/Contents/MacOS/DevMon --scan-report
```

## Privacy

- **No network.** DevMon makes no network requests. It has no telemetry, no accounts and no analytics.
  The one exception is the **AI spend** card: the `ai-usage` script it runs asks Cursor's dashboard and the Codex CLI for your usage, with the sign-ins those tools already saved. Turn the card off in the gear menu to stop it.
- **No sudo, no helper, no kernel extension.** Everything runs as your user.
- **No Accessibility permission.** The `⌥M` hotkey uses the Carbon hotkey API.
- **Permissions DevMon can ask for:**
  - **Menu Bar** (macOS 26 and later), to show the icon.
  - **Automation → Finder**, only when you click **Empty Trash**.
  - **Login Items**, only if you turn on **Open at login**.

<a id="ai-spend"></a>
## How it works

DevMon is about 3,000 lines of Swift: an AppKit status item and SwiftUI views. It reads everything from public macOS interfaces.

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
| SSD | `diskutil info` (SMART status) |
| AI spend | The `ai-usage` script bundled in AI Usage.app (or `~/.local/bin/ai-usage`, or `DEVMON_AI_USAGE`), which prints JSON |

**Cost:** DevMon uses about 0.5% CPU and 17 MB while closed, and about 14% CPU and 31 MB with the popover open. It samples less often while closed:

| What | Closed | Open |
|---|---|---|
| System metrics | every 5 s | every 2 s |
| Processes | every 15 s | every 4 s |
| Ports and emulators (`lsof`) | every 60 s | every 10 s |
| Bluetooth, SSD | every 5 min | every 5 min |
| AI spend (`ai-usage`, about 2 s of CPU) | every 5 min | also when you open it, if older than 2 min |
| Cleanup scan | at launch, then every 2 h | when the main window opens |

## Development

```bash
swift build          # debug build
swift test           # port and agent detection tests
./build.sh           # release build: build/DevMon.app
./build.sh --zip --dmg   # release build plus build/DevMon.zip and build/DevMon.dmg
open build/DevMon.app --args --demo --open   # demo data, for screenshots
```

| Path | What it holds |
|---|---|
| `Sources/DevMon/App.swift` | Menu bar item, popover, `⌥M` hotkey |
| `Sources/DevMon/Store.swift` | State, sampling cadence, alerts, actions |
| `Sources/DevMon/Metrics/` | System and process samplers |
| `Sources/DevMon/Dev/` | Ports (parsing, classification, grouping), agent sessions, emulators, orphans, health, cleanup scanner |
| `Tests/DevMonTests/` | Unit tests for ports (parser, classifier, grouping) and agents (detection, MCPs, leftovers) (`swift test`) |
| `Sources/DevMon/UI/` | Popover, main window, shared lists, components, themes |
| `Sources/DevMon/L10n.swift` | `L("…")` lookup and the language override |
| `scripts/localizations.py` | Translations (the source of truth) |
| `Support/` | `Info.plist`, the app icon (`AppIcon.svg`, generated `AppIcon.icns`) and the generated `.lproj` tables |

**Adding UI text:**
1. Write the text in English and wrap it: `L("Your text")`.
2. Add its translations to `scripts/localizations.py`.
3. Run `python3 scripts/localizations.py`. It regenerates the `.lproj` tables and fails on missing keys or mismatched `%@` and `%ld` specifiers.

**Launch flags:**
- `--demo` shows made-up data. It stops sampling and disables every action.
- `--open` opens the popover at launch.
- `--window` opens the main window at launch; `--cleanup` opens it on Cleanup.
- `--scan-report` prints the cleanup scan and exits.
- `--agents-report` prints each agent session (harness, name, project, model, host, memory, processes, ports) with its work and MCP servers, then the processes left behind, and exits.
- `--ports-report` prints the port groups from one real `lsof` and exits. Each line shows `dev` or `system`, the pid, the name, the project, the port count and every `:port@host`. A trailing `!` marks a port reachable from the network.

You can also force any setting for a single run, for example `-language es -popoverTab dev -textSize large -theme oled`. For screenshots:
- `-expandPort <name>` opens a port group.
- `-showSystemPorts YES` opens the System and apps section.
- `-expandAgent <session name>` opens an agent session.
- `-showLeftovers YES` opens Left behind by agents.
- `-popoverTab summary|processes|agents|dev` opens that tab.
- `-windowPage overview|processes|agents|dev|cleanup|apps|settings` picks the main window's page.

**Releases:** push a tag such as `v0.1.0`. The release workflow does three things:
1. Builds the app.
2. Attaches `DevMon.dmg` and `DevMon.zip` to a GitHub release.
3. Updates `Casks/devmon.rb` with the new version and checksum.

## Contributing

Issues and pull requests are welcome. Keep DevMon native, dependency-free and cheap to run. If your change adds sampling, say how often it runs and what it costs.

## License

[MIT](LICENSE)
