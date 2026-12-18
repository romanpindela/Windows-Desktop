Describe 'Set-SmbShareAccessRule' {
    BeforeAll {
        $path = Join-Path (Split-Path $PSScriptRoot) 'Set-SmbShareAccessRule.ps1'
        $source = Get-Content -LiteralPath $path -Raw
        # Run the production code with an in-memory ACL and no elevation or SMB provider.
        $runner = [scriptblock]::Create(($source -replace '(?m)^        \$isAdmin = .+$', '$isAdmin = $true'))
        $user = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
        function Get-SmbShare { [pscustomobject]@{ Name='Reports'; Path=$TestDrive } }
        function Get-SmbShareAccess { $fake.Entries }
        function Get-Acl { $fake.Acl }
        function Set-Acl { $fake.Writes++ }
        function Grant-SmbShareAccess {
            param($AccessRight)
            $fake.Entries = @([pscustomobject]@{ AccountName=$user; AccessControlType='Allow'; AccessRight=$AccessRight })
        }
        function Revoke-SmbShareAccess { $fake.Entries = @() }
        function Block-SmbShareAccess {
            $fake.Entries = @([pscustomobject]@{ AccountName=$user; AccessControlType='Deny'; AccessRight='Full' })
        }
        function Unblock-SmbShareAccess { $fake.Entries = @() }
    }
    BeforeEach {
        $fake = @{ Entries=@(); Acl=[System.Security.AccessControl.DirectorySecurity]::new(); Writes=0 }
        $options = @{ AccountName=$user; ShareName='Reports'; LogPath=(Get-Item $TestDrive).FullName }
    }
    It 'rejects invalid actions and levels' {
        $caught = $false
        try { & $runner @options -Action Remove } catch { $caught = $true }
        $caught | Should Be $true
        $caught = $false
        try { & $runner @options -Action Grant -AccessRight Write } catch { $caught = $true }
        $caught | Should Be $true
    }
    It 'previews without changing either ACL' {
        $result = & $runner @options -Action Grant -WhatIf
        $result.Applied | Should Be $false
        $fake.Writes | Should Be 0
        $fake.Entries.Count | Should Be 0
    }
    It 'maps all grant levels and reports before and after' {
        foreach ($level in 'Read','Change','FullControl') {
            $result = & $runner @options -Action Grant -AccessRight $level
            $result.After.Comparison | Should Be 'Comparable direct rights'
            $result.After.NTFS.Count | Should Be 1
            $result.After.NTFS[0] | Should Match 'ContainerInherit'
            $result.After.NTFS[0] | Should Match 'ObjectInherit'
        }
        $result.Before.SMB[0] | Should Be 'Allow:Change'
        $result.After.SMB[0] | Should Be 'Allow:Full'
        Test-Path -LiteralPath $result.LogFile | Should Be $true
    }
    It 'blocks, refuses implicit unblocking and revokes both layers' {
        $result = & $runner @options -Action Deny
        $result.After.NTFS[0] | Should Match 'Deny:FullControl'
        $caught = $false
        try { & $runner @options -Action Grant } catch { $caught = $true }
        $caught | Should Be $true
        $result = & $runner @options -Action Revoke
        $result.After.SMB.Count | Should Be 0
        $result.After.NTFS.Count | Should Be 0
    }
    It 'leaves NTFS untouched with SMB-only changes' {
        $result = & $runner @options -Action Grant -ApplyToNtfs:$false
        $result.After.SMB[0] | Should Be 'Allow:Read'
        $fake.Writes | Should Be 0
    }
}
