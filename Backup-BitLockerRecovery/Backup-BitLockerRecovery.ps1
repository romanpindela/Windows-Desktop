<#
.SYNOPSIS
    Exports BitLocker recovery keys to an ACL-hardened TXT report, optionally backs them up to Active
    Directory and Microsoft Entra ID, and displays a detailed scope-of-success execution report.

.DESCRIPTION
    Backup-BitLockerRecovery.ps1 is an enterprise-grade Windows 10, Windows 11, and Windows Server
    utility that discovers BitLocker volumes, extracts RecoveryPassword / NumericalPassword key
    protectors, writes a verified timestamped TXT report, and optionally escrows keys to Active
    Directory (Backup-BitLockerKeyProtector) and/or Microsoft Entra ID (BackupToAAD-BitLockerKeyProtector).

    Key capabilities:
      - Language-independent administrator elevation check using Well-Known SID S-1-5-32-544
        with automatic UAC relaunch (can be bypassed with -SkipAdminCheck for dry-runs/testing).
      - Local TXT export with on-disk file existence, byte-size, and SHA-256 hash verification.
      - Automatic SID-based NTFS ACL hardening on the exported TXT file (SYSTEM, S-1-5-32-544,
        and current user SID) unless -NoAclRestriction is specified.
      - Optional creation of missing RecoveryPassword protectors (-CreateMissingRecoveryKey).
      - Optional Active Directory (-BackupToAD) and Microsoft Entra ID (-BackupToEntraID) escrow.
      - Detailed, colorized console report classifying the overall result (FULL SUCCESS,
        PARTIAL SUCCESS, NO BITLOCKER VOLUMES, WHATIF / SIMULATION, or FAILED) along with exact
        per-stage and per-volume scope metrics and actionable recommendations.
      - Security-first logging to C:\Logs\ (recovery passwords are NEVER written to log files).
      - Full -WhatIf / -Confirm support via SupportsShouldProcess and structured -PassThru output.

.PARAMETER Export
    Executes the BitLocker recovery key backup and reporting workflow.
    Running the script without any parameters or with -Help displays usage help and exits safely.
    Aliases: -Run, -Backup.

.PARAMETER OutputPath
    Target directory where the timestamped TXT recovery key report will be saved.
    Default: "$env:USERPROFILE\Documents\BitLockerRecovery"

.PARAMETER MountPoint
    Optional array of specific drive letters or mount points (e.g., 'C:', 'D:') to process.
    When omitted, all BitLocker volumes returned by Get-BitLockerVolume are inspected.

.PARAMETER BackupToAD
    When specified, backs up each discovered recovery key protector to Active Directory via
    Backup-BitLockerKeyProtector.

.PARAMETER BackupToEntraID
    When specified, backs up each discovered recovery key protector to Microsoft Entra ID (Azure AD)
    via BackupToAAD-BitLockerKeyProtector.

.PARAMETER CreateMissingRecoveryKey
    When specified, adds a new RecoveryPassword protector to encrypted or protected volumes that
    currently have no RecoveryPassword / NumericalPassword protector.

.PARAMETER NoAclRestriction
    When specified, skips restricting NTFS permissions on the generated TXT file.
    By default, the exported TXT file ACL is locked down to SYSTEM, Built-in Administrators
    (S-1-5-32-544), and the current user SID.

.PARAMETER ShowKeysInConsole
    When specified, prints full 48-digit recovery passwords in the console summary report.
    By default, console previews are masked (e.g., 123456-******-...-654321) to prevent
    shoulder-surfing while full keys are written to the protected TXT file.

.PARAMETER LogDirectory
    Directory where timestamped execution logs are written.
    Default: "C:\Logs"

.PARAMETER PassThru
    Emits the structured [PSCustomObject] execution report (including per-volume and per-protector
    results) to the PowerShell pipeline.

.PARAMETER SkipAdminCheck
    Bypasses the mandatory SID S-1-5-32-544 elevation check and automatic UAC relaunch.

.PARAMETER Help
    Displays formatted console help documentation and exits cleanly. Alias: -h.

.EXAMPLE
    .\Backup-BitLockerRecovery.ps1 -Help
    Displays syntax, parameters, scope classification rules, and usage examples.

.EXAMPLE
    .\Backup-BitLockerRecovery.ps1 -Export
    Exports recovery keys for all BitLocker volumes to the default Documents\BitLockerRecovery
    folder, applies NTFS ACL hardening, and displays the detailed scope report.

.EXAMPLE
    .\Backup-BitLockerRecovery.ps1 -OutputPath "C:\BitLockerKeys" -BackupToAD -BackupToEntraID
    Exports recovery keys to C:\BitLockerKeys, backs up protectors to both Active Directory and
    Microsoft Entra ID, and displays a per-volume scope summary.

.EXAMPLE
    .\Backup-BitLockerRecovery.ps1 -Export -MountPoint "C:" -CreateMissingRecoveryKey -WhatIf
    Simulates backing up volume C: and creating a missing recovery password without modifying
    system state or writing files.

.EXAMPLE
    $report = .\Backup-BitLockerRecovery.ps1 -Export -PassThru
    $report.OverallStatus
    $report.Volumes | Format-Table MountPoint, LocalExportStatus, AdBackupStatus, RecoveryKeyCount
    Captures the structured execution report object for automation or compliance pipelines.

.EXAMPLE
    .\Invoke-GitHubScript.ps1 -UrlToDownload "https://github.com/romanpindela/Windows-Desktop/blob/main/Backup-BitLockerRecovery/Backup-BitLockerRecovery.ps1" -ScriptArgs "-Help"
    Downloads and displays help for Backup-BitLockerRecovery.ps1 directly from GitHub.

.NOTES
    Author:        Roman Pindela
    Email:         roman.pindela@gmail.com
    GitHub:        https://github.com/romanpindela
    LinkedIn:      https://www.linkedin.com/in/romanmaksymilianpindela/
    Repository:    Windows-Desktop
    Version:       1.0.0
    Last Modified: 2026-11-30
    Requires:      Windows 10 / 11 / Windows Server 2016+, PowerShell 5.1+ or 7+, BitLocker Module
#>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param (
    [Parameter(Mandatory = $false)]
    [Alias('Run', 'Backup')]
    [switch]$Export,

    [Parameter(Mandatory = $false)]
    [ValidateNotNullOrEmpty()]
    [string]$OutputPath = (Join-Path -Path $env:USERPROFILE -ChildPath 'Documents\BitLockerRecovery'),

    [Parameter(Mandatory = $false)]
    [ValidateNotNullOrEmpty()]
    [string[]]$MountPoint,

    [Parameter(Mandatory = $false)]
    [switch]$BackupToAD,

    [Parameter(Mandatory = $false)]
    [switch]$BackupToEntraID,

    [Parameter(Mandatory = $false)]
    [switch]$CreateMissingRecoveryKey,

    [Parameter(Mandatory = $false)]
    [switch]$NoAclRestriction,

    [Parameter(Mandatory = $false)]
    [switch]$ShowKeysInConsole,

    [Parameter(Mandatory = $false)]
    [ValidateNotNullOrEmpty()]
    [string]$LogDirectory = 'C:\Logs',

    [Parameter(Mandatory = $false)]
    [switch]$PassThru,

    [Parameter(Mandatory = $false)]
    [switch]$SkipAdminCheck,

    [Parameter(Mandatory = $false)]
    [Alias('h')]
    [switch]$Help
)

