# Universal Update Manager

**[Deutsche Version](README_DE.md)** | English Version

---

**Platform:** Windows 10/11
**Language:** PowerShell

> This project was developed with AI assistance (Claude) and also serves as a learning project for better understanding PowerShell automation.

---

## Description

A comprehensive Windows update manager that consolidates updates from multiple sources into a single tool with hardware auto-detection, flexible configuration, silent background mode, and Windows Task Scheduler integration.

---

## Features

### Multi-Source Update Management:
- **Windows Update** - Official Microsoft updates (including optional driver updates)
- **Winget** - Microsoft package manager
- **Chocolatey** - Community package manager
- **Microsoft Store** - UWP app updates (opens Store for manual confirmation)

### Hardware Auto-Detection:
- **CPU Vendor** - Intel, AMD
- **GPU Vendor** - NVIDIA (App + GeForce Experience fallback), AMD, Intel
- **Mainboard** - MSI Center support
- **Automatic Driver Selection** - Updates only relevant hardware vendors

### Silent Mode:
- Runs Winget + Chocolatey fully in the background (no interactive prompts)
- **Pinned packages** (marked by Winget as requiring "explicit targeting") are automatically updated individually via `--id`
- **Internet retry:** Waits up to 2.5 minutes for an internet connection after boot (5 attempts, 30s apart)
- **Lock file protection:** Prevents parallel silent mode runs when multiple task triggers fire
- Skips if already ran today (duplicate-run protection)
- Detailed logging: Shows which packages were actually updated (name + count)
- Can be triggered via `-SilentMode` parameter

### Automatic Scheduling (Task Scheduler):
- Creates a Windows Task Scheduler entry for fully automated silent updates
- **Dual-trigger:** runs daily at a set time AND 2 minutes after every login
- Login trigger catches missed runs (e.g. PC was off during scheduled time)
- Skips if already ran today to prevent duplicate execution
- Detect, edit, and delete existing tasks directly from the menu

### Multilingual:
- **Automatic language detection** based on Windows system locale
- German (`de`) and English (all other locales) supported
- No manual language selection needed

### Configuration:
- **JSON-based** - Easy to customize (`update-config.json`)
- **Flexible** - Enable/disable components individually
- **KISS Principle** - Only settings that are actually used

---

## Open Source and installation

The Update Manager is **open source under the GPL-3.0** (see below). The
public repository is `github.com/MelucioLabs/update-manager`; it is a mirror
of this folder, the source of truth stays in the MelucioLabs monorepo.

**The goal, for people who do not want to touch a console:**

1. Download the setup once from `meluciolabs.de/update`.
2. Run it. It installs to `C:\Program Files\MelucioLabs Update-Manager`,
   adds a Start menu entry, optionally a desktop shortcut, and on request
   the nightly background check (Task Scheduler).
3. From then on the manager updates itself from the GitHub releases.

**Status:** The setup (installer script `installer/update-manager.iss`) and the
release workflow are live since 2026-09-28; the guide sits at
`meluciolabs.de/update`. **Signed setups are not available yet**; code
signing through the SignPath Foundation is planned. Until then Windows
SmartScreen will warn about an unknown publisher. The window checks GitHub on opening (throttled: at most one call every 5 minutes) and shows a new version as a banner at the top of the window; the
"install new version" button is built but OFF by default until the setup is
signed (`SELBST-UPDATE.md`). Linux and macOS have their own
script in `linux/` (see `linux/LIESMICH.md`).

Own settings belong in `update-config.local.json` next to the scripts; the
setup never touches that file, so it survives every update.

---

## Code signing policy

Setups are meant to be signed with a certificate from the SignPath
Foundation. **Status: application in preparation, nothing granted yet**; until then every
setup is unsigned. Roles, release process, privacy and the exact wording
that applies from the first signed release are in
[`CODE-SIGNING-POLICY.md`](CODE-SIGNING-POLICY.md).

---

## Installation & Usage

### Requirements:
- Windows 10/11
- PowerShell 5.1 or higher
- Administrator rights
- PSWindowsUpdate module (installed automatically if missing)

### Quick Start:
1. Download all files to a folder
2. Double-click `update-manager-gui.vbs` for the window - a wscript starter
   without any console flash (it asks for admin elevation by itself)
3. Confirm admin elevation
4. The window opens; `universal-update-manager.bat` starts the console menu

