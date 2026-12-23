<#
.SYNOPSIS
    Office Laptop Setup v2.0 - Windows 11 Optimization
.DESCRIPTION
    All-in-one Windows 11 cleanup and optimization for office workstations.
    Interactive menu or fully automatic mode.
.PARAMETER Mode
    "menu" (default) - Interactive: choose what to run.
    "all"            - Automatic: run everything, no prompts.
.EXAMPLE
    .\office-setup.ps1              # Interactive
    .\office-setup.ps1 -Mode all    # Everything, automatic
#>

param(
    [ValidateSet("menu","all")]
    [string]$Mode = "menu"
)

$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$PSDefaultParameterValues['Out-File:Encoding'] = 'utf8'
$script:LogPath = "$env:USERPROFILE\Desktop\PC-Report.txt"
$script:Counters = @{ Removed = 0; Tweaked = 0; Disabled = 0; Installed = 0 }

# ================================================================
#  HELPERS
# ================================================================

function Log([string]$Msg, [string]$Color = "Gray") {
    Write-Host $Msg -ForegroundColor $Color
    $Msg | Out-File $script:LogPath -Append -Encoding utf8
}

function Phase([string]$Num, [string]$Title) {
    Log ""
    Log "[$Num] $Title" "Cyan"
    Log ("-" * 50) "DarkGray"
}

function Reg([string]$Path, [string]$Name, $Value, [string]$Desc, [string]$RegType = "DWord") {
    if (!(Test-Path $Path)) { New-Item $Path -Force -EA 0 | Out-Null }
    Set-ItemProperty $Path -Name $Name -Value $Value -Type $RegType -EA 0
    Log "  [-] $Desc"
    $script:Counters.Tweaked++
}

function DisableSvc([string]$Name, [string]$Desc) {
    $s = Get-Service $Name -EA 0
    if ($s) {
        Stop-Service $Name -Force -EA 0
        Set-Service $Name -StartupType Disabled -EA 0
        Log "  [-] Service: $Desc"
        $script:Counters.Disabled++
    }
}

function DisableTask([string]$TaskPath) {
    try {
        Disable-ScheduledTask -TaskName $TaskPath -EA Stop | Out-Null
        $leaf = $TaskPath.Split('\')[-1]
        Log "  [-] Task: $leaf"
        $script:Counters.Disabled++
    } catch {}
}

# ================================================================
#  ADMIN CHECK
# ================================================================

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
           ).IsInRole([Security.Principal.WindowsBuiltInRole]"Administrator")
if (-not $isAdmin) {
    Write-Host "ERROR: Run as Administrator! Use run.bat" -ForegroundColor Red
    pause; exit 1
}

# ================================================================
#  SYSTEM INFO (always runs)
# ================================================================

function Get-SystemReport {
    $header = @"

===========================================================
  OFFICE LAPTOP SETUP v2.0 - System Report
  Date: $(Get-Date -Format "yyyy-MM-dd HH:mm")
===========================================================
"@
    $header | Out-File $script:LogPath -Encoding utf8
    Write-Host $header -ForegroundColor Cyan

    Phase "*" "SYSTEM INFORMATION"

    $os    = Get-CimInstance Win32_OperatingSystem
    $nt    = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -EA 0
    $cs    = Get-CimInstance Win32_ComputerSystem
    $bios  = Get-CimInstance Win32_BIOS
    $cpu   = Get-CimInstance Win32_Processor
    $ram   = @(Get-CimInstance Win32_PhysicalMemory)
    $totalRAM = [math]::Round(($ram | Measure-Object Capacity -Sum).Sum / 1GB, 1)

    $edition = $null
    try { $edition = (Get-WindowsEdition -Online).Edition } catch {}
    if (!$edition) { $edition = $nt.EditionID }
    $build = $os.BuildNumber

    Log "  OS:        $($os.Caption) $($nt.DisplayVersion) (Build $build)"
    Log "  Edition:   $edition"

    # Detect unusual editions
    $flags = @()
    if ($edition -match "Cloud|S$")       { $flags += "!! S MODE - Store apps only!" }
    if ($edition -match "IoT")            { $flags += "!! IoT Edition" }
    if ($edition -match "Education|SE$")  { $flags += "!! Education Edition" }
    if ($edition -match "LTSC|LTSB")      { $flags += "!! LTSC - no Store" }
    if ([int]$build -gt 26200)            { $flags += "!! Insider Preview / Dev channel" }
    if ([int]$build -lt 22000)            { $flags += "!! NOT Windows 11 (build < 22000)" }
    if ($env:PROCESSOR_ARCHITECTURE -match "ARM") { $flags += "!! ARM processor" }

    foreach ($f in $flags) { Log "  $f" "Red" }
    if ($flags.Count -eq 0) { Log "  Verdict:   Standard Windows 11 - OK" "Green" }

    # Activation
    $lic = Get-CimInstance SoftwareLicensingProduct |
           Where-Object { $_.PartialProductKey -and $_.Name -like "*Windows*" } |
           Select-Object -First 1
    if ($lic) {
        $lStatus = switch ($lic.LicenseStatus) {
            0 {"NOT ACTIVATED"}; 1 {"Activated"}; 2 {"Grace period"}
            4 {"Non-genuine grace"}; 5 {"Notification"}; default {"Unknown"}
        }
        Log "  License:   $lStatus"
        $desc = $lic.Description
        if     ($desc -match "OEM")    { Log "  Channel:   OEM (pre-installed)" }
        elseif ($desc -match "RETAIL") { Log "  Channel:   Retail" }
        elseif ($desc -match "VOLUME") { Log "  Channel:   Volume (corporate)" }
        elseif ($desc -match "KMS")    { Log "  Channel:   KMS (may be pirated!)" "Yellow" }
    }

    Log "  Installed: $($os.InstallDate.ToString('yyyy-MM-dd'))"
    Log ""
    Log "  Device:    $($cs.Manufacturer) $($cs.Model)"
    Log "  Serial:    $($bios.SerialNumber)"
    Log "  BIOS:      $($bios.SMBIOSBIOSVersion)"
    Log "  CPU:       $($cpu.Name.Trim()) ($($cpu.NumberOfCores)C/$($cpu.NumberOfLogicalProcessors)T)"

    $ramType = switch ($ram[0].SMBIOSMemoryType) {
        24{"DDR3"}; 26{"DDR4"}; 34{"DDR5"}; default{""}
    }
    Log "  RAM:       $totalRAM GB $ramType $($ram[0].Speed) MHz"

    foreach ($g in @(Get-CimInstance Win32_VideoController)) { Log "  GPU:       $($g.Name)" }

    # Disks
    Log ""
    foreach ($pd in @(Get-PhysicalDisk)) {
        $sz = [math]::Round($pd.Size / 1GB, 1)
        Log "  Disk:      $($pd.FriendlyName) | $($pd.MediaType) | $sz GB | $($pd.HealthStatus)"
        try {
            $r = $pd | Get-StorageReliabilityCounter
            if ($r) {
                $poh = if ($r.PowerOnHours) {"$($r.PowerOnHours)h"} else {"n/a"}
                $w   = if ($null -ne $r.Wear) {"$($r.Wear)%"} else {"n/a"}
                Log "             Hours: $poh | Wear: $w | Read errors: $($r.ReadErrorsTotal)"
            }
        } catch {}
    }

    $c = Get-PSDrive C
    Log "  C: Drive:  $([math]::Round($c.Free/1GB,1)) GB free / $([math]::Round(($c.Used+$c.Free)/1GB,1)) GB"

    # Battery
    $bat = Get-CimInstance Win32_Battery
    if ($bat) {
        Log ""
        Log "  Battery:   $($bat.EstimatedChargeRemaining)% | $($bat.Status)"
        try {
            $dCap = (Get-CimInstance -Namespace root\WMI -ClassName BatteryStaticData).DesignedCapacity
            $fCap = (Get-CimInstance -Namespace root\WMI -ClassName BatteryFullChargedCapacity).FullChargedCapacity
            if ($dCap -and $fCap -and $dCap -gt 0) {
                $hp = [math]::Round(($fCap / $dCap) * 100, 1)
                Log "  Capacity:  $fCap / $dCap mWh ($hp% health)"
                if     ($hp -lt 50) { Log "  !! BATTERY WORN OUT - replace it" "Red" }
                elseif ($hp -lt 80) { Log "  !  Battery worn but functional" "Yellow" }
                else                { Log "  Battery: OK" "Green" }
            }
        } catch {}
        powercfg /batteryreport /output "$env:USERPROFILE\Desktop\battery-report.html" 2>$null
    }

    # Event log errors
    Log ""
    $evts = @(Get-WinEvent -FilterHashtable @{
        LogName='System'; Level=1,2; StartTime=(Get-Date).AddDays(-30)
    } -MaxEvents 50 2>$null)
    if ($evts.Count -gt 0) {
        Log "  Errors (30d): $($evts.Count)"
        $bsods = @($evts | Where-Object { $_.ProviderName -eq 'Microsoft-Windows-WER-SystemErrorReporting' })
        if ($bsods.Count -gt 0) { Log "  !! BSODs detected: $($bsods.Count)" "Red" }
    } else {
        Log "  Errors (30d): None" "Green"
    }

    return $flags
}

