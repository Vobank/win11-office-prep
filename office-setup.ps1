<#
.SYNOPSIS
    Office Laptop Setup v2.1 - Windows 11 Optimization
.DESCRIPTION
    All-in-one Windows 11 cleanup and optimization for office workstations.
    Interactive menu or fully automatic mode.
.PARAMETER Mode
    "menu" (default) - Interactive: choose what to run.
    "all"            - Automatic: run everything, no prompts.
.PARAMETER OfficePlan
    Which Microsoft 365 license you have: home (Personal/Family), business, enterprise.
    "auto" (default): business if this PC is joined to a work account, otherwise home.
.EXAMPLE
    .\office-setup.ps1              # Interactive
    .\office-setup.ps1 -Mode all    # Everything, automatic
#>

param(
    [ValidateSet("menu","all")]
    [string]$Mode = "menu",
    [ValidateSet("auto","home","business","enterprise")]
    [string]$OfficePlan = "auto"
)

$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$PSDefaultParameterValues['Out-File:Encoding'] = 'utf8'
$script:LogPath = "$env:USERPROFILE\Desktop\PC-Report.txt"
$script:Counters = @{ Removed = 0; Tweaked = 0; Disabled = 0; Installed = 0 }
$script:Problems = @()
$script:StateKey = "HKLM:\SOFTWARE\win11-office-prep"

# ================================================================
#  HELPERS
# ================================================================

function Log([string]$Msg, [string]$Color = "Gray") {
    Write-Host $Msg -ForegroundColor $Color
    $Msg | Out-File $script:LogPath -Append -Encoding utf8
}

function Problem([string]$Msg) {
    # Something that did not work: shown now and again in the summary
    Log "  [!] $Msg" "Red"
    $script:Problems += $Msg
}

function Phase([string]$Num, [string]$Title) {
    Log ""
    Log "[$Num] $Title" "Cyan"
    Log ("-" * 50) "DarkGray"
}

function Reg([string]$Path, [string]$Name, $Value, [string]$Desc, [string]$RegType = "DWord") {
    try {
        if (!(Test-Path $Path)) { New-Item $Path -Force -EA Stop | Out-Null }
        Set-ItemProperty $Path -Name $Name -Value $Value -Type $RegType -EA Stop
        Log "  [-] $Desc"
        $script:Counters.Tweaked++
    } catch { Log "  [i] Skipped, Windows does not allow it: $Desc" }
}