### Manual Execution:
```powershell
# Run as Administrator
.\universal-update-manager.ps1

# Run in Silent Mode directly (e.g. from Task Scheduler)
.\universal-update-manager.ps1 -SilentMode
```

---

## Menu Overview

| # | Option | Description |
|---|--------|-------------|
| 1 | Full Update | All sources + hardware vendors |
| 2 | Winget only | Winget package updates |
| 3 | Chocolatey only | Chocolatey package updates |
| 4 | Windows Update only | Microsoft updates + drivers |
| 5 | Microsoft Store | Opens Store for UWP updates |
| 6 | Hardware Vendors | NVIDIA / AMD / Intel / MSI tools |
| 7 | Silent Mode | Background update (Winget + Choco) |
| 8 | Auto-Update Setup | Create/edit/delete Task Scheduler entry |
| 9 | System Info | Hardware & installed tool overview |
| L | Open log file | Protocol view in the editor, newest runs on top |

> Most inputs use single-key press (no Enter required). Only the time input for Task Scheduler needs Enter.

---

## Configuration

### update-config.json Structure:

```json
{
  "updateSources": {
    "winget": { "enabled": true, "autoAccept": false, "timeoutSeconds": 1800, "includeUnknown": true },
    "chocolatey": { "enabled": true, "autoAccept": false, "timeoutSeconds": 1800 },
    "windowsUpdate": { "enabled": true, "includeDrivers": true, "includeOptional": false },
    "microsoftStore": { "enabled": true }
  },
  "hardwareVendors": {
    "nvidia": { "enabled": true },
    "amd": { "enabled": true },
    "intel": { "enabled": true },
    "msi": { "enabled": true }
  },
  "silentMode": {
    "scheduledTaskName": "UpdateManager-SilentMode"
  }
}
```

### Enable/Disable Components:
- Set `enabled` to `true` or `false`
- Configuration persists across runs

---

## Driver Updates

| Vendor | Tool | Notes |
|--------|------|-------|
| **NVIDIA** | NVIDIA App (priority) or GeForce Experience | Auto-detected |
| **AMD** | Radeon Software | Auto-detected |
| **Intel** | Intel Driver & Support Assistant: scan results are read from the local DSA interface; installation only with the switch `hardwareVendors.intel.autoInstall` (default off, toggle in the window). If the interface does not answer, the manager falls back to launching the DSA tray. | Auto-detected |
| **MSI** | MSI Center | Mainboard auto-detected |

---

## Task Scheduler Details

The auto-update setup (Menu item 8) creates a scheduled task with two triggers:

- **Daily trigger** – runs at the time you specify
- **AtLogOn trigger** – runs 2 minutes after every login

The login trigger ensures missed runs are caught after the PC was off.
A log-based check prevents the task from running more than once per day.

The task runs under your user account with highest privileges and does **not** require a password prompt.


**The time can also be set in the window** (since 22 Sep 2026): at the bottom of
the "what should be checked" block there is "Naechtlich um HH:MM / Uebernehmen",
plus a line with the next and last run. No detour through the console menu. The
window computes nothing itself - it asks the core (`-AufgabeStatus`) and lets it
register the task (`-AufgabeZeit HH:MM`).

**The task points at the file it was registered from.** If the folder is later moved or copied, the scheduler keeps starting the old file — and then the nightly run uses a different version than the manual one. That was exactly the case between 21 and 22 Sep 2026 (466 lines apart, the nightly run being the older one). The manager therefore checks this on every start and reports a mismatch in log and console; it **changes nothing** — re-pointing a task is a decision. To fix: run menu entry 8 from the file that should run from now on.

---

## Local settings and notifications

Two files side by side: `update-config.json` belongs to the tool and lives in
the repo, `update-config.local.json` belongs to the **machine** and is not
versioned. The local one wins section by section, so a local setting survives
the next `git pull` and the tool can be handed on without cleaning up first.

A notification is sent when a **nightly** run had errors, and only then:

```json
{
  "benachrichtigung": {
    "enabled": true,
    "url": "https://ntfy.example.org/<topic>",
    "authDatei": "%USERPROFILE%\.ntfy-auth"
  }
}
```

The credentials file holds a single line `user:password` and does not belong in
the repo. If it or the address is missing, the manager says so in the log
instead of silently doing nothing.

---

## Probe (a test without side effects)

```
pwsh -File probe.ps1
```

Checks in seconds and without administrator rights: syntax of both scripts, the
BOM (without it Windows PowerShell 5.1 mangles the umlauts), whether every job
name used by the window exists in the core, whether every text key is present in
both language tables, whether the window builds in light **and** dark, and
whether the configuration is readable.

