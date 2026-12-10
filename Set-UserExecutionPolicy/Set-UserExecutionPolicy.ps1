<#
.SYNOPSIS
    Audits and configures PowerShell ExecutionPolicy for the current user (or process/machine) across all supported variants, with optional Mark-of-the-Web unblocking.

.DESCRIPTION
    Set-UserExecutionPolicy.ps1 provides a safe, standardized way to inspect and configure PowerShell
    script execution policies across all built-in variants without requiring Administrator privileges
    for CurrentUser and Process scopes.

    Supported ExecutionPolicy Variants:
      - RemoteSigned : (Recommended) Local scripts run without signature; downloaded scripts must be signed or unblocked.
      - Unrestricted : Runs all scripts; prompts before running unsigned scripts downloaded from the internet.
      - Bypass       : Nothing is blocked and there are no warnings or prompts.
      - AllSigned    : High security; all scripts (including local) must be signed by a trusted publisher.
      - Restricted   : Blocks all script execution (interactive commands only; Windows client default).
      - Default      : Resets to the Windows platform default (Restricted on Windows client, RemoteSigned on Server).
      - Undefined    : Removes the execution policy from the target scope so lower-precedence scopes apply.

    Supported Scopes:
      - CurrentUser  : (Default) Persisted in HKCU registry for the active user. No Administrator privileges required.
      - Process      : Applies only to the current PowerShell session ($env:PSExecutionPolicyPreference). No Admin required.
      - LocalMachine : Persisted in HKLM registry for all users. Requires Administrator privileges (SID S-1-5-32-544).

    Additional Capabilities:
      - Read-only -AuditOnly mode inspecting all 5 scopes (MachinePolicy, UserPolicy, Process, CurrentUser, LocalMachine)
        and detecting Group Policy (GPO) overrides that supersede local settings.
      - Built-in Mark-of-the-Web (Zone.Identifier) unblocking for a single script file or an entire folder (-UnblockPath / -Recurse).
      - Optional -Reset switch to clear the CurrentUser (or selected scope) policy back to Undefined.
      - Full -WhatIf / -Confirm (SupportsShouldProcess) support and structured [PSCustomObject] output.
      - Dual compatibility with Windows PowerShell 5.1 and PowerShell 7+.

.PARAMETER AuditOnly
    Performs a read-only audit of the effective ExecutionPolicy, all 5 PowerShell scopes, and GPO override status
    without modifying any settings.

.PARAMETER Policy
    Target ExecutionPolicy to configure. Valid values:
    RemoteSigned, Unrestricted, Bypass, AllSigned, Restricted, Default, Undefined.

.PARAMETER Scope
    Target ExecutionPolicy scope. Valid values: CurrentUser (default), Process, LocalMachine.
    CurrentUser and Process do not require Administrator privileges. LocalMachine requires elevation.

.PARAMETER Reset
    Shortcut to reset the selected -Scope (default: CurrentUser) to Undefined, removing custom overrides.

.PARAMETER UnblockPath
    Optional path to a script file (e.g., C:\Scripts\MyScript.ps1) or directory to remove the Mark-of-the-Web
    (Zone.Identifier) NTFS alternate data stream using Unblock-File.

.PARAMETER Recurse
    When -UnblockPath points to a directory, recursively unblocks all .ps1, .psm1, and .psd1 files in subfolders.

.PARAMETER Force
    Suppresses Set-ExecutionPolicy confirmation prompts. Enabled by default when applying a policy unless
    overridden with -Force:$false.

.PARAMETER ShowCommands
    Prints a ready-to-copy cheat sheet of PowerShell console commands for all ExecutionPolicy variants and exits.

.PARAMETER Help
    Displays the interactive console help screen and exits cleanly (code 0). Aliased to -h and -HelpMe.

.EXAMPLE
    .\Set-UserExecutionPolicy.ps1 -AuditOnly
    Audits effective ExecutionPolicy, all 5 scopes, and checks for GPO (MachinePolicy/UserPolicy) overrides.