# ================================================================
#  RESTORE POINT (before any change)
# ================================================================

function New-SafetyRestorePoint {
    Phase "0" "RESTORE POINT (before any change)"
    $srKey = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore"
    $old = (Get-ItemProperty $srKey -Name SystemRestorePointCreationFrequency -EA 0).SystemRestorePointCreationFrequency
    $ok = $false
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -EA Stop
        # Windows makes at most one restore point per 24 hours unless this value is 0: set it for this one call
        Set-ItemProperty $srKey -Name SystemRestorePointCreationFrequency -Value 0 -Type DWord -EA 0
        Checkpoint-Computer -Description "win11-office-prep (before changes)" -RestorePointType MODIFY_SETTINGS -EA Stop
        Log "  [+] Restore point created" "Green"
        $ok = $true
    } catch {
        Log "  [!] Restore point could not be created: $($_.Exception.Message)" "Red"
    } finally {
        if ($null -eq $old) { Remove-ItemProperty $srKey -Name SystemRestorePointCreationFrequency -EA 0 }
        else { Set-ItemProperty $srKey -Name SystemRestorePointCreationFrequency -Value $old -Type DWord -EA 0 }
    }
    return $ok
}

# ================================================================
#  CATEGORY 1: REMOVE BLOATWARE
# ================================================================