The window itself offers `-NurPruefen` (builds, opens nothing) and
`-Abbild <file.png>` (renders the window to a file without opening it).

---

## Light and dark

The window follows the Windows **app mode** setting; `-Erscheinung hell` or
`-Erscheinung dunkel` overrides it. The colours are measured, not guessed: body
text reaches at least 4.5:1 in both variants. White on the brand purple #7C6AF5
only reaches 4.01:1, so filled buttons use #5B47D6 (6.33:1) while the brand
purple stays for surfaces and borders.

---

## Log Files

Logs are stored in:
```
C:\ProgramData\UpdateManager\universal-update-manager.log
```

> This path is accessible to all user accounts, including the scheduled task context.

The log keeps **7 days** (since 3 Oct 2026). On every start, older lines are
dropped; leftover files next to it (`.ansi-sicherung`, `.log.1`, dated archives)
go after the same period. Before that, two size-based rotations ran side by
side (1 MB and 5 MB), and neither said how far back the log reaches.

A silent run ends with `[SILENT-DONE]`, a failed one with `[SILENT-FAILED]`.
Only the first counts as "already ran today"; a failed run is retried by the
task's next trigger.

**What the nightly run did is shown in the window** since 22 Sep 2026 - one line
below the hardware ("Letzter stiller Lauf: ... - 3 Updates"), including the error
count if there was one. A run without a window is otherwise invisible.

---

## File Structure

```
update-manager/
├── universal-update-manager.bat    # Launcher (admin elevation), console menu
├── universal-update-manager.ps1    # Main script
├── update-manager-gui.bat          # Launcher for the window (admin elevation), console start
├── update-manager-gui.vbs          # Flash-free wscript starter for the window (no console at all)
├── update-manager-gui.ps1          # Window (WPF)
├── update-config.json              # Default configuration
├── update-config.local.json        # Own settings (not shipped, survives updates)
├── probe.ps1                       # Test without side effects
├── diagnose-silent.ps1             # Diagnosis for the silent mode
├── installer/update-manager.iss    # Inno Setup script
├── linux/update-manager.sh         # Linux and macOS
├── .github/workflows/release.yml   # Build (active in the public repo)
├── LICENSE                         # GPL-3.0
├── NOTICE                          # Copyright, license, trademark
├── README.md                       # English documentation
└── README_DE.md                    # German documentation
```

---

## Changelog

### v3.3.23 (unreleased, goes out with the release run)
- **No re-scan after the silent run (David):** when the nightly run completed, the window shows its result on open, clearly labelled as the stand of that run ("Updated at 18.12.2026, 04:10, values from this run") instead of scanning everything again. The Update button remains the way to a fresh scan; a failed or missing silent run still lets the opening check run.
- **German dates in the header (David):** "18.12.2026 um 04:10" instead of "2026-12-18 um 04:10:26"; seconds are dropped, all header dates read alike.
- **Slimmer history (David):** update lines (with the check mark) come first in each day and stand out in semibold; errors and warnings stay visible; the info lines (log trimmed, startup times, BIOS notes, support links) follow in a smaller, quieter style. Nothing is deleted: the log button still shows everything.

### v3.3.7 (unreleased, goes out with the release run)
- **Starter false alarm fixed (board 596):** the starter read the window's command line via WMI; for an ELEVATED window that reads as NULL, so it reported an error while the surface was already open. The GUI now writes its process id to `C:\ProgramData\UpdateManager\gui.pid` and removes the file on close; the starter checks that marker and waits 30 instead of 5 seconds.
- **One check, not two (board 597):** when the result card showed a check mark as the number (check-only run, or a run with nothing to do), the icon next to it appeared as a second check. The icon now steps aside.
- **Full time (board 598):** the "last check" line broke in the middle of the time ("26.11.2026, 14"); the minutes are back.
- **ONE history area (board 599):** the second log tile is gone; history and log are one area, the history tile opens it.
- **Settings sorted (board 599):** the language is now the first field of its own in the settings; the self-update statement and the installed version live in the "Self update" section instead of the header.

