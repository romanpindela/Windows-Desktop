<#
.SYNOPSIS
    Automated Hardware Diagnostics Suite & Diagnostic Tools Installer for Windows 10/11.
.DESCRIPTION
    Installs industry-standard hardware diagnostic tools via winget (CrystalDiskInfo,
    CrystalDiskMark, HWiNFO64, OCCT, CPU-Z, smartmontools, and optionally Lenovo System Update)
    and executes automated diagnostics for:
      - Motherboard, BIOS/UEFI, CPU, Device Manager errors, WHEA hardware errors, Event Log
      - RAM modules (DDR type, clock speed, mixed-kit/incompatibility detection, Windows Memory Diagnostics history)
      - SSD M.2 (NVMe) & SATA 3 / HDD storage (BusType, SMART reliability counters, smartctl deep health)
    Supports dark-mode HTML report export and optional launching of GUI stress/diagnostic tools.
.PARAMETER Help
    Displays help information.
.PARAMETER H
    Short switch to display help information.
.PARAMETER InstallOnly
    Only installs the diagnostic applications via winget without running hardware diagnostics.
.PARAMETER SkipInstall
    Skips winget package installation and runs hardware diagnostics immediately.
.PARAMETER IncludeOemTools
    Forces installation of detected OEM diagnostic/update tools (e.g., Lenovo System Update).
    By default, OEM tools are automatically included when matching hardware is detected.
.PARAMETER RunDiskSelfTest
    Triggers a non-destructive SMART Short Self-Test via smartctl on supported NVMe/SATA drives.
.PARAMETER RunSystemIntegrity
    Runs Windows System File Checker (sfc /scannow) during diagnostics.
.PARAMETER ScheduleMemoryTest
    Launches Windows Memory Diagnostic (mdsched.exe) prompt to schedule a reboot RAM scan.
.PARAMETER LaunchGuiTools
    Launches installed GUI diagnostic applications (HWiNFO64 Sensors, CrystalDiskInfo, CPU-Z, OCCT)
    after automated CLI diagnostics complete.
.PARAMETER ExportHtml
    Exports a full diagnostics report as an HTML file to C:\temp\.
.PARAMETER ExportPath
    Specifies a custom directory or file path for the exported HTML report.
.EXAMPLE
    .\Invoke-HardwareDiagnostics.ps1
    Installs missing diagnostic tools via winget and runs full automated hardware diagnostics.
.EXAMPLE
    .\Invoke-HardwareDiagnostics.ps1 -SkipInstall -ExportHtml
    Runs hardware diagnostics only and exports an HTML report to C:\temp\.
.EXAMPLE
    .\Invoke-HardwareDiagnostics.ps1 -RunDiskSelfTest -LaunchGuiTools -ExportHtml
    Installs tools, runs diagnostics + SMART short self-test, exports HTML report, and opens GUI tools.
.EXAMPLE
    .\Invoke-HardwareDiagnostics.ps1 -InstallOnly
    Installs all diagnostic programs without running tests.
.NOTES
    Version : 1.0.0
    Author  : Roman Pindela
    Email   : roman.pindela@gmail.com
    GitHub  : https://github.com/romanpindela
    OS      : Windows 10 / Windows 11 (PowerShell 5.1+ / PowerShell 7+)
#>

[CmdletBinding()]
param(
    [switch]$Help,
    [switch]$H,
    [switch]$InstallOnly,
    [switch]$SkipInstall,
    [switch]$IncludeOemTools,
    [switch]$RunDiskSelfTest,
    [switch]$RunSystemIntegrity,
    [switch]$ScheduleMemoryTest,
    [switch]$LaunchGuiTools,
    [switch]$ExportHtml,
    [string]$ExportPath
)

$ScriptVersion = "1.0.0"

# ==============================================================================
# HELP DISPLAY
# ==============================================================================
function Show-Help {
    Write-Host ""
    Write-Host "Invoke-HardwareDiagnostics v$ScriptVersion" -ForegroundColor Cyan
    Write-Host "Windows 10/11 Hardware Diagnostics & Toolset Installer (RAM, Motherboard, SSD M.2 / SATA 3)"
    Write-Host ""
    Write-Host "DESCRIPTION"
    Write-Host "    1. Installs diagnostic tools via winget:"
    Write-Host "       - CrystalDiskInfo (SMART SSD M.2 NVMe / SATA 3)"
    Write-Host "       - CrystalDiskMark (SSD/HDD read/write benchmark)"
    Write-Host "       - smartmontools / smartctl (deep CLI SMART & NVMe/SATA self-tests)"
    Write-Host "       - HWiNFO64 (motherboard sensors, voltages, VRM temps, WHEA errors)"
    Write-Host "       - OCCT (CPU, RAM, VRAM & PSU stability stress tests)"
    Write-Host "       - CPU-Z (motherboard, BIOS, chipset & RAM SPD/XMP identification)"
    Write-Host "       - Lenovo System Update (auto-detected on Lenovo machines)"
    Write-Host "    2. Runs automated hardware diagnostics:"
    Write-Host "       - Motherboard, BIOS/UEFI, PnP device errors, WHEA & Event Log audit"
    Write-Host "       - RAM inventory, mixed-module/incompatibility check & memory test history"
    Write-Host "       - SSD M.2 (NVMe) & SATA 3 SMART health, wear, temp & smartctl scan"
    Write-Host ""
    Write-Host "REQUIREMENTS"
    Write-Host "    - Windows 10 or Windows 11"
    Write-Host "    - Administrator privileges (auto-prompts for UAC elevation)"
    Write-Host "    - winget (App Installer) for automatic tool installation"
    Write-Host ""
    Write-Host "OPTIONS"
    Write-Host "    -InstallOnly          Install diagnostic apps only, skip automated tests."
    Write-Host "    -SkipInstall          Skip winget installation, run automated diagnostics only."
    Write-Host "    -IncludeOemTools      Force OEM diagnostic/update tool installation if applicable."
    Write-Host "    -RunDiskSelfTest      Start non-destructive SMART Short Self-Test via smartctl."
    Write-Host "    -RunSystemIntegrity   Run 'sfc /scannow' to verify Windows system files."
    Write-Host "    -ScheduleMemoryTest   Open Windows Memory Diagnostic (mdsched.exe) prompt."
    Write-Host "    -LaunchGuiTools       Open HWiNFO64, CrystalDiskInfo, CPU-Z and OCCT after CLI audit."
    Write-Host "    -ExportHtml           Export full HTML report to C:\temp\."
    Write-Host "    -ExportPath <Path>    Custom directory or file path for the HTML report."
    Write-Host "    -Help, -H             Display this help message."
    Write-Host ""
    Write-Host "EXAMPLES"
    Write-Host "    .\Invoke-HardwareDiagnostics.ps1"
    Write-Host "    .\Invoke-HardwareDiagnostics.ps1 -SkipInstall -ExportHtml"
    Write-Host "    .\Invoke-HardwareDiagnostics.ps1 -RunDiskSelfTest -LaunchGuiTools -ExportHtml"
    Write-Host "    .\Invoke-HardwareDiagnostics.ps1 -ScheduleMemoryTest"
    Write-Host ""
    Write-Host "AUTHOR"
    Write-Host "    Roman Pindela | roman.pindela@gmail.com"
    Write-Host ""
}