.EXAMPLE
    .\Set-UserExecutionPolicy.ps1 -Policy RemoteSigned
    Allows local scripts for the current user without requiring Administrator privileges.

.EXAMPLE
    .\Set-UserExecutionPolicy.ps1 -Policy RemoteSigned -UnblockPath "C:\Path\To\Script.ps1"
    Sets RemoteSigned for CurrentUser and removes the Zone.Identifier internet block from the target script.

.EXAMPLE
    .\Set-UserExecutionPolicy.ps1 -Policy RemoteSigned -UnblockPath "C:\Scripts" -Recurse
    Sets RemoteSigned for CurrentUser and recursively unblocks all PowerShell scripts in C:\Scripts.

.EXAMPLE
    .\Set-UserExecutionPolicy.ps1 -Policy Bypass -Scope Process
    Temporarily sets Bypass for the current PowerShell process only without touching the registry.

.EXAMPLE
    .\Set-UserExecutionPolicy.ps1 -Reset
    Removes the CurrentUser ExecutionPolicy override (sets CurrentUser scope to Undefined).

.EXAMPLE
    .\Set-UserExecutionPolicy.ps1 -ShowCommands
    Prints a copy-paste reference of ready-to-run PowerShell commands for all variants.

.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Set-UserExecutionPolicy.ps1" -Policy RemoteSigned
    Bootstraps and executes this script even when the current ExecutionPolicy is Restricted.

.EXAMPLE
    .\Invoke-GitHubScript.ps1 -UrlToDownload "https://github.com/romanpindela/Windows-Desktop/blob/main/Set-UserExecutionPolicy/Set-UserExecutionPolicy.ps1" -ScriptArgs "-AuditOnly"
    Downloads and runs Set-UserExecutionPolicy.ps1 in audit mode directly from GitHub.

.NOTES
    Author:        Roman Pindela
    Email:         roman.pindela@gmail.com
    GitHub:        https://github.com/romanpindela
    Version:       1.0.0
    Last Modified: 2026-12-10
    Requirements:  Windows 10/11 or Windows Server, Windows PowerShell 5.1+ or PowerShell 7+
#>

