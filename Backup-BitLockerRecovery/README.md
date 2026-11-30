# Backup-BitLockerRecovery

![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207%2B-blue?logo=powershell)
![Platform](https://img.shields.io/badge/Platform-Windows%2010%20%7C%2011%20%7C%20Server-0078D6?logo=windows)
![Version](https://img.shields.io/badge/Version-1.0.0-brightgreen)
![License](https://img.shields.io/badge/License-MIT-lightgrey)

An enterprise-grade PowerShell utility for **Windows 10**, **Windows 11**, and **Windows Server** that discovers BitLocker volumes, exports `RecoveryPassword` / `NumericalPassword` key protectors to a verified, ACL-hardened TXT file, optionally escrows keys to **Active Directory** and/or **Microsoft Entra ID**, and displays a **detailed scope-of-success execution report**.

---

## 📋 Overview

Managing BitLocker recovery keys across workstations and servers requires not only exporting the keys, but also knowing **exactly whether the process succeeded and to what extent** (for example: whether all encrypted drives had a recovery password, whether the TXT file was verified on disk and ACL-protected, and whether Active Directory or Entra ID escrow succeeded for every protector).

### Key Capabilities

* **Language-Independent Elevation (`S-1-5-32-544`):** Checks administrator privileges by Well-Known SID (compatible with Polish, English, German, and all other Windows locales) and triggers automatic UAC elevation when needed.
* **Verified Local TXT Export:** Exports all `RecoveryPassword` and `NumericalPassword` protectors to a timestamped UTF-8 TXT file and validates file existence, byte size, and SHA-256 checksum.
* **Automatic NTFS ACL Hardening:** Restricts permissions on the generated TXT file exclusively to `SYSTEM` (`S-1-5-18`), Built-in `Administrators` (`S-1-5-32-544`), and the current user SID (can be disabled via `-NoAclRestriction`).
* **Active Directory & Entra ID Escrow:** Supports `-BackupToAD` (`Backup-BitLockerKeyProtector`) and `-BackupToEntraID` (`BackupToAAD-BitLockerKeyProtector`) with independent per-protector error handling.
* **Optional Missing Key Generation:** Automatically adds a `RecoveryPassword` protector to encrypted volumes that lack one when `-CreateMissingRecoveryKey` is specified.
* **Detailed Scope-of-Success Console Report:** Classifies every run as `FULL SUCCESS`, `PARTIAL SUCCESS`, `NO BITLOCKER VOLUMES`, `WHATIF / SIMULATION`, or `FAILED` with an 8-component breakdown, per-volume coverage table, masked key previews (or full keys via `-ShowKeysInConsole`), and actionable recommendations.
* **Security-First Logging:** Writes execution logs to `C:\Logs\` while **never** writing plaintext 48-digit recovery passwords into log files.
* **Automation-Ready:** Full `-WhatIf` / `-Confirm` (`SupportsShouldProcess`) and structured `[PSCustomObject]` pipeline output via `-PassThru`.

---

## 🏗️ Technical Architecture

### Workflow Flowchart (Mermaid)

```mermaid
flowchart TD
    A[Start Backup-BitLockerRecovery.ps1] --> B{No Args or -Help?}
    B -- Yes --> C[Show-ScriptHelp & Exit 0]
    B -- No --> D{Is Admin SID S-1-5-32-544?}
    D -- No & !SkipAdminCheck --> E[Invoke-SelfElevation via UAC]
    D -- Yes --> F[Initialize C:\Logs Audit Log]
    F --> G[Discover BitLocker Volumes]
    G --> H{Volumes Found?}
    H -- No --> I[Report: NO BITLOCKER VOLUMES]
    H -- Yes --> J[Inspect Protectors per Volume]
    J --> K{Missing Key & -CreateMissingRecoveryKey?}
    K -- Yes --> L[Add-BitLockerKeyProtector]
    K -- No --> M[Collect Recovery Passwords]
    L --> M
    M --> N[Optional: -BackupToAD / -BackupToEntraID]
    N --> O[Write TXT Report & Verify SHA-256]
    O --> P[Harden NTFS ACL via SIDs]
    P --> Q[Compute Overall Status & Scope Verdict]
    Q --> R[Show-BackupSummaryReport & Optional -PassThru]
```

### ASCII Execution Pipeline

```text
[Invocation] -> [Help/Param Gate] -> [SID S-1-5-32-544 UAC Check] -> [Init C:\Logs\]
      |
      v
[Get-BitLockerVolume] -> (Optional: Add Missing RecoveryPassword)
      |
      +---> [Local TXT Report] -> [Size & SHA-256 Verify] -> [NTFS ACL Hardening]
      +---> [Optional: Active Directory Escrow (Backup-BitLockerKeyProtector)]
      +---> [Optional: Entra ID Escrow (BackupToAAD-BitLockerKeyProtector)]
      |
      v
[Scope Classifier: FULL SUCCESS | PARTIAL SUCCESS | NO BITLOCKER VOLUMES | WHATIF | FAILED]
      |
      v
[Colorized Console Report] + [Optional: -PassThru PSCustomObject]
```

---

## 🛠️ Prerequisites

* **Operating System:** Windows 10 (Pro/Enterprise/Education), Windows 11, or Windows Server 2016+ with the `BitLocker` module.
* **PowerShell:** Windows PowerShell `5.1+` or PowerShell `7+`.
* **Privileges:** Local Administrator (`S-1-5-32-544`) — script automatically requests UAC elevation if launched non-elevated.
* **Unblock Downloaded Script:**
  ```powershell
  Unblock-File -Path ".\Backup-BitLockerRecovery.ps1"
  ```

---

## ⚙️ Parameters

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `-Export` | `[switch]` | `$false` | Executes the backup and detailed reporting workflow. Aliases: `-Run`, `-Backup`. |
| `-OutputPath` | `[string]` | `$env:USERPROFILE\Documents\BitLockerRecovery` | Target folder for the timestamped TXT recovery key report. |
| `-MountPoint` | `[string[]]` | All volumes | Optional specific drive letters / mount points (e.g., `'C:'`, `'D:'`). |
| `-BackupToAD` | `[switch]` | `$false` | Backs up recovery key protectors to Active Directory. |
| `-BackupToEntraID` | `[switch]` | `$false` | Backs up recovery key protectors to Microsoft Entra ID (Azure AD). |
| `-CreateMissingRecoveryKey` | `[switch]` | `$false` | Generates a `RecoveryPassword` protector on encrypted volumes that currently lack one. |
| `-NoAclRestriction` | `[switch]` | `$false` | Skips NTFS ACL hardening on the exported TXT file. |
| `-ShowKeysInConsole` | `[switch]` | `$false` | Prints full 48-digit recovery keys in the console summary instead of masked previews. |
| `-LogDirectory` | `[string]` | `C:\Logs` | Target directory for timestamped execution logs. |
| `-PassThru` | `[switch]` | `$false` | Emits the structured `[PSCustomObject]` execution report to the PowerShell pipeline. |
| `-SkipAdminCheck` | `[switch]` | `$false` | Bypasses the SID `S-1-5-32-544` elevation check (useful for `-WhatIf` or CI tests). |
| `-WhatIf` / `-Confirm` | `[switch]` | `$false` | Simulates or prompts before creating folders, adding protectors, escrowing keys, or writing files. |
| `-Help` | `[switch]` | `$false` | Displays formatted console help and exits cleanly (`exit 0`). Alias: `-h`. |

---

## 🚀 Usage Examples

### 1. Display Help Screen
```powershell
.\Backup-BitLockerRecovery.ps1 -Help
```
*(Running `.\Backup-BitLockerRecovery.ps1` with no arguments also displays help safely without modifying anything.)*

### 2. Standard Local TXT Backup (with NTFS ACL Hardening & Scope Report)
```powershell
.\Backup-BitLockerRecovery.ps1 -Export
```

### 3. Custom Output Path + Active Directory & Entra ID Escrow
```powershell
.\Backup-BitLockerRecovery.ps1 -OutputPath "C:\BitLockerKeys" -BackupToAD -BackupToEntraID
```

### 4. Target Specific Volume + Auto-Create Missing Recovery Key (Dry-Run First)
```powershell
.\Backup-BitLockerRecovery.ps1 -Export -MountPoint "C:" -CreateMissingRecoveryKey -WhatIf
.\Backup-BitLockerRecovery.ps1 -Export -MountPoint "C:" -CreateMissingRecoveryKey
```

### 5. Pipeline Automation with `-PassThru`
```powershell
$report = .\Backup-BitLockerRecovery.ps1 -Export -BackupToAD -PassThru
$report.OverallStatus
$report.ScopeSummary
$report.Volumes | Format-Table MountPoint, VolumeStatus, RecoveryKeyCount, LocalExportStatus, AdBackupStatus
```

### 6. Direct Execution via `Invoke-GitHubScript.ps1`
```powershell
.\Invoke-GitHubScript.ps1 -UrlToDownload "https://github.com/romanpindela/Windows-Desktop/blob/main/Backup-BitLockerRecovery/Backup-BitLockerRecovery.ps1" -ScriptArgs "-Export"
```

---

## 📊 Detailed Scope Classification

Every execution ends with a colorized summary classifying **both overall success and exact scope**:

| Overall Status | Meaning |
| :--- | :--- |
| **`FULL SUCCESS`** | All discovered BitLocker recovery keys were exported to TXT, the file was verified on disk (size + SHA-256), NTFS ACL hardening succeeded (unless `-NoAclRestriction`), and every requested AD/Entra ID backup succeeded with zero missing keys on encrypted volumes. |
| **`PARTIAL SUCCESS`** | Core local TXT export (or at least one escrow target) succeeded, **but** at least one component had a gap — e.g., an encrypted volume lacked a recovery password, AD/Entra ID backup failed for one or more protectors, or ACL hardening failed. Exact counts (`X/Y`) and actionable recommendations are displayed. |
| **`NO BITLOCKER VOLUMES`** | `Get-BitLockerVolume` returned 0 volumes on the host. |
| **`WHATIF / SIMULATION`** | Script ran with `-WhatIf`; volumes and protectors were inspected without modifying files, ACLs, or directory services. |
| **`FAILED`** | A fatal error occurred (e.g., BitLocker module unavailable, access denied, or 0 keys exported with failures). |

---

## 📁 Assets

Place optional screenshots, sample reports, or architecture diagrams in `./assets/`.

---

## 🔍 Logging & Troubleshooting

* **Log Location:** `C:\Logs\<yyyyMMdd-HHmmss>-Backup-BitLockerRecovery-<COMPUTERNAME>-<USERNAME>.log`
* **Key Confidentiality:** Plaintext 48-digit recovery passwords are written **only** to the ACL-hardened TXT file in `-OutputPath` and **never** logged to `C:\Logs\`.
* **AD Backup Fails (`PARTIAL SUCCESS`):** Verify the computer is domain-joined, can reach a Domain Controller, and has permissions to update `msFVE-RecoveryInformation` objects.
* **Entra ID Backup Fails (`PARTIAL SUCCESS`):** Run `dsregcmd /status` to confirm `AzureAdJoined : YES` and verify outbound HTTPS connectivity.

---

## 📜 Changelog

### [1.0.0] - 2026-11-30
* Initial production release in `Windows-Desktop`.
* Added verified TXT export with SHA-256 hash check and SID-based NTFS ACL hardening.
* Added optional Active Directory (`-BackupToAD`), Microsoft Entra ID (`-BackupToEntraID`), and missing key creation (`-CreateMissingRecoveryKey`).
* Added 8-component scope-of-success console report, per-volume breakdown, actionable recommendations, and `-PassThru` structured object output.

---

## 👤 Author

* **Roman Pindela**
* **Email:** [roman.pindela@gmail.com](mailto:roman.pindela@gmail.com)
* **GitHub:** [https://github.com/romanpindela](https://github.com/romanpindela)
* **LinkedIn:** [https://www.linkedin.com/in/romanmaksymilianpindela/](https://www.linkedin.com/in/romanmaksymilianpindela/)