### v3.3.5 (unreleased, goes out with the release run)
- **Window start without any console flash:** the starter `update-manager-gui.vbs` (wscript) builds the window directly.
- **One history card:** the running session's history and the seven-day log share one field — the session on top under "This session", the days below.
- **Proactive check (field test 2026-11-26):** on open, the manager looks for pending updates once on its own (nothing is installed); the header now also says when the last check ran.
- **Click opens the log (field test 2026-11-26):** Update and the check button expand the log view immediately, so the run is visible.
- **Closing during a run (field test 2026-11-26):** the old close hang only occurred while a background run was still going; the window now closes immediately and tears down the whole process tree of the run.
- **White icon after download:** the setup carries icon and version info; while it is unsigned, Windows evaluates the file late after a download and briefly shows a blank sheet. The planned signature (SignPath) fixes this for good.

### v3.3.4 (2026-11-25)
- **GUI starter:** admin elevation via `-Command` with `&` instead of `-File`.

### v3.3.3 (2026-11-25)
- **Click lock:** during a run every control is locked, not only the run buttons.
- **Combined history/log view** instead of a switch between history and log.
- **Error paths:** the tick exception cleans up, unlocking the click lock comes first, the queue is drained completely; a denied admin elevation is reported visibly.

### v3.3.2 (2026-11-25)
- **Setup:** output name without a doubled extension; `gui-sprache.ps1` ships in the package; duplicate directive in the installer resolved.

### v3.3.1 (2026-11-25)
- **Short log with an end-of-run summary** and **read-only BIOS report** including microcode and BIOS-age warnings (2026-10-29).
- **Security-relevant marking** of Windows updates when just looking them up.
- **Keyboard shortcuts** Ctrl+S/N/P/F/Q on existing buttons; readable buttons (border, focus, touch).
- **Settings entry for self-update** with a status line; the window is bilingual.
- Plain setup name with its own icon, version taken from the setup name.

### v3.2.0 (2026-10-09)
- **The log keeps seven days**; old size-based rotations replaced, the view shows newest runs on top.
- **Live window** with the last ten lines during a run; **result card** states the outcome in one sentence.
- **Self-update prepared:** daily GitHub check, notice in the window, install with checksum (switch stays OFF until signing).
- **Download page `/update`**, privacy notice in the setup, license statement.

### v3.1 (2026-02-26)
- **Silent Mode fix:** Winget updates now install reliably (including via Task Scheduler)
- **Pinned packages:** Automatically updated individually via `winget upgrade --id`
- **Internet retry:** Waits up to 2.5 min for internet connection after boot
- **Lock file:** Prevents parallel silent mode runs from dual-trigger
- **Single-key input:** Menu and yes/no prompts work without pressing Enter
- **Detailed logging:** Shows which packages were actually updated
- Winget output parser improved for German and English locales

### v3.0 (2026-02-24)
- Silent Mode added (Winget + Chocolatey in background, no prompts)
- Task Scheduler integration with dual-trigger (Daily + AtLogOn with 2min delay)
- Duplicate-run protection: skips if already ran today
- Automatic DE/EN language detection based on system locale
- Log path moved to `C:\ProgramData\UpdateManager` (multi-account compatible)
- Winget `--include-unknown` removed (safer for production use)
- Winget Silent Mode timeout increased to 300s
- Menu restructured to 10 items
- Task Scheduler status/edit/delete integrated in menu item 8
- UTF-8 with BOM for correct special character display in PowerShell 5.1
- Internet connection check improved (TCP-based, faster)

### v2.2 (2025-11-23)
- Added NVIDIA App support (replaces GeForce Experience)
- Hardware vendor `enabled` flags now respected
- Cleaned up config (KISS principle)
- Log path moved to `%LOCALAPPDATA%\UpdateManager`
- Simplified prerequisites check

### v2.1 (2025-11-02)
- Config settings now actually used
- PSWindowsUpdate module check at startup
- Special character fixes
- Improved error handling

---

## Author

**David Vaupel**
Windows Automation Enthusiast | PowerShell Learner

---

## License

Copyright (C) 2025-2026 MelucioLabs / David Vaupel

This program is free software: you can redistribute it and/or modify it under
the terms of the **GNU General Public License, version 3 or (at your option)
any later version** (`SPDX-License-Identifier: GPL-3.0-or-later`). It is
distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY. The
full text is in [`LICENSE`](LICENSE).

In short: use it, change it, pass it on. Whoever passes on a modified version
has to publish its source under the same license.

### Name and trademark

The license covers the source code. The name and the mark "MelucioLabs" (including
logos and brand colors) are not part of the free license. Modified versions
may be passed on under the license, but not under this name or mark in a way
that suggests they come from MelucioLabs.

---

**Status:** Production-Ready
**Last Updated:** November 2026