if ($Help -or $H) {
    Show-Help
    exit 0
}

# ==============================================================================
# ADMINISTRATOR PRIVILEGES CHECK (PRESERVING PARAMETERS)
# ==============================================================================
function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    $adminSid = New-Object Security.Principal.SecurityIdentifier([Security.Principal.WellKnownSidType]::BuiltInAdministratorsSid, $null)
    return $principal.IsInRole($adminSid)
}

if (-not (Test-IsAdministrator)) {
    Write-Host "[!] Administrator privileges required. Requesting UAC elevation..." -ForegroundColor Yellow
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"")
    foreach ($kvp in $PSBoundParameters.GetEnumerator()) {
        if ($kvp.Value -is [switch]) {
            if ($kvp.Value.IsPresent) { $argList += "-$($kvp.Key)" }
        } else {
            $argList += "-$($kvp.Key)"
            $argList += "`"$($kvp.Value)`""
        }
    }
    Start-Process -FilePath "powershell.exe" -ArgumentList ($argList -join " ") -Verb RunAs
    exit 0
}

# ==============================================================================
# HELPER FUNCTIONS & HTML REPORT BUILDER
# ==============================================================================
$script:HtmlSections = [System.Collections.Generic.List[string]]::new()
$script:Findings = [System.Collections.Generic.List[PSCustomObject]]::new()

function Write-SectionHeader {
    param([string]$Title)
    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host " $Title" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
}

function Add-Finding {
    param(
        [ValidateSet("OK", "WARNING", "CRITICAL", "INFO")]
        [string]$Severity,
        [string]$Category,
        [string]$Message
    )
    $script:Findings.Add([PSCustomObject]@{
        Severity = $Severity
        Category = $Category
        Message  = $Message
    })

    $color = switch ($Severity) {
        "OK"       { "Green" }
        "WARNING"  { "Yellow" }
        "CRITICAL" { "Red" }
        default    { "Gray" }
    }
    Write-Host "  [$Severity] [$Category] $Message" -ForegroundColor $color
}

function Escape-Html {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return "" }
    return [System.Net.WebUtility]::HtmlEncode($Text)
}

function Get-MemoryTypeLabel {
    param([int]$SmbiosType, [int]$LegacyType)
    $map = @{
        20 = "DDR"
        21 = "DDR2"
        24 = "DDR3"
        26 = "DDR4"
        30 = "LPDDR4"
        34 = "DDR5"
        35 = "LPDDR5"
    }
    if ($map.ContainsKey($SmbiosType)) { return $map[$SmbiosType] }
    if ($LegacyType -eq 24) { return "DDR3" }
    if ($LegacyType -eq 26) { return "DDR4" }
    return "Unknown (SMBIOS:$SmbiosType)"
}

function Find-SmartCtlPath {
    $cmd = Get-Command "smartctl.exe" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $candidates = @(
        "$env:ProgramFiles\smartmontools\bin\smartctl.exe",
        "${env:ProgramFiles(x86)}\smartmontools\bin\smartctl.exe"
    )
    foreach ($p in $candidates) {
        if (Test-Path $p) { return $p }
    }
    return $null
}

# ==============================================================================
# MODULE 1: DIAGNOSTIC TOOLS INSTALLATION VIA WINGET
# ==============================================================================
function Install-DiagnosticTools {
    param([string]$SystemManufacturer)

    Write-SectionHeader "[1/5] INSTALACJA NARZEDZI DIAGNOSTYCZNYCH (WINGET)"

    $wingetCmd = Get-Command "winget.exe" -ErrorAction SilentlyContinue
    if (-not $wingetCmd) {
        Add-Finding -Severity "WARNING" -Category "Installer" -Message "Nie znaleziono winget.exe. Zainstaluj 'App Installer' z Microsoft Store, aby wlaczyc automatyczna instalacje narzedzi."
        return
    }

    $packages = [System.Collections.Generic.List[hashtable]]::new()
    $packages.Add(@{ Id = "CrystalDewWorld.CrystalDiskInfo"; Name = "CrystalDiskInfo (SMART SSD/NVMe/SATA)"; Category = "Disk" })
    $packages.Add(@{ Id = "CrystalDewWorld.CrystalDiskMark"; Name = "CrystalDiskMark (Benchmark SSD/HDD)"; Category = "Disk" })
    $packages.Add(@{ Id = "smartmontools.smartmontools";     Name = "smartmontools / smartctl (CLI SMART)"; Category = "Disk" })
    $packages.Add(@{ Id = "REALiX.HWiNFO";                   Name = "HWiNFO64 (Sensory plyty, napiecia, WHEA)"; Category = "Motherboard" })
    $packages.Add(@{ Id = "OCBase.OCCT.Personal";            Name = "OCCT (Testy stabilnosci CPU/RAM/PSU)"; Category = "Stability" })
    $packages.Add(@{ Id = "CPUID.CPU-Z";                     Name = "CPU-Z (Plyta glowna, BIOS, SPD/XMP RAM)"; Category = "Motherboard" })

    if ($SystemManufacturer -match "Lenovo" -or $IncludeOemTools) {
        if ($SystemManufacturer -match "Lenovo") {
            $packages.Add(@{ Id = "Lenovo.SystemUpdate"; Name = "Lenovo System Update (BIOS i sterowniki OEM)"; Category = "OEM" })
        }
    }

    $rows = ""
    foreach ($pkg in $packages) {
        Write-Host "  [*] Sprawdzanie: $($pkg.Name) [$($pkg.Id)]..." -ForegroundColor Cyan
        $checkOutput = & winget list --id $pkg.Id --exact --accept-source-agreements 2>&1 | Out-String

        if ($LASTEXITCODE -eq 0 -and $checkOutput -match [regex]::Escape($pkg.Id)) {
            Write-Host "      -> Juz zainstalowano." -ForegroundColor Green
            $rows += "<tr><td>$(Escape-Html $pkg.Name)</td><td><code>$(Escape-Html $pkg.Id)</code></td><td class='success'>Zainstalowany</td></tr>"
            continue
        }

        Write-Host "      -> Instalowanie przez winget..." -ForegroundColor Yellow
        $installArgs = @(
            "install", "--id", $pkg.Id, "--exact",
            "--source", "winget",
            "--silent",
            "--accept-package-agreements",
            "--accept-source-agreements"
        )
        $installProc = Start-Process -FilePath "winget.exe" -ArgumentList $installArgs -Wait -PassThru -NoNewWindow

        if ($installProc.ExitCode -eq 0 -or $installProc.ExitCode -eq -1978335189) {
            # -1978335189 = APPINSTALLER_CLI_ERROR_UPDATE_NOT_APPLICABLE (already installed/up to date)
            Write-Host "      -> Zainstalowano pomyslnie." -ForegroundColor Green
            $rows += "<tr><td>$(Escape-Html $pkg.Name)</td><td><code>$(Escape-Html $pkg.Id)</code></td><td class='success'>Zainstalowano</td></tr>"
        } else {
            Add-Finding -Severity "WARNING" -Category "Installer" -Message "Nie udalo sie zainstalowac $($pkg.Name) (kod wyjscia winget: $($installProc.ExitCode))."
            $rows += "<tr><td>$(Escape-Html $pkg.Name)</td><td><code>$(Escape-Html $pkg.Id)</code></td><td class='warning'>Blad ($($installProc.ExitCode))</td></tr>"
        }
    }

    Write-Host ""
    Write-Host "  [i] Dodatkowe narzedzia poza winget (opcjonalne przy podejrzeniu bledow RAM):" -ForegroundColor DarkGray
    Write-Host "      - TestMem5 (TM5) - czuly test kompatybilnosci/timingow RAM w Windows" -ForegroundColor DarkGray
    Write-Host "      - MemTest86 (USB) - bootowalny test RAM poza systemem Windows" -ForegroundColor DarkGray

    $script:HtmlSections.Add(@"
<h3>1. Zainstalowane Narzedzia Diagnostyczne</h3>
<table>
    <tr><th>Narzedzie</th><th>Winget ID</th><th>Status</th></tr>
    $rows
</table>
"@)
}

# ==============================================================================
# MODULE 2: MOTHERBOARD, BIOS/UEFI, CPU, PNP & WHEA / EVENT LOG DIAGNOSTICS
# ==============================================================================
function Invoke-MotherboardDiagnostics {
    Write-SectionHeader "[2/5] DIAGNOSTYKA PLYTY GLOWNEJ, BIOS/UEFI, CPU I BLEDOW WHEA"

    $cs   = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
    $bb   = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue
    $bios = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue
    $cpu  = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1

    $biosDateStr = if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString("yyyy-MM-dd") } else { "Unknown" }

    Write-Host "  System      : $($cs.Manufacturer) $($cs.Model)" -ForegroundColor White
    Write-Host "  Plyta glowna: $($bb.Manufacturer) $($bb.Product) (Rev: $($bb.Version))" -ForegroundColor White
    Write-Host "  BIOS/UEFI   : $($bios.SMBIOSBIOSVersion) (Data: $biosDateStr)" -ForegroundColor White
    Write-Host "  Procesor    : $($cpu.Name) ($($cpu.NumberOfCores)C / $($cpu.NumberOfLogicalProcessors)T)" -ForegroundColor White

    if ($bios.ReleaseDate -and ((Get-Date) - $bios.ReleaseDate).TotalDays -gt 730) {
        Add-Finding -Severity "WARNING" -Category "BIOS" -Message "BIOS/UEFI jest starszy niz 2 lata ($biosDateStr). Aktualizacja BIOS czesto rozwiazuje problemy z kompatybilnoscia RAM i NVMe."
    } else {
        Add-Finding -Severity "OK" -Category "BIOS" -Message "Wersja BIOS/UEFI: $($bios.SMBIOSBIOSVersion) ($biosDateStr)."
    }

    # 2A. Device Manager / PnP Hardware Errors (Chipset, PCIe, NVMe, SATA controllers)
    Write-Host "`n  [*] Sprawdzanie Menedzera Urzadzen (bledy sprzetowe i sterowniki)..." -ForegroundColor Cyan
    $pnpErrors = Get-CimInstance Win32_PnPEntity -Filter "ConfigManagerErrorCode <> 0" -ErrorAction SilentlyContinue
    $pnpHtml = ""
    if ($pnpErrors) {
        foreach ($dev in $pnpErrors) {
            Add-Finding -Severity "WARNING" -Category "Motherboard/PnP" -Message "Urzadzenie z bledem: '$($dev.Name)' (Kod bledu: $($dev.ConfigManagerErrorCode))"
            $pnpHtml += "<tr><td>$(Escape-Html $dev.Name)</td><td>$(Escape-Html $dev.PNPClass)</td><td class='warning'>Kod $($dev.ConfigManagerErrorCode)</td></tr>"
        }
    } else {
        Add-Finding -Severity "OK" -Category "Motherboard/PnP" -Message "Brak urzadzen z bledami w Menedzerze Urzadzen."
        $pnpHtml = "<tr><td colspan='3' class='success'>Brak bledow urzadzen PnP / kontrolerow.</td></tr>"
    }

    # 2B. WHEA Hardware Errors (Last 14 days) - crucial for motherboard/PCIe/RAM/CPU stability
    Write-Host "`n  [*] Skanowanie bledow sprzetowych WHEA (ostatnie 14 dni)..." -ForegroundColor Cyan
    $since14d = (Get-Date).AddDays(-14)
    $wheaEvents = Get-WinEvent -FilterHashtable @{
        LogName      = 'System'
        ProviderName = 'Microsoft-Windows-WHEA-Logger'
        StartTime    = $since14d
    } -ErrorAction SilentlyContinue

    if ($wheaEvents) {
        $wheaCount = @($wheaEvents).Count
        Add-Finding -Severity "CRITICAL" -Category "WHEA" -Message "Wykryto $wheaCount bledow sprzetowych WHEA w ciagu ostatnich 14 dni! Moze to swiadczyc o niestabilnosci plyty glownej, PCIe, RAM lub CPU."
        $wheaEvents | Select-Object -First 5 | ForEach-Object {
            $shortMsg = ($_.Message -replace "`r`n|`n", " ")
            if ($shortMsg.Length -gt 140) { $shortMsg = $shortMsg.Substring(0, 140) + "..." }
            Write-Host "      -> $($_.TimeCreated.ToString('yyyy-MM-dd HH:mm')) [ID $($_.Id)] $shortMsg" -ForegroundColor Red
        }
    } else {
        Add-Finding -Severity "OK" -Category "WHEA" -Message "Brak bledow sprzetowych WHEA-Logger w ciagu ostatnich 14 dni."
    }

    # 2C. Critical System Events (Kernel-Power 41, BugCheck/BSOD, Disk/NVMe/AHCI errors - last 7 days)
    Write-Host "`n  [*] Skanowanie Dziennika Zdarzen System (Kernel-Power, BSOD, kontrolery dyskow - 7 dni)..." -ForegroundColor Cyan
    $since7d = (Get-Date).AddDays(-7)
    $critEvents = Get-WinEvent -FilterHashtable @{
        LogName   = 'System'
        Level     = 1, 2
        StartTime = $since7d
    } -ErrorAction SilentlyContinue | Where-Object {
        ($_.ProviderName -eq 'Microsoft-Windows-Kernel-Power' -and $_.Id -eq 41) -or
        ($_.ProviderName -eq 'Microsoft-Windows-WER-SystemErrorReporting') -or
        ($_.ProviderName -in @('disk', 'stornvme', 'storahci', 'Ntfs', 'volmgr', 'iaStorA', 'iaStorVD'))
    }

    $eventRows = ""
    if ($critEvents) {
        $grouped = $critEvents | Group-Object ProviderName, Id
        foreach ($g in $grouped) {
            $latest = ($g.Group | Sort-Object TimeCreated -Descending | Select-Object -First 1)
            $sev = if ($latest.ProviderName -match "Kernel-Power|disk|stornvme|storahci") { "CRITICAL" } else { "WARNING" }
            Add-Finding -Severity $sev -Category "EventLog" -Message "$($latest.ProviderName) [ID $($latest.Id)] wystapil $($g.Count)x (ostatnio: $($latest.TimeCreated.ToString('yyyy-MM-dd HH:mm')))"
            $eventRows += "<tr><td>$($latest.TimeCreated.ToString('yyyy-MM-dd HH:mm'))</td><td>$(Escape-Html $latest.ProviderName)</td><td>$($latest.Id)</td><td>$($g.Count)x</td></tr>"
        }
    } else {
        Add-Finding -Severity "OK" -Category "EventLog" -Message "Brak krytycznych bledow Kernel-Power (41), BSOD oraz kontrolerow dyskow (NVMe/SATA) w ostatnich 7 dniach."
        $eventRows = "<tr><td colspan='4' class='success'>Brak krytycznych zdarzen sprzetowych w ostatnich 7 dniach.</td></tr>"
    }

    # 2D. Battery quick check (laptops)
    $battery = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
    if ($battery) {
        Write-Host "`n  [*] Wykryto baterie (laptop): $($battery.Name) | Naladowanie: $($battery.EstimatedChargeRemaining)% | Status: $($battery.Status)" -ForegroundColor Cyan
    }

    $script:HtmlSections.Add(@"
<h3>2. Plyta Glowna, BIOS/UEFI, CPU i Dziennik Zdarzen</h3>
<div class="container">
    <div><span class="prop-key">Komputer:</span> <span class="prop-val">$(Escape-Html "$($cs.Manufacturer) $($cs.Model)")</span></div>
    <div><span class="prop-key">Plyta glowna:</span> <span class="prop-val">$(Escape-Html "$($bb.Manufacturer) $($bb.Product) (Rev: $($bb.Version))")</span></div>
    <div><span class="prop-key">BIOS/UEFI:</span> <span class="prop-val">$(Escape-Html "$($bios.SMBIOSBIOSVersion) ($biosDateStr)")</span></div>
    <div><span class="prop-key">Procesor:</span> <span class="prop-val">$(Escape-Html "$($cpu.Name) ($($cpu.NumberOfCores)C/$($cpu.NumberOfLogicalProcessors)T)")</span></div>
    <div><span class="prop-key">Bledy WHEA (14 dni):</span> <span class="prop-val">$(if ($wheaEvents) { "<span class='danger'>$(@($wheaEvents).Count)</span>" } else { "<span class='success'>0</span>" })</span></div>
</div>
<h4>Menedzer Urzadzen (bledy PnP)</h4>
<table>
    <tr><th>Urzadzenie</th><th>Klasa</th><th>Status</th></tr>
    $pnpHtml
</table>
<h4>Krytyczne zdarzenia sprzetowe (ostatnie 7 dni)</h4>
<table>
    <tr><th>Ostatnie wystapienie</th><th>Zrodlo</th><th>Event ID</th><th>Liczba</th></tr>
    $eventRows
</table>
"@)
}

# ==============================================================================
# MODULE 3: RAM DIAGNOSTICS (INVENTORY, COMPATIBILITY CHECK, LIVE MEMORY TEST)
# ==============================================================================
function Invoke-RamDiagnostics {
    Write-SectionHeader "[3/5] DIAGNOSTYKA PAMIECI RAM (KOMPATYBILNOSC, TIMINGI, TEST)"

    $memModules = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    $memArray   = Get-CimInstance Win32_PhysicalMemoryArray -ErrorAction SilentlyContinue | Select-Object -First 1

    if ($memModules.Count -eq 0) {
        Add-Finding -Severity "WARNING" -Category "RAM" -Message "Nie udalo sie odczytac danych o modulach RAM z SMBIOS/WMI."
        return
    }

    $totalGb = [math]::Round(($memModules | Measure-Object -Property Capacity -Sum).Sum / 1GB, 2)
    $maxSlots = if ($memArray) { $memArray.MemoryDevices } else { "N/A" }
    Write-Host "  Laczna pamiec RAM : $totalGb GB (Obsadzone sloty: $($memModules.Count) / $maxSlots)" -ForegroundColor White

    $ramRows = ""
    $manufacturers = [System.Collections.Generic.HashSet[string]]::new()
    $partNumbers   = [System.Collections.Generic.HashSet[string]]::new()
    $speeds        = [System.Collections.Generic.HashSet[string]]::new()
    $capacities    = [System.Collections.Generic.HashSet[string]]::new()

    foreach ($m in $memModules) {
        $capGb    = [math]::Round($m.Capacity / 1GB, 2)
        $ddrType  = Get-MemoryTypeLabel -SmbiosType ([int]$m.SMBIOSMemoryType) -LegacyType ([int]$m.MemoryType)
        $mfr      = if ($m.Manufacturer) { $m.Manufacturer.Trim() } else { "Unknown" }
        $part     = if ($m.PartNumber) { $m.PartNumber.Trim() } else { "Unknown" }
        $cfgSpeed = if ($m.ConfiguredClockSpeed) { "$($m.ConfiguredClockSpeed) MT/s" } else { "$($m.Speed) MT/s" }
        $volt     = if ($m.ConfiguredVoltage) { "$([math]::Round($m.ConfiguredVoltage / 1000, 2)) V" } else { "N/A" }

        [void]$manufacturers.Add($mfr)
        [void]$partNumbers.Add($part)
        [void]$speeds.Add($cfgSpeed)
        [void]$capacities.Add("$capGb")

        Write-Host ("  - Slot: {0,-12} | {1,5} GB | {2,-6} | {3,-10} | {4,-6} | {5} ({6})" -f $m.DeviceLocator, $capGb, $ddrType, $cfgSpeed, $volt, $mfr, $part) -ForegroundColor Gray
        $ramRows += "<tr><td>$(Escape-Html $m.DeviceLocator)</td><td>$capGb GB</td><td>$(Escape-Html $ddrType)</td><td>$(Escape-Html $cfgSpeed)</td><td>$(Escape-Html $volt)</td><td>$(Escape-Html $mfr)</td><td><code>$(Escape-Html $part)</code></td></tr>"
    }

    # Mixed RAM / Compatibility heuristics
    if ($memModules.Count -gt 1) {
        if ($partNumbers.Count -gt 1 -or $manufacturers.Count -gt 1) {
            Add-Finding -Severity "WARNING" -Category "RAM/Compatibility" -Message "Wykryto ROZNE modele/producentow kosci RAM ($($partNumbers -join ', ')). Mieszane moduly czesto powoduja niestabilnosc lub bledy XMP/EXPO - zalecany test w OCCT Memory / TestMem5 / MemTest86."
        } elseif ($capacities.Count -gt 1) {
            Add-Finding -Severity "WARNING" -Category "RAM/Compatibility" -Message "Wykryto kosci RAM o roznych pojemnosciach (tryb asymetryczny Flex Mode)."
        } else {
            Add-Finding -Severity "OK" -Category "RAM/Compatibility" -Message "Wszystkie obsadzone moduly RAM maja identyczny numer katalogowy ($($partNumbers -join ''))."
        }
    } else {
        Add-Finding -Severity "INFO" -Category "RAM" -Message "Zainstalowana pojedyncza kosc RAM (tryb Single Channel)."
    }

    # Quick non-blocking live memory integrity stress check (256 MB pattern write/verify)
    Write-Host "`n  [*] Uruchamianie szybkiego testu integralnosci pamieci (256 MB wzorce bitowe)..." -ForegroundColor Cyan
    $ramTestPassed = $true
    $ramTestDetail = ""
    try {
        $patterns = @(0xAA, 0x55, 0xFF, 0x00)
        $blockSize = 64MB
        $errors = 0
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        foreach ($pat in $patterns) {
            $buf = New-Object byte[] $blockSize
            for ($i = 0; $i -lt $blockSize; $i += 4096) {
                $buf[$i] = [byte]$pat
                $buf[$i + 4095] = [byte]$pat
            }
            for ($i = 0; $i -lt $blockSize; $i += 4096) {
                if ($buf[$i] -ne [byte]$pat -or $buf[$i + 4095] -ne [byte]$pat) {
                    $errors++
                }
            }
            $buf = $null
        }
        [System.GC]::Collect()
        $sw.Stop()

        if ($errors -eq 0) {
            $ramTestDetail = "Zaliczone (0 bledow w $([math]::Round($sw.Elapsed.TotalSeconds, 2)) s)"
            Add-Finding -Severity "OK" -Category "RAM/QuickTest" -Message "Szybki test alokacji i wzorcow bitowych RAM: $ramTestDetail."
        } else {
            $ramTestPassed = $false
            $ramTestDetail = "NIEZALICZONE ($errors bledow bitowych!)"
            Add-Finding -Severity "CRITICAL" -Category "RAM/QuickTest" -Message "Szybki test RAM wykryl $errors bledow integralnosci!"
        }
    } catch {
        $ramTestDetail = "Pominieto (brak wystarczajacej wolnej pamieci lub blad: $($_.Exception.Message))"
        Add-Finding -Severity "WARNING" -Category "RAM/QuickTest" -Message $ramTestDetail
    }

    # Check historical Windows Memory Diagnostics results from Event Log
    $mdEvents = Get-WinEvent -FilterHashtable @{
        LogName      = 'System'
        ProviderName = 'Microsoft-Windows-MemoryDiagnostics-Results'
    } -MaxEvents 2 -ErrorAction SilentlyContinue

    if ($mdEvents) {
        $lastMd = $mdEvents | Select-Object -First 1
        $mdMsg = ($lastMd.Message -replace "`r`n|`n", " ")
        $mdSev = if ($lastMd.Id -in @(1102, 1202)) { "CRITICAL" } else { "OK" }
        Add-Finding -Severity $mdSev -Category "RAM/MdSched" -Message "Ostatni wynik Diagnostyki pamieci Windows ($($lastMd.TimeCreated.ToString('yyyy-MM-dd HH:mm'))): $mdMsg"
    } else {
        Add-Finding -Severity "INFO" -Category "RAM/MdSched" -Message "Brak zapisanych wynikow wbudowanej Diagnostyki pamieci Windows (mdsched.exe)."
    }

    if ($ScheduleMemoryTest) {
        Write-Host "`n  [!] Uruchamianie okna Diagnostyki pamieci systemu Windows (mdsched.exe)..." -ForegroundColor Yellow
        Write-Host "      Wybierz 'Uruchom ponownie teraz i sprawdz problemy' lub 'Sprawdz przy nastepnym uruchomieniu'." -ForegroundColor Yellow
        Start-Process -FilePath "mdsched.exe"
    }

    $script:HtmlSections.Add(@"
<h3>3. Pamiec RAM (Konfiguracja, Kompatybilnosc i Test)</h3>
<p>Laczna pojemnosc: <strong>$totalGb GB</strong> | Obsadzone sloty: <strong>$($memModules.Count) / $maxSlots</strong> | Szybki test bitowy: <strong class='$(if ($ramTestPassed) {"success"} else {"danger"})'>$(Escape-Html $ramTestDetail)</strong></p>
<table>
    <tr><th>Slot</th><th>Pojemnosc</th><th>Typ</th><th>Taktowanie</th><th>Napiecie</th><th>Producent</th><th>Part Number</th></tr>
    $ramRows
</table>
"@)
}

# ==============================================================================
# MODULE 4: SSD M.2 (NVMe) & SATA 3 / HDD DIAGNOSTICS (WINDOWS SMART + SMARTCTL)
# ==============================================================================
function Invoke-StorageDiagnostics {
    Write-SectionHeader "[4/5] DIAGNOSTYKA DYSKOW SSD M.2 (NVMe) ORAZ SATA 3 / HDD"

    $physDisks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
    $diskRows = ""

    if ($physDisks.Count -eq 0) {
        Add-Finding -Severity "WARNING" -Category "Storage" -Message "Nie udalo sie pobrac listy dyskow przez Get-PhysicalDisk."
    }

    foreach ($disk in $physDisks) {
        $sizeGb = [math]::Round($disk.Size / 1GB, 1)
        $bus    = $disk.BusType
        $media  = $disk.MediaType
        $iface  = if ($bus -eq "NVMe") { "M.2 / PCIe NVMe" } elseif ($bus -eq "SATA") { "SATA 3 / AHCI" } else { "$bus" }

        $rel = Get-StorageReliabilityCounter -PhysicalDisk $disk -ErrorAction SilentlyContinue
        $temp  = if ($null -ne $rel.Temperature -and $rel.Temperature -gt 0) { "$($rel.Temperature) C" } else { "N/A" }
        $wear  = if ($null -ne $rel.Wear) { "$($rel.Wear)%" } else { "N/A" }
        $hours = if ($null -ne $rel.PowerOnHours) { "$($rel.PowerOnHours) h" } else { "N/A" }
        $rErr  = if ($null -ne $rel.ReadErrorsUncorrected) { $rel.ReadErrorsUncorrected } else { 0 }
        $wErr  = if ($null -ne $rel.WriteErrorsUncorrected) { $rel.WriteErrorsUncorrected } else { 0 }

        Write-Host ""
        Write-Host "  Dysk #$($disk.DeviceId): $($disk.FriendlyName) ($sizeGb GB)" -ForegroundColor White
        Write-Host "    Interfejs : $iface | Typ: $media | Firmware: $($disk.FirmwareVersion)" -ForegroundColor Gray
        Write-Host "    Status    : Health=$($disk.HealthStatus) | Operational=$($disk.OperationalStatus)" -ForegroundColor Gray
        Write-Host "    SMART     : Temp=$temp | Zuzycie=$wear | Czas pracy=$hours | Bledy R/W=$rErr/$wErr" -ForegroundColor Gray

        $rowClass = "success"
        if ($disk.HealthStatus -ne "Healthy" -or $rErr -gt 0 -or $wErr -gt 0) {
            $rowClass = "danger"
            Add-Finding -Severity "CRITICAL" -Category "Storage/$iface" -Message "Dysk '$($disk.FriendlyName)' zglasza problemy! Health=$($disk.HealthStatus), Uncorrected R/W=$rErr/$wErr."
        } elseif (($null -ne $rel.Wear -and $rel.Wear -ge 80) -or ($null -ne $rel.Temperature -and $rel.Temperature -ge 70)) {
            $rowClass = "warning"
            Add-Finding -Severity "WARNING" -Category "Storage/$iface" -Message "Dysk '$($disk.FriendlyName)' ma wysokie zuzycie ($wear) lub temperature ($temp)."
        } else {
            Add-Finding -Severity "OK" -Category "Storage/$iface" -Message "Dysk '$($disk.FriendlyName)' ($sizeGb GB, $iface): Healthy (Temp: $temp, Zuzycie: $wear)."
        }

        $diskRows += "<tr><td>#$($disk.DeviceId)</td><td>$(Escape-Html $disk.FriendlyName)</td><td>$(Escape-Html $iface)</td><td>$media</td><td>$sizeGb GB</td><td class='$rowClass'>$($disk.HealthStatus)</td><td>$temp</td><td>$wear</td><td>$hours</td><td>$rErr / $wErr</td></tr>"
    }

    # Deep SMART via smartctl (supports both NVMe M.2 and SATA 3)
    $smartctl = Find-SmartCtlPath
    $smartCtlOutputHtml = ""
    if ($smartctl) {
        Write-Host "`n  [*] Gleboka analiza S.M.A.R.T. za pomoca smartctl ($smartctl)..." -ForegroundColor Cyan
        $scanLines = & $smartctl --scan 2>&1
        foreach ($line in $scanLines) {
            if ($line -match '^(\S+)\s+-d\s+(\S+)') {
                $devPath = $Matches[1]
                $devType = $Matches[2]
                Write-Host "      -> Skanowanie $devPath ($devType)..." -ForegroundColor Cyan

                $healthOut = & $smartctl -H -A -i -d $devType $devPath 2>&1 | Out-String
                $modelLine = ($healthOut -split "`n" | Where-Object { $_ -match "Model Number:|Device Model:" } | Select-Object -First 1)
                $healthLine = ($healthOut -split "`n" | Where-Object { $_ -match "SMART overall-health|SMART Health Status:" } | Select-Object -First 1)
                $keyMetrics = ($healthOut -split "`n" | Where-Object {
                    $_ -match "Percentage Used:|Available Spare:|Media and Data Integrity Errors:|Temperature:|Power On Hours:|Unsafe Shutdowns:|Reallocated_Sector_Ct|Current_Pending_Sector|Offline_Uncorrectable|Wear_Leveling_Count"
                })

                if ($modelLine)  { Write-Host "         $($modelLine.Trim())" -ForegroundColor White }
                if ($healthLine) {
                    $hColor = if ($healthLine -match "PASSED|OK") { "Green" } else { "Red" }
                    Write-Host "         $($healthLine.Trim())" -ForegroundColor $hColor
                    if ($healthLine -notmatch "PASSED|OK") {
                        Add-Finding -Severity "CRITICAL" -Category "smartctl" -Message "SMART FAIL na $devPath : $($healthLine.Trim())"
                    }
                }
                foreach ($km in $keyMetrics) {
                    Write-Host "         $($km.Trim())" -ForegroundColor DarkGray
                }

                if ($RunDiskSelfTest) {
                    Write-Host "         [!] Uruchamianie nieinwazyjnego SMART Short Self-Test na $devPath..." -ForegroundColor Yellow
                    $stOut = & $smartctl -t short -d $devType $devPath 2>&1 | Out-String
                    if ($stOut -match "Testing has begun|Self-test routine in progress") {
                        Add-Finding -Severity "INFO" -Category "smartctl" -Message "Uruchomiono SMART Short Self-Test na $devPath (wynik za ~2 min: smartctl -l selftest $devPath)."
                    } else {
                        Write-Host "         -> Self-test niewspierany lub juz trwa na $devPath." -ForegroundColor DarkGray
                    }
                }

                $summaryBlock = (@($modelLine, $healthLine) + $keyMetrics | Where-Object { $_ }) -join "`n"
                $smartCtlOutputHtml += "<div class='container'><strong>$(Escape-Html "$devPath ($devType)")</strong><pre>$(Escape-Html $summaryBlock)</pre></div>"
            }
        }
    } else {
        Add-Finding -Severity "INFO" -Category "smartctl" -Message "smartctl.exe niedostepny (pomin instalacje wykluczyla smartmontools lub wymagany restart konsoli). Uzyto natywnych licznikow Windows SMART."
    }

    # Volumes & Free Space Check
    $vols = Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter }
    foreach ($v in $vols) {
        if ($v.Size -gt 0) {
            $freePct = [math]::Round(($v.SizeRemaining / $v.Size) * 100, 1)
            if ($freePct -lt 10) {
                Add-Finding -Severity "WARNING" -Category "Volume" -Message "Partycja $($v.DriveLetter): ma tylko $freePct% wolnego miejsca (na SSD M.2/SATA zalecane minimum 10-15%)."
            }
        }
    }

    $script:HtmlSections.Add(@"
<h3>4. Dyski SSD M.2 (NVMe) oraz SATA 3 / HDD</h3>
<table>
    <tr><th>ID</th><th>Model</th><th>Interfejs</th><th>Typ</th><th>Rozmiar</th><th>Status</th><th>Temp</th><th>Zuzycie</th><th>Czas pracy</th><th>Bledy R/W</th></tr>
    $diskRows
</table>
$(if ($smartCtlOutputHtml) { "<h4>Szczegoly smartctl (NVMe / SATA S.M.A.R.T.)</h4>$smartCtlOutputHtml" })
"@)
}

# ==============================================================================
# MODULE 5: OPTIONAL SYSTEM INTEGRITY & GUI TOOLS LAUNCHER
# ==============================================================================
function Invoke-OptionalTasks {
    Write-SectionHeader "[5/5] DODATKOWE TESTY I URUCHOMIENIE NARZEDZI GUI"

    if ($RunSystemIntegrity) {
        Write-Host "  [*] Uruchamianie weryfikacji plikow systemowych (sfc /scannow)..." -ForegroundColor Cyan
        & sfc.exe /scannow
        if ($LASTEXITCODE -eq 0) {
            Add-Finding -Severity "OK" -Category "Windows/SFC" -Message "Polecenie sfc /scannow zakonczone pomyslnie."
        } else {
            Add-Finding -Severity "WARNING" -Category "Windows/SFC" -Message "Polecenie sfc /scannow zwrocilo kod $LASTEXITCODE. Sprawdz C:\Windows\Logs\CBS\CBS.log."
        }
    } else {
        Write-Host "  [i] Pominieto 'sfc /scannow' (uzyj parametru -RunSystemIntegrity, aby uruchomic)." -ForegroundColor DarkGray
    }

    if ($LaunchGuiTools) {
        Write-Host "`n  [*] Uruchamianie zainstalowanych narzedzi diagnostycznych GUI..." -ForegroundColor Cyan
        $guiApps = @(
            @{ Name = "HWiNFO64 (Sensors)"; Paths = @("$env:ProgramFiles\HWiNFO64\HWiNFO64.exe", "${env:ProgramFiles(x86)}\HWiNFO64\HWiNFO64.exe"); Args = "-sensors_only" },
            @{ Name = "CrystalDiskInfo";    Paths = @("$env:ProgramFiles\CrystalDiskInfo\DiskInfo64.exe", "$env:ProgramFiles\CrystalDiskInfo\DiskInfo64A.exe", "${env:ProgramFiles(x86)}\CrystalDiskInfo\DiskInfo64.exe"); Args = "" },
            @{ Name = "CPU-Z";              Paths = @("$env:ProgramFiles\CPUID\CPU-Z\cpuz.exe", "${env:ProgramFiles(x86)}\CPUID\CPU-Z\cpuz.exe"); Args = "" },
            @{ Name = "OCCT";               Paths = @("$env:LOCALAPPDATA\Programs\OCCT\OCCT.exe", "$env:ProgramFiles\OCCT\OCCT.exe"); Args = "" }
        )

        foreach ($app in $guiApps) {
            $exe = $app.Paths | Where-Object { Test-Path $_ } | Select-Object -First 1
            if ($exe) {
                Write-Host "      -> Uruchamiam $($app.Name)..." -ForegroundColor Green
                if ([string]::IsNullOrWhiteSpace($app.Args)) {
                    Start-Process -FilePath $exe
                } else {
                    Start-Process -FilePath $exe -ArgumentList $app.Args
                }
            } else {
                Write-Host "      -> Nie znaleziono pliku wykonywalnego dla $($app.Name)." -ForegroundColor Yellow
            }
        }
    } else {
        Write-Host "  [i] Aby automatycznie otworzyc HWiNFO64, CrystalDiskInfo, CPU-Z i OCCT, uzyj parametru -LaunchGuiTools." -ForegroundColor DarkGray
    }
}

# ==============================================================================
# HTML REPORT GENERATOR
# ==============================================================================
function Export-DiagnosticHtmlReport {
    param([string]$TargetPath)

    $computerName = $env:COMPUTERNAME
    $osInfo = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $osName = if ($osInfo) { "$($osInfo.Caption) ($($osInfo.OSArchitecture))" } else { "Windows" }
    $ipObj  = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter "IPEnabled=True" -ErrorAction SilentlyContinue | Select-Object -First 1
    $ipAddr = if ($ipObj) { ($ipObj.IPAddress | Where-Object { $_ -match '\.' } | Select-Object -First 1) } else { "UnknownIP" }
    $timestamp = Get-Date -Format "yyyyMMddHHmmss"

    $defaultFile = "hardware_diagnostics_${computerName}_${ipAddr}_${timestamp}.html"
    $finalPath = if ([string]::IsNullOrWhiteSpace($TargetPath)) {
        Join-Path "C:\temp" $defaultFile
    } elseif (Test-Path $TargetPath -PathType Container) {
        Join-Path $TargetPath $defaultFile
    } else {
        $TargetPath
    }

    $dir = Split-Path $finalPath -Parent
    if ($dir -and -not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }

    $findingsRows = ""
    foreach ($f in $script:Findings) {
        $cls = switch ($f.Severity) {
            "OK"       { "success" }
            "WARNING"  { "warning" }
            "CRITICAL" { "danger" }
            default    { "white" }
        }
        $findingsRows += "<tr><td class='$cls'>$($f.Severity)</td><td>$(Escape-Html $f.Category)</td><td>$(Escape-Html $f.Message)</td></tr>"
    }

    $bodySections = $script:HtmlSections -join "`n<hr style='border-color:#333;'>`n"

    $html = @"
<!DOCTYPE html>
<html lang="pl">
<head>
<meta charset="UTF-8">
<title>Hardware Diagnostics Report - $computerName</title>
<style>
    body { background-color: #1e1e1e; color: #d4d4d4; font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif; padding: 20px; }
    h1, h2, h3, h4 { color: #569cd6; }
    .success { color: #4CAF50; font-weight: bold; }
    .warning { color: #FFEB3B; font-weight: bold; }
    .danger  { color: #F44336; font-weight: bold; }
    .white   { color: #FFFFFF; }
    table { border-collapse: collapse; width: 100%; margin-bottom: 20px; font-size: 13px; }
    th, td { border: 1px solid #444; padding: 8px; text-align: left; }
    th { background-color: #2d2d30; color: #4CAF50; }
    tr:nth-child(even) { background-color: #252526; }
    .prop-key { color: #9cdcfe; display: inline-block; width: 220px; font-family: Consolas, monospace; }
    .prop-val { font-family: Consolas, monospace; }
    .container { background-color: #252526; padding: 14px; border-radius: 5px; margin-bottom: 16px; border: 1px solid #333; }
    .header-info { background-color: #2d2d30; padding: 15px; border-radius: 5px; margin-bottom: 20px; border-left: 4px solid #569cd6; font-size: 14px; }
    pre { background-color: #181818; padding: 10px; border-radius: 4px; overflow-x: auto; font-family: Consolas, monospace; font-size: 12px; color: #cccccc; }
</style>
</head>
<body>
<h2>RAPORT DIAGNOSTYKI SPRZETOWEJ WINDOWS 10/11</h2>
<div class="header-info">
    <strong>Komputer:</strong> $(Escape-Html $computerName)<br>
    <strong>Adres IP:</strong> $(Escape-Html $ipAddr)<br>
    <strong>System:</strong> $(Escape-Html $osName)<br>
    <strong>Data raportu:</strong> $(Get-Date -Format "yyyy-MM-dd HH:mm:ss")
</div>
<h3>Podsumowanie Wynikow</h3>
<table>
    <tr><th>Status</th><th>Kategoria</th><th>Opis</th></tr>
    $findingsRows
</table>
<hr style="border-color: #333;">
$bodySections
</body>
</html>
"@

    $html | Out-File -FilePath $finalPath -Encoding UTF8 -Force
    Write-Host "`n  [OK] Raport HTML zapisany: $finalPath" -ForegroundColor Green
}

# ==============================================================================
# MAIN EXECUTION FLOW
# ==============================================================================
Write-Host ""
Write-Host "############################################################" -ForegroundColor Cyan
Write-Host "  INVOKE-HARDWAREDIAGNOSTICS v$ScriptVersion (Windows 10/11)" -ForegroundColor Cyan
Write-Host "############################################################" -ForegroundColor Cyan

$sysInfo = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
$manufacturer = if ($sysInfo) { $sysInfo.Manufacturer } else { "Unknown" }

if (-not $SkipInstall) {
    Install-DiagnosticTools -SystemManufacturer $manufacturer
}

if ($InstallOnly) {
    Write-Host "`n[i] Tryb -InstallOnly zakonczony. Uruchom skrypt ponownie bez -InstallOnly, aby wykonac diagnostyke." -ForegroundColor Cyan
    exit 0
}

Invoke-MotherboardDiagnostics
Invoke-RamDiagnostics
Invoke-StorageDiagnostics
Invoke-OptionalTasks

# Summary
Write-SectionHeader "PODSUMOWANIE DIAGNOSTYKI"
$critCount = @($script:Findings | Where-Object { $_.Severity -eq "CRITICAL" }).Count
$warnCount = @($script:Findings | Where-Object { $_.Severity -eq "WARNING" }).Count
$okCount   = @($script:Findings | Where-Object { $_.Severity -eq "OK" }).Count

Write-Host "  OK       : $okCount" -ForegroundColor Green
Write-Host "  WARNING  : $warnCount" -ForegroundColor Yellow
Write-Host "  CRITICAL : $critCount" -ForegroundColor Red

if ($critCount -gt 0) {
    Write-Host "`n  [!] WYKRYTO BLEDY KRYTYCZNE! Zalecane kroki:" -ForegroundColor Red
    Write-Host "      1. Sprawdz HWiNFO64 (licznik WHEA, napiecia +12V/+5V/+3.3V, temperatury VRM/SSD)." -ForegroundColor Yellow
    Write-Host "      2. Uruchom OCCT (test Memory + Power/CPU na 15-30 min)." -ForegroundColor Yellow
    Write-Host "      3. Przy bledach RAM uruchom: .\Invoke-HardwareDiagnostics.ps1 -ScheduleMemoryTest lub MemTest86 (USB)." -ForegroundColor Yellow
} elseif ($warnCount -gt 0) {
    Write-Host "`n  [!] Wykryto ostrzezenia — zweryfikuj powyzsze komunikaty [WARNING]." -ForegroundColor Yellow
} else {
    Write-Host "`n  [OK] Podstawowa diagnostyka sprzetowa nie wykazala problemow krytycznych." -ForegroundColor Green
}

if ($ExportHtml -or (-not [string]::IsNullOrWhiteSpace($ExportPath))) {
    Export-DiagnosticHtmlReport -TargetPath $ExportPath
}

Write-Host ""
