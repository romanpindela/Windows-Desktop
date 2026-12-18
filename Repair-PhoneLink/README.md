# Repair-PhoneLink

[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207%2B-blue.svg?logo=powershell)](https://microsoft.com/powershell)
[![Platform](https://img.shields.io/badge/Platform-Windows%2010%20%7C%2011-0078D6.svg?logo=windows)](https://www.microsoft.com/windows)
[![Version](https://img.shields.io/badge/Version-1.0.0-brightgreen.svg)](#changelog)

## Problem Statement

Use this script when Phone Link freezes on **Continue**, cannot pair with a phone, or still fails after a reset in Windows Settings.

> **Destructive repair.** `-Repair` uninstalls Phone Link for **all existing users** and removes provisioning for **new profiles**. It clears the current user's local Phone Link settings and reinstalls the app **only for that user**. Other users may lose local data and need to reinstall the app. There is no automatic rollback.

## Overview

Run [Repair-PhoneLink.ps1](Repair-PhoneLink.ps1) from the affected Windows account. Start with an audit or preview. Repair requests confirmation by default and checks that WinGet can find [Phone Link in Microsoft Store](https://apps.microsoft.com/detail/9NMPJ99VJBWV) before stopping processes. Repair accepts the source and package agreements.

1. Stop `PhoneExperienceHost` and `YourPhone`.
2. Remove `Microsoft.YourPhone` packages for all users and the provisioned copy, if present.
3. Check that the current user's registration is gone. Delete only the remaining `%LOCALAPPDATA%\Packages\Microsoft.YourPhone_8wekyb3d8bbwe` directory. Skip unsafe directory links.
4. After successful cleanup, remove the current user's `HKCU\Software\Microsoft\YourPhone` and AppModel `SystemAppData\Microsoft.YourPhone_8wekyb3d8bbwe` keys if present.
5. Install Store product `9NMPJ99VJBWV` with WinGet. Check its exit code and the current user's AppX registration and status. Request launch unless `-NoLaunch` was supplied.

## Technical Architecture

```mermaid
flowchart TD
    A[Start] --> B{Mode}
    B -->|Help or no arguments| C[Show help]
    B -->|AuditOnly| D[Inspect local state]
    B -->|Repair with WhatIf| E[Preview without UAC or logging]
    B -->|Repair| F[Confirm and check account and elevation]
    F --> G{Package inventory and Store lookup OK?}
    G -->|No| H[Stop before removing packages]
    G -->|Yes| I[Stop processes and remove packages]
    I --> J[Clean local data and registry]
    J --> K[Reinstall and verify current user]
    K --> L{All steps succeeded?}
    L -->|No| M[Report failure and cleanup warnings]
    L -->|Yes| N[Optionally launch and return result]
```

## Environment & Prerequisites

- **OS:** Windows 10 or Windows 11 (English and Polish editions)
- **PowerShell:** Windows PowerShell 5.1 or PowerShell 7.x+
- **Dependencies:** `winget` (Microsoft **App Installer** from Microsoft Store) and internet access to the `msstore` source
- **Unblock downloaded script if needed:**
  ```powershell
  Unblock-File -Path ".\Repair-PhoneLink.ps1"
  ```

## Permissions Required

- **`-AuditOnly` / `-Help`:** **User** (no elevation required; `ProvisionedPackage` inspection is skipped unless already elevated)
- **`-Repair`:** **Admin** — Removing `-AllUsers` AppX packages and online `ProvisionedPackage` registrations requires Local Administrator privileges (`S-1-5-32-544`). The script automatically requests UAC elevation unless `-NoElevation` is specified.

Use the same account at the UAC prompt. Repair rejects SYSTEM and a change of account during elevation. Run from an already elevated user session to capture the result object in a pipeline. Automatic elevation returns the child process exit code to the calling console.

## Parameters

| Parameter | Alias | Type | Default | Description |
| :--- | :--- | :--- | :--- | :--- |
| `-AuditOnly` | `-Audit` | `[switch]` | `$false` | Read-only audit of Phone Link processes, AppX/Provisioned packages, AppData folders, HKCU registry keys, and `winget` availability. |
| `-Repair` | `-Apply`, `-Reinstall` | `[switch]` | `$false` | Executes the full 5-step clean reset and Microsoft Store reinstallation of Phone Link. |
| `-NoLaunch` | | `[switch]` | `$false` | Prevents automatically launching Phone Link after successful reinstallation. |
| `-NoElevation` | | `[switch]` | `$false` | Disables automatic UAC relaunch; fails cleanly if not running elevated. |
| `-LogPath` | | `[string]` | `C:\Logs` | Directory path for timestamped execution log files. |
| `-NoLog` | | `[switch]` | `$false` | Disables writing log files to disk. |
| `-Help` | `-h` | `[switch]` | `$false` | Displays interactive help and syntax reference. |

---

## Usage Examples

```powershell
# Display built-in help (also shown when run with no parameters)
.\Repair-PhoneLink.ps1 -Help

# Perform a read-only audit without Administrator privileges
.\Repair-PhoneLink.ps1 -AuditOnly

# Preview all 5 clean reset and reinstall steps without making changes
.\Repair-PhoneLink.ps1 -Repair -WhatIf

# Run full clean reset and Microsoft Store reinstallation, then launch Phone Link
.\Repair-PhoneLink.ps1 -Repair

# Unattended repair from an elevated session of the affected user
.\Repair-PhoneLink.ps1 -Repair -NoLaunch -NoElevation -Confirm:$false

# Export audit results to JSON for inventory/monitoring pipelines
.\Repair-PhoneLink.ps1 -AuditOnly -NoLog | ConvertTo-Json
```

### Run Directly from GitHub (via `Invoke-GitHubScript.ps1`)

```powershell
.\Invoke-GitHubScript.ps1 -UrlToDownload "https://github.com/romanpindela/Windows-Desktop/blob/main/Repair-PhoneLink/Repair-PhoneLink.ps1" -ScriptArgs "-AuditOnly"
# or
C:\PowerShell\Invoke-GitHubScript.ps1 -UrlToDownload "https://github.com/romanpindela/Windows-Desktop/blob/main/Repair-PhoneLink/Repair-PhoneLink.ps1" -ScriptArgs "-Repair"
```

---

## Results and troubleshooting

- Audit returns `Ready`, `WingetMissing`, `NotInstalled` or `Unhealthy`. `Ready` confirms local registration and WinGet availability only. It does not test pairing or Store connectivity.
- `-Repair -WhatIf` returns `Simulated`. Declining confirmation returns `Cancelled`. Neither writes a log.
- Successful repair returns `Success` with versions, removal counts, WinGet exit code and launch request status. Check that **Continue** opens the pairing screen and pair your phone again.
- Logs default to `C:\Logs\<yyyyMMdd-HHmmss>-Repair-PhoneLink-<COMPUTERNAME>-<USERNAME>.log`. Use `-NoLog` for a file-free audit.
- If the initial check fails, update App Installer and run `winget show --id 9NMPJ99VJBWV --exact --source msstore` to diagnose Store access.
- A successful lookup cannot guarantee the download. After removal the script attempts reinstallation even if cleanup reports errors. Incomplete cleanup or failed verification raises a terminating error. Review the log and reinstall [Phone Link](https://apps.microsoft.com/detail/9NMPJ99VJBWV) manually if needed.

## Changelog

### 1.0.0 (2026-12-18)
- Initial release with `-AuditOnly`, `-Repair`, `-NoLaunch`, `-NoElevation`, `-WhatIf` / `-Confirm` support, `Write-Progress` tracking, SID-based UAC elevation (`S-1-5-32-544`), centralized `C:\Logs\` logging, and PowerShell 5.1 / 7+ dual compatibility.

## Author

- **Roman Pindela**
- **Email:** [roman.pindela@gmail.com](mailto:roman.pindela@gmail.com)
- **GitHub:** [https://github.com/romanpindela](https://github.com/romanpindela)
- **License:** MIT
