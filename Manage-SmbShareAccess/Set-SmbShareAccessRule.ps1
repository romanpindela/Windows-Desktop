<#
.SYNOPSIS
    Manage direct SMB and folder permissions on an existing local share.
.NOTES
    Author: Roman Pindela
    Email: roman.pindela@gmail.com
    GitHub: https://github.com/romanpindela
    Version: 1.0.0
    Last Modified: 2026-12-18
#>
using namespace System.Security.Principal
using namespace System.Security.AccessControl

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [ValidateNotNullOrEmpty()][ValidatePattern('^[^\s*?\[\]\\/\x00-\x1f][^*?\[\]\\/\x00-\x1f]*$')]
    [string]$ShareName,
    [ValidateNotNullOrEmpty()][ValidatePattern('\S')][string[]]$AccountName,
    [ValidateSet('Grant','Revoke','Deny')][string]$Action,
    [ValidateSet('Read','Change','FullControl')][string]$AccessRight = 'Read',
    [switch]$ApplyToNtfs,
    [ValidateNotNullOrEmpty()][ValidatePattern('^[a-zA-Z]:[\\/]')][string]$LogPath = 'C:\Logs',
    [Alias('h')][switch]$Help
)

begin {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    function Show-ScriptHelp {
        Write-Host 'Set-SmbShareAccessRule.ps1 -ShareName NAME -AccountName USER[,USER] -Action Grant|Revoke|Deny' -ForegroundColor Cyan
        Write-Host 'Grant [-AccessRight Read|Change|FullControl] (default Read). Deny blocks all rights.'
        Write-Host 'Revoke removes explicit Allow AND Deny entries. Inherited rules remain.'
        Write-Host 'Options: -ApplyToNtfs:$false (SMB only), -LogPath C:\Logs, -WhatIf, -Confirm, -Help (-h)'
        Write-Host 'Example: .\Set-SmbShareAccessRule.ps1 -ShareName Data -AccountName ".\Editors" -Action Grant -WhatIf'
    }

    function Show-LogLine {
        param([string]$Text, [string]$Color)
        Write-Host $Text -ForegroundColor $Color
    }

    function Write-ShareLog {
        param([string]$Level, [string]$Step, [string]$Message)
        $colors = @{ INFO='Green'; WARN='Yellow'; ERROR='Red'; DEBUG='Cyan' }
        $line = '[{0:yyyy-MM-dd HH:mm:ss}] [{1}] [{2}] {3}' -f (Get-Date), $Level, $Step, ($Message -replace '[\r\n]', ' ')
        Show-LogLine -Text $line -Color $colors[$Level]
        if ($logFile) {
            [IO.File]::AppendAllText($logFile, $line + [Environment]::NewLine)
        }
    }

    function Resolve-AccountSid {
        param([string]$Name)
        if ($Name.StartsWith('.\')) { $Name = $env:COMPUTERNAME + $Name.Substring(1) }
        if ($Name -match '^S-\d-') { return [SecurityIdentifier]::new($Name) }
        return [NTAccount]::new($Name).Translate([SecurityIdentifier])
    }

    function Get-RuleState {
        param([SecurityIdentifier]$Sid)
        $smb = @(foreach ($entry in (Get-SmbShareAccess -InputObject $share -ErrorAction Stop)) {
            if ($entry.AccountName -eq $account -or (Resolve-AccountSid $entry.AccountName) -eq $Sid) {
                '{0}:{1}' -f $entry.AccessControlType, $entry.AccessRight
            }
        })
        $rules = @()
        $acl = $null
        if ($ApplyToNtfs) {
            $acl = Get-Acl -LiteralPath $share.Path -ErrorAction Stop
            $rules = @($acl.GetAccessRules($true, $true, [SecurityIdentifier]) |
                Where-Object { $_.IdentityReference -eq $Sid })
        }
        [pscustomobject]@{ SMB=$smb; Rules=$rules; Acl=$acl }
    }

    function Get-RuleReport {
        param($State)
        $levels = @{ 'Allow:Read'=1; 'Allow:Change'=2; 'Allow:Full'=3 }
        $shareRank = 0
        $mask = 0
        $folderDenied = $false
        $details = @(foreach ($rule in $State.Rules) {
            if (-not ($rule.PropagationFlags -band [PropagationFlags]::InheritOnly)) {
                if ($rule.AccessControlType -eq 'Deny') { $folderDenied = $true }
                else { $mask = $mask -bor [int]$rule.FileSystemRights }
            }
            '{0}:{1} (Inherited={2}, Flags={3}, Propagation={4})' -f $rule.AccessControlType,
                $rule.FileSystemRights, $rule.IsInherited, $rule.InheritanceFlags, $rule.PropagationFlags
        })
        foreach ($entry in $State.SMB) {
            $shareRank = [Math]::Max($shareRank, [int]$levels[$entry])
        }
        $folderRank = 0
        foreach ($key in 'Read','Change','FullControl') {
            if (($mask -band $rights[$key]) -eq $rights[$key]) { $folderRank = $levels["Allow:$($mapping[$key])"] }
        }
        $comparison = 'Comparable direct rights'
        if (-not $ApplyToNtfs) { $comparison = 'NTFS skipped' }
        elseif ($folderDenied -or ($State.SMB -like 'Deny:*') -or ($State.SMB -like '*:Custom')) {
            $comparison = 'Deny or custom rules present. Review effective access.'
        }
        elseif ($shareRank -gt $folderRank) { $comparison = 'NTFS is more restrictive' }
        elseif ($shareRank -lt $folderRank) { $comparison = 'SMB is more restrictive' }
        [pscustomobject]@{ SMB=$State.SMB; NTFS=$details; Comparison=$comparison }
    }

    function Set-DirectRule {
        [CmdletBinding(SupportsShouldProcess)]
        param($State, [SecurityIdentifier]$Sid)
        $allow = @($State.SMB -like 'Allow:*')
        $blocked = [bool]($State.SMB -like 'Deny:*')
        $explicit = @($State.Rules | Where-Object { -not $_.IsInherited })
        $target = @{ InputObject=$share; AccountName=$account; Force=$true; Confirm=$false; ErrorAction='Stop' }
        if ($Action -eq 'Grant' -and ($blocked -or ($explicit | Where-Object AccessControlType -eq Deny))) {
            throw "Explicit deny for $account. Review before removing it with Revoke."
        }
        if (-not $PSCmdlet.ShouldProcess("$ShareName ($($share.Path)) / $account", $operation)) { return $false }
        $replaceAllow = $Action -eq 'Grant' -and ($allow.Count -ne 1 -or $allow[0] -ne "Allow:$($mapping[$AccessRight])")
        if ($Action -eq 'Deny' -and -not $blocked) { Block-SmbShareAccess @target | Out-Null }
        if ($allow.Count -and ($Action -eq 'Revoke' -or $replaceAllow)) { Revoke-SmbShareAccess @target | Out-Null }
        if ($ApplyToNtfs) {
            $acl = $State.Acl
            if ($Action -eq 'Revoke') {
                foreach ($rule in $explicit) { $acl.RemoveAccessRuleSpecific($rule) }
            }
            else {
                $type = if ($Action -eq 'Grant') { 'Allow' } else { 'Deny' }
                $bits = if ($Action -eq 'Grant') { $rights[$AccessRight] } else { $rights.FullControl }
                $acl.SetAccessRule([FileSystemAccessRule]::new($Sid, $bits, 'ContainerInherit, ObjectInherit', 'None', $type))
            }
            if ($Action -ne 'Revoke' -or $explicit.Count) {
                Set-Acl -LiteralPath $share.Path -AclObject $acl -Confirm:$false -ErrorAction Stop
            }
        }
        if ($replaceAllow) { Grant-SmbShareAccess @target -AccessRight $mapping[$AccessRight] | Out-Null }
        if ($Action -eq 'Revoke' -and $blocked) { Unblock-SmbShareAccess @target | Out-Null }
        return $true
    }

    if ($Help -or $PSBoundParameters.Count -eq 0) { Show-ScriptHelp; exit 0 }
    if (-not ($ShareName -and $AccountName -and $Action)) { throw 'Specify ShareName, AccountName and Action.' }
    if (-not $PSBoundParameters.ContainsKey('ApplyToNtfs')) { $ApplyToNtfs = $true }
    $rights = @{
        Read = [int][FileSystemRights]'ReadAndExecute, Synchronize'
        Change = [int][FileSystemRights]'Modify, Synchronize'
        FullControl = [int][FileSystemRights]::FullControl
    }
    $mapping = @{ Read='Read'; Change='Change'; FullControl='Full' }
    $operation = switch ($Action) {
        Grant { "Grant $AccessRight" }
        Deny { 'Deny all rights' }
        Revoke { 'Remove explicit Allow and Deny entries' }
    }
    $operation += " (NTFS=$ApplyToNtfs)"
    $logFile = $null
    $identity = [WindowsIdentity]::GetCurrent()
}
process {
    try {
        $principal = [WindowsPrincipal]::new($identity)
        $isAdmin = $principal.IsInRole([SecurityIdentifier]::new('S-1-5-32-544'))
        if (-not $isAdmin -and -not $WhatIfPreference) {
            if ($env:SMB_RULE_ELEVATED -eq '1') { throw 'Elevation did not provide administrator access.' }
            $params = @{ ShareName=$ShareName; AccountName=$AccountName; Action=$Action; AccessRight=$AccessRight
                ApplyToNtfs=[bool]$ApplyToNtfs; LogPath=$LogPath }
            if ($PSBoundParameters.ContainsKey('Confirm')) { $params.Confirm = [bool]$PSBoundParameters.Confirm }
            $payload = [Management.Automation.PSSerializer]::Serialize(@{ Path=$PSCommandPath; Params=$params })
            $data = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($payload))
            $command = @'
$env:SMB_RULE_ELEVATED = '1'
$job = [Management.Automation.PSSerializer]::Deserialize([Text.Encoding]::Unicode.GetString([Convert]::FromBase64String('PAYLOAD')))
$options = $job.Params
& $job.Path @options
if (-not $?) { exit 1 }
'@
            $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command.Replace('PAYLOAD',$data)))
            $exe = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
            $child = Start-Process -FilePath (Join-Path $PSHOME $exe) -Verb RunAs -Wait -PassThru -ArgumentList "-NoProfile -EncodedCommand $encoded"
            if ($child.ExitCode -ne 0) { throw "Elevated run failed ($($child.ExitCode)). Check the log." }
            return
        }
        if (-not $WhatIfPreference) {
            $directory = [IO.Directory]::CreateDirectory($LogPath)
            $logFile = Join-Path $directory.FullName ('Manage-SmbShareAccess_{0:yyyyMMdd}.log' -f (Get-Date))
        }
        Write-ShareLog -Level INFO -Step Start -Message "$ShareName / $operation / Operator=$($identity.User)"
        $shares = @(Get-SmbShare -Name $ShareName -ErrorAction Stop)
        if ($shares.Count -ne 1 -or $shares[0].Name -ne $ShareName -or -not $shares[0].Path) {
            throw 'Expected exactly one local folder share.'
        }
        $share = $shares[0]
        if ($ApplyToNtfs -and -not (Test-Path -LiteralPath $share.Path -PathType Container)) { throw 'Share folder unavailable.' }
        $accounts = [ordered]@{}
        foreach ($name in $AccountName) {
            $sid = Resolve-AccountSid $name
            $accounts[$sid.Value] = $sid.Translate([NTAccount]).Value
        }
        foreach ($key in $accounts.Keys) {
            $account = $accounts[$key]
            $state = Get-RuleState $key
            $before = Get-RuleReport $state
            Write-ShareLog -Level DEBUG -Step Before -Message "$account ($key) $(ConvertTo-Json $before -Compress)"
            $confirmation = @{}
            if ($PSBoundParameters.ContainsKey('Confirm')) { $confirmation.Confirm = $PSBoundParameters.Confirm }
            $changed = Set-DirectRule -State $state -Sid $key @confirmation
            $after = if ($changed) { Get-RuleReport (Get-RuleState $key) } else { $before }
            Write-ShareLog -Level INFO -Step After -Message "$account Applied=$changed $(ConvertTo-Json $after -Compress)"
            if ($after.Comparison -notin 'NTFS skipped','Comparable direct rights') { Write-ShareLog -Level WARN -Step Compare -Message "$account / $($after.Comparison)" }
            [pscustomobject]@{ ShareName=$ShareName; AccountName=$account; SID=$key; Action=$Action
                Applied=$changed; Before=$before; After=$after; LogFile=$logFile }
        }
    }
    catch {
        Write-ShareLog -Level ERROR -Step Failure -Message "$ShareName / $AccountName / $($_.Exception.Message) Check both ACLs for partial changes."
        throw
    }
    finally { $identity.Dispose() }
}
end { Write-Verbose 'Share permission processing finished.' }