function Invoke-RemoveBloatware {
    Phase "1" "REMOVE BLOATWARE"

    $apps = @(
        # Games
        "Microsoft.GamingApp","Microsoft.MicrosoftSolitaireCollection"
        "Microsoft.Xbox.TCUI","Microsoft.XboxGameOverlay","Microsoft.XboxGamingOverlay"
        "Microsoft.XboxIdentityProvider","Microsoft.XboxSpeechToTextOverlay"
        # Social & Entertainment
        "SpotifyAB.SpotifyMusic","BytedancePte.Ltd.TikTok","Disney.37853FC22B2CE"
        "Facebook.Facebook","Facebook.InstagramBeta","Amazon.com.Amazon"
        "king.com.CandyCrushSaga","king.com.CandyCrushSodaSaga","king.com.BubbleWitch3Saga"
        "ROBLOXCORPORATION.ROBLOX","Flipboard.Flipboard","9E2F88E3.Twitter"
        "PandoraMediaInc","DuoLingo","LinkedInforWindows"
        # Microsoft bloat
        "Clipchamp.Clipchamp","Microsoft.BingNews","Microsoft.BingWeather"
        "Microsoft.GetHelp","Microsoft.Getstarted","Microsoft.MixedReality.Portal"
        "Microsoft.Microsoft3DViewer","Microsoft.Paint3D","Microsoft.3DBuilder"
        "Microsoft.People","Microsoft.PowerAutomateDesktop","Microsoft.SkypeApp"
        "Microsoft.WindowsFeedbackHub","Microsoft.WindowsMaps"
        "Microsoft.WindowsSoundRecorder","Microsoft.YourPhone"
        "MicrosoftCorporationII.MicrosoftFamily","Microsoft.ZuneMusic"
        "Microsoft.ZuneVideo","MicrosoftCorporationII.QuickAssist"
        "Microsoft.News","Microsoft.Todos","Microsoft.MicrosoftOfficeHub"
        "Microsoft.WindowsCommunicationsApps","Microsoft.Office.Sway"
        "Microsoft.NetworkSpeedTest","Microsoft.549981C3F5F10"
        "MicrosoftTeams","MSTeams","Microsoft.OutlookForWindows"
        "Microsoft.WindowsAlarms","Microsoft.Wallet","Microsoft.BingTranslator"
        "Microsoft.OneConnect","Microsoft.Print3D","Microsoft.Messaging"
        "Microsoft.ConnectivityStore","Microsoft.MinecraftEducationEdition"
    )

    foreach ($app in $apps) {
        $pkgs = @(Get-AppxPackage -AllUsers -Name "*$app*" 2>$null)
        foreach ($pkg in $pkgs) {
            try {
                Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -EA Stop 2>$null
                Log "  [-] $($pkg.Name)"; $script:Counters.Removed++
            } catch {
                try {
                    Remove-AppxPackage -Package $pkg.PackageFullName -EA Stop 2>$null
                    Log "  [-] $($pkg.Name)"; $script:Counters.Removed++
                } catch {}
            }
        }
        Get-AppxProvisionedPackage -Online 2>$null |
            Where-Object { $_.PackageName -like "*$app*" } |
            Remove-AppxProvisionedPackage -Online 2>$null | Out-Null
    }

    Log "  Total removed: $($script:Counters.Removed)" "White"
}

# ================================================================
#  CATEGORY 2: PRIVACY & TELEMETRY
# ================================================================

function Invoke-Privacy {
    Phase "2" "PRIVACY & TELEMETRY"

    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" "Enabled" 0 "Advertising ID"
    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy" "TailoredExperiencesWithDiagnosticDataEnabled" 0 "Tailored experiences"
    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" "Start_TrackProgs" 0 "App launch tracking"
    Reg "HKCU:\Software\Microsoft\Input\TIPC" "Enabled" 0 "Typing data sharing"

    # Suggested content & silent installs
    $cdm = "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
    Reg $cdm "SilentInstalledAppsEnabled" 0 "Silent app installs"
    Reg $cdm "SystemPaneSuggestionsEnabled" 0 "Start menu suggestions"
    Reg $cdm "SoftLandingEnabled" 0 "Windows tips"
    Reg $cdm "OemPreInstalledAppsEnabled" 0 "OEM app reinstall"
    Reg $cdm "PreInstalledAppsEnabled" 0 "Pre-installed app reinstall"
    Reg $cdm "PreInstalledAppsEverEnabled" 0 "Pre-installed (ever)"
    Reg $cdm "SubscribedContent-338388Enabled" 0 "Suggested in Settings"
    Reg $cdm "SubscribedContent-338389Enabled" 0 "Tips in Settings"
    Reg $cdm "SubscribedContent-338393Enabled" 0 "Suggested content"
    Reg $cdm "SubscribedContent-353694Enabled" 0 "Suggested content (2)"
    Reg $cdm "SubscribedContent-353696Enabled" 0 "Suggested content (3)"
    Reg $cdm "SubscribedContent-310093Enabled" 0 "Welcome Experience"
    Reg $cdm "RotatingLockScreenOverlayEnabled" 0 "Lock screen tips"
    Reg $cdm "SubscribedContent-338387Enabled" 0 "Lock screen fun facts"

    # Feedback
    Reg "HKCU:\Software\Microsoft\Siuf\Rules" "NumberOfSIUFInPeriod" 0 "Feedback prompts"

    # Activity history
    $sys = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\System"
    Reg $sys "EnableActivityFeed" 0 "Activity feed"
    Reg $sys "PublishUserActivities" 0 "Publish activities"
    Reg $sys "UploadUserActivities" 0 "Upload activities"
    Reg $sys "AllowCrossDeviceClipboard" 0 "Cross-device clipboard"

    # Telemetry minimum
    Reg "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection" "AllowTelemetry" 1 "Telemetry -> Required only"

    # Input personalization
    Reg "HKCU:\Software\Microsoft\InputPersonalization" "RestrictImplicitTextCollection" 1 "Text collection"
    Reg "HKCU:\Software\Microsoft\InputPersonalization" "RestrictImplicitInkCollection" 1 "Ink collection"
    Reg "HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore" "HarvestContacts" 0 "Contact harvesting"

    # Location
    Reg "HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors" "DisableLocation" 1 "Location services"

    # Consumer features (prevent reinstall of Candy Crush etc.)
    $cl = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent"
    Reg $cl "DisableWindowsConsumerFeatures" 1 "Consumer features (bloat reinstall)"
    Reg $cl "DisableCloudOptimizedContent" 1 "Cloud content"
    Reg $cl "DisableSoftLanding" 1 "Soft landing tips"

    # Bing in search
    Reg "HKCU:\Software\Policies\Microsoft\Windows\Explorer" "DisableSearchBoxSuggestions" 1 "Bing in Start search"

    # Telemetry scheduled tasks
    DisableTask "\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser"
    DisableTask "\Microsoft\Windows\Application Experience\ProgramDataUpdater"
    DisableTask "\Microsoft\Windows\Autochk\Proxy"
    DisableTask "\Microsoft\Windows\Customer Experience Improvement Program\Consolidator"
    DisableTask "\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip"
    DisableTask "\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector"
    DisableTask "\Microsoft\Windows\Maps\MapsToastTask"
    DisableTask "\Microsoft\Windows\Maps\MapsUpdateTask"
    DisableTask "\Microsoft\Windows\Feedback\Siuf\DmClient"
}