begin {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    $script:ScriptName      = 'Backup-BitLockerRecovery'
    $script:ScriptVersion   = '1.0.0'
    $script:StartTime       = Get-Date
    $script:TimestampFile   = $script:StartTime.ToString('yyyyMMdd-HHmmss')
    $script:TimestampReport = $script:StartTime.ToString('yyyyMMdd_HHmmss')
    $script:LogFilePath     = $null
    $script:ShouldExit      = $false
    $script:ExitCode        = 0

    # --------------------------------------------------------------------------
    # Helper Functions (Approved PowerShell Verbs)
    # --------------------------------------------------------------------------

    function Show-ScriptHelp {
        [CmdletBinding()]
        param ()

        Write-Host ''
        Write-Host '==============================================================================' -ForegroundColor Cyan
        Write-Host "  $($script:ScriptName).ps1  (v$($script:ScriptVersion))" -ForegroundColor White
        Write-Host '  BitLocker Recovery Key Backup & Detailed Scope Reporting Utility' -ForegroundColor Gray
        Write-Host '==============================================================================' -ForegroundColor Cyan
        Write-Host ''
        Write-Host 'SYNOPSIS' -ForegroundColor Yellow
        Write-Host '  Exports BitLocker recovery keys (RecoveryPassword / NumericalPassword) to an'
        Write-Host '  ACL-hardened TXT file, optionally escrows them to Active Directory and/or'
        Write-Host '  Microsoft Entra ID, and prints a detailed scope-of-success execution report.'
        Write-Host ''
        Write-Host 'SYNTAX' -ForegroundColor Yellow
        Write-Host '  .\Backup-BitLockerRecovery.ps1 -Export [-OutputPath <String>] [-MountPoint <String[]>]' -ForegroundColor Green
        Write-Host '      [-BackupToAD] [-BackupToEntraID] [-CreateMissingRecoveryKey] [-NoAclRestriction]' -ForegroundColor Green
        Write-Host '      [-ShowKeysInConsole] [-LogDirectory <String>] [-PassThru] [-WhatIf] [-Confirm]' -ForegroundColor Green
        Write-Host ''
        Write-Host 'PARAMETERS' -ForegroundColor Yellow
        Write-Host '  -Export (-Run, -Backup)      Execute backup and scope report workflow.'
        Write-Host '  -OutputPath <String>         Target directory for TXT report'
        Write-Host '                               (Default: $env:USERPROFILE\Documents\BitLockerRecovery).'
        Write-Host '  -MountPoint <String[]>       Specific volume(s) to process (e.g., "C:", "D:").'
        Write-Host '  -BackupToAD                  Escrow recovery keys to Active Directory.'
        Write-Host '  -BackupToEntraID             Escrow recovery keys to Microsoft Entra ID (Azure AD).'
        Write-Host '  -CreateMissingRecoveryKey    Generate a RecoveryPassword if an encrypted volume lacks one.'
        Write-Host '  -NoAclRestriction            Skip locking down NTFS permissions on the output TXT file.'
        Write-Host '  -ShowKeysInConsole           Display full 48-digit keys in console (masked by default).'
        Write-Host '  -LogDirectory <String>       Directory for execution logs (Default: C:\Logs).'
        Write-Host '  -PassThru                    Return structured [PSCustomObject] report to the pipeline.'
        Write-Host '  -SkipAdminCheck              Bypass SID S-1-5-32-544 elevation check.'
        Write-Host '  -WhatIf / -Confirm           Preview or confirm write/escrow operations safely.'
        Write-Host '  -Help (-h)                   Show this help screen and exit.'
        Write-Host ''
        Write-Host 'EXAMPLES' -ForegroundColor Yellow
        Write-Host '  1. Standard local TXT backup with ACL hardening and detailed scope report:' -ForegroundColor DarkGray
        Write-Host '     .\Backup-BitLockerRecovery.ps1 -Export' -ForegroundColor White
        Write-Host ''
        Write-Host '  2. Export to custom path + escrow to Active Directory and Entra ID:' -ForegroundColor DarkGray
        Write-Host '     .\Backup-BitLockerRecovery.ps1 -OutputPath "C:\BitLockerKeys" -BackupToAD -BackupToEntraID' -ForegroundColor White
        Write-Host ''
        Write-Host '  3. Dry-run simulation on C: with missing key creation preview:' -ForegroundColor DarkGray
        Write-Host '     .\Backup-BitLockerRecovery.ps1 -Export -MountPoint "C:" -CreateMissingRecoveryKey -WhatIf' -ForegroundColor White
        Write-Host ''
        Write-Host '  4. Capture structured report object in pipeline:' -ForegroundColor DarkGray
        Write-Host '     $report = .\Backup-BitLockerRecovery.ps1 -Export -PassThru' -ForegroundColor White
        Write-Host ''
        Write-Host 'AUTHOR' -ForegroundColor Yellow
        Write-Host '  Roman Pindela (roman.pindela@gmail.com) | https://github.com/romanpindela' -ForegroundColor Gray
        Write-Host '==============================================================================' -ForegroundColor Cyan
        Write-Host ''
    }

    function Initialize-LogFile {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory = $true)]
            [string]$DirectoryPath
        )

        $safeComputer = ($env:COMPUTERNAME -replace '[^a-zA-Z0-9_-]', '_')
        $safeUser     = ($env:USERNAME -replace '[^a-zA-Z0-9_-]', '_')
        $fileName     = "{0}-{1}-{2}-{3}.log" -f $script:TimestampFile, $script:ScriptName, $safeComputer, $safeUser
        $script:LogFilePath = Join-Path -Path $DirectoryPath -ChildPath $fileName

        if ($WhatIfPreference) {
            return
        }

        if (-not (Test-Path -LiteralPath $DirectoryPath)) {
            New-Item -Path $DirectoryPath -ItemType Directory -Force | Out-Null
        }
    }

    function Write-Log {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory = $true)]
            [string]$Message,

            [Parameter(Mandatory = $false)]
            [ValidateSet('INFO', 'SUCCESS', 'WARN', 'ERROR')]
            [string]$Level = 'INFO',

            [Parameter(Mandatory = $false)]
            [switch]$Quiet
        )

        $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'
        $entry     = "[$timestamp] [$Level] $Message"

        if ($script:LogFilePath -and -not $WhatIfPreference) {
            try {
                Add-Content -LiteralPath $script:LogFilePath -Value $entry -Encoding UTF8 -ErrorAction Stop
            }
            catch {
                # Prevent logging failure from aborting recovery key backup
                Write-Warning "Failed to write log entry to '$($script:LogFilePath)': $($_.Exception.Message)"
            }
        }

        if (-not $Quiet) {
            switch ($Level) {
                'INFO'    { Write-Host $entry -ForegroundColor Cyan }
                'SUCCESS' { Write-Host $entry -ForegroundColor Green }
                'WARN'    { Write-Host $entry -ForegroundColor Yellow }
                'ERROR'   { Write-Host $entry -ForegroundColor Red }
            }
        }
    }

    function Test-IsAdministrator {
        [CmdletBinding()]
        [OutputType([bool])]
        param ()

        $identity  = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
        $adminSid  = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')
        return $principal.IsInRole($adminSid)
    }

    function Invoke-SelfElevation {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory = $true)]
            [string]$ScriptPath,

            [Parameter(Mandatory = $true)]
            [hashtable]$BoundParameters
        )

        $shellExe = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
        $argList  = New-Object System.Collections.Generic.List[string]
        $argList.Add('-NoProfile')
        $argList.Add('-ExecutionPolicy')
        $argList.Add('Bypass')
        $argList.Add('-File')
        $argList.Add("`"$ScriptPath`"")

        foreach ($key in $BoundParameters.Keys) {
            $value = $BoundParameters[$key]
            if ($value -is [switch]) {
                if ($value.IsPresent) {
                    $argList.Add("-$key")
                }
            }
            elseif ($value -is [System.Array]) {
                $joined = ($value | ForEach-Object { "`"$_`"" }) -join ','
                $argList.Add("-$key")
                $argList.Add($joined)
            }
            else {
                $argList.Add("-$key")
                $argList.Add("`"$value`"")
            }
        }

        Write-Host '[INFO] Administrator privileges (SID S-1-5-32-544) are required. Requesting UAC elevation...' -ForegroundColor Yellow
        Start-Process -FilePath $shellExe -ArgumentList ($argList -join ' ') -Verb RunAs
    }

    function Format-MaskedRecoveryKey {
        [CmdletBinding()]
        [OutputType([string])]
        param (
            [Parameter(Mandatory = $false)]
            [string]$RecoveryPassword
        )

        if ([string]::IsNullOrWhiteSpace($RecoveryPassword)) {
            return '<None>'
        }

        $segments = $RecoveryPassword -split '-'
        if ($segments.Count -ge 3) {
            return "{0}-******-******-******-******-******-******-{1}" -f $segments[0], $segments[$segments.Count - 1]
        }

        if ($RecoveryPassword.Length -gt 8) {
            return "{0}***{1}" -f $RecoveryPassword.Substring(0, 4), $RecoveryPassword.Substring($RecoveryPassword.Length - 4)
        }

        return '********'
    }

    function Set-RestrictedFileAcl {
        [CmdletBinding(SupportsShouldProcess = $true)]
        [OutputType([PSCustomObject])]
        param (
            [Parameter(Mandatory = $true)]
            [string]$FilePath
        )

        $result = [PSCustomObject]@{
            Status  = 'SKIPPED'
            Details = ''
        }

        if (-not $PSCmdlet.ShouldProcess($FilePath, 'Restrict NTFS ACL to SYSTEM, Administrators (S-1-5-32-544), and current user')) {
            $result.Status  = 'WHATIF'
            $result.Details = 'Simulated NTFS ACL hardening via -WhatIf.'
            return $result
        }

        try {
            $acl = Get-Acl -LiteralPath $FilePath
            # Disable inheritance and remove inherited ACEs
            $acl.SetAccessRuleProtection($true, $false)

            $existingRules = @($acl.Access)
            foreach ($rule in $existingRules) {
                [void]$acl.RemoveAccessRule($rule)
            }

            $systemSid  = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-18')
            $adminSid   = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')
            $currentSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User

            $sidsToGrant = @($systemSid, $adminSid)
            if ($currentSid -and ($currentSid.Value -notin @($systemSid.Value, $adminSid.Value))) {
                $sidsToGrant += $currentSid
            }

            foreach ($sid in $sidsToGrant) {
                $accessRule = New-Object System.Security.AccessControl.FileSystemAccessRule(
                    $sid,
                    [System.Security.AccessControl.FileSystemRights]::FullControl,
                    [System.Security.AccessControl.AccessControlType]::Allow
                )
                $acl.AddAccessRule($accessRule)
            }

            Set-Acl -LiteralPath $FilePath -AclObject $acl
            $result.Status  = 'SUCCESS'
            $result.Details = 'Restricted to SYSTEM (S-1-5-18), Administrators (S-1-5-32-544), and current user SID.'
        }
        catch {
            $result.Status  = 'FAILED'
            $result.Details = "ACL hardening failed: $($_.Exception.Message)"
        }

        return $result
    }

    function Get-ScopeStatusColor {
        [CmdletBinding()]
        [OutputType([System.ConsoleColor])]
        param (
            [Parameter(Mandatory = $true)]
            [string]$Status
        )

        switch -Wildcard ($Status) {
            'FULL SUCCESS*'          { return [System.ConsoleColor]::Green }
            'SUCCESS*'               { return [System.ConsoleColor]::Green }
            'OK*'                    { return [System.ConsoleColor]::Green }
            'PARTIAL*'               { return [System.ConsoleColor]::Yellow }
            'WARN*'                  { return [System.ConsoleColor]::Yellow }
            'MISSING*'               { return [System.ConsoleColor]::Yellow }
            'NO BITLOCKER*'          { return [System.ConsoleColor]::Yellow }
            'WHATIF*'                { return [System.ConsoleColor]::Magenta }
            'NOT REQUESTED*'         { return [System.ConsoleColor]::DarkGray }
            'SKIPPED*'               { return [System.ConsoleColor]::DarkGray }
            'FAILED*'                { return [System.ConsoleColor]::Red }
            default                  { return [System.ConsoleColor]::White }
        }
    }

    function Show-BackupSummaryReport {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory = $true)]
            [PSCustomObject]$Report
        )

        $overallColor = Get-ScopeStatusColor -Status $Report.OverallStatus

        Write-Host ''
        Write-Host '==============================================================================' -ForegroundColor Cyan
        Write-Host '  BITLOCKER RECOVERY KEY BACKUP - DETAILED EXECUTION REPORT' -ForegroundColor White
        Write-Host '==============================================================================' -ForegroundColor Cyan
        Write-Host ("  Host / User     : {0} ({1})" -f $Report.ComputerName, $Report.UserName) -ForegroundColor Gray
        Write-Host ("  Timestamp       : {0}  (Duration: {1:N2}s)" -f $Report.ExecutedAt, $Report.DurationSeconds) -ForegroundColor Gray
        Write-Host -NoNewline '  Overall Outcome : ' -ForegroundColor White
        Write-Host ("[{0}]" -f $Report.OverallStatus) -ForegroundColor $overallColor
        Write-Host ("  Scope Verdict   : {0}" -f $Report.ScopeSummary) -ForegroundColor $overallColor
        Write-Host '------------------------------------------------------------------------------' -ForegroundColor DarkGray
        Write-Host '  SCOPE BREAKDOWN BY COMPONENT' -ForegroundColor Yellow
        Write-Host '------------------------------------------------------------------------------' -ForegroundColor DarkGray

        $scopeRows = @(
            [PSCustomObject]@{ Component = '1. Volume Discovery';        Status = $Report.Scope.VolumeDiscoveryStatus;   Detail = $Report.Scope.VolumeDiscoveryDetail }
            [PSCustomObject]@{ Component = '2. Local TXT Export';        Status = $Report.Scope.LocalExportStatus;       Detail = $Report.Scope.LocalExportDetail }
            [PSCustomObject]@{ Component = '3. File Integrity Check';    Status = $Report.Scope.FileVerificationStatus;  Detail = $Report.Scope.FileVerificationDetail }
            [PSCustomObject]@{ Component = '4. NTFS ACL Hardening';      Status = $Report.Scope.AclProtectionStatus;     Detail = $Report.Scope.AclProtectionDetail }
            [PSCustomObject]@{ Component = '5. Active Directory Escrow'; Status = $Report.Scope.AdBackupStatus;          Detail = $Report.Scope.AdBackupDetail }
            [PSCustomObject]@{ Component = '6. Entra ID (AAD) Escrow';   Status = $Report.Scope.EntraBackupStatus;       Detail = $Report.Scope.EntraBackupDetail }
            [PSCustomObject]@{ Component = '7. Missing Key Creation';    Status = $Report.Scope.KeyCreationStatus;       Detail = $Report.Scope.KeyCreationDetail }
            [PSCustomObject]@{ Component = '8. Execution Audit Log';     Status = $Report.Scope.LogStatus;               Detail = $Report.Scope.LogDetail }
        )

        foreach ($row in $scopeRows) {
            $color = Get-ScopeStatusColor -Status $row.Status
            Write-Host -NoNewline ("  {0,-27} " -f $row.Component) -ForegroundColor White
            Write-Host -NoNewline ("[{0,-13}] " -f $row.Status) -ForegroundColor $color
            Write-Host $row.Detail -ForegroundColor Gray
        }

        if ($Report.Volumes.Count -gt 0) {
            Write-Host ''
            Write-Host '------------------------------------------------------------------------------' -ForegroundColor DarkGray
            Write-Host '  PER-VOLUME COVERAGE DETAILS' -ForegroundColor Yellow
            Write-Host '------------------------------------------------------------------------------' -ForegroundColor DarkGray

            foreach ($vol in $Report.Volumes) {
                $volColor = Get-ScopeStatusColor -Status $vol.LocalExportStatus
                Write-Host ''
                Write-Host ("  Volume {0} ({1}) | Status: {2} | Protection: {3} | Cipher: {4}" -f `
                    $vol.MountPoint, $vol.VolumeType, $vol.VolumeStatus, $vol.ProtectionStatus, $vol.EncryptionMethod) -ForegroundColor Cyan

                Write-Host -NoNewline '    Local TXT : ' -ForegroundColor Gray
                Write-Host -NoNewline ("[{0}]" -f $vol.LocalExportStatus) -ForegroundColor $volColor
                Write-Host -NoNewline '   AD Escrow : ' -ForegroundColor Gray
                Write-Host -NoNewline ("[{0}]" -f $vol.AdBackupStatus) -ForegroundColor (Get-ScopeStatusColor -Status $vol.AdBackupStatus)
                Write-Host -NoNewline '   Entra ID : ' -ForegroundColor Gray
                Write-Host ("[{0}]" -f $vol.EntraBackupStatus) -ForegroundColor (Get-ScopeStatusColor -Status $vol.EntraBackupStatus)

                if ($vol.Protectors.Count -eq 0) {
                    Write-Host '    Keys      : None found (no RecoveryPassword / NumericalPassword protector).' -ForegroundColor Yellow
                }
                else {
                    foreach ($p in $vol.Protectors) {
                        $displayKey = if ($ShowKeysInConsole) { $p.RecoveryPassword } else { $p.MaskedPassword }
                        Write-Host ("    Key ID    : {0} ({1})" -f $p.KeyProtectorId, $p.KeyProtectorType) -ForegroundColor White
                        Write-Host ("    Password  : {0}" -f $displayKey) -ForegroundColor White
                    }
                }

                if ($vol.Notes.Count -gt 0) {
                    foreach ($note in $vol.Notes) {
                        Write-Host ("    Note      : {0}" -f $note) -ForegroundColor Yellow
                    }
                }
            }
        }

        if ($Report.Recommendations.Count -gt 0) {
            Write-Host ''
            Write-Host '------------------------------------------------------------------------------' -ForegroundColor DarkGray
            Write-Host '  ACTIONABLE RECOMMENDATIONS' -ForegroundColor Yellow
            Write-Host '------------------------------------------------------------------------------' -ForegroundColor DarkGray
            foreach ($rec in $Report.Recommendations) {
                Write-Host ("  * {0}" -f $rec) -ForegroundColor Yellow
            }
        }

        Write-Host ''
        Write-Host '==============================================================================' -ForegroundColor Cyan
        Write-Host ''
    }

    # --------------------------------------------------------------------------
    # Help & Parameter Gate (Zero Parameters or -Help exits cleanly)
    # --------------------------------------------------------------------------
    if ($Help.IsPresent -or ($PSBoundParameters.Count -eq 0)) {
        Show-ScriptHelp
        $script:ShouldExit = $true
        $script:ExitCode   = 0
        return
    }

    # --------------------------------------------------------------------------
    # Language-Independent UAC Elevation Check (SID S-1-5-32-544)
    # --------------------------------------------------------------------------
    if (-not $SkipAdminCheck.IsPresent -and -not (Test-IsAdministrator)) {
        if ($WhatIfPreference) {
            Write-Host '[WARN] Running in -WhatIf mode without Administrator elevation (SID S-1-5-32-544). BitLocker volume queries may require elevation.' -ForegroundColor Yellow
        }
        else {
            try {
                Invoke-SelfElevation -ScriptPath $MyInvocation.MyCommand.Path -BoundParameters $PSBoundParameters
                $script:ShouldExit = $true
                $script:ExitCode   = 0
                return
            }
            catch {
                Write-Host "[ERROR] Automatic UAC elevation failed: $($_.Exception.Message)" -ForegroundColor Red
                Write-Host '[ERROR] Please re-run this script from an elevated PowerShell session (Run as Administrator).' -ForegroundColor Red
                $script:ShouldExit = $true
                $script:ExitCode   = 1
                return
            }
        }
    }

    # Initialize logging in C:\Logs\
    Initialize-LogFile -DirectoryPath $LogDirectory
    Write-Log -Message "Starting $($script:ScriptName) v$($script:ScriptVersion) on host '$env:COMPUTERNAME' as '$env:USERNAME'."
}

