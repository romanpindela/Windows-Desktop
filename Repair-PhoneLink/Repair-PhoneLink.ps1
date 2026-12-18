<#
.SYNOPSIS
    Audits or completely resets and reinstalls Microsoft Phone Link (Microsoft.YourPhone) on Windows 10/11.

.DESCRIPTION
    Repair-PhoneLink.ps1 resolves persistent Microsoft Phone Link (formerly Your Phone) malfunctions such as
    frozen onboarding screens (e.g., stuck "Continue" button), corrupted local profiles, broken pairing states,
    or damaged AppX registrations by performing a full clean reset and fresh reinstallation from Microsoft Store.

    Workflow in -Repair mode:
      1. [1/5] Terminates running Phone Link processes (PhoneExperienceHost, YourPhone).
      2. [2/5] Removes the Microsoft.YourPhone AppX package for all users and its built-in ProvisionedPackage
               so Windows does not restore a corrupted inbox copy.
      3. [3/5] Deletes leftover local application data and profiles under %LOCALAPPDATA%\Packages\Microsoft.YourPhone_8wekyb3d8bbwe.
      4. [4/5] Purges residual current-user registry keys (YourPhone & AppModel SystemAppData).
      5. [5/5] Reinstalls the latest version of Phone Link from Microsoft Store via winget (ID: 9NMPJ99VJBWV),
               verifies installation, and optionally launches the refreshed application.

    Features:
      - Read-only -AuditOnly mode (runs without Administrator privileges).
      - Full -WhatIf / -Confirm (SupportsShouldProcess) simulation support.
      - Language-independent UAC auto-elevation using Administrators SID (S-1-5-32-544).
      - Real-time Write-Progress tracking across all 5 repair stages.
      - Dual compatibility with Windows PowerShell 5.1 and PowerShell 7+.
      - Structured logging to C:\Logs\ and structured [PSCustomObject] pipeline output.

.PARAMETER AuditOnly
    Performs a read-only audit of Phone Link processes, AppX package status, ProvisionedPackage status (when elevated),
    local AppData folders, HKCU registry keys, and winget availability without modifying the system. Aliased to -Audit.

.PARAMETER Repair
    Executes the full 5-step clean reset and Microsoft Store reinstallation of Phone Link.
    Removes Phone Link for all users and new profiles. Only the current user gets a new installation.
    Accepts Store source and package agreements. Pair the phone again after repair.
    Requires Local Administrator privileges (auto-elevates via UAC unless -NoElevation is specified).
    Aliased to -Apply and -Reinstall.

.PARAMETER NoLaunch
    Prevents automatically launching the Phone Link application after successful reinstallation in -Repair mode.

.PARAMETER NoElevation
    Disables automatic UAC relaunch in -Repair mode. Fails cleanly with an error if the current session
    is not elevated.

.PARAMETER LogPath
    Directory path where timestamped execution logs are saved. Defaults to 'C:\Logs'.

.PARAMETER NoLog
    Disables writing execution logs to disk.

.PARAMETER Help
    Displays the interactive console help screen and exits cleanly (code 0). Aliased to -h.

.EXAMPLE
    .\Repair-PhoneLink.ps1 -Help
    Displays the interactive console help screen and syntax reference.

.EXAMPLE
    .\Repair-PhoneLink.ps1 -AuditOnly
    Performs a read-only audit of Phone Link installation state, residual data, and winget readiness.

.EXAMPLE
    .\Repair-PhoneLink.ps1 -Repair -WhatIf
    Simulates all 5 clean reset and reinstallation steps without modifying packages, files, or registry keys.

.EXAMPLE
    .\Repair-PhoneLink.ps1 -Repair
    Completely resets Phone Link (processes, AppX/Provisioned packages, AppData, registry), reinstalls it via winget,
    verifies the package, and launches Phone Link.