# ================================================================
#  CATEGORY 3: UI CLEANUP
# ================================================================

function Invoke-UICleanup {
    Phase "3" "UI CLEANUP"

    $adv = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"

    # Taskbar
    Reg $adv "TaskbarMn" 0 "Chat icon"
    Reg $adv "TaskbarDa" 0 "Widgets"
    Reg $adv "ShowTaskViewButton" 0 "Task View button"
    Reg $adv "ShowCopilotButton" 0 "Copilot button"
    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Search" "SearchboxTaskbarMode" 1 "Search -> icon only"
    Reg "HKLM:\SOFTWARE\Policies\Microsoft\Dsh" "AllowNewsAndInterests" 0 "Widgets service"

    # Classic right-click
    $clsid = "HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32"
    if (!(Test-Path $clsid)) { New-Item $clsid -Force | Out-Null }
    Set-ItemProperty $clsid -Name "(Default)" -Value "" -EA 0
    Log "  [-] Classic right-click menu restored"; $script:Counters.Tweaked++

    # Search highlights
    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings" "IsDynamicSearchBoxEnabled" 0 "Search highlights"

    # File Explorer
    Reg $adv "HideFileExt" 0 "Show file extensions"
    Reg $adv "LaunchTo" 1 "Explorer -> This PC"
    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer" "ShowRecent" 0 "Recent files"
    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer" "ShowFrequent" 0 "Frequent folders"

    # Nag screens
    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement" "ScoobeSystemSettingEnabled" 0 "'Finish setting up' nag"
    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" "SubscribedContent-310093Enabled" 0 "Welcome Experience"

    # Snap suggestions
    Reg $adv "SnapAssist" 0 "Snap layout suggestions"

    # Disable F1 Help key
    $helpPane = "$env:SystemRoot\HelpPane.exe"
    if (Test-Path $helpPane) {
        try {
            takeown /f $helpPane /a 2>$null | Out-Null
            icacls $helpPane /grant Administrators:F 2>$null | Out-Null
            Rename-Item $helpPane "$helpPane.disabled" -Force -EA Stop
            Log "  [-] F1 Help key disabled"; $script:Counters.Tweaked++
        } catch { Log "  [!] F1 Help: access denied (skipped)" }
    }

    # Accessibility shortcut triggers
    Set-ItemProperty "HKCU:\Control Panel\Accessibility\StickyKeys" -Name "Flags" -Value "506" -EA 0
    Set-ItemProperty "HKCU:\Control Panel\Accessibility\Keyboard Response" -Name "Flags" -Value "122" -EA 0
    Set-ItemProperty "HKCU:\Control Panel\Accessibility\ToggleKeys" -Name "Flags" -Value "58" -EA 0
    Log "  [-] Sticky/Filter/Toggle Keys shortcuts disabled"; $script:Counters.Tweaked++

    # Cortana
    Reg "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search" "AllowCortana" 0 "Cortana"

    # Game Bar / DVR
    Reg "HKCU:\Software\Microsoft\GameBar" "AutoGameModeEnabled" 0 "Game Mode"
    Reg "HKCU:\System\GameConfigStore" "GameDVR_Enabled" 0 "Game DVR"
    Reg "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" "AllowGameDVR" 0 "Game Bar"

    # Windows Ink / Recall
    Reg "HKLM:\SOFTWARE\Policies\Microsoft\WindowsInkWorkspace" "AllowWindowsInkWorkspace" 0 "Windows Ink"
    Reg "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI" "DisableAIDataAnalysis" 1 "Windows Recall"
    Reg $adv "DisallowRecall" 1 "Recall (user level)"
}

# ================================================================
#  CATEGORY 4: PERFORMANCE
# ================================================================