[CmdletBinding(DefaultParameterSetName = 'Help', SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param (
    [Parameter(ParameterSetName = 'Audit', Mandatory = $true, HelpMessage = 'Read-only audit of all ExecutionPolicy scopes and GPO overrides.')]
    [Alias('Audit', 'Status')]
    [switch]$AuditOnly,

    [Parameter(ParameterSetName = 'Apply', Mandatory = $true, Position = 0, HelpMessage = 'ExecutionPolicy variant to apply.')]
    [ValidateSet('RemoteSigned', 'Unrestricted', 'Bypass', 'AllSigned', 'Restricted', 'Default', 'Undefined')]
    [string]$Policy,

    [Parameter(ParameterSetName = 'Apply', Mandatory = $false, HelpMessage = 'Target scope (CurrentUser, Process, LocalMachine).')]
    [Parameter(ParameterSetName = 'Reset', Mandatory = $false, HelpMessage = 'Target scope to reset to Undefined.')]
    [ValidateSet('CurrentUser', 'Process', 'LocalMachine')]
    [string]$Scope = 'CurrentUser',

    [Parameter(ParameterSetName = 'Reset', Mandatory = $true, HelpMessage = 'Reset target scope execution policy to Undefined.')]
    [switch]$Reset,

    [Parameter(ParameterSetName = 'Apply', Mandatory = $false, HelpMessage = 'Optional file or folder path to unblock (remove Zone.Identifier).')]
    [Parameter(ParameterSetName = 'UnblockOnly', Mandatory = $true, HelpMessage = 'File or folder path to unblock (remove Zone.Identifier).')]
    [ValidateNotNullOrEmpty()]
    [string]$UnblockPath,

    [Parameter(ParameterSetName = 'Apply', Mandatory = $false, HelpMessage = 'Recursively unblock PowerShell files when -UnblockPath is a directory.')]
    [Parameter(ParameterSetName = 'UnblockOnly', Mandatory = $false, HelpMessage = 'Recursively unblock PowerShell files when -UnblockPath is a directory.')]
    [switch]$Recurse,

    [Parameter(ParameterSetName = 'Apply', Mandatory = $false, HelpMessage = 'Suppress Set-ExecutionPolicy confirmation prompts.')]
    [Parameter(ParameterSetName = 'Reset', Mandatory = $false, HelpMessage = 'Suppress Set-ExecutionPolicy confirmation prompts.')]
    [switch]$Force = $true,

    [Parameter(ParameterSetName = 'Commands', Mandatory = $true, HelpMessage = 'Display ready-to-copy PowerShell commands for all variants.')]
    [Alias('CheatSheet', 'Examples')]
    [switch]$ShowCommands,

    [Parameter(ParameterSetName = 'Help', Mandatory = $false, HelpMessage = 'Display help screen.')]
    [Alias('h', 'HelpMe')]
    [switch]$Help
)

Set-StrictMode -Version Latest

# --- CONSTANTS & METADATA ---
$SCRIPT_VERSION = '1.0.0'
$AUTHOR_NAME    = 'Roman Pindela'
$AUTHOR_EMAIL   = 'roman.pindela@gmail.com'
$AUTHOR_GITHUB  = 'https://github.com/romanpindela'

$POLICY_DESCRIPTIONS = @{
    'RemoteSigned' = 'Recommended: Local scripts run without signature; downloaded scripts require signature or Unblock-File.'
    'Unrestricted' = 'Permissive: Runs all scripts; shows a security prompt before running unsigned internet scripts.'
    'Bypass'       = 'No restrictions: Nothing is blocked and there are no warnings or prompts.'
    'AllSigned'    = 'Strict: Every script (including local) must be digitally signed by a trusted publisher.'
    'Restricted'   = 'Locked down: Blocks all scripts; interactive commands only (Windows client default).'
    'Default'      = 'Platform default: Restricted on Windows client, RemoteSigned on Windows Server.'
    'Undefined'    = 'Cleared: Removes the policy from this scope so lower-precedence scopes take effect.'
}

# --- HELPER FUNCTIONS ---

function Test-IsAdministrator {
    <#
    .SYNOPSIS
        Language-independent check for Local Administrators membership (SID S-1-5-32-544).
    #>
    $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    $adminSid  = New-Object Security.Principal.SecurityIdentifier([Security.Principal.WellKnownSidType]::BuiltInAdministratorsSid, $null)
    return $principal.IsInRole($adminSid)
}

function Show-ScriptHelp {
    Write-Host '==========================================================================' -ForegroundColor Cyan
    Write-Host ' SCRIPT  : Set-UserExecutionPolicy.ps1' -ForegroundColor Cyan
    Write-Host " VERSION : $SCRIPT_VERSION" -ForegroundColor Cyan
    Write-Host " AUTHOR  : $AUTHOR_NAME ($AUTHOR_EMAIL)" -ForegroundColor Cyan
    Write-Host " GITHUB  : $AUTHOR_GITHUB" -ForegroundColor Cyan
    Write-Host '==========================================================================' -ForegroundColor Cyan
    Write-Host ''
    Write-Host 'Description:' -ForegroundColor Yellow
    Write-Host '  Audits and sets PowerShell ExecutionPolicy for CurrentUser (no Admin),'
    Write-Host '  Process (current console only), or LocalMachine (Admin), across all'
    Write-Host '  variants, with optional Zone.Identifier (Mark of the Web) unblocking.'
    Write-Host ''
    Write-Host 'Supported Variants (-Policy):' -ForegroundColor Yellow
    foreach ($key in @('RemoteSigned', 'Unrestricted', 'Bypass', 'AllSigned', 'Restricted', 'Default', 'Undefined')) {
        Write-Host ("  {0,-14} - {1}" -f $key, $POLICY_DESCRIPTIONS[$key]) -ForegroundColor Gray
    }
    Write-Host ''
    Write-Host 'Quick Usage Examples:' -ForegroundColor Yellow
    Write-Host '  1. Audit current ExecutionPolicy across all scopes (read-only):'
    Write-Host '     .\Set-UserExecutionPolicy.ps1 -AuditOnly' -ForegroundColor Green
    Write-Host ''
    Write-Host '  2. Recommended: Allow local scripts for CurrentUser (no Admin):'
    Write-Host '     .\Set-UserExecutionPolicy.ps1 -Policy RemoteSigned' -ForegroundColor Green
    Write-Host ''
    Write-Host '  3. Allow local scripts + unblock a specific downloaded script:'
    Write-Host '     .\Set-UserExecutionPolicy.ps1 -Policy RemoteSigned -UnblockPath "C:\Scripts\MyScript.ps1"' -ForegroundColor Green
    Write-Host ''
    Write-Host '  4. Allow local scripts + recursively unblock a folder of scripts:'
    Write-Host '     .\Set-UserExecutionPolicy.ps1 -Policy RemoteSigned -UnblockPath "C:\Scripts" -Recurse' -ForegroundColor Green
    Write-Host ''
    Write-Host '  5. Temporary Bypass for current PowerShell window only:'
    Write-Host '     .\Set-UserExecutionPolicy.ps1 -Policy Bypass -Scope Process' -ForegroundColor Green
    Write-Host ''
    Write-Host '  6. Reset CurrentUser scope back to Undefined:'
    Write-Host '     .\Set-UserExecutionPolicy.ps1 -Reset' -ForegroundColor Green
    Write-Host ''
    Write-Host '  7. Print full copy-paste command cheat sheet:'
    Write-Host '     .\Set-UserExecutionPolicy.ps1 -ShowCommands' -ForegroundColor Green
    Write-Host '==========================================================================' -ForegroundColor Cyan
}

function Show-CommandCheatSheet {
    Write-Host '==========================================================================' -ForegroundColor Cyan
    Write-Host ' READY-TO-COPY POWERSHELL COMMANDS (USER CONSOLE CHEAT SHEET)' -ForegroundColor Cyan
    Write-Host '==========================================================================' -ForegroundColor Cyan

    Write-Host "`n[1] Check current ExecutionPolicy (all scopes + GPO):" -ForegroundColor Yellow
    Write-Host '    Get-ExecutionPolicy -List' -ForegroundColor Green

    Write-Host "`n[2] Recommended: Local scripts allowed for CurrentUser (No Admin):" -ForegroundColor Yellow
    Write-Host '    Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force' -ForegroundColor Green

    Write-Host "`n[3] RemoteSigned + Unblock single downloaded script (No Admin):" -ForegroundColor Yellow
    Write-Host '    Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force; Unblock-File -Path "C:\Sciezka\Do\skryptu.ps1"' -ForegroundColor Green

    Write-Host "`n[4] RemoteSigned + Unblock entire folder recursively (No Admin):" -ForegroundColor Yellow
    Write-Host '    Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force; Get-ChildItem -Path "C:\Sciezka\Do\Folderu" -Include *.ps1,*.psm1,*.psd1 -Recurse | Unblock-File' -ForegroundColor Green

    Write-Host "`n[5] Temporary Bypass for current console session ONLY (No Admin, no registry change):" -ForegroundColor Yellow
    Write-Host '    Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process -Force' -ForegroundColor Green

    Write-Host "`n[6] One-shot run from CMD / Run / PowerShell without changing policy:" -ForegroundColor Yellow
    Write-Host '    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Sciezka\Do\skryptu.ps1"' -ForegroundColor Green
    Write-Host '    pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Sciezka\Do\skryptu.ps1"' -ForegroundColor Green

    Write-Host "`n[7] Other CurrentUser variants (No Admin):" -ForegroundColor Yellow
    Write-Host '    # Unrestricted (all scripts, warns on downloaded):' -ForegroundColor DarkGray
    Write-Host '    Set-ExecutionPolicy -ExecutionPolicy Unrestricted -Scope CurrentUser -Force' -ForegroundColor Green
    Write-Host '    # Bypass (no blocks, no warnings):' -ForegroundColor DarkGray
    Write-Host '    Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope CurrentUser -Force' -ForegroundColor Green
    Write-Host '    # AllSigned (strict - only digitally signed scripts):' -ForegroundColor DarkGray
    Write-Host '    Set-ExecutionPolicy -ExecutionPolicy AllSigned -Scope CurrentUser -Force' -ForegroundColor Green
    Write-Host '    # Restricted (block all scripts):' -ForegroundColor DarkGray
    Write-Host '    Set-ExecutionPolicy -ExecutionPolicy Restricted -Scope CurrentUser -Force' -ForegroundColor Green
    Write-Host '    # Undefined (remove CurrentUser override):' -ForegroundColor DarkGray
    Write-Host '    Set-ExecutionPolicy -ExecutionPolicy Undefined -Scope CurrentUser -Force' -ForegroundColor Green

    Write-Host "`n[8] System-wide LocalMachine (REQUIRES Administrator):" -ForegroundColor Yellow
    Write-Host '    Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine -Force' -ForegroundColor Green
    Write-Host '==========================================================================' -ForegroundColor Cyan
}

function Get-ExecutionPolicyState {
    <#
    .SYNOPSIS
        Returns a structured snapshot of effective ExecutionPolicy, all 5 scopes, and GPO override status.
    #>
    $scopeList = Get-ExecutionPolicy -List
    $scopeMap  = @{}
    foreach ($entry in $scopeList) {
        $scopeMap[$entry.Scope.ToString()] = $entry.ExecutionPolicy.ToString()
    }

    $machineGpo = $scopeMap['MachinePolicy']
    $userGpo    = $scopeMap['UserPolicy']
    $gpoActive  = ($machineGpo -ne 'Undefined') -or ($userGpo -ne 'Undefined')

    $effective = (Get-ExecutionPolicy).ToString()

    return [PSCustomObject]@{
        ComputerName        = $env:COMPUTERNAME
        UserName            = "$env:USERDOMAIN\$env:USERNAME"
        PowerShellVersion   = $PSVersionTable.PSVersion.ToString()
        PowerShellEdition   = $PSVersionTable.PSEdition
        IsAdministrator     = Test-IsAdministrator
        EffectivePolicy     = $effective
        MachinePolicy_GPO   = $machineGpo
        UserPolicy_GPO      = $userGpo
        Process             = $scopeMap['Process']
        CurrentUser         = $scopeMap['CurrentUser']
        LocalMachine        = $scopeMap['LocalMachine']
        GpoOverrideActive   = $gpoActive
        Timestamp           = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    }
}

function Write-PolicyAuditSummary {
    param (
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$State,

        [Parameter(Mandatory = $false)]
        [string]$Header = 'PowerShell ExecutionPolicy Audit'
    )

    Write-Host "`n=== $Header ===" -ForegroundColor Cyan
    Write-Host ("  Host / User        : {0} ({1})" -f $State.ComputerName, $State.UserName) -ForegroundColor Gray
    Write-Host ("  PowerShell         : {0} ({1})" -f $State.PowerShellVersion, $State.PowerShellEdition) -ForegroundColor Gray
    Write-Host ("  Elevated (Admin)   : {0}" -f $State.IsAdministrator) -ForegroundColor Gray
    Write-Host ("  Effective Policy   : {0}" -f $State.EffectivePolicy) -ForegroundColor Green
    Write-Host ''
    Write-Host '  Scope Precedence (highest -> lowest):' -ForegroundColor Yellow
    Write-Host ("    1. MachinePolicy (GPO) : {0}" -f $State.MachinePolicy_GPO) -ForegroundColor $(if ($State.MachinePolicy_GPO -ne 'Undefined') { 'Magenta' } else { 'DarkGray' })
    Write-Host ("    2. UserPolicy    (GPO) : {0}" -f $State.UserPolicy_GPO) -ForegroundColor $(if ($State.UserPolicy_GPO -ne 'Undefined') { 'Magenta' } else { 'DarkGray' })
    Write-Host ("    3. Process             : {0}" -f $State.Process) -ForegroundColor $(if ($State.Process -ne 'Undefined') { 'Cyan' } else { 'DarkGray' })
    Write-Host ("    4. CurrentUser         : {0}" -f $State.CurrentUser) -ForegroundColor $(if ($State.CurrentUser -ne 'Undefined') { 'Green' } else { 'DarkGray' })
    Write-Host ("    5. LocalMachine        : {0}" -f $State.LocalMachine) -ForegroundColor $(if ($State.LocalMachine -ne 'Undefined') { 'White' } else { 'DarkGray' })

    if ($State.GpoOverrideActive) {
        Write-Host "`n  [WARNING] Group Policy (MachinePolicy/UserPolicy) is active and overrides local scopes!" -ForegroundColor Yellow
        Write-Host '            Set-ExecutionPolicy for CurrentUser/LocalMachine will succeed in registry,' -ForegroundColor Yellow
        Write-Host '            but the GPO setting takes precedence until changed by an AD/Intune admin.' -ForegroundColor Yellow
    }
}

function Invoke-TargetUnblock {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param (
        [Parameter(Mandatory = $true)]
        [string]$TargetPath,

        [Parameter(Mandatory = $false)]
        [switch]$Recursive
    )

    if (-not (Test-Path -LiteralPath $TargetPath)) {
        Write-Error "UnblockPath does not exist: $TargetPath"
        return [PSCustomObject]@{
            Path      = $TargetPath
            Found     = 0
            Unblocked = 0
            Skipped   = 0
            Failed    = 1
        }
    }

    $resolved = (Resolve-Path -LiteralPath $TargetPath).Path
    $filesToCheck = @()

    if (Test-Path -LiteralPath $resolved -PathType Leaf) {
        $filesToCheck = @(Get-Item -LiteralPath $resolved)
    } else {
        $gciParams = @{
            Path        = $resolved
            File        = $true
            ErrorAction = 'SilentlyContinue'
        }
        if ($Recursive) {
            $gciParams['Recurse'] = $true
        }
        $filesToCheck = @(Get-ChildItem @gciParams | Where-Object { $_.Extension -in @('.ps1', '.psm1', '.psd1') })
    }

    $unblockedCount = 0
    $skippedCount   = 0
    $failedCount    = 0

    Write-Host "`n[INFO] Checking Zone.Identifier (Mark of the Web) on $($filesToCheck.Count) file(s)..." -ForegroundColor Cyan

    foreach ($file in $filesToCheck) {
        $hasZoneId = $null -ne (Get-Item -LiteralPath $file.FullName -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue)
        if (-not $hasZoneId) {
            $skippedCount++
            Write-Host "  [SKIPPED]   Not blocked: $($file.FullName)" -ForegroundColor DarkGray
            continue
        }

        if ($PSCmdlet.ShouldProcess($file.FullName, 'Remove Zone.Identifier (Unblock-File)')) {
            try {
                Unblock-File -LiteralPath $file.FullName -ErrorAction Stop
                $unblockedCount++
                Write-Host "  [UNBLOCKED] Cleared Zone.Identifier: $($file.FullName)" -ForegroundColor Green
            }
            catch {
                $failedCount++
                Write-Host "  [FAILED]    Could not unblock $($file.FullName): $($_.Exception.Message)" -ForegroundColor Red
            }
        }
    }

    return [PSCustomObject]@{
        Path      = $resolved
        Found     = $filesToCheck.Count
        Unblocked = $unblockedCount
        Skipped   = $skippedCount
        Failed    = $failedCount
    }
}

# --- MAIN EXECUTION ---

# 1. Handle Help or empty invocation
if ($PSCmdlet.ParameterSetName -eq 'Help' -or $Help) {
    Show-ScriptHelp
    return
}

# 2. Handle Copy-Paste Command Cheat Sheet
if ($PSCmdlet.ParameterSetName -eq 'Commands') {
    Show-CommandCheatSheet
    return
}

# 3. Handle Audit-Only Mode
if ($PSCmdlet.ParameterSetName -eq 'Audit') {
    $state = Get-ExecutionPolicyState
    Write-PolicyAuditSummary -State $state -Header 'PowerShell ExecutionPolicy Audit (Read-Only)'
    return $state
}

# 4. Handle Unblock-Only Mode
if ($PSCmdlet.ParameterSetName -eq 'UnblockOnly') {
    $unblockResult = Invoke-TargetUnblock -TargetPath $UnblockPath -Recursive:$Recurse
    return $unblockResult
}

# 5. Handle Apply / Reset Modes
$targetPolicy = if ($PSCmdlet.ParameterSetName -eq 'Reset') { 'Undefined' } else { $Policy }

# Validate permissions for LocalMachine scope
if ($Scope -eq 'LocalMachine' -and -not (Test-IsAdministrator)) {
    Write-Host '[ERROR] Setting ExecutionPolicy for Scope "LocalMachine" requires Administrator privileges.' -ForegroundColor Red
    Write-Host '        Run PowerShell as Administrator, or use -Scope CurrentUser / -Scope Process (no Admin required).' -ForegroundColor Yellow
    exit 1
}

$beforeState = Get-ExecutionPolicyState
$currentInScope = $beforeState.$Scope
$policyChanged  = $false

Write-Host "`n[INFO] Target Scope  : $Scope" -ForegroundColor Cyan
Write-Host "[INFO] Target Policy : $targetPolicy ($($POLICY_DESCRIPTIONS[$targetPolicy]))" -ForegroundColor Cyan
Write-Host "[INFO] Current Value : $currentInScope" -ForegroundColor Gray

if ($currentInScope -eq $targetPolicy) {
    Write-Host "[OK] Scope '$Scope' is already set to '$targetPolicy'. No policy change required." -ForegroundColor Green
} else {
    $actionDesc = "Set-ExecutionPolicy -ExecutionPolicy $targetPolicy -Scope $Scope"
    if ($PSCmdlet.ShouldProcess("Scope=$Scope", $actionDesc)) {
        try {
            Set-ExecutionPolicy -ExecutionPolicy $targetPolicy -Scope $Scope -Force:$Force -ErrorAction Stop
            $policyChanged = $true
            Write-Host "[SUCCESS] Updated ExecutionPolicy for Scope '$Scope': '$currentInScope' -> '$targetPolicy'." -ForegroundColor Green
        }
        catch [System.Security.SecurityException] {
            # PowerShell throws SecurityException when a higher-precedence scope (e.g., GPO or Process) overrides the new setting,
            # even though the registry value for CurrentUser/LocalMachine was updated.
            Write-Host "[WARNING] Registry updated for Scope '$Scope', but a higher-precedence scope overrides it:" -ForegroundColor Yellow
            Write-Host "          $($_.Exception.Message)" -ForegroundColor Yellow
            $policyChanged = $true
        }
        catch {
            Write-Error "Failed to set ExecutionPolicy '$targetPolicy' for Scope '$Scope': $($_.Exception.Message)"
            exit 1
        }
    }
}

# Optional: Unblock target file or directory if -UnblockPath was provided
$unblockSummary = $null
if (-not [string]::IsNullOrWhiteSpace($UnblockPath)) {
    $unblockSummary = Invoke-TargetUnblock -TargetPath $UnblockPath -Recursive:$Recurse
}

$afterState = Get-ExecutionPolicyState
Write-PolicyAuditSummary -State $afterState -Header 'Updated PowerShell ExecutionPolicy State'

return [PSCustomObject]@{
    ComputerName      = $afterState.ComputerName
    UserName          = $afterState.UserName
    TargetScope       = $Scope
    PreviousValue     = $currentInScope
    TargetPolicy      = $targetPolicy
    PolicyChanged     = $policyChanged
    EffectivePolicy   = $afterState.EffectivePolicy
    GpoOverrideActive = $afterState.GpoOverrideActive
    UnblockResult     = $unblockSummary
    Timestamp         = $afterState.Timestamp
}
