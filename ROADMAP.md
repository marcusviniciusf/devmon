# Roadmap

Planned work, in rough order. Mockups for the window and the agent controls live with the popover redesign discussion.

## Main window (Hex-style settings layout)
Mockup: `docs/mockups/main-window.html`. First version shipped: Overview, Processes, Agents & AI, Dev, Cleanup, Apps, Settings. Still to do: "Control with an agent" (needs the CLI), update check, What's new.
- Turn the cleanup window into DevMon's main window, with a sidebar in three groups:
  - Monitor: Overview, Processes, Agents & AI, Dev.
  - Maintain: Cleanup, Apps (uninstaller).
  - DevMon: Settings, Control with an agent.
- Sidebar shows live data: CPU and memory sparklines, and a count next to each section (processes, AI spend today, ports, space to clean, apps).
- Footer: version and update check.
- Settings: language, theme, text size; popover (opening tab, fourth tile, search hotkey); alerts and power (CPU, memory, keep awake, AI spend, launch at login) as grouped rows.
- Accent color follows the selected theme, so it does not read as a copy of Hex.

## Widgets (WidgetKit)
Mockup: `docs/mockups/widgets.html`. Do this after the main window and Developer ID signing.
- Small: vitals (CPU, memory, disk, AI today), or AI spend alone.
- Medium: vitals with sparklines plus the top "worth a look" item.
- Large: vitals, worth a look, dev servers, agent sessions.
- Constraints: WidgetKit refreshes every few minutes, so data is a snapshot, not live. The widget is an app extension, which SwiftPM alone does not build (needs an Xcode project or XcodeGen/Tuist), and data has to be shared through an App Group. Unsigned apps may not show widgets. Buttons (e.g. "Stop" leftovers) go through App Intents.

## Control with an agent
- A `devmon` CLI: `devmon top --why`, `devmon ports`, `devmon agents --leftovers`, `devmon stop <pid>`, `devmon clean --dry-run`.
- An "Install skill" button that installs a skill for Claude Code, Codex and OpenCode, plus copyable example prompts.

## Publishing (LinkedIn and GitHub)
- Merge the open PRs into main first.
- Screenshots and a short GIF from `--demo` data with the app in English; no work data in public images.
- AI spend depends on the private AI Usage app: publish `ai-usage`, read Claude and Codex logs directly, or leave it out of the announcement.
- Developer ID signing and notarization ($99/year Apple Developer account), or install instructions that explain Gatekeeper.
- Installer: a DMG with drag-to-Applications, and a Homebrew cask.
- Refresh the README screenshots after the redesign.