function Invoke-Performance {
    Phase "4" "PERFORMANCE TWEAKS"

    # Services
    DisableSvc "DiagTrack"        "Telemetry"
    DisableSvc "dmwappushservice" "WAP Push"
    DisableSvc "XblAuthManager"   "Xbox Live Auth"
    DisableSvc "XblGameSave"      "Xbox Live Save"
    DisableSvc "XboxGipSvc"       "Xbox Accessory"
    DisableSvc "XboxNetApiSvc"    "Xbox Networking"
    DisableSvc "MapsBroker"       "Maps Manager"
    DisableSvc "RetailDemo"       "Retail Demo"
    DisableSvc "WMPNetworkSvc"    "Media Player Sharing"
    DisableSvc "AJRouter"         "AllJoyn Router"
    DisableSvc "PhoneSvc"         "Phone Service"
    DisableSvc "lfsvc"            "Geolocation"
    DisableSvc "wisvc"            "Windows Insider"
    DisableSvc "WerSvc"           "Error Reporting"
    DisableSvc "Fax"              "Fax"

    # Visual effects: performance + ClearType
    Log ""
    $vfx = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects"
    if (!(Test-Path $vfx)) { New-Item $vfx -Force | Out-Null }
    Set-ItemProperty $vfx -Name "VisualFXSetting" -Value 2 -EA 0
    $desk = "HKCU:\Control Panel\Desktop"
    Set-ItemProperty $desk -Name "UserPreferencesMask" `
        -Value ([byte[]](0x90,0x12,0x03,0x80,0x10,0x00,0x00,0x00)) -Type Binary -EA 0
    Set-ItemProperty $desk -Name "FontSmoothing" -Value "2" -EA 0
    Set-ItemProperty $desk -Name "FontSmoothingType" -Value 2 -EA 0
    Log "  [-] Visual effects: performance mode (ClearType kept)"; $script:Counters.Tweaked++

    # Startup delay
    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize" "StartupDelayInMSec" 0 "Startup delay"

    # Background apps
    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications" "GlobalUserDisabled" 1 "Background apps"
    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Search" "BackgroundAppGlobalToggle" 0 "Background search"

    # CPU scheduling
    Reg "HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl" "Win32PrioritySeparation" 38 "Foreground app priority"

    # Keep kernel in RAM if >= 8 GB
    $totalGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 0)
    if ($totalGB -ge 8) {
        Reg "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management" "DisablePagingExecutive" 1 "Kernel in RAM ($totalGB GB)"
    }

    # Cleanup
    Log ""
    Remove-Item "$env:TEMP\*" -Recurse -Force -Confirm:$false -EA 0
    Remove-Item "C:\Windows\Temp\*" -Recurse -Force -Confirm:$false -EA 0
    Remove-Item "C:\Windows\Prefetch\*" -Recurse -Force -Confirm:$false -EA 0
    Log "  [-] Temp / Prefetch cleaned"

    Stop-Service wuauserv -Force -EA 0
    Remove-Item "C:\Windows\SoftwareDistribution\Download\*" -Recurse -Force -EA 0
    Start-Service wuauserv -EA 0
    Log "  [-] Windows Update cache cleaned"

    Delete-DeliveryOptimizationCache -Force -EA 0
    Log "  [-] Delivery Optimization cache cleaned"

    # TRIM or Defrag
    $disk = Get-PhysicalDisk | Select-Object -First 1
    if ($disk.MediaType -match "SSD|NVMe|Unspecified") {
        Optimize-Volume -DriveLetter C -ReTrim -EA 0
        Log "  [+] TRIM executed"
    } else {
        Log "  Defragmenting HDD..."
        Optimize-Volume -DriveLetter C -Defrag -EA 0
        Log "  [+] Defrag complete"
    }
}

# ================================================================
#  CATEGORY 5: OFFICE POWER SETTINGS
# ================================================================

function Invoke-OfficePower {
    Phase "5" "OFFICE POWER SETTINGS"

    # AC: always on
    powercfg /change monitor-timeout-ac 15
    powercfg /change standby-timeout-ac 0
    powercfg /change hibernate-timeout-ac 0
    powercfg /change disk-timeout-ac 0
    Log "  [+] AC: Monitor 15min, Sleep NEVER, Hibernate NEVER"

    # DC: battery saver
    powercfg /change monitor-timeout-dc 5
    powercfg /change standby-timeout-dc 15
    powercfg /change hibernate-timeout-dc 30
    Log "  [+] DC: Monitor 5min, Sleep 15min, Hibernate 30min"

    # USB suspend off
    powercfg /setacvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0
    powercfg /setactive SCHEME_CURRENT
    Log "  [+] USB selective suspend disabled"

    # Update schedule
    $wu = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
    Set-ItemProperty $wu -Name "ActiveHoursStart" -Value 7 -EA 0
    Set-ItemProperty $wu -Name "ActiveHoursEnd" -Value 20 -EA 0
    Log "  [+] Update hours: 7:00-20:00"

    Reg "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" "NoAutoRebootWithLoggedOnUsers" 1 "Auto-restart after updates"

    # High performance plan
    powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c 2>$null
    if ($LASTEXITCODE -ne 0) {
        powercfg /duplicatescheme 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c 2>$null
        powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c 2>$null
    }
    Log "  [+] High Performance power plan activated"
}

# ================================================================
#  CATEGORY 6: INSTALL SOFTWARE
# ================================================================

function Remove-EdgeBrowser {
    Log ""
    Log "  Removing Microsoft Edge..."

    # Block Edge reinstall via Windows Update
    $euPath = "HKLM:\SOFTWARE\Microsoft\EdgeUpdate"
    if (!(Test-Path $euPath)) { New-Item $euPath -Force | Out-Null }
    Set-ItemProperty $euPath -Name "DoNotUpdateToEdgeWithChromium" -Value 1 -Type DWord -EA 0

    # Remove Edge-related startup entries
    Remove-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" -Name "MicrosoftEdgeAutoLaunch*" -EA 0
    Remove-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run" -Name "MicrosoftEdgeAutoLaunch*" -EA 0

    # Disable Edge scheduled tasks
    Get-ScheduledTask -TaskPath "\Microsoft\EdgeUpdate*" -EA 0 | Disable-ScheduledTask -EA 0 | Out-Null
    Get-ScheduledTask -TaskName "MicrosoftEdge*" -EA 0 | Disable-ScheduledTask -EA 0 | Out-Null

    # Try winget uninstall
    $null = winget uninstall "Microsoft Edge" --force --silent --accept-source-agreements 2>&1
    if ($LASTEXITCODE -eq 0) {
        Log "  [-] Microsoft Edge removed" "Green"; $script:Counters.Removed++
        return
    }

    # Fallback: Edge's own setup.exe --uninstall
    $edgeBase = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application"
    if (Test-Path $edgeBase) {
        $ver = (Get-ChildItem $edgeBase -Directory -EA 0 |
                Where-Object { $_.Name -match '^\d+\.' } |
                Sort-Object { try{[version]$_.Name}catch{[version]'0.0'} } -Descending |
                Select-Object -First 1).Name
        if ($ver) {
            $setup = "$edgeBase\$ver\Installer\setup.exe"
            if (Test-Path $setup) {
                Start-Process $setup -ArgumentList "--uninstall","--system-level","--force-uninstall" -Wait -EA 0
                Log "  [-] Microsoft Edge removed (setup.exe)" "Green"; $script:Counters.Removed++
                return
            }
        }
    }

    Log "  [!] Could not fully remove Edge (may need manual removal)" "Yellow"
}

function Initialize-Winget {
    # Ensure winget is installed
    $hasWinget = Get-Command winget -EA 0
    if (-not $hasWinget) {
        Log "  winget not found, installing..."
        Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -EA 0
        Start-Sleep 8
        $hasWinget = Get-Command winget -EA 0
    }
    if (-not $hasWinget) { return $false }

    # Reset and update sources (fixes "failed" on fresh Windows 11)
    Log "  Initializing winget sources..."
    $null = winget source reset --force 2>&1
    $null = winget source update 2>&1
    Start-Sleep 3
    return $true
}

function Install-WingetPackage([string]$Id, [string]$Name) {
    $null = winget install --id $Id --accept-source-agreements --accept-package-agreements --silent 2>&1
    if ($LASTEXITCODE -eq 0) {
        Log "  [+] $Name" "Green"; $script:Counters.Installed++
        return $true
    }
    # Retry once (winget can fail on first try after source reset)
    Start-Sleep 2
    $null = winget install --id $Id --accept-source-agreements --accept-package-agreements --silent 2>&1
    if ($LASTEXITCODE -eq 0) {
        Log "  [+] $Name" "Green"; $script:Counters.Installed++
        return $true
    }
    return $false
}

function Get-VerifiedInstaller([string]$Url, [string]$OutFile, [string]$Signer) {
    # Downloads an installer over HTTPS and keeps it only if Windows says it is validly signed by $Signer.
    # Anything else (a broken download, an HTML page, another signer) is deleted and never run.
    if ($Url -notmatch '^https://') { Log "  [!] Refused a non-HTTPS download: $Url" "Yellow"; return $false }
    $oldProgress = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'   # the progress bar slows PS 5.1 downloads a lot
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing -EA Stop
    } catch {
        Log "  [!] Download failed: $($_.Exception.Message)" "Yellow"
        Remove-Item $OutFile -Force -EA 0
        return $false
    } finally { $ProgressPreference = $oldProgress }
    $sig = Get-AuthenticodeSignature $OutFile
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch [regex]::Escape($Signer)) {
        Log "  [!] Not installed: the download is not validly signed by $Signer" "Yellow"
        Remove-Item $OutFile -Force -EA 0
        return $false
    }
    return $true
}

function Install-ChromeDirect {
    # Direct download fallback when winget fails
    Log "  Downloading Chrome directly..."
    $installer = "$env:TEMP\chrome_installer.exe"
    try {
        if (-not (Get-VerifiedInstaller "https://dl.google.com/chrome/install/latest/chrome_installer.exe" $installer "Google LLC")) { return $false }
        Start-Process $installer -ArgumentList "/silent","/install" -Wait -EA Stop
        Start-Sleep 5
        if ((Test-Path "${env:ProgramFiles}\Google\Chrome\Application\chrome.exe") -or
            (Test-Path "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe")) {
            Log "  [+] Google Chrome (direct download)" "Green"; $script:Counters.Installed++
            return $true
        }
        Log "  [!] Chrome installer ran, but chrome.exe was not found" "Yellow"
    } catch {
        Log "  [!] Chrome direct install failed: $($_.Exception.Message)" "Yellow"
    } finally {
        Remove-Item $installer -Force -EA 0
    }
    return $false
}

function Install-FirefoxDirect {
    Log "  Downloading Firefox directly..."
    $installer = "$env:TEMP\firefox_installer.exe"
    try {
        if (-not (Get-VerifiedInstaller "https://download.mozilla.org/?product=firefox-latest-ssl&os=win64&lang=en-US" $installer "Mozilla Corporation")) { return $false }
        Start-Process $installer -ArgumentList "/S" -Wait -EA Stop
        Start-Sleep 5
        if (Test-Path "${env:ProgramFiles}\Mozilla Firefox\firefox.exe") {
            Log "  [+] Mozilla Firefox (direct download)" "Green"; $script:Counters.Installed++
            return $true
        }
        Log "  [!] Firefox installer ran, but firefox.exe was not found" "Yellow"
    } catch {
        Log "  [!] Firefox direct install failed: $($_.Exception.Message)" "Yellow"
    } finally {
        Remove-Item $installer -Force -EA 0
    }
    return $false
}

function Install-LibreOfficeDirect {
    Log "  Downloading LibreOffice directly..."
    $installer = "$env:TEMP\libreoffice_installer.msi"
    try {
        # The download page links to .../dl/win-x86_64/<version>/<lang>/LibreOffice_<version>_Win_x86-64.msi (a donation
        # page); the file itself is on download.documentfoundation.org under the same version and name.
        $page = Invoke-WebRequest -Uri "https://www.libreoffice.org/download/download-libreoffice/" -UseBasicParsing -EA Stop
        $link = ($page.Links | Where-Object { $_.href -match 'win[-_]x86[-_]64.*\.msi$' } | Select-Object -First 1).href
        if (-not $link) { Log "  [!] No LibreOffice download link found" "Yellow"; return $false }
        if ($link -match '/(?<v>\d+(\.\d+)+)/[^/]+/(?<f>LibreOffice_[\d.]+_Win_x86-64\.msi)$') {
            $url = "https://download.documentfoundation.org/libreoffice/stable/$($Matches.v)/win/x86_64/$($Matches.f)"
        } else { $url = $link }
        if (-not (Get-VerifiedInstaller $url $installer "The Document Foundation")) { return $false }
        $p = Start-Process msiexec -ArgumentList "/i","`"$installer`"","/qn","/norestart" -Wait -PassThru -EA Stop
        if ($p.ExitCode -in 0, 3010) {
            Log "  [+] LibreOffice (direct download)" "Green"; $script:Counters.Installed++
            return $true
        }
        Log "  [!] LibreOffice installer exit code $($p.ExitCode)" "Yellow"
    } catch {
        Log "  [!] LibreOffice direct install failed: $($_.Exception.Message)" "Yellow"
    } finally {
        Remove-Item $installer -Force -EA 0
    }
    return $false
}