function DisableSvc([string]$Name, [string]$Desc) {
    $s = Get-Service $Name -EA 0
    if ($s) {
        Stop-Service $Name -Force -EA 0
        try {
            Set-Service $Name -StartupType Disabled -EA Stop
            Log "  [-] Service: $Desc"
            $script:Counters.Disabled++
        } catch { Log "  [i] Skipped, Windows does not allow it: service $Desc" }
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
    # Did version 2.0 install LibreOffice only because Microsoft Office failed? Its report says so; remember it before
    # the report is overwritten (see Remove-FallbackLibreOffice).
    $oldReport = Get-Content $script:LogPath -Raw -EA 0
    if ($oldReport -match '(?s)Trying LibreOffice as free fallback.*\[\+\] LibreOffice') {
        if (!(Test-Path $script:StateKey)) { New-Item $script:StateKey -Force | Out-Null }
        Set-ItemProperty $script:StateKey -Name LibreOfficeFallback -Value 1 -Type DWord
    }

    $header = @"

===========================================================
  OFFICE LAPTOP SETUP v2.1 - System Report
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
    $sPolicy = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy" -Name SkuPolicyRequired -EA 0).SkuPolicyRequired
    $insider = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\WindowsSelfHost\Applicability" -Name BranchName -EA 0).BranchName
    if ($sPolicy -eq 1)                   { $flags += "!! S MODE - Store apps only!" }
    if ($edition -match "Cloud")          { $flags += "!! Windows 11 SE / Cloud edition" }
    if ($edition -match "IoT")            { $flags += "!! IoT Edition" }
    if ($edition -match "Education")      { $flags += "!! Education Edition" }
    if ($edition -match "EnterpriseS")    { $flags += "!! LTSC - no Store" }
    if ($edition -match "Eval")           { $flags += "!! Evaluation copy - it expires" }
    if ($insider)                         { $flags += "!! Insider Preview ($insider)" }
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
        if     ($desc -match "OEM")       { Log "  Channel:   OEM (pre-installed)" }
        elseif ($desc -match "RETAIL")    { Log "  Channel:   Retail" }
        elseif ($desc -match "KMSCLIENT") { Log "  Channel:   KMS (normal on a company PC, suspicious on a privately bought used one)" "Yellow" }
        elseif ($desc -match "VOLUME")    { Log "  Channel:   Volume (corporate)" }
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

    # Disable F1 Help key (current user only, no system file is touched)
    $f1 = "HKCU:\Software\Classes\TypeLib\{8cec5860-07a1-11d9-b15e-000d56bfe6ee}\1.0\0"
    foreach ($arch in "win32","win64") {
        New-Item "$f1\$arch" -Force -EA 0 | Out-Null
        Set-ItemProperty "$f1\$arch" -Name "(Default)" -Value "" -EA 0
    }
    Log "  [-] F1 Help key"; $script:Counters.Tweaked++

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

    # Power plan first: the settings below go to the active plan
    powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c 2>$null
    if ($LASTEXITCODE -eq 0) { Log "  [+] High Performance power plan activated" }
    else { Log "  [i] This laptop has no High Performance plan (normal on newer models): keeping the current one" }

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
}

# ================================================================
#  CATEGORY 6: INSTALL SOFTWARE
# ================================================================

function Test-EdgeInstalled {
    foreach ($pf in @(${env:ProgramFiles(x86)}, $env:ProgramFiles)) {
        if ($pf -and (Test-Path "$pf\Microsoft\Edge\Application\msedge.exe")) { return $true }
    }
    return $false
}

function Get-EdgeUninstaller {
    # Returns @{ Exe; Args } from the uninstall entry, or from the newest version folder, or $null
    $entry = Get-ItemProperty "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Microsoft Edge" -EA 0
    if ($entry.UninstallString -match '^\s*"([^"]+)"\s*(.*)$') {
        $exe = $Matches[1]; $arguments = $Matches[2]
        if (Test-Path $exe) { return @{ Exe = $exe; Args = $arguments } }
    }
    $setup = Get-ChildItem "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\*\Installer\setup.exe" -EA 0 |
             Sort-Object { try { [version]$_.Directory.Parent.Name } catch { [version]'0.0' } } -Descending |
             Select-Object -First 1
    if ($setup) { return @{ Exe = $setup.FullName; Args = "--uninstall --system-level" } }
    return $null
}

function Remove-EdgeBrowser {
    Log ""
    Log "  Removing Microsoft Edge..."

    # WebView2 (needed by Office and many other apps) is updated by these tasks. Version 2.0 of this script turned
    # them off together with Edge: turn them back on. WebView2 itself is never removed.
    Get-ScheduledTask -TaskName "MicrosoftEdgeUpdateTaskMachine*" -EA 0 | Enable-ScheduledTask -EA 0 | Out-Null

    if (-not (Test-EdgeInstalled)) { Log "  [+] Microsoft Edge is not installed" "Green"; return }

    Get-Process msedge -EA 0 | Stop-Process -Force -EA 0
    Start-Sleep 2

    # The Edge uninstaller refuses to run (exit code 93) unless it finds this value and this file. Both are temporary.
    # Same method as Win11Debloat (MIT): https://github.com/Raphire/Win11Debloat
    $devKey  = "HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdateDev"
    $stubDir = "$env:SystemRoot\SystemApps\Microsoft.MicrosoftEdge_8wekyb3d8bbwe"
    $stub    = "$stubDir\MicrosoftEdge.exe"
    $madeValue = $false; $madeDir = $false; $madeStub = $false
    $code = "not started"
    try {
        if (!(Test-Path $devKey)) { New-Item $devKey -Force -EA Stop | Out-Null }
        if ($null -eq (Get-ItemProperty $devKey -Name AllowUninstall -EA 0)) {
            New-ItemProperty $devKey -Name AllowUninstall -Value "" -PropertyType String -EA Stop | Out-Null; $madeValue = $true
        }
        if (!(Test-Path $stubDir)) { New-Item $stubDir -ItemType Directory -EA Stop | Out-Null; $madeDir = $true }
        if (!(Test-Path $stub))    { New-Item $stub -ItemType File -EA Stop | Out-Null; $madeStub = $true }

        $u = Get-EdgeUninstaller
        if ($u) {
            $p = Start-Process $u.Exe -ArgumentList "$($u.Args) --force-uninstall" -PassThru -EA Stop
            $null = $p.Handle      # without this, PowerShell 5.1 loses the exit code
            if ($p.WaitForExit(300000)) { $code = $p.ExitCode } else { $code = "no answer in 5 minutes" }
        } else { $code = "uninstaller not found" }

        # The uninstaller can finish deleting files a little later
        for ($i = 0; $i -lt 15 -and (Test-EdgeInstalled); $i++) { Start-Sleep 2 }
    } catch {
        $code = $_.Exception.Message
    } finally {
        if ($madeDir)      { Remove-Item $stubDir -Recurse -Force -Confirm:$false -EA 0 }
        elseif ($madeStub) { Remove-Item $stub -Force -EA 0 }
        if ($madeValue)    { Remove-ItemProperty $devKey -Name AllowUninstall -EA 0 }
    }

    if (Test-EdgeInstalled) {
        if ($code -eq 29) { Problem "Edge: Windows needs a restart to finish removing it" }
        else { Problem "Edge is STILL installed (uninstaller result: $code). Restart and run category 6 again" }
        return
    }

    Log "  [-] Microsoft Edge removed (checked: msedge.exe is gone)" "Green"; $script:Counters.Removed++
    Set-ItemProperty "HKLM:\SOFTWARE\Microsoft\EdgeUpdate" -Name "DoNotUpdateToEdgeWithChromium" -Value 1 -Type DWord -EA 0

    # Leftover shortcuts and autostart
    foreach ($lnk in @(
        "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Microsoft Edge.lnk"
        "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\Microsoft Edge.lnk"
        "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar\Microsoft Edge.lnk"
        "$env:PUBLIC\Desktop\Microsoft Edge.lnk"
        "$env:USERPROFILE\Desktop\Microsoft Edge.lnk"
    )) { Remove-Item $lnk -Force -EA 0 }
    Remove-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run" -Name "MicrosoftEdgeAutoLaunch*" -EA 0
}

function Test-Winget {
    if (-not (Get-Command winget -EA 0)) { return $false }
    $null = winget show --id 7zip.7zip -e --source winget --accept-source-agreements 2>&1
    return ($LASTEXITCODE -eq 0)
}

function Initialize-Winget {
    if (Test-Winget) { return $true }
    Log "  winget is not working yet, repairing it..."

    Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -EA 0
    if (Get-Command winget -EA 0) {
        $null = winget source reset --force 2>&1
        $null = winget source update --name winget 2>&1
        if (Test-Winget) { Log "  [+] winget repaired (sources reset)" "Green"; return $true }
    }

    # Newer App Installer and package list from Microsoft. Windows itself checks the signature of .msix packages.
    $oldProgress = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
    try {
        foreach ($m in @(
            @("https://aka.ms/getwinget", "$env:TEMP\winget.msixbundle"),
            @("https://cdn.winget.microsoft.com/cache/source.msix", "$env:TEMP\winget-source.msix")
        )) {
            try {
                Invoke-WebRequest -Uri $m[0] -OutFile $m[1] -UseBasicParsing -EA Stop
                Add-AppxPackage -Path $m[1] -ForceApplicationShutdown -EA Stop
            } catch { Log "  [i] $($m[0]): $($_.Exception.Message)" }
            finally { Remove-Item $m[1] -Force -EA 0 }
        }
    } finally { $ProgressPreference = $oldProgress }
    if (Test-Winget) { Log "  [+] winget repaired (updated)" "Green"; return $true }
    return $false
}

function Install-WingetPackage([string]$Id, [string]$Name) {
    # --source winget: without it, a problem with the Microsoft Store source makes every install fail
    $code = 0
    foreach ($try in 1..2) {
        $null = winget install --id $Id -e --source winget --accept-source-agreements --accept-package-agreements --silent 2>&1
        $code = $LASTEXITCODE
        if ($code -in 0, -1978334967) {                    # 0x8A150109: installed, restart needed
            Log "  [+] $Name" "Green"; $script:Counters.Installed++
            return $true
        }
        if ($code -in -1978335189, -1978335135) {          # 0x8A15002B / 0x8A150061: already there
            Log "  [+] $Name (already installed)" "Green"
            return $true
        }
        Start-Sleep 2
    }
    Log ("  [i] winget could not install {0} (code 0x{1:X8})" -f $Name, $code)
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

function Get-WordPath {
    foreach ($pf in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        $exe = "$pf\Microsoft Office\root\Office16\WINWORD.EXE"
        if ($pf -and (Test-Path $exe)) { return $exe }
    }
    return $null
}

function Resolve-OfficeProduct([string]$Plan) {
    # The edition has to match the license, otherwise Office installs but does not activate
    if ($Plan -eq "auto") {
        $ds = (& dsregcmd /status 2>&1 | Out-String)
        $Plan = if ($ds -match '(AzureAdJoined|WorkplaceJoined)\s*:\s*YES') { "business" } else { "home" }
        Log "  License type detected: $Plan"
    }
    switch ($Plan) {
        "business"   { return "O365BusinessRetail" }
        "enterprise" { return "O365ProPlusRetail" }
        default      { return "O365HomePremRetail" }
    }
}

function Install-MicrosoftOffice([string]$Plan) {
    # Microsoft's own Office Deployment Tool. Not winget: its Microsoft.Office package is always the enterprise
    # edition, and it breaks every time Microsoft updates setup.exe (installer hash mismatch).
    if (Get-WordPath) { Log "  [+] Microsoft Office (already installed)" "Green"; return $true }

    $product = Resolve-OfficeProduct $Plan
    $dir = "$env:TEMP\win11-office-prep"
    $setup = "$dir\setup.exe"; $config = "$dir\office.xml"
    try {
        New-Item $dir -ItemType Directory -Force -EA Stop | Out-Null
        if (-not (Get-VerifiedInstaller "https://officecdn.microsoft.com/pr/wsus/setup.exe" $setup "Microsoft Corporation")) { return $false }
        @"
<Configuration>
  <Add Channel="Current">
    <Product ID="$product">
      <Language ID="MatchOS" Fallback="en-us" />
      <ExcludeApp ID="Lync" />
      <ExcludeApp ID="Groove" />
      <ExcludeApp ID="Teams" />
    </Product>
  </Add>
  <Updates Enabled="TRUE" />
  <Display Level="None" AcceptEULA="TRUE" />
</Configuration>
"@ | Set-Content $config -Encoding UTF8 -EA Stop

        Log "  Downloading and installing $product from Microsoft. This is a big download: do not close the window..."
        $p = Start-Process $setup -ArgumentList "/configure `"$config`"" -Wait -PassThru -EA Stop
        if (Get-WordPath) {
            Log "  [+] Microsoft Office installed (checked: Word is there)" "Green"; $script:Counters.Installed++
            return $true
        }
        Log "  [!] Office setup finished with code $($p.ExitCode), but Word is not there" "Yellow"
    } catch {
        Log "  [!] Office install failed: $($_.Exception.Message)" "Yellow"
    } finally {
        Remove-Item $dir -Recurse -Force -Confirm:$false -EA 0
    }
    return $false
}

function Remove-FallbackLibreOffice {
    # Version 2.0 installed LibreOffice when Microsoft Office failed, without being asked. Only that copy is removed:
    # the marker is set from the old report (see Get-SystemReport), never for a LibreOffice the user chose.
    if (-not (Get-ItemProperty $script:StateKey -Name LibreOfficeFallback -EA 0)) { return }
    $entries = @(Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*" -EA 0 |
                 Where-Object { $_.DisplayName -like "LibreOffice *" -and $_.PSChildName -match '^\{[0-9A-Fa-f-]+\}$' })
    foreach ($e in $entries) {
        $p = Start-Process msiexec -ArgumentList "/x $($e.PSChildName) /qn /norestart" -Wait -PassThru
        if ($p.ExitCode -in 0, 1605, 3010) { Log "  [-] $($e.DisplayName) removed (it was only a stand-in)" "Green"; $script:Counters.Removed++ }
        else { Problem "LibreOffice could not be removed (code $($p.ExitCode))"; return }
    }
    Remove-ItemProperty $script:StateKey -Name LibreOfficeFallback -EA 0
}

function Invoke-InstallSoftware {
    Phase "6" "INSTALL SOFTWARE"

    $sMode = $false
    try { $sMode = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy" -Name SkuPolicyRequired -EA 0).SkuPolicyRequired -eq 1 } catch {}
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
            else { Problem "Chrome could not be installed (Edge was kept)" }
        }
        "F" {
            Log ""; Log "  Installing Firefox..."
            $ok = $false
            if ($wingetOK) { $ok = Install-WingetPackage "Mozilla.Firefox" "Mozilla Firefox" }
            if (-not $ok) { $ok = Install-FirefoxDirect }
            if ($ok) { Remove-EdgeBrowser }
            else { Problem "Firefox could not be installed (Edge was kept)" }
        }
        default { Log "  Keeping Microsoft Edge" }
    }

    # ---- OFFICE CHOICE ----
    $officeChoice = "M"; $plan = $OfficePlan   # ALL mode = Microsoft 365
    if ($Mode -ne "all") {
        Write-Host ""
        Write-Host "  Office Suite (Microsoft 365: pick the license you have):" -ForegroundColor White
        Write-Host "    [M] Microsoft 365 Personal / Family" -ForegroundColor Cyan -NoNewline; Write-Host " (default)"
        Write-Host "    [B] Microsoft 365 Business (work account)"
        Write-Host "    [E] Microsoft 365 Enterprise (large company or school)"
        Write-Host "    [L] LibreOffice (free)"
        Write-Host "    [S] Skip"
        $officeChoice = (Read-Host "    Choice [M/B/E/L/S]").Trim().ToUpper()
        if ($officeChoice -eq "") { $officeChoice = "M" }
        switch ($officeChoice) { "M" { $plan = "home" } "B" { $plan = "business" } "E" { $plan = "enterprise" } }
    }

    if ($officeChoice -in "M","B","E") {
        Log ""; Log "  Installing Microsoft Office..."
        if (Install-MicrosoftOffice $plan) { Remove-FallbackLibreOffice }
        else { Problem "Microsoft Office could not be installed (nothing else was installed instead)" }
    } elseif ($officeChoice -eq "L") {
        Log ""; Log "  Installing LibreOffice..."
        $ok = $false
        if ($wingetOK) { $ok = Install-WingetPackage "TheDocumentFoundation.LibreOffice" "LibreOffice" }
        if (-not $ok) { $ok = Install-LibreOfficeDirect }
        if ($ok) { Remove-ItemProperty $script:StateKey -Name LibreOfficeFallback -EA 0 }   # chosen now: keep it
        else { Problem "LibreOffice could not be installed" }
    } else { Log "  Skipping office suite" }

    # ---- UTILITIES (always) ----
    Log ""; Log "  Installing utilities..."
    foreach ($t in @(
        @("7zip.7zip", "7-Zip"), @("SumatraPDF.SumatraPDF", "SumatraPDF"), @("Notepad++.Notepad++", "Notepad++")
    )) {
        if (-not ($wingetOK -and (Install-WingetPackage $t[0] $t[1]))) { Problem "$($t[1]) could not be installed (winget)" }
    }
}

# ================================================================
#  CATEGORY 7: SYSTEM HEALTH CHECK
# ================================================================

function Invoke-HealthCheck {
    Phase "7" "SYSTEM HEALTH CHECK"

    # None of these checks reads the tools' screen text: it is translated, so on a German or Russian Windows
    # version 2.0 could not understand it and reported "possible issues" on a healthy disk.

    # Windows image (same check as DISM /ScanHealth)
    Log "  Windows image check (DISM)..."
    try {
        $state = "$((Repair-WindowsImage -Online -ScanHealth -EA Stop).ImageHealthState)"
        if ($state -eq "Repairable") {
            Log "  [i] Damage found, repairing..."
            $state = "$((Repair-WindowsImage -Online -RestoreHealth -EA Stop).ImageHealthState)"
        }
        if ($state -eq "Healthy") { Log "  [+] Windows image: OK" "Green" }
        else { Problem "Windows image is damaged ($state)" }
    } catch { Log "  [i] Windows image could not be checked: $($_.Exception.Message)" }

    # System files. SFC writes its findings to CBS.log, always in English
    Log ""; Log "  System files check (SFC)..."
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $started = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss", $inv)
    $null = & sfc /scannow 2>&1
    $sr = @(Select-String -Path "$env:SystemRoot\Logs\CBS\CBS.log" -Pattern "[SR]" -SimpleMatch -EA 0 |
            ForEach-Object { $_.Line } |
            Where-Object { $_.Length -gt 19 -and [string]::CompareOrdinal($_.Substring(0,19), $started) -ge 0 })
    if ($sr -match "Cannot repair member file")                   { Problem "SFC found damaged system files it could not repair" }
    elseif ($sr -match "Repairing corrupted file|Repaired file")  { Log "  [+] System files: damage found and repaired" "Green" }
    elseif ($sr -match "Verify complete")                         { Log "  [+] System files: OK" "Green" }
    else { Log "  [i] SFC ran, but its result could not be read (see C:\Windows\Logs\CBS\CBS.log)" }

    # File system (online scan, repairs nothing)
    Log ""; Log "  Disk C: file system check..."
    try {
        $vol = "$(Repair-Volume -DriveLetter C -Scan -EA Stop)"
        if ($vol -eq "NoErrorsFound") { Log "  [+] File system: OK" "Green" }
        else { Problem "File system on C: has errors ($vol). To repair at the next restart: chkdsk C: /F" }
    } catch { Log "  [i] File system could not be checked: $($_.Exception.Message)" }

    # Defender
    Log ""
    try {
        $def = Get-MpComputerStatus -EA Stop
        if ($def.AntivirusEnabled) { Log "  [+] Defender: active" "Green" }
        else { Problem "Windows Defender is off (normal only if you use another antivirus)" }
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
    Write-Host "  [A] ALL  " -NoNewline -ForegroundColor Green; Write-Host "Everything, no more questions (Chrome + Microsoft 365, removes Edge)"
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
    # ALL in the menu means the same as "run.bat all": no more questions
    if ($choice -in "A","ALL") { $Mode = "all"; Log "  Mode: ALL (automatic)" "Green" }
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
if ($script:Problems.Count) { Log "  DONE, but $($script:Problems.Count) thing(s) did not work:" "Yellow" }
else { Log "  COMPLETE" "Green" }
foreach ($x in $script:Problems) { Log "   - $x" "Red" }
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
if ($selected -contains 6 -and (Get-WordPath)) {
    Log ""
    Log "  Office: open Word and sign in once with the account that has your license." "White"
}
Log ""
Log "  >>> RESTART YOUR COMPUTER <<<" "Yellow"
Log "==========================================================" "Cyan"