.EXAMPLE
    .\Repair-PhoneLink.ps1 -Repair -NoLaunch -NoElevation -Confirm:$false
    Runs a repair without launching the app or triggering interactive UAC (for elevated user sessions).

.EXAMPLE
    .\Invoke-GitHubScript.ps1 -UrlToDownload "https://github.com/romanpindela/Windows-Desktop/blob/main/Repair-PhoneLink/Repair-PhoneLink.ps1" -ScriptArgs "-AuditOnly"
    Downloads and executes Repair-PhoneLink.ps1 in audit mode directly from GitHub.

.NOTES
    Author:        Roman Pindela
    Email:         roman.pindela@gmail.com
    GitHub:        https://github.com/romanpindela
    Version:       1.0.0
    Last Modified: 2026-12-18
    Requirements:  Windows 10/11, PowerShell 5.1+ / PowerShell 7+, winget (App Installer) for reinstallation
#>

[CmdletBinding(DefaultParameterSetName = 'Help', SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param (
    [Parameter(ParameterSetName = 'Audit', Mandatory = $true, HelpMessage = 'Run read-only audit of Phone Link state and prerequisites.')]
    [Alias('Audit')]
    [switch]$AuditOnly,

    [Parameter(ParameterSetName = 'Repair', Mandatory = $true, HelpMessage = 'Perform full clean reset and reinstallation of Phone Link.')]
    [Alias('Apply', 'Reinstall')]
    [switch]$Repair,

    [Parameter(ParameterSetName = 'Repair', Mandatory = $false, HelpMessage = 'Skip launching Phone Link after successful reinstallation.')]
    [switch]$NoLaunch,

    [Parameter(ParameterSetName = 'Repair', Mandatory = $false, HelpMessage = 'Disable automatic UAC relaunch when not elevated.')]
    [switch]$NoElevation,

    [Parameter(ParameterSetName = 'Repair', DontShow = $true)]
    [string]$OriginalUserSid,

    [Parameter(ParameterSetName = 'Audit', Mandatory = $false, HelpMessage = 'Directory for log files.')]
    [Parameter(ParameterSetName = 'Repair', Mandatory = $false, HelpMessage = 'Directory for log files.')]
    [ValidateNotNullOrEmpty()]
    [string]$LogPath = 'C:\Logs',

    [Parameter(ParameterSetName = 'Audit', Mandatory = $false, HelpMessage = 'Disable file logging.')]
    [Parameter(ParameterSetName = 'Repair', Mandatory = $false, HelpMessage = 'Disable file logging.')]
    [switch]$NoLog,

    [Parameter(ParameterSetName = 'Help', Mandatory = $false)]
    [Alias('h')]
    [switch]$Help
)

begin {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    #region Constants & Script State
    $Script:ScriptName      = 'Repair-PhoneLink'
    $Script:ScriptVersion   = '1.0.0'
    $Script:PackageName     = 'Microsoft.YourPhone'
    $Script:PackageFamily   = 'Microsoft.YourPhone_8wekyb3d8bbwe'
    $Script:StoreId         = '9NMPJ99VJBWV'
    $Script:ProcessNames    = @('PhoneExperienceHost', 'YourPhone')
    $Script:RegistryPaths   = @(
        'HKCU:\Software\Microsoft\YourPhone',
        'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\Microsoft.YourPhone_8wekyb3d8bbwe'
    )
    $Script:LogFilePath     = $null
    #endregion Constants & Script State

    #region Helper Functions
    function Initialize-LogFile {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory = $true)]
            [ValidateNotNullOrEmpty()]
            [string]$DirectoryPath
        )

        if (-not (Test-Path -LiteralPath $DirectoryPath)) {
            New-Item -Path $DirectoryPath -ItemType Directory -Force | Out-Null
        }

        $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $fileName  = '{0}-{1}-{2}-{3}.log' -f $timestamp, $Script:ScriptName, $env:COMPUTERNAME, $env:USERNAME
        $Script:LogFilePath = Join-Path -Path (Get-Item -LiteralPath $DirectoryPath).FullName -ChildPath $fileName

        $header = '[{0}] [INFO] Log initialized for {1} v{2} on {3} (User: {4})' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Script:ScriptName, $Script:ScriptVersion, $env:COMPUTERNAME, $env:USERNAME
        [System.IO.File]::AppendAllText($Script:LogFilePath, $header + [Environment]::NewLine, [System.Text.Encoding]::UTF8)
    }

    function Write-PhoneLinkLog {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive color-coded console UI is required by repository standard.')]
        [CmdletBinding()]
        param (
            [Parameter(Mandatory = $true)]
            [ValidateNotNullOrEmpty()]
            [string]$Message,

            [Parameter(Mandatory = $false)]
            [ValidateSet('INFO', 'WARN', 'ERROR', 'SUCCESS', 'STEP')]
            [string]$Level = 'INFO'
        )

        $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        $line      = '[{0}] [{1}] {2}' -f $timestamp, $Level, $Message

        $color = switch ($Level) {
            'INFO'    { 'Gray' }
            'WARN'    { 'Yellow' }
            'ERROR'   { 'Red' }
            'SUCCESS' { 'Green' }
            'STEP'    { 'Cyan' }
        }

        Write-Host $line -ForegroundColor $color

        if (-not [string]::IsNullOrWhiteSpace($Script:LogFilePath)) {
            try {
                [System.IO.File]::AppendAllText($Script:LogFilePath, $line + [Environment]::NewLine, [System.Text.Encoding]::UTF8)
            }
            catch {
                Write-Warning ("Failed to write to log file '{0}': {1}" -f $Script:LogFilePath, $_.Exception.Message)
            }
        }
    }

    function Test-IsAdministrator {
        [CmdletBinding()]
        [OutputType([bool])]
        param ()

        $identity  = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object -TypeName System.Security.Principal.WindowsPrincipal -ArgumentList $identity
        $adminSid  = New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList 'S-1-5-32-544'
        return $principal.IsInRole($adminSid)
    }

    function Invoke-SelfElevation {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory = $true)]
            [string]$ScriptPath,

            [Parameter(Mandatory = $true)]
            [hashtable]$BoundParams
        )

        $hostName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
        $userSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $arguments = @('-NoProfile', '-Command', '&', ("'{0}'" -f $ScriptPath.Replace("'", "''")), '-Repair', '-NoElevation', '-Confirm:$false', '-OriginalUserSid', $userSid)
        if ($BoundParams['NoLaunch']) { $arguments += '-NoLaunch' }
        if ($BoundParams['NoLog']) { $arguments += '-NoLog' }
        if ($BoundParams['LogPath']) {
            $directory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($BoundParams['LogPath'])
            if ($directory.Contains('"')) { throw 'Invalid log directory.' }
            $arguments += @('-LogPath', ("'{0}'" -f $directory.Replace("'", "''")))
        }
        Write-PhoneLinkLog -Message 'Requesting administrator privileges for the same Windows account.' -Level WARN
        $proc = Start-Process -FilePath (Join-Path $PSHOME $hostName) -ArgumentList $arguments -Verb RunAs -PassThru -Wait
        exit $proc.ExitCode
    }

    function Initialize-AppxCompatibility {
        [CmdletBinding()]
        param ()

        if ($PSVersionTable.PSEdition -eq 'Core' -and -not (Get-Command -Name 'Get-AppxPackage' -ErrorAction SilentlyContinue)) {
            try {
                Import-Module -Name 'Appx' -UseWindowsPowerShell -WarningAction SilentlyContinue -ErrorAction Stop
            }
            catch {
                Write-Verbose ("Could not import Appx module via Windows PowerShell compatibility: {0}" -f $_.Exception.Message)
            }
        }
    }

    function Show-ScriptHelp {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive color-coded console help screen is required by repository standard.')]
        [CmdletBinding()]
        param ()

        Write-Host ''
        Write-Host '=========================================================================' -ForegroundColor Cyan
        Write-Host ("  {0} v{1} - Microsoft Phone Link Clean Reset & Reinstall" -f $Script:ScriptName, $Script:ScriptVersion) -ForegroundColor White
        Write-Host '=========================================================================' -ForegroundColor Cyan
        Write-Host ''
        Write-Host 'DESCRIPTION:' -ForegroundColor Yellow
        Write-Host '  Audits or performs a complete clean reset and reinstallation of Microsoft' -ForegroundColor Gray
        Write-Host '  Phone Link (Microsoft.YourPhone) by stopping processes, removing AppX and' -ForegroundColor Gray
        Write-Host '  Provisioned packages, clearing AppData/registry leftovers, and reinstalling' -ForegroundColor Gray
        Write-Host '  the latest release from Microsoft Store via winget (ID: 9NMPJ99VJBWV).' -ForegroundColor Gray
        Write-Host ''
        Write-Host '  WARNING: Removes Phone Link for ALL accounts and new profiles.' -ForegroundColor Yellow
        Write-Host '  Clears local data and reinstalls only for the current account. Pair again after repair.' -ForegroundColor Yellow
        Write-Host 'USAGE:' -ForegroundColor Yellow
        Write-Host '  .\Repair-PhoneLink.ps1 -AuditOnly [-LogPath <Dir>] [-NoLog]' -ForegroundColor Green
        Write-Host '  .\Repair-PhoneLink.ps1 -Repair [-NoLaunch] [-NoElevation] [-WhatIf] [-Confirm]' -ForegroundColor Green
        Write-Host '  .\Repair-PhoneLink.ps1 -Help' -ForegroundColor Green
        Write-Host ''
        Write-Host 'PARAMETERS:' -ForegroundColor Yellow
        Write-Host '  -AuditOnly (-Audit)        Read-only inspection of Phone Link packages, processes, AppData, registry, and winget.' -ForegroundColor Gray
        Write-Host '  -Repair (-Apply/-Reinstall) Full 5-step clean reset and Microsoft Store reinstallation (Admin required).' -ForegroundColor Gray
        Write-Host '  -NoLaunch                  Do not automatically launch Phone Link after reinstallation.' -ForegroundColor Gray
        Write-Host '  -NoElevation               Disable automatic UAC relaunch; fail cleanly if not elevated.' -ForegroundColor Gray
        Write-Host '  -LogPath <String>          Log directory path (default: C:\Logs).' -ForegroundColor Gray
        Write-Host '  -NoLog                     Disable writing execution logs to disk.' -ForegroundColor Gray
        Write-Host '  -WhatIf / -Confirm         Simulate or confirm destructive operations before executing.' -ForegroundColor Gray
        Write-Host '  -Help (-h)                 Show this help screen and exit cleanly (code 0).' -ForegroundColor Gray
        Write-Host ''
        Write-Host 'EXAMPLES:' -ForegroundColor Yellow
        Write-Host '  .\Repair-PhoneLink.ps1 -AuditOnly' -ForegroundColor DarkCyan
        Write-Host '  .\Repair-PhoneLink.ps1 -Repair -WhatIf' -ForegroundColor DarkCyan
        Write-Host '  .\Repair-PhoneLink.ps1 -Repair' -ForegroundColor DarkCyan
        Write-Host '  .\Repair-PhoneLink.ps1 -Repair -NoLaunch -NoElevation -Confirm:$false' -ForegroundColor DarkCyan
        Write-Host ''
        Write-Host ("Author: Roman Pindela | Email: roman.pindela@gmail.com | GitHub: https://github.com/romanpindela") -ForegroundColor DarkGray
        Write-Host ''
    }

    function Get-PhoneLinkState {
        [CmdletBinding()]
        [OutputType([PSCustomObject])]
        param (
            [Parameter(Mandatory = $false)]
            [bool]$IsAdmin = $false
        )

        $runningProcs = @(
            foreach ($procName in $Script:ProcessNames) {
                Get-Process -Name $procName -ErrorAction SilentlyContinue
            }
        )

        $currentUserPkgs = @(Get-AppxPackage -Name $Script:PackageName -ErrorAction Stop |
            Where-Object { $_.PackageFamilyName -eq $Script:PackageFamily })
        $provisionedPkgs = @()
        $provisionedChecked = $false
        if ($IsAdmin) {
            try {
                $provisionedPkgs = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop |
                    Where-Object { $_.DisplayName -eq $Script:PackageName -and $_.PackageName -like '*_8wekyb3d8bbwe' })
                $provisionedChecked = $true
            }
            catch {
                if ($Repair) { throw }
                Write-PhoneLinkLog -Message $_.Exception.Message -Level WARN
            }
        }
        $dataFolders = @()
        if (Test-Path -LiteralPath $Script:DataPath) {
            $dataFolders = @(Get-Item -LiteralPath $Script:DataPath -Force)
        }
        $existingRegPaths = @(
            foreach ($regPath in $Script:RegistryPaths) {
                if (Test-Path -LiteralPath $regPath) {
                    $regPath
                }
            }
        )

        $wingetCmd = Get-Command -Name 'winget.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        return [PSCustomObject]@{
            RunningProcesses     = $runningProcs
            RunningProcessCount  = $runningProcs.Count
            IsInstalled          = ($currentUserPkgs.Count -gt 0)
            Version              = if ($currentUserPkgs.Count) { [string]$currentUserPkgs[0].Version } else { $null }
            Healthy              = ($currentUserPkgs.Count -gt 0 -and [string]$currentUserPkgs[0].Status -eq 'Ok')
            ProvisionedChecked   = $provisionedChecked
            ProvisionedPackages  = $provisionedPkgs
            ProvisionedCount     = $provisionedPkgs.Count
            DataFolders          = $dataFolders
            DataFolderCount      = $dataFolders.Count
            RegistryKeys         = $existingRegPaths
            RegistryKeyCount     = $existingRegPaths.Count
            WingetAvailable      = ($null -ne $wingetCmd)
            WingetPath           = if ($null -ne $wingetCmd) { $wingetCmd.Source } else { $null }
        }
    }

    function Invoke-PhoneLinkStore {
        param([string]$Executable, [ValidateSet('show','install')][string]$Action)

        $storeArgs = @($Action, '--id', $Script:StoreId, '--exact', '--source', 'msstore',
                       '--accept-source-agreements', '--disable-interactivity')
        if ($Action -eq 'install') { $storeArgs += @('--accept-package-agreements', '--force') }
        Write-PhoneLinkLog -Message ("winget {0}" -f ($storeArgs -join ' '))
        $PSNativeCommandUseErrorActionPreference = $false
        & $Executable @storeArgs | ForEach-Object {
            if (-not [string]::IsNullOrWhiteSpace($_)) { Write-PhoneLinkLog -Message $_ }
        }
        return $LASTEXITCODE
    }

    function Test-PhoneLinkDirectory {
        param([System.IO.DirectoryInfo]$Directory)
        # Windows PowerShell 5.1 can follow directory junctions during recursive deletion.
        if ($Directory.Attributes -band [IO.FileAttributes]::ReparsePoint) { return $false }
        foreach ($child in $Directory.EnumerateDirectories()) {
            if (-not (Test-PhoneLinkDirectory -Directory $child)) { return $false }
        }
        return $true
    }

    #endregion Helper Functions

    if (-not ($Repair -or $AuditOnly)) {
        Show-ScriptHelp
        exit 0
    }

    $Script:IsAdmin = Test-IsAdministrator
    $Script:DataPath = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) "Packages\$Script:PackageFamily"
    if ($Repair) {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        if ($identity.IsSystem -or ($OriginalUserSid -and $OriginalUserSid -ne $identity.User.Value)) {
            throw 'Run repair as the affected Windows user. SYSTEM and alternate UAC accounts are unsupported.'
        }
        $action = 'Check Store, stop Phone Link, remove AppX for ALL users and provisioning for new users, erase current AppData and HKCU settings, accept Store agreements and reinstall for the current user'
        if (-not $PSCmdlet.ShouldProcess($identity.Name, $action)) {
            [PSCustomObject]@{ Mode = 'Repair'; Status = if ($WhatIfPreference) { 'Simulated' } else { 'Cancelled' }; LogFile = $null }
            exit 0
        }
        # The complete workflow has already been confirmed, including when relaunched via UAC.
        $ConfirmPreference = 'None'
        if (-not $Script:IsAdmin) {
            if ($NoElevation -or -not $PSCommandPath) { throw 'Repair requires an elevated PowerShell session.' }
            Invoke-SelfElevation -ScriptPath $PSCommandPath -BoundParams $PSBoundParameters
        }
    }

    Initialize-AppxCompatibility
    if (-not $NoLog -and -not $WhatIfPreference) {
        try {
            Initialize-LogFile -DirectoryPath $LogPath
        }
        catch {
            Write-Warning ("Could not initialize log file in '{0}': {1}. Continuing without file logging." -f $LogPath, $_.Exception.Message)
            $Script:LogFilePath = $null
        }
    }
}