function Invoke-InstallSoftware {
    Phase "6" "INSTALL SOFTWARE"

    $sMode = $false
    try { $sMode = (Get-WindowsEdition -Online).Edition -match "Cloud" } catch {}
    if ($sMode) {
        Log "  !! Windows S Mode - exit it first" "Red"
        Log "  Settings > System > Activation > Switch"
        return
    }

    # Initialize winget
    $wingetOK = Initialize-Winget

    # ---- BROWSER CHOICE ----
    $browserChoice = "C"  # default for ALL mode = Chrome
    if ($Mode -ne "all") {
        Write-Host ""
        Write-Host "  Browser:" -ForegroundColor White
        Write-Host "    [C] Google Chrome" -ForegroundColor Cyan -NoNewline; Write-Host " (default)"
        Write-Host "    [F] Mozilla Firefox"
        Write-Host "    [K] Keep Microsoft Edge"
        $browserChoice = (Read-Host "    Choice [C/F/K]").Trim().ToUpper()
        if ($browserChoice -eq "") { $browserChoice = "C" }
    }

    switch ($browserChoice) {
        "C" {
            Log ""; Log "  Installing Google Chrome..."
            $ok = $false
            if ($wingetOK) { $ok = Install-WingetPackage "Google.Chrome" "Google Chrome" }
            if (-not $ok) { $ok = Install-ChromeDirect }
            if ($ok) { Remove-EdgeBrowser }
            else { Log "  [!] Chrome: install failed. Download: google.com/chrome" "Yellow" }
        }
        "F" {
            Log ""; Log "  Installing Firefox..."
            $ok = $false
            if ($wingetOK) { $ok = Install-WingetPackage "Mozilla.Firefox" "Mozilla Firefox" }
            if (-not $ok) { $ok = Install-FirefoxDirect }
            if ($ok) { Remove-EdgeBrowser }
            else { Log "  [!] Firefox: install failed. Download: mozilla.org" "Yellow" }
        }
        default { Log "  Keeping Microsoft Edge" }
    }

    # ---- OFFICE CHOICE ----
    $officeChoice = "M"  # default for ALL mode = MS Office
    if ($Mode -ne "all") {
        Write-Host ""
        Write-Host "  Office Suite:" -ForegroundColor White
        Write-Host "    [M] Microsoft Office" -ForegroundColor Cyan -NoNewline; Write-Host " (Word, Excel, PowerPoint — default)"
        Write-Host "    [L] LibreOffice (free alternative)"
        Write-Host "    [S] Skip"
        $officeChoice = (Read-Host "    Choice [M/L/S]").Trim().ToUpper()
        if ($officeChoice -eq "") { $officeChoice = "M" }
    }

    switch ($officeChoice) {
        "M" {
            Log ""; Log "  Installing Microsoft Office (Word, Excel, PowerPoint)..."
            $ok = $false
            if ($wingetOK) { $ok = Install-WingetPackage "Microsoft.Office" "Microsoft Office (Word, Excel, PowerPoint)" }
            if (-not $ok) {
                Log "  [!] MS Office needs a license — download from office.com" "Yellow"
                Log "  Trying LibreOffice as free fallback..."
                $ok = $false
                if ($wingetOK) { $ok = Install-WingetPackage "TheDocumentFoundation.LibreOffice" "LibreOffice" }
                if (-not $ok) { $ok = Install-LibreOfficeDirect }
                if (-not $ok) { Log "  [!] Download manually: office.com or libreoffice.org" }
            }
        }
        "L" {
            Log ""; Log "  Installing LibreOffice..."
            $ok = $false
            if ($wingetOK) { $ok = Install-WingetPackage "TheDocumentFoundation.LibreOffice" "LibreOffice" }
            if (-not $ok) { $ok = Install-LibreOfficeDirect }
            if (-not $ok) { Log "  [!] Download manually: libreoffice.org" }
        }
        default { Log "  Skipping office suite" }
    }

    # ---- UTILITIES (always) ----
    Log ""
    if ($wingetOK) {
        Install-WingetPackage "7zip.7zip"            "7-Zip" | Out-Null
        Install-WingetPackage "SumatraPDF.SumatraPDF" "SumatraPDF" | Out-Null
        Install-WingetPackage "Notepad++.Notepad++"   "Notepad++" | Out-Null
    } else {
        Log "  [!] winget unavailable — install utilities manually:" "Yellow"
        Log "      7-zip.org | sumatrapdfreader.org | notepad-plus-plus.org"
    }
}

