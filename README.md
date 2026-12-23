# win11-office-prep

**One-click Windows 11 optimization for office workstations.**

Takes a fresh (or used) Windows 11 laptop, removes 50+ bloatware apps, kills telemetry, cleans up the UI, optimizes performance, sets up office-friendly power management, installs essential software, checks hardware health, and hardens security — all in one script.

Designed for machines that will run 24/7 in an office, handling Word/Excel/email.

## Quick Start

```
run.bat          # Interactive — choose what to run
run.bat all      # Everything, automatic, no questions
```

**Requirements:** Windows 11, Administrator rights.

**Before anything changes**, the script makes a System Restore point. If that fails, the menu asks whether to go on
without one; `run.bat all` goes on with a red warning.

## What It Does

### [1] Remove Bloatware
Removes 50+ pre-installed apps that have no business on an office machine:

| Category | Examples |
|----------|----------|
| Games | Xbox, Solitaire, Candy Crush, Bubble Witch |
| Social | TikTok, Instagram, Facebook, Twitter, LinkedIn |
| Entertainment | Spotify, Disney+, Zune Music/Video |
| Unnecessary | Clipchamp, Maps, People, Phone Link, 3D apps, Teams, Cortana |

**Kept:** Calculator, Photos, Snipping Tool, Notepad, Paint, Store, Edge, Terminal.

Also removes provisioned packages so they don't come back after updates.

### [2] Privacy & Telemetry
30+ registry tweaks to stop Windows from tracking you:

- Advertising ID, tailored experiences, app launch tracking
- Silent app installs, suggested content in Start/Settings/Lock Screen
- Activity history, cross-device clipboard sync
- Input/ink/handwriting data collection
- Location services, consumer features (prevents bloatware reinstall)
- Bing web results in Start menu search
- Telemetry set to minimum allowed level (Required)
- 9 telemetry-related scheduled tasks disabled

### [3] UI Cleanup
Makes Windows 11 usable for office work:

- **Taskbar:** removes Chat, Widgets, Task View, Copilot, minimizes Search
- **Right-click:** restores classic context menu (no more "Show more options")
- **Explorer:** shows file extensions, opens to This PC, removes recent/frequent
- **Disables:** F1 Help key (by renaming `C:\Windows\HelpPane.exe` after taking ownership of it; `sfc /scannow` may put it back), Snap suggestions, search highlights, Welcome Experience, "Finish setting up" nag
- **Disables:** Sticky/Filter/Toggle Keys accidental shortcuts
- **Disables:** Game Bar, Game DVR, Game Mode, Windows Ink, Windows Recall
- **Disables:** Cortana

### [4] Performance Tweaks
15 unnecessary services disabled:

| Service | Why |
|---------|-----|
| DiagTrack | Telemetry |
| Xbox (4 services) | Gaming |
| MapsBroker | Offline maps |
| Fax, Phone, Geolocation | Unused |
| WMP Sharing, AllJoyn | Unused protocols |
| Windows Insider, Error Reporting | Not needed |

Also:
- Visual effects set to performance mode (ClearType font smoothing kept)
- Startup delay removed
- Background apps disabled globally
- Foreground app CPU priority
- Kernel kept in RAM (if 8+ GB)
- Temp files, prefetch, Windows Update cache, Delivery Optimization cache cleaned
- SSD TRIM / HDD defrag

### [5] Office Power Settings
Configured for a machine that stays on during work hours:

| Setting | On AC (plugged in) | On Battery |
|---------|-------------------|------------|
| Monitor off | 15 minutes | 5 minutes |
| Sleep | **Never** | 15 minutes |
| Hibernate | **Never** | 30 minutes |
| Disk off | **Never** | Default |

