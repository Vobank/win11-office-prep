# win11-office-prep

**One-click Windows 11 optimization for office workstations.**

Takes a fresh (or used) Windows 11 laptop, removes 50+ bloatware apps, kills telemetry, cleans up the UI, optimizes performance, sets up office-friendly power management, installs essential software, checks hardware health, and hardens security — all in one script.

Designed for machines that will run 24/7 in an office, handling Word/Excel/email.

## Quick Start

```
run.bat          # Interactive — choose what to run
run.bat all      # Everything, automatic, no questions
run.bat all business   # The same, for a Microsoft 365 work account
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

**Kept:** Calculator, Photos, Snipping Tool, Notepad, Paint, Store, Terminal. Edge is handled in category 6.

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
- **Disables:** F1 Help key, Snap suggestions, search highlights, Welcome Experience, "Finish setting up" nag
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
- High Performance power plan activated, if the laptop has one

### [6] Install Software
Interactive sub-menus let you choose your browser and office suite.
`ALL` asks nothing and uses **Chrome + Microsoft 365**.

**Browser choice:**

| Option | What happens |
|--------|-------------|
| `C` Chrome (default) | Installs Chrome, then removes Edge |
| `F` Firefox | Installs Firefox, then removes Edge |
| `K` Keep Edge | Keeps Edge as-is |

Edge is removed with Microsoft's own uninstaller, and only after the new browser is installed. The uninstaller refuses to
run without a registry value and an empty file that the script adds for that moment and then deletes (method from
[Win11Debloat](https://github.com/Raphire/Win11Debloat), MIT). The script then checks that Edge is really gone and says so
if it is not. Your Edge profile and the WebView2 component, which Office needs, are kept. Outside the EEA Microsoft does not
support removing Edge, and Windows Update can bring it back.

**Office choice:**

| Option | What happens |
|--------|-------------|
| `M` (default) | Microsoft 365 Personal / Family |
| `B` | Microsoft 365 Business (work account) |
| `E` | Microsoft 365 Enterprise (large company or school) |
| `L` | LibreOffice, free |
| `S` | No office suite |

Office is downloaded and installed silently with Microsoft's Office Deployment Tool, in the language of Windows, and its
license terms are accepted for you. **You need your own Microsoft 365 license:** open Word once and sign in. The edition has
to match the license. `ALL` picks Business if the PC is joined to a work account and Personal / Family otherwise; to choose
yourself: `run.bat all home`, `run.bat all business` or `run.bat all enterprise`. One-time purchases (Office 2021 / 2024) are
not covered.

If Office fails, nothing else is installed in its place. Version 2.0 installed LibreOffice in that case: once Microsoft Office
is in, that stand-in copy is removed. A LibreOffice you installed or chose yourself is left alone.

**Always installed:** 7-Zip, SumatraPDF, Notepad++ (through `winget`, which is repaired first if it does not work).

Direct downloads (Office, and Chrome, Firefox or LibreOffice when `winget` fails) come from the vendor over HTTPS, and an
installer runs only if Windows confirms it is validly signed by that vendor.

### [7] System Health Check
Essential for used/refurbished laptops:

- **DISM** image integrity scan (auto-repairs if corruption found)
- **SFC** system file checker
- **File system** check of drive C (online scan, repairs nothing)
- **Windows Defender** status verification
- **Hardware report** (in system info): CPU, RAM, GPU, disk SMART data, battery health, event log errors, BSOD detection

The results do not depend on the language of Windows. Version 2.0 only understood English and could report "CHKDSK: possible
issues" on a healthy disk.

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
Runs all 8 categories without any prompts. Typing `ALL` in the menu does the same.

### Direct PowerShell
```powershell
Set-ExecutionPolicy Bypass -Scope Process
.\office-setup.ps1 -Mode all
```

## Safety

- **Restore point** made before any category runs (see above).
- **What a restore point does not bring back:** removed apps (including Edge) and deleted temp and cache files.
  Reinstall apps from the Microsoft Store or with `winget`.
- **Failures are listed at the end** of the run and of the report.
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