# ================================================================
#  CATEGORY 7: SYSTEM HEALTH CHECK
# ================================================================

function Invoke-HealthCheck {
    Phase "7" "SYSTEM HEALTH CHECK"

    # DISM (the restore point is made before any category runs: New-SafetyRestorePoint)
    Log "  DISM image check..."
    $dism = & DISM /Online /Cleanup-Image /ScanHealth 2>&1 | Out-String
    if ($dism -match "No component store corruption") { Log "  [+] DISM: OK" "Green" }
    elseif ($dism -match "corruption") {
        Log "  [!] DISM: corruption found, repairing..."
        $null = & DISM /Online /Cleanup-Image /RestoreHealth 2>&1
        Log "  [+] DISM: repaired"
    } else { Log "  DISM: done" }

    # SFC
    Log ""; Log "  SFC scan..."
    $sfc = & sfc /scannow 2>&1 | Out-String
    if ($sfc -match "did not find any integrity") { Log "  [+] SFC: OK" "Green" }
    elseif ($sfc -match "successfully repaired")  { Log "  [+] SFC: repaired" "Green" }
    elseif ($sfc -match "found corrupt")          { Log "  [!] SFC: could not repair all" "Red" }
    else { Log "  SFC: done" }

    # CHKDSK read-only
    Log ""; Log "  CHKDSK..."
    $chk = & chkdsk C: 2>&1 | Out-String
    if ($chk -match "found no problems|no further action") { Log "  [+] CHKDSK: OK" "Green" }
    else { Log "  [!] CHKDSK: possible issues (run chkdsk C: /F)" "Yellow" }

    # Defender
    Log ""
    try {
        $def = Get-MpComputerStatus -EA Stop
        if ($def.AntivirusEnabled) { Log "  [+] Defender: active" "Green" }
        else { Log "  [!] Defender: DISABLED" "Red" }
    } catch { Log "  [!] Defender status unknown" }
}

# ================================================================
#  CATEGORY 8: SECURITY HARDENING
# ================================================================