process {
    $progressActivity = 'Repairing Microsoft Phone Link'

    try {
        if ($PSCmdlet.ParameterSetName -eq 'Audit') {
            Write-PhoneLinkLog -Message ("Starting read-only Phone Link audit on {0} (Elevated: {1})..." -f $env:COMPUTERNAME, $Script:IsAdmin) -Level 'STEP'
            $state = Get-PhoneLinkState -IsAdmin $Script:IsAdmin

            Write-PhoneLinkLog -Message ("Installed AppX Package : {0} (Version: {1})" -f $state.IsInstalled, $(if ($state.Version) { $state.Version } else { 'N/A' })) -Level 'INFO'
            Write-PhoneLinkLog -Message ("Running Processes      : {0}" -f $state.RunningProcessCount) -Level 'INFO'
            if ($state.ProvisionedChecked) {
                Write-PhoneLinkLog -Message ("Provisioned Package    : {0}" -f ($state.ProvisionedCount -gt 0)) -Level 'INFO'
            }
            else {
                Write-PhoneLinkLog -Message 'Provisioned Package    : Not checked (requires Administrator privileges)' -Level 'WARN'
            }
            Write-PhoneLinkLog -Message ("Local AppData Folders  : {0}" -f $state.DataFolderCount) -Level 'INFO'
            Write-PhoneLinkLog -Message ("HKCU Registry Keys     : {0}" -f $state.RegistryKeyCount) -Level 'INFO'
            Write-PhoneLinkLog -Message ("winget Available       : {0}" -f $state.WingetAvailable) -Level $(if ($state.WingetAvailable) { 'SUCCESS' } else { 'WARN' })

            return [PSCustomObject]@{
                ComputerName           = $env:COMPUTERNAME
                UserName               = $env:USERNAME
                Mode                   = 'AuditOnly'
                Timestamp              = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
                IsElevated             = $Script:IsAdmin
                PackageInstalledBefore = $state.IsInstalled
                VersionBefore          = $state.Version
                ProvisionedBefore      = if ($state.ProvisionedChecked) { ($state.ProvisionedCount -gt 0) } else { $null }
                RunningProcessesBefore = $state.RunningProcessCount
                AppDataFoldersBefore   = $state.DataFolderCount
                RegistryKeysBefore     = $state.RegistryKeyCount
                ProcessesStopped       = 0
                PackagesRemoved        = 0
                ProvisionedRemoved     = 0
                FoldersRemoved         = 0
                RegistryKeysRemoved    = 0
                WingetAvailable        = $state.WingetAvailable
                WingetExitCode         = $null
                PackageInstalledAfter  = $state.IsInstalled
                VersionAfter           = $state.Version
                Launched               = $false
                Status                 = if ($state.Healthy -and $state.WingetAvailable) { 'Ready' } elseif (-not $state.WingetAvailable) { 'WingetMissing' } elseif ($state.IsInstalled) { 'Unhealthy' } else { 'NotInstalled' }
                LogFile                = $Script:LogFilePath
            }
        }

        if ($PSCmdlet.ParameterSetName -eq 'Repair') {
            Write-PhoneLinkLog -Message ("=== Starting clean reset & reinstallation of Microsoft Phone Link on {0} ===" -f $env:COMPUTERNAME) -Level 'STEP'
            $beforeState = Get-PhoneLinkState -IsAdmin $Script:IsAdmin

            if (-not $beforeState.WingetAvailable) { throw 'Install App Installer before repair. No packages were removed.' }
            $installed = @(Get-AppxPackage -AllUsers -Name $Script:PackageName -ErrorAction Stop |
                Where-Object { $_.PackageFamilyName -eq $Script:PackageFamily })
            if ((Invoke-PhoneLinkStore -Executable $beforeState.WingetPath -Action show) -ne 0) {
                throw 'Microsoft Store lookup failed. No packages were removed.'
            }

            $processesStopped = $packagesRemoved = $provisionedRemoved = $foldersRemoved = $regKeysRemoved = 0
            $cleanupErrors = [Collections.Generic.List[string]]::new()
            $step = '[1/5] Stopping Phone Link processes'
            Write-Progress -Activity $progressActivity -Status $step -PercentComplete 10
            Write-PhoneLinkLog -Message $step -Level STEP
            foreach ($proc in $beforeState.RunningProcesses) {
                if (-not $proc.HasExited) {
                    Stop-Process -InputObject $proc -Force
                    if (-not $proc.WaitForExit(5000)) { throw "Process $($proc.Id) did not exit." }
                    $processesStopped++
                }
            }

            $step = '[2/5] Removing packages for all users and provisioning for new profiles'
            Write-Progress -Activity $progressActivity -Status $step -PercentComplete 30
            Write-PhoneLinkLog -Message $step -Level STEP
            foreach ($pkg in $installed) {
                try {
                    Write-PhoneLinkLog -Message $pkg.PackageFullName
                    Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction Stop
                    $packagesRemoved++
                }
                catch { $cleanupErrors.Add($_.Exception.Message) }
            }
            foreach ($pkg in $beforeState.ProvisionedPackages) {
                try {
                    Write-PhoneLinkLog -Message $pkg.PackageName
                    Remove-AppxProvisionedPackage -Online -PackageName $pkg.PackageName -ErrorAction Stop | Out-Null
                    $provisionedRemoved++
                }
                catch { $cleanupErrors.Add($_.Exception.Message) }
            }

            # Continue to reinstallation even when a leftover cannot be removed.
            $step = '[3/5] Removing local Phone Link data'
            Write-Progress -Activity $progressActivity -Status $step -PercentComplete 50
            Write-PhoneLinkLog -Message $step -Level STEP
            try {
                if (Get-AppxPackage -Name $Script:PackageName -ErrorAction Stop) {
                    throw 'Phone Link is still registered. Skipping manual profile cleanup.'
                }
                if (Test-Path -LiteralPath $Script:DataPath) {
                    $folder = Get-Item -LiteralPath $Script:DataPath -Force
                    if (($folder.Parent.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
                        -not (Test-PhoneLinkDirectory -Directory $folder)) {
                        throw "Refusing to traverse a reparse point in $Script:DataPath"
                    }
                    Remove-Item -LiteralPath $Script:DataPath -Recurse -Force
                    $foldersRemoved++
                }
            }
            catch { $cleanupErrors.Add($_.Exception.Message) }

            $step = '[4/5] Removing current-user registry leftovers'
            Write-Progress -Activity $progressActivity -Status $step -PercentComplete 70
            Write-PhoneLinkLog -Message $step -Level STEP
            if ($cleanupErrors.Count -eq 0) {
                foreach ($key in $Script:RegistryPaths) {
                    try {
                        if (Test-Path -LiteralPath $key) {
                            Remove-Item -LiteralPath $key -Recurse -Force
                            $regKeysRemoved++
                        }
                    }
                    catch { $cleanupErrors.Add($_.Exception.Message) }
                }
            }
            foreach ($issue in $cleanupErrors) { Write-PhoneLinkLog -Message $issue -Level WARN }

            $step = '[5/5] Installing Phone Link from Microsoft Store'
            Write-Progress -Activity $progressActivity -Status $step -PercentComplete 85
            Write-PhoneLinkLog -Message $step -Level STEP
            $exitCode = Invoke-PhoneLinkStore -Executable $beforeState.WingetPath -Action install
            for ($attempt = 0; $attempt -lt 6; $attempt++) {
                $afterState = Get-PhoneLinkState -IsAdmin $false
                if ($afterState.Healthy -or $exitCode -ne 0) { break }
                if ($attempt -lt 5) { Start-Sleep -Seconds 2 }
            }
            $launched = $false
            if ($exitCode -ne 0 -or -not $afterState.Healthy) {
                throw "Phone Link installation failed verification (winget exit $exitCode). Install manually from https://apps.microsoft.com/detail/$Script:StoreId"
            }
            if ($cleanupErrors.Count) { throw 'Phone Link is installed but the reset was incomplete. Review cleanup warnings.' }
            $status = 'Success'
            Write-PhoneLinkLog -Message "Verified Phone Link $($afterState.Version) for $env:USERNAME." -Level SUCCESS
            if (-not $NoLaunch) {
                try {
                    Start-Process -FilePath 'explorer.exe' -ArgumentList "shell:AppsFolder\$Script:PackageFamily!App"
                    $launched = $true
                }
                catch { Write-PhoneLinkLog -Message $_.Exception.Message -Level WARN }
            }

            return [PSCustomObject]@{
                ComputerName           = $env:COMPUTERNAME
                UserName               = $env:USERNAME
                Mode                   = 'Repair'
                Timestamp              = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
                IsElevated             = $Script:IsAdmin
                PackageInstalledBefore = $beforeState.IsInstalled
                VersionBefore          = $beforeState.Version
                ProvisionedBefore      = if ($beforeState.ProvisionedChecked) { ($beforeState.ProvisionedCount -gt 0) } else { $null }
                RunningProcessesBefore = $beforeState.RunningProcessCount
                AppDataFoldersBefore   = $beforeState.DataFolderCount
                RegistryKeysBefore     = $beforeState.RegistryKeyCount
                ProcessesStopped       = $processesStopped
                PackagesRemoved        = $packagesRemoved
                ProvisionedRemoved     = $provisionedRemoved
                FoldersRemoved         = $foldersRemoved
                RegistryKeysRemoved    = $regKeysRemoved
                WingetAvailable        = $beforeState.WingetAvailable
                WingetExitCode         = $exitCode
                PackageInstalledAfter  = $afterState.IsInstalled
                VersionAfter           = $afterState.Version
                Launched               = $launched
                Status                 = $status
                LogFile                = $Script:LogFilePath
            }
        }
    }
    catch {
        Write-PhoneLinkLog -Message ("Operation failed: {0}" -f $_.Exception.Message) -Level 'ERROR'
        throw
    }
    finally {
        Write-Progress -Activity $progressActivity -Completed
    }
}

end {
    if (-not [string]::IsNullOrWhiteSpace($Script:LogFilePath)) {
        Write-PhoneLinkLog -Message ("Execution finished. Log saved to: {0}" -f $Script:LogFilePath) -Level 'INFO'
    }
}