process {
    if ($script:ShouldExit) {
        return
    }

    $volumeResults   = New-Object System.Collections.Generic.List[PSCustomObject]
    $recommendations = New-Object System.Collections.Generic.List[string]

    $txtReportPath   = $null
    $txtFileSize     = 0
    $txtFileHash     = $null
    $aclResult       = [PSCustomObject]@{ Status = 'SKIPPED'; Details = 'Not executed.' }

    $totalVolumes               = 0
    $encryptedOrProtectedCount  = 0
    $volumesExportedCount       = 0
    $volumesMissingKeyCount     = 0
    $totalRecoveryKeysFound     = 0
    $keysCreatedCount           = 0
    $keysCreationFailedCount    = 0
    $adAttemptedCount           = 0
    $adSucceededCount           = 0
    $adFailedCount              = 0
    $entraAttemptedCount        = 0
    $entraSucceededCount        = 0
    $entraFailedCount           = 0

    $localExportStageStatus     = 'FAILED'
    $localExportStageDetail     = ''
    $fileVerifyStageStatus      = 'SKIPPED'
    $fileVerifyStageDetail      = 'No TXT file written.'
    $adStageStatus              = if ($BackupToAD) { 'SKIPPED' } else { 'NOT REQUESTED' }
    $adStageDetail              = if ($BackupToAD) { 'No recovery key protectors eligible for AD backup.' } else { 'Use -BackupToAD to escrow keys to Active Directory.' }
    $entraStageStatus           = if ($BackupToEntraID) { 'SKIPPED' } else { 'NOT REQUESTED' }
    $entraStageDetail           = if ($BackupToEntraID) { 'No recovery key protectors eligible for Entra ID backup.' } else { 'Use -BackupToEntraID to escrow keys to Microsoft Entra ID.' }
    $keyCreateStageStatus       = if ($CreateMissingRecoveryKey) { 'SKIPPED' } else { 'NOT REQUESTED' }
    $keyCreateStageDetail       = if ($CreateMissingRecoveryKey) { 'All encrypted volumes already had a recovery key protector.' } else { 'Use -CreateMissingRecoveryKey to generate missing protectors.' }
    $volumeDiscoveryStatus      = 'FAILED'
    $volumeDiscoveryDetail      = ''
    $overallStatus              = 'FAILED'
    $scopeSummary               = ''

    try {
        # Step 1: Verify BitLocker module availability
        Write-Progress -Activity 'BitLocker Recovery Key Backup' -Status 'Verifying BitLocker PowerShell module...' -PercentComplete 10

        $getBitLockerCmd = Get-Command -Name 'Get-BitLockerVolume' -ErrorAction SilentlyContinue
        if (-not $getBitLockerCmd) {
            throw 'The BitLocker PowerShell module (Get-BitLockerVolume) is not available on this system.'
        }

        $hasEntraCmd = [bool](Get-Command -Name 'BackupToAAD-BitLockerKeyProtector' -ErrorAction SilentlyContinue)
        if ($BackupToEntraID -and -not $hasEntraCmd) {
            Write-Log -Message 'BackupToAAD-BitLockerKeyProtector cmdlet is unavailable on this OS/PowerShell edition.' -Level 'WARN'
            $recommendations.Add('Run on Windows 10/11 Pro/Enterprise with the built-in BitLocker module to enable -BackupToEntraID.')
        }

        # Step 2: Enumerate BitLocker volumes
        Write-Progress -Activity 'BitLocker Recovery Key Backup' -Status 'Enumerating BitLocker volumes...' -PercentComplete 20

        $rawVolumes = @()
        if ($MountPoint -and $MountPoint.Count -gt 0) {
            foreach ($mp in $MountPoint) {
                try {
                    $found = Get-BitLockerVolume -MountPoint $mp -ErrorAction Stop
                    if ($found) {
                        $rawVolumes += $found
                    }
                }
                catch {
                    Write-Log -Message "Failed to query BitLocker volume '$mp': $($_.Exception.Message)" -Level 'WARN'
                    $recommendations.Add("Verify that mount point '$mp' exists and supports BitLocker.")
                }
            }
        }
        else {
            $rawVolumes = @(Get-BitLockerVolume -ErrorAction Stop)
        }

        $totalVolumes = $rawVolumes.Count
        if ($totalVolumes -eq 0) {
            $volumeDiscoveryStatus  = 'WARN'
            $volumeDiscoveryDetail  = "No BitLocker volumes found on '$env:COMPUTERNAME'."
            $localExportStageStatus = 'SKIPPED'
            $localExportStageDetail = 'No BitLocker volumes available to export.'
            $overallStatus          = 'NO BITLOCKER VOLUMES'
            $scopeSummary           = "0 BitLocker volumes discovered on '$env:COMPUTERNAME'; no recovery keys exported."
            Write-Log -Message $volumeDiscoveryDetail -Level 'WARN'
            $recommendations.Add('Enable BitLocker on OS/data volumes or specify a valid -MountPoint.')
        }
        else {
            $volumeDiscoveryStatus = 'SUCCESS'
            $volumeDiscoveryDetail = "Discovered $totalVolumes BitLocker volume(s) on '$env:COMPUTERNAME'."
            Write-Log -Message $volumeDiscoveryDetail -Level 'INFO'

            # Ensure output directory exists
            if (-not (Test-Path -LiteralPath $OutputPath)) {
                if ($PSCmdlet.ShouldProcess($OutputPath, 'Create BitLocker recovery output directory')) {
                    New-Item -Path $OutputPath -ItemType Directory -Force | Out-Null
                    Write-Log -Message "Created output directory: '$OutputPath'" -Level 'INFO'
                }
                else {
                    Write-Log -Message "[WhatIf] Would create output directory: '$OutputPath'" -Level 'INFO'
                }
            }

            # Prepare TXT report buffer
            $reportLines = New-Object System.Collections.Generic.List[string]
            $reportLines.Add('======================================================================')
            $reportLines.Add('BITLOCKER RECOVERY KEYS BACKUP REPORT')
            $reportLines.Add('======================================================================')
            $reportLines.Add("ComputerName : $env:COMPUTERNAME")
            $reportLines.Add("UserName     : $env:USERNAME")
            $reportLines.Add("ExportedAt   : $($script:StartTime.ToString('yyyy-MM-dd HH:mm:ss'))")
            $reportLines.Add("Script       : $($script:ScriptName).ps1 v$($script:ScriptVersion)")
            $reportLines.Add('======================================================================')
            $reportLines.Add('')

            $index = 0
            foreach ($vol in $rawVolumes) {
                $index++
                $percent = 25 + [int](($index / $totalVolumes) * 55)
                Write-Progress -Activity 'BitLocker Recovery Key Backup' -Status "Processing volume $($vol.MountPoint) ($index of $totalVolumes)..." -PercentComplete $percent

                $volNotes          = New-Object System.Collections.Generic.List[string]
                $protectorRecords  = New-Object System.Collections.Generic.List[PSCustomObject]
                $isEncryptedOrProt = ($vol.VolumeStatus -ne 'FullyDecrypted') -or ($vol.ProtectionStatus -eq 'On')
                if ($isEncryptedOrProt) {
                    $encryptedOrProtectedCount++
                }

                $recoveryProtectors = @($vol.KeyProtector | Where-Object {
                    $_.KeyProtectorType -in @('RecoveryPassword', 'NumericalPassword')
                })

                # Optional: Create missing recovery password protector on encrypted/protected volumes
                if ($recoveryProtectors.Count -eq 0 -and $CreateMissingRecoveryKey -and $isEncryptedOrProt) {
                    if ($PSCmdlet.ShouldProcess($vol.MountPoint, 'Add new BitLocker RecoveryPassword protector')) {
                        try {
                            Add-BitLockerKeyProtector -MountPoint $vol.MountPoint -RecoveryPasswordProtector -ErrorAction Stop | Out-Null
                            $keysCreatedCount++
                            Write-Log -Message "Created new RecoveryPassword protector on volume $($vol.MountPoint)." -Level 'SUCCESS'
                            $volNotes.Add('New RecoveryPassword protector was created automatically.')

                            # Re-query volume to obtain the newly generated recovery password
                            $vol = Get-BitLockerVolume -MountPoint $vol.MountPoint -ErrorAction Stop
                            $recoveryProtectors = @($vol.KeyProtector | Where-Object {
                                $_.KeyProtectorType -in @('RecoveryPassword', 'NumericalPassword')
                            })
                        }
                        catch {
                            $keysCreationFailedCount++
                            $msg = "Failed to create RecoveryPassword protector on $($vol.MountPoint): $($_.Exception.Message)"
                            Write-Log -Message $msg -Level 'ERROR'
                            $volNotes.Add($msg)
                        }
                    }
                    else {
                        $volNotes.Add('[WhatIf] Would create a new RecoveryPassword protector on this volume.')
                    }
                }

                $volAdSuccess    = 0
                $volAdFail       = 0
                $volEntraSuccess = 0
                $volEntraFail    = 0

                $reportLines.Add("Volume           : $($vol.MountPoint)")
                $reportLines.Add("VolumeType       : $($vol.VolumeType)")
                $reportLines.Add("VolumeStatus     : $($vol.VolumeStatus)")
                $reportLines.Add("ProtectionStatus : $($vol.ProtectionStatus)")
                $reportLines.Add("EncryptionMethod : $($vol.EncryptionMethod)")

                if ($recoveryProtectors.Count -eq 0) {
                    $volLocalStatus = if ($isEncryptedOrProt) { 'MISSING KEY' } else { 'SKIPPED' }
                    if ($isEncryptedOrProt) {
                        $volumesMissingKeyCount++
                        $msg = "Volume $($vol.MountPoint) is encrypted/protected ($($vol.VolumeStatus)) but has NO RecoveryPassword protector."
                        Write-Log -Message $msg -Level 'WARN'
                        $volNotes.Add('Encrypted volume has no recovery password protector. Re-run with -CreateMissingRecoveryKey to add one.')
                        $recommendations.Add("Add a RecoveryPassword protector to $($vol.MountPoint) using -CreateMissingRecoveryKey or 'manage-bde -protectors -add $($vol.MountPoint) -RecoveryPassword'.")
                    }
                    else {
                        Write-Log -Message "Volume $($vol.MountPoint) is not encrypted ($($vol.VolumeStatus)) and has no recovery keys." -Level 'INFO'
                        $volNotes.Add('Volume is FullyDecrypted; no recovery key expected.')
                    }

                    $reportLines.Add('RecoveryKeys     : None (No RecoveryPassword / NumericalPassword protector found)')
                    $reportLines.Add('----------------------------------------------------------------------')
                    $reportLines.Add('')
                }
                else {
                    $volumesExportedCount++
                    $volLocalStatus = if ($WhatIfPreference) { 'WHATIF' } else { 'SUCCESS' }

                    foreach ($protector in $recoveryProtectors) {
                        $totalRecoveryKeysFound++
                        $maskedKey = Format-MaskedRecoveryKey -RecoveryPassword $protector.RecoveryPassword
                        Write-Log -Message "Captured recovery key protector $($protector.KeyProtectorId) on $($vol.MountPoint) (Preview: $maskedKey)." -Level 'INFO'

                        $pAdStatus    = if ($BackupToAD) { 'SKIPPED' } else { 'NOT REQUESTED' }
                        $pEntraStatus = if ($BackupToEntraID) { 'SKIPPED' } else { 'NOT REQUESTED' }

                        # Active Directory backup
                        if ($BackupToAD) {
                            $adAttemptedCount++
                            if ($PSCmdlet.ShouldProcess("$($vol.MountPoint) ($($protector.KeyProtectorId))", 'Backup BitLocker key protector to Active Directory')) {
                                try {
                                    Backup-BitLockerKeyProtector -MountPoint $vol.MountPoint -KeyProtectorId $protector.KeyProtectorId -ErrorAction Stop | Out-Null
                                    $adSucceededCount++
                                    $volAdSuccess++
                                    $pAdStatus = 'SUCCESS'
                                    Write-Log -Message "Backed up protector $($protector.KeyProtectorId) on $($vol.MountPoint) to Active Directory." -Level 'SUCCESS'
                                }
                                catch {
                                    $adFailedCount++
                                    $volAdFail++
                                    $pAdStatus = 'FAILED'
                                    $errMsg = "AD backup failed on $($vol.MountPoint) ($($protector.KeyProtectorId)): $($_.Exception.Message)"
                                    Write-Log -Message $errMsg -Level 'WARN'
                                    $volNotes.Add($errMsg)
                                }
                            }
                            else {
                                $pAdStatus = 'WHATIF'
                            }
                        }

                        # Microsoft Entra ID backup
                        if ($BackupToEntraID) {
                            $entraAttemptedCount++
                            if (-not $hasEntraCmd) {
                                $entraFailedCount++
                                $volEntraFail++
                                $pEntraStatus = 'FAILED'
                                $volNotes.Add('Entra ID backup unavailable: BackupToAAD-BitLockerKeyProtector cmdlet not found.')
                            }
                            elseif ($PSCmdlet.ShouldProcess("$($vol.MountPoint) ($($protector.KeyProtectorId))", 'Backup BitLocker key protector to Microsoft Entra ID')) {
                                try {
                                    BackupToAAD-BitLockerKeyProtector -MountPoint $vol.MountPoint -KeyProtectorId $protector.KeyProtectorId -ErrorAction Stop | Out-Null
                                    $entraSucceededCount++
                                    $volEntraSuccess++
                                    $pEntraStatus = 'SUCCESS'
                                    Write-Log -Message "Backed up protector $($protector.KeyProtectorId) on $($vol.MountPoint) to Microsoft Entra ID." -Level 'SUCCESS'
                                }
                                catch {
                                    $entraFailedCount++
                                    $volEntraFail++
                                    $pEntraStatus = 'FAILED'
                                    $errMsg = "Entra ID backup failed on $($vol.MountPoint) ($($protector.KeyProtectorId)): $($_.Exception.Message)"
                                    Write-Log -Message $errMsg -Level 'WARN'
                                    $volNotes.Add($errMsg)
                                }
                            }
                            else {
                                $pEntraStatus = 'WHATIF'
                            }
                        }

                        $protectorRecords.Add([PSCustomObject]@{
                            KeyProtectorId   = $protector.KeyProtectorId
                            KeyProtectorType = [string]$protector.KeyProtectorType
                            RecoveryPassword = $protector.RecoveryPassword
                            MaskedPassword   = $maskedKey
                            AdBackupStatus   = $pAdStatus
                            EntraStatus      = $pEntraStatus
                        })

                        $reportLines.Add("ProtectorType    : $($protector.KeyProtectorType)")
                        $reportLines.Add("KeyProtectorId   : $($protector.KeyProtectorId)")
                        $reportLines.Add("RecoveryPassword : $($protector.RecoveryPassword)")
                        $reportLines.Add("ADBackupStatus   : $pAdStatus")
                        $reportLines.Add("EntraIDStatus    : $pEntraStatus")
                        $reportLines.Add('----------------------------------------------------------------------')
                    }
                    $reportLines.Add('')
                }

                # Compute per-volume AD / Entra status rollup
                $volAdRollup = if (-not $BackupToAD) {
                    'NOT REQUESTED'
                }
                elseif ($recoveryProtectors.Count -eq 0) {
                    'SKIPPED'
                }
                elseif ($WhatIfPreference) {
                    'WHATIF'
                }
                elseif ($volAdFail -eq 0 -and $volAdSuccess -gt 0) {
                    'SUCCESS'
                }
                elseif ($volAdSuccess -gt 0 -and $volAdFail -gt 0) {
                    'PARTIAL'
                }
                else {
                    'FAILED'
                }

                $volEntraRollup = if (-not $BackupToEntraID) {
                    'NOT REQUESTED'
                }
                elseif ($recoveryProtectors.Count -eq 0) {
                    'SKIPPED'
                }
                elseif ($WhatIfPreference) {
                    'WHATIF'
                }
                elseif ($volEntraFail -eq 0 -and $volEntraSuccess -gt 0) {
                    'SUCCESS'
                }
                elseif ($volEntraSuccess -gt 0 -and $volEntraFail -gt 0) {
                    'PARTIAL'
                }
                else {
                    'FAILED'
                }

                $volumeResults.Add([PSCustomObject]@{
                    MountPoint        = $vol.MountPoint
                    VolumeType        = [string]$vol.VolumeType
                    VolumeStatus      = [string]$vol.VolumeStatus
                    ProtectionStatus  = [string]$vol.ProtectionStatus
                    EncryptionMethod  = [string]$vol.EncryptionMethod
                    RecoveryKeyCount  = $protectorRecords.Count
                    LocalExportStatus = $volLocalStatus
                    AdBackupStatus    = $volAdRollup
                    EntraBackupStatus = $volEntraRollup
                    Protectors        = @($protectorRecords)
                    Notes             = @($volNotes)
                })
            }

            # Step 3: Write TXT report file and verify integrity
            Write-Progress -Activity 'BitLocker Recovery Key Backup' -Status 'Writing and verifying TXT recovery report...' -PercentComplete 85

            $txtFileName   = "BitLocker_Recovery_{0}_{1}.txt" -f $env:COMPUTERNAME, $script:TimestampReport
            $txtReportPath = Join-Path -Path $OutputPath -ChildPath $txtFileName

            if ($PSCmdlet.ShouldProcess($txtReportPath, 'Write BitLocker recovery keys TXT report')) {
                $reportLines | Set-Content -LiteralPath $txtReportPath -Encoding UTF8 -ErrorAction Stop
                Write-Log -Message "TXT report written to '$txtReportPath'." -Level 'SUCCESS'

                if (Test-Path -LiteralPath $txtReportPath) {
                    $fileItem    = Get-Item -LiteralPath $txtReportPath
                    $txtFileSize = $fileItem.Length
                    $txtFileHash = (Get-FileHash -LiteralPath $txtReportPath -Algorithm SHA256).Hash

                    if ($txtFileSize -gt 0) {
                        $fileVerifyStageStatus = 'SUCCESS'
                        $fileVerifyStageDetail = "Verified on disk ($txtFileSize bytes, SHA256: $($txtFileHash.Substring(0, 16))...) -> '$txtReportPath'"
                    }
                    else {
                        $fileVerifyStageStatus = 'FAILED'
                        $fileVerifyStageDetail = "File exists at '$txtReportPath' but size is 0 bytes."
                    }
                }
                else {
                    $fileVerifyStageStatus = 'FAILED'
                    $fileVerifyStageDetail = "Expected TXT file not found at '$txtReportPath'."
                }

                # Step 4: NTFS ACL Hardening
                Write-Progress -Activity 'BitLocker Recovery Key Backup' -Status 'Applying NTFS ACL hardening...' -PercentComplete 95
                if ($NoAclRestriction) {
                    $aclResult = [PSCustomObject]@{
                        Status  = 'SKIPPED'
                        Details = 'Skipped by user (-NoAclRestriction). Ensure the TXT file is stored securely.'
                    }
                    $recommendations.Add("Protect '$txtReportPath' or move it to an encrypted vault / password manager.")
                }
                else {
                    $aclResult = Set-RestrictedFileAcl -FilePath $txtReportPath
                    if ($aclResult.Status -eq 'SUCCESS') {
                        Write-Log -Message "NTFS ACL hardened on '$txtReportPath'." -Level 'SUCCESS'
                    }
                    elseif ($aclResult.Status -eq 'FAILED') {
                        Write-Log -Message $aclResult.Details -Level 'WARN'
                        $recommendations.Add("Manually restrict NTFS permissions on '$txtReportPath' to Administrators only.")
                    }
                }
            }
            else {
                $fileVerifyStageStatus = 'WHATIF'
                $fileVerifyStageDetail = "Simulated TXT write to '$txtReportPath'."
                $aclResult = [PSCustomObject]@{
                    Status  = 'WHATIF'
                    Details = if ($NoAclRestriction) { 'Skipped (-NoAclRestriction).' } else { 'Would restrict NTFS ACL to SYSTEM, S-1-5-32-544, and current user.' }
                }
            }

            # Evaluate stage statuses
            if ($WhatIfPreference) {
                $localExportStageStatus = 'WHATIF'
                $localExportStageDetail = "Simulated export for $volumesExportedCount/$totalVolumes volume(s) ($totalRecoveryKeysFound recovery key(s))."
            }
            elseif ($volumesExportedCount -gt 0 -and $volumesMissingKeyCount -eq 0 -and $fileVerifyStageStatus -eq 'SUCCESS') {
                $localExportStageStatus = 'SUCCESS'
                $localExportStageDetail = "Exported $totalRecoveryKeysFound recovery key(s) across $volumesExportedCount/$totalVolumes volume(s)."
            }
            elseif ($volumesExportedCount -gt 0 -and $fileVerifyStageStatus -eq 'SUCCESS') {
                $localExportStageStatus = 'PARTIAL'
                $localExportStageDetail = "Exported $totalRecoveryKeysFound key(s) from $volumesExportedCount volume(s); $volumesMissingKeyCount encrypted volume(s) missing a recovery key."
            }
            elseif ($encryptedOrProtectedCount -eq 0 -and $fileVerifyStageStatus -eq 'SUCCESS') {
                $localExportStageStatus = 'WARN'
                $localExportStageDetail = "Report written, but 0 of $totalVolumes volume(s) are currently BitLocker-encrypted."
            }
            else {
                $localExportStageStatus = 'FAILED'
                $localExportStageDetail = "No recovery keys exported ($volumesMissingKeyCount encrypted volume(s) missing recovery keys)."
            }

            # AD stage summary
            if ($BackupToAD) {
                if ($WhatIfPreference) {
                    $adStageStatus = 'WHATIF'
                    $adStageDetail = "Would attempt Active Directory backup for $adAttemptedCount protector(s)."
                }
                elseif ($adAttemptedCount -eq 0) {
                    $adStageStatus = 'SKIPPED'
                    $adStageDetail = 'No recovery key protectors found to back up to Active Directory.'
                }
                elseif ($adFailedCount -eq 0) {
                    $adStageStatus = 'SUCCESS'
                    $adStageDetail = "Backed up $adSucceededCount/$adAttemptedCount recovery key protector(s) to Active Directory."
                }
                elseif ($adSucceededCount -gt 0) {
                    $adStageStatus = 'PARTIAL'
                    $adStageDetail = "Backed up $adSucceededCount/$adAttemptedCount protector(s) to AD ($adFailedCount failed)."
                    $recommendations.Add('Verify domain connectivity (DC reachable) and computer account permissions in AD for failed volumes.')
                }
                else {
                    $adStageStatus = 'FAILED'
                    $adStageDetail = "0/$adAttemptedCount protector(s) backed up to Active Directory ($adFailedCount failed)."
                    $recommendations.Add('Confirm the host is Active Directory domain-joined and can reach a Domain Controller.')
                }
            }

            # Entra ID stage summary
            if ($BackupToEntraID) {
                if ($WhatIfPreference) {
                    $entraStageStatus = 'WHATIF'
                    $entraStageDetail = "Would attempt Microsoft Entra ID backup for $entraAttemptedCount protector(s)."
                }
                elseif ($entraAttemptedCount -eq 0) {
                    $entraStageStatus = 'SKIPPED'
                    $entraStageDetail = 'No recovery key protectors found to back up to Microsoft Entra ID.'
                }
                elseif ($entraFailedCount -eq 0) {
                    $entraStageStatus = 'SUCCESS'
                    $entraStageDetail = "Backed up $entraSucceededCount/$entraAttemptedCount recovery key protector(s) to Microsoft Entra ID."
                }
                elseif ($entraSucceededCount -gt 0) {
                    $entraStageStatus = 'PARTIAL'
                    $entraStageDetail = "Backed up $entraSucceededCount/$entraAttemptedCount protector(s) to Entra ID ($entraFailedCount failed)."
                    $recommendations.Add('Verify Entra ID / Hybrid Entra join status (dsregcmd /status) and internet connectivity.')
                }
                else {
                    $entraStageStatus = 'FAILED'
                    $entraStageDetail = "0/$entraAttemptedCount protector(s) backed up to Microsoft Entra ID ($entraFailedCount failed)."
                    $recommendations.Add('Confirm the device is Entra ID or Hybrid Entra ID joined (dsregcmd /status) before using -BackupToEntraID.')
                }
            }

            # Missing key creation stage summary
            if ($CreateMissingRecoveryKey) {
                if ($WhatIfPreference) {
                    $keyCreateStageStatus = 'WHATIF'
                    $keyCreateStageDetail = 'Simulated missing recovery key creation check.'
                }
                elseif ($keysCreatedCount -gt 0 -and $keysCreationFailedCount -eq 0) {
                    $keyCreateStageStatus = 'SUCCESS'
                    $keyCreateStageDetail = "Created $keysCreatedCount new RecoveryPassword protector(s)."
                }
                elseif ($keysCreatedCount -gt 0 -and $keysCreationFailedCount -gt 0) {
                    $keyCreateStageStatus = 'PARTIAL'
                    $keyCreateStageDetail = "Created $keysCreatedCount protector(s); $keysCreationFailedCount failed."
                }
                elseif ($keysCreationFailedCount -gt 0) {
                    $keyCreateStageStatus = 'FAILED'
                    $keyCreateStageDetail = "Failed to create $keysCreationFailedCount missing protector(s)."
                }
            }

            # Determine overall outcome & human-readable scope verdict
            if ($WhatIfPreference) {
                $overallStatus = 'WHATIF / SIMULATION'
                $scopeSummary  = "Dry-run completed: $totalVolumes volume(s) inspected, $totalRecoveryKeysFound recovery key(s) detected; no files or protectors were modified."
            }
            else {
                $hasAnyFailure = (
                    $localExportStageStatus -eq 'FAILED' -or
                    $fileVerifyStageStatus -eq 'FAILED' -or
                    $aclResult.Status -eq 'FAILED' -or
                    $adStageStatus -in @('FAILED', 'PARTIAL') -or
                    $entraStageStatus -in @('FAILED', 'PARTIAL') -or
                    $keyCreateStageStatus -in @('FAILED', 'PARTIAL') -or
                    $volumesMissingKeyCount -gt 0
                )

                $hasCoreSuccess = ($volumesExportedCount -gt 0 -and $fileVerifyStageStatus -eq 'SUCCESS')

                if ($hasCoreSuccess -and -not $hasAnyFailure) {
                    $overallStatus = 'FULL SUCCESS'
                    $parts = New-Object System.Collections.Generic.List[string]
                    $parts.Add("Local TXT: $totalRecoveryKeysFound key(s) across $volumesExportedCount/$totalVolumes volume(s) verified")
                    if (-not $NoAclRestriction) { $parts.Add('NTFS ACL hardened') }
                    if ($BackupToAD) { $parts.Add("AD escrow: $adSucceededCount/$adAttemptedCount") }
                    if ($BackupToEntraID) { $parts.Add("Entra ID escrow: $entraSucceededCount/$entraAttemptedCount") }
                    $scopeSummary = ($parts -join '; ') + '.'
                }
                elseif ($hasCoreSuccess -or $adSucceededCount -gt 0 -or $entraSucceededCount -gt 0 -or ($encryptedOrProtectedCount -eq 0 -and $fileVerifyStageStatus -eq 'SUCCESS')) {
                    $overallStatus = 'PARTIAL SUCCESS'
                    $parts = New-Object System.Collections.Generic.List[string]
                    $parts.Add("Local TXT: $volumesExportedCount/$totalVolumes volume(s) exported ($totalRecoveryKeysFound key(s))")
                    if ($volumesMissingKeyCount -gt 0) { $parts.Add("$volumesMissingKeyCount encrypted volume(s) missing recovery key") }
                    if ($BackupToAD) { $parts.Add("AD escrow: $adSucceededCount/$adAttemptedCount") }
                    if ($BackupToEntraID) { $parts.Add("Entra ID escrow: $entraSucceededCount/$entraAttemptedCount") }
                    if ($aclResult.Status -eq 'FAILED') { $parts.Add('NTFS ACL hardening failed') }
                    $scopeSummary = ($parts -join '; ') + '.'
                }
                else {
                    $overallStatus = 'FAILED'
                    $scopeSummary  = "Backup did not export any recovery keys ($volumesMissingKeyCount encrypted volume(s) missing keys; file status: $fileVerifyStageStatus)."
                    $script:ExitCode = 1
                }
            }
        }
    }
    catch {
        $overallStatus         = 'FAILED'
        $volumeDiscoveryDetail = if ([string]::IsNullOrWhiteSpace($volumeDiscoveryDetail)) { $_.Exception.Message.Trim() } else { $volumeDiscoveryDetail }
        if ([string]::IsNullOrWhiteSpace($localExportStageDetail)) {
            $localExportStageStatus = 'SKIPPED'
            $localExportStageDetail = 'Skipped because an earlier stage failed.'
        }
        $scopeSummary          = "Execution aborted due to error: $($_.Exception.Message.Trim())"
        $script:ExitCode       = 1
        Write-Log -Message "Execution failed: $($_.Exception.Message.Trim())" -Level 'ERROR'
        $recommendations.Add('Review the execution log in C:\Logs\ and ensure the script runs elevated on a BitLocker-capable Windows edition.')
    }
    finally {
        Write-Progress -Activity 'BitLocker Recovery Key Backup' -Completed
    }

    # Build final structured report object
    $durationSeconds = ((Get-Date) - $script:StartTime).TotalSeconds
    $logStatus       = if ($WhatIfPreference) { 'WHATIF' } elseif ($script:LogFilePath -and (Test-Path -LiteralPath $script:LogFilePath)) { 'SUCCESS' } else { 'WARN' }
    $logDetail       = if ($WhatIfPreference) { "Log writing suppressed in -WhatIf mode (target: $($script:LogFilePath))." } elseif ($script:LogFilePath) { $script:LogFilePath } else { 'Log file was not created.' }

    $finalReport = [PSCustomObject]@{
        PSTypeName      = 'BackupBitLockerRecovery.Report'
        ComputerName    = $env:COMPUTERNAME
        UserName        = $env:USERNAME
        ExecutedAt      = $script:StartTime.ToString('yyyy-MM-dd HH:mm:ss')
        DurationSeconds = [math]::Round($durationSeconds, 2)
        OverallStatus   = $overallStatus
        ScopeSummary    = $scopeSummary
        OutputFilePath  = $txtReportPath
        OutputFileBytes = $txtFileSize
        OutputFileSha256 = $txtFileHash
        LogFilePath     = $script:LogFilePath
        Metrics         = [PSCustomObject]@{
            TotalVolumesDiscovered    = $totalVolumes
            EncryptedOrProtectedCount = $encryptedOrProtectedCount
            VolumesExportedToTxt      = $volumesExportedCount
            VolumesMissingRecoveryKey = $volumesMissingKeyCount
            TotalRecoveryKeysExported = $totalRecoveryKeysFound
            RecoveryKeysCreated       = $keysCreatedCount
            AdProtectorsAttempted     = $adAttemptedCount
            AdProtectorsSucceeded     = $adSucceededCount
            AdProtectorsFailed        = $adFailedCount
            EntraProtectorsAttempted  = $entraAttemptedCount
            EntraProtectorsSucceeded  = $entraSucceededCount
            EntraProtectorsFailed     = $entraFailedCount
        }
        Scope           = [PSCustomObject]@{
            VolumeDiscoveryStatus  = $volumeDiscoveryStatus
            VolumeDiscoveryDetail  = $volumeDiscoveryDetail
            LocalExportStatus      = $localExportStageStatus
            LocalExportDetail      = $localExportStageDetail
            FileVerificationStatus = $fileVerifyStageStatus
            FileVerificationDetail = $fileVerifyStageDetail
            AclProtectionStatus    = $aclResult.Status
            AclProtectionDetail    = $aclResult.Details
            AdBackupStatus         = $adStageStatus
            AdBackupDetail         = $adStageDetail
            EntraBackupStatus      = $entraStageStatus
            EntraBackupDetail      = $entraStageDetail
            KeyCreationStatus      = $keyCreateStageStatus
            KeyCreationDetail      = $keyCreateStageDetail
            LogStatus              = $logStatus
            LogDetail              = $logDetail
        }
        Volumes         = @($volumeResults)
        Recommendations = @($recommendations)
    }

    Write-Log -Message "Final Outcome: [$overallStatus] $scopeSummary" -Level $(if ($overallStatus -eq 'FAILED') { 'ERROR' } elseif ($overallStatus -eq 'FULL SUCCESS') { 'SUCCESS' } else { 'WARN' }) -Quiet
    Show-BackupSummaryReport -Report $finalReport

    if ($PassThru.IsPresent) {
        Write-Output $finalReport
    }
}

end {
    if ($script:ExitCode -ne 0) {
        exit $script:ExitCode
    }
}