function Invoke-Security {
    Phase "8" "SECURITY HARDENING"

    Reg "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server" "fDenyTSConnections" 1 "Remote Desktop off"
    Reg "HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance" "fAllowToGetHelp" 0 "Remote Assistance off"
    DisableSvc "RemoteRegistry" "Remote Registry"

    # SMB1
    try {
        Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -NoRestart -EA Stop | Out-Null
        Log "  [-] SMB1 protocol disabled"; $script:Counters.Tweaked++
    } catch {
        Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force -EA 0
        Log "  [-] SMB1 server disabled"; $script:Counters.Tweaked++
    }

    # AutoRun / AutoPlay
    Reg "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" "NoDriveTypeAutoRun" 255 "AutoRun off (all drives)"
    Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\AutoplayHandlers" "DisableAutoplay" 1 "AutoPlay off"

    # Firewall
    Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled True -EA 0
    Log "  [+] Firewall: enabled (all profiles)" "Green"

    # NetBIOS
    foreach ($a in @(Get-ChildItem "HKLM:\SYSTEM\CurrentControlSet\Services\NetBT\Parameters\Interfaces" -EA 0)) {
        Set-ItemProperty $a.PSPath -Name "NetbiosOptions" -Value 2 -EA 0
    }
    Log "  [-] NetBIOS over TCP/IP off"; $script:Counters.Tweaked++

    # LLMNR
    Reg "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient" "EnableMulticast" 0 "LLMNR off"

    # Ctrl+Alt+Del at login
    Reg "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" "DisableCAD" 0 "Require Ctrl+Alt+Del"

    # LM hash
    Reg "HKLM:\SYSTEM\CurrentControlSet\Control\Lsa" "NoLMHash" 1 "LM hash storage off"
}

# ================================================================
#  MENU
# ================================================================

function Show-Menu {
    Write-Host ""
    Write-Host "  ========================================================" -ForegroundColor White
    Write-Host "  Select categories (comma-separated, or type ALL):" -ForegroundColor White
    Write-Host "  ========================================================" -ForegroundColor White
    Write-Host ""
    Write-Host "  [1] Remove Bloatware       " -NoNewline; Write-Host "50+ apps"
    Write-Host "  [2] Privacy & Telemetry    " -NoNewline; Write-Host "Ads, tracking, suggestions"
    Write-Host "  [3] UI Cleanup             " -NoNewline; Write-Host "Taskbar, context menu, F1, Recall"
    Write-Host "  [4] Performance Tweaks     " -NoNewline; Write-Host "Services, effects, temp files"
    Write-Host "  [5] Office Power Settings  " -NoNewline; Write-Host "Never sleep, update schedule"
    Write-Host "  [6] Install Software       " -NoNewline; Write-Host "Browser + Office choice, remove Edge"
    Write-Host "  [7] System Health Check    " -NoNewline; Write-Host "DISM, SFC, CHKDSK, Defender"
    Write-Host "  [8] Security Hardening     " -NoNewline; Write-Host "RDP off, SMB1 off, firewall"
    Write-Host ""
    Write-Host "  [A] ALL  " -NoNewline -ForegroundColor Green; Write-Host "Run everything automatically"
    Write-Host "  [Q] QUIT" -ForegroundColor DarkGray
    Write-Host ""
    return (Read-Host "  Choice").Trim().ToUpper()
}

function Parse-Choice([string]$Text) {
    # not $Input: that is an automatic variable in PowerShell and would hide the argument
    if ($Text -eq "A" -or $Text -eq "ALL") { return 1..8 }
    if ($Text -eq "Q" -or $Text -eq "QUIT" -or $Text -eq "") { return @() }
    $nums = @()
    foreach ($p in $Text.Split(',')) {
        $t = $p.Trim()
        if ($t -match '^\d+$' -and [int]$t -ge 1 -and [int]$t -le 8) { $nums += [int]$t }
    }
    return $nums | Sort-Object -Unique
}

# ================================================================
#  MAIN
# ================================================================

$sysFlags = Get-SystemReport

if ($Mode -eq "all") {
    $selected = 1..8
    Log ""; Log "  Mode: ALL (automatic)" "Green"
} else {
    $choice = Show-Menu
    $selected = Parse-Choice $choice
    if ($selected.Count -eq 0) {
        Write-Host "  Goodbye!" -ForegroundColor Yellow; exit 0
    }
}

# A restore point before anything changes. In the menu, no restore point means a question; in ALL mode a red warning.
if (-not (New-SafetyRestorePoint)) {
    if ($Mode -eq "all") {
        Log "  [!] Continuing WITHOUT a restore point (ALL mode)" "Red"
    } else {
        $go = (Read-Host "  Continue WITHOUT a restore point? [y/N]").Trim().ToUpper()
        if ($go -ne "Y") { Write-Host "  Nothing was changed." -ForegroundColor Yellow; exit 1 }
    }
}

$spaceBefore = (Get-PSDrive C).Free

foreach ($cat in $selected) {
    switch ($cat) {
        1 { Invoke-RemoveBloatware }
        2 { Invoke-Privacy }
        3 { Invoke-UICleanup }
        4 { Invoke-Performance }
        5 { Invoke-OfficePower }
        6 { Invoke-InstallSoftware }
        7 { Invoke-HealthCheck }
        8 { Invoke-Security }
    }
}

# ================================================================
#  SUMMARY
# ================================================================

$spaceAfter = (Get-PSDrive C).Free
$freedMB = [math]::Round(($spaceAfter - $spaceBefore) / 1MB, 0)
$freeGB  = [math]::Round($spaceAfter / 1GB, 1)

Log ""
Log "==========================================================" "Cyan"
Log "  COMPLETE" "Green"
Log "==========================================================" "Cyan"
Log "  Apps removed:    $($script:Counters.Removed)"
Log "  Tweaks applied:  $($script:Counters.Tweaked)"
Log "  Services/tasks:  $($script:Counters.Disabled) disabled"
Log "  Software:        $($script:Counters.Installed) installed"
if ($freedMB -gt 0) { Log "  Space freed:     ~$freedMB MB" }
Log "  Free on C:       $freeGB GB"
Log ""
Log "  Report saved: Desktop\PC-Report.txt"
if (Test-Path "$env:USERPROFILE\Desktop\battery-report.html") {
    Log "  Battery:    Desktop\battery-report.html"
}
Log ""
Log "  >>> RESTART YOUR COMPUTER <<<" "Yellow"
Log "==========================================================" "Cyan"