- USB selective suspend disabled (peripherals won't disconnect)
- Windows Update active hours: 7:00–20:00 (no surprise restarts)
- Auto-restart after updates disabled
- High Performance power plan activated

### [6] Install Software
Interactive sub-menus let you choose your browser and office suite.
In `ALL` mode, defaults to **Chrome + Microsoft Office**.

**Browser choice:**

| Option | What happens |
|--------|-------------|
| `C` Chrome (default) | Installs Chrome, removes Edge, blocks Edge reinstall |
| `F` Firefox | Installs Firefox, removes Edge, blocks Edge reinstall |
| `K` Keep Edge | Keeps Edge as-is |

Edge removal: uninstalls via `winget`, falls back to Edge's own `setup.exe --uninstall`, disables Edge scheduled tasks and auto-launch entries, and sets the `DoNotUpdateToEdgeWithChromium` key. Windows Update can still bring Edge back, and outside the EEA Microsoft does not support removing it: choose `K` if unsure.

**Office choice:**

| Option | What happens |
|--------|-------------|
| `M` Microsoft Office (default) | Installs Microsoft 365 Apps (Word, Excel, PowerPoint and more; needs a Microsoft 365 license to use), falls back to LibreOffice |
| `L` LibreOffice | Free alternative with Writer, Calc, Impress |
| `S` Skip | No office suite |

**Always installed:** 7-Zip, SumatraPDF, Notepad++.

Handles Windows S Mode detection and `winget` availability automatically. On a fresh Windows 11, `winget` often fails
until its sources are set up, so the script resets and updates them first and retries a failed install once. If
`winget` still fails, Chrome, Firefox and LibreOffice fall back to a direct download from the vendor over HTTPS
(`dl.google.com`, `download.mozilla.org`, `download.documentfoundation.org`), and the installer runs only if Windows
confirms it is validly signed by that vendor.

### [7] System Health Check
Essential for used/refurbished laptops:

- **DISM** image integrity scan (auto-repairs if corruption found)
- **SFC** system file checker
- **CHKDSK** filesystem check (read-only)
- **Windows Defender** status verification
- **Hardware report** (in system info): CPU, RAM, GPU, disk SMART data, battery health, event log errors, BSOD detection

### [8] Security Hardening
Reduces attack surface for an office machine:

- Remote Desktop disabled
- Remote Assistance disabled
- Remote Registry service disabled
- SMB1 protocol disabled (WannaCry vulnerability)
- AutoRun/AutoPlay disabled (USB malware vector)
- Windows Firewall enabled on all profiles
- NetBIOS over TCP/IP disabled
- LLMNR disabled (network poisoning vector)
- Ctrl+Alt+Del required at login
- LAN Manager hash storage disabled

If your office uses Remote Desktop, remote help, or older printers and network drives found by name (NetBIOS), skip
this category or turn those back on afterwards.

## System Report

The script always generates a detailed system report saved to `Desktop\PC-Report.txt`:

- Windows edition detection (flags unusual editions: S Mode, IoT, LTSC, Insider, ARM)
- License status and channel (OEM, Retail, Volume, KMS)
- Full hardware inventory (CPU, RAM, GPU, disks)
- Disk SMART data (power-on hours, wear level, read errors)
- Battery health percentage and capacity degradation
- Event log analysis (errors and BSODs in last 30 days)
- Battery report saved as `Desktop\battery-report.html`

## Usage

### Interactive Mode (default)
```
run.bat
```
Shows a numbered menu. Enter comma-separated numbers to run specific categories:
```
Choice: 1,2,3     # Run bloatware removal, privacy, and UI cleanup
Choice: ALL        # Run everything
Choice: Q          # Quit
```

### Automatic Mode
```
run.bat all
```
Runs all 8 categories without any prompts. Fire and forget.

### Direct PowerShell
```powershell
Set-ExecutionPolicy Bypass -Scope Process
.\office-setup.ps1 -Mode all
```

## Safety

- **Restore point** made before any category runs (see above).
- **What a restore point does not bring back:** removed apps (including Edge) and deleted temp and cache files.
  Reinstall apps from the Microsoft Store or with `winget`.
- **One system file is changed:** `HelpPane.exe` is renamed to turn off the F1 key (category 3).
- Everything the script does is logged to `Desktop\PC-Report.txt`. It can be run again.
- To undo settings: System Restore to the point named "win11-office-prep (before changes)".
- Try it on one machine before rolling it out to the whole office.

## Files

| File | Purpose |
|------|---------|
| `run.bat` | Launcher with auto-elevation and argument passing |
| `office-setup.ps1` | Main PowerShell script (all logic) |
| `README.md` | This file |
| `.gitattributes` | Keeps Windows line endings in `.bat` and `.ps1` files |

## License

MIT — see [LICENSE](LICENSE).

Made with AI help.
