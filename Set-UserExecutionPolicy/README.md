# Set-UserExecutionPolicy

[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207%2B-blue.svg?logo=powershell)](https://microsoft.com/powershell)
[![Platform](https://img.shields.io/badge/Platform-Windows%2010%20%7C%2011%20%7C%20Server-0078D6.svg?logo=windows)](https://www.microsoft.com/windows)
[![Version](https://img.shields.io/badge/Version-1.0.0-brightgreen.svg)](#author)

> **Purpose:** Ready-to-copy PowerShell commands and a standardized script (`Set-UserExecutionPolicy.ps1`) to audit and configure PowerShell **ExecutionPolicy** for a user across **all supported variants**, unblock downloaded scripts (`Zone.Identifier`), and execute scripts cleanly in a standard user's PowerShell console (without requiring Administrator rights for `CurrentUser` or `Process` scopes).

---

## 📋 Ready-to-Copy Commands (User PowerShell Console Cheat Sheet)

Copy and paste the exact variant you need directly into the user's PowerShell console.

### 0. Audit / Check Current Policy (Read-Only, No Admin)

```powershell
# Pure PowerShell: show all 5 scopes (including GPO overrides) and effective policy
Get-ExecutionPolicy -List
Get-ExecutionPolicy

# Using this script (detailed audit + GPO override detection)
.\Set-UserExecutionPolicy.ps1 -AuditOnly
```

---

### 1. `RemoteSigned` — Recommended Default (No Admin)

Allows local scripts to run without a digital signature. Scripts downloaded from the internet (`Zone.Identifier` / Mark of the Web) must be signed **or** unblocked with `Unblock-File`.

```powershell
# 1A. Pure PowerShell: Allow local scripts for CurrentUser (persistent, no Admin)
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force

# 1B. Pure PowerShell: Allow local scripts + unblock ONE specific downloaded script + run it
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force
Unblock-File -Path "C:\Sciezka\Do\Twojego\skryptu.ps1"
& "C:\Sciezka\Do\Twojego\skryptu.ps1"

# 1C. Pure PowerShell (one-liner): Set RemoteSigned + unblock + run
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force; Unblock-File -Path "C:\Sciezka\Do\Twojego\skryptu.ps1"; & "C:\Sciezka\Do\Twojego\skryptu.ps1"

# 1D. Pure PowerShell: Allow local scripts + recursively unblock ALL scripts in a folder
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force
Get-ChildItem -Path "C:\Sciezka\Do\Folderu" -Include *.ps1,*.psm1,*.psd1 -Recurse | Unblock-File

# 1E. Using Set-UserExecutionPolicy.ps1
.\Set-UserExecutionPolicy.ps1 -Policy RemoteSigned
.\Set-UserExecutionPolicy.ps1 -Policy RemoteSigned -UnblockPath "C:\Sciezka\Do\Twojego\skryptu.ps1"
.\Set-UserExecutionPolicy.ps1 -Policy RemoteSigned -UnblockPath "C:\Sciezka\Do\Folderu" -Recurse
```

---

### 2. `Process` Scope — Temporary for Current Console Window Only (No Admin, Zero Registry Changes)

Applies **only** to the currently open PowerShell window (`$env:PSExecutionPolicyPreference`). As soon as the console closes, everything reverts automatically.

```powershell
# 2A. Temporary Bypass for current PowerShell console + run script
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process -Force
& "C:\Sciezka\Do\Twojego\skryptu.ps1"

# 2B. One-liner: Temporary Bypass + unblock + run script
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process -Force; Unblock-File -Path "C:\Sciezka\Do\Twojego\skryptu.ps1"; & "C:\Sciezka\Do\Twojego\skryptu.ps1"

# 2C. Temporary RemoteSigned for current console only
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope Process -Force

# 2D. Using Set-UserExecutionPolicy.ps1
.\Set-UserExecutionPolicy.ps1 -Policy Bypass -Scope Process
.\Set-UserExecutionPolicy.ps1 -Policy RemoteSigned -Scope Process -UnblockPath "C:\Sciezka\Do\Twojego\skryptu.ps1"
```

---

### 3. One-Shot Script Launch Without Changing Policy (Bootstrap / `Restricted` Workaround)

Use these when the user's policy is `Restricted` and you want to run a script immediately (including running `Set-UserExecutionPolicy.ps1` itself for the first time!).

```powershell
# 3A. Windows PowerShell 5.1 — run any script once without changing ExecutionPolicy
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Sciezka\Do\Twojego\skryptu.ps1"

# 3B. Windows PowerShell 5.1 — run a script with arguments
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Sciezka\Do\Twojego\skryptu.ps1" -Param1 "Wartosc"

# 3C. PowerShell 7+ (pwsh) — run any script once without changing ExecutionPolicy
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Sciezka\Do\Twojego\skryptu.ps1"

# 3D. Bootstrap Set-UserExecutionPolicy.ps1 itself on a fresh/Restricted workstation
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Set-UserExecutionPolicy.ps1" -Policy RemoteSigned
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\Set-UserExecutionPolicy.ps1" -Policy RemoteSigned -UnblockPath "C:\Sciezka\Do\Twojego\skryptu.ps1"
```

---

### 4. `Unrestricted` — Permissive (No Admin)

Runs all local and downloaded scripts without requiring a signature, but still displays a security confirmation prompt before running unsigned scripts downloaded from the internet (unless unblocked).

```powershell
# Pure PowerShell
Set-ExecutionPolicy -ExecutionPolicy Unrestricted -Scope CurrentUser -Force

# Using Set-UserExecutionPolicy.ps1
.\Set-UserExecutionPolicy.ps1 -Policy Unrestricted
.\Set-UserExecutionPolicy.ps1 -Policy Unrestricted -Scope Process
```

---

### 5. `Bypass` — No Blocks, No Warnings (No Admin)

Nothing is blocked and there are no security warnings or prompts. Best used in `-Scope Process` for temporary runs; persistent `CurrentUser` `Bypass` is intended for trusted automation/dev profiles only.

```powershell
# Pure PowerShell (persistent for CurrentUser)
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope CurrentUser -Force

# Pure PowerShell (temporary for current session — safer)
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process -Force

# Using Set-UserExecutionPolicy.ps1
.\Set-UserExecutionPolicy.ps1 -Policy Bypass
.\Set-UserExecutionPolicy.ps1 -Policy Bypass -Scope Process
```

---

### 6. `AllSigned` — Strict Security (No Admin for `CurrentUser`)

Every script (including locally created `.ps1` files and PowerShell profiles) must be digitally signed by a trusted publisher.

```powershell
# Pure PowerShell
Set-ExecutionPolicy -ExecutionPolicy AllSigned -Scope CurrentUser -Force

# Using Set-UserExecutionPolicy.ps1
.\Set-UserExecutionPolicy.ps1 -Policy AllSigned
```

---

### 7. `Restricted` — Lock Down / Block All Scripts (No Admin for `CurrentUser`)

Blocks all `.ps1` script execution completely; only interactive commands in the console are allowed (Windows 10/11 client default).

```powershell
# Pure PowerShell
Set-ExecutionPolicy -ExecutionPolicy Restricted -Scope CurrentUser -Force

# Using Set-UserExecutionPolicy.ps1
.\Set-UserExecutionPolicy.ps1 -Policy Restricted
```

---

### 8. `Undefined` / `Default` / `-Reset` — Remove Override or Restore Defaults (No Admin for `CurrentUser`)

Use this after finishing work to remove the custom `CurrentUser` setting so Windows falls back to `LocalMachine` / platform defaults.

```powershell
# Pure PowerShell: Remove CurrentUser override (recommended cleanup)
Set-ExecutionPolicy -ExecutionPolicy Undefined -Scope CurrentUser -Force

# Pure PowerShell: Reset CurrentUser to Windows platform default (Restricted on client, RemoteSigned on Server)
Set-ExecutionPolicy -ExecutionPolicy Default -Scope CurrentUser -Force

# Using Set-UserExecutionPolicy.ps1
.\Set-UserExecutionPolicy.ps1 -Reset
.\Set-UserExecutionPolicy.ps1 -Policy Undefined
.\Set-UserExecutionPolicy.ps1 -Policy Default
```

---

### 9. `LocalMachine` Scope — System-Wide for All Users (Requires Administrator)

Persists the policy in `HKLM` for all users on the workstation. Requires an elevated PowerShell console (`Run as Administrator`).

```powershell
# Pure PowerShell (Admin required)
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine -Force
Set-ExecutionPolicy -ExecutionPolicy AllSigned    -Scope LocalMachine -Force
Set-ExecutionPolicy -ExecutionPolicy Restricted   -Scope LocalMachine -Force
Set-ExecutionPolicy -ExecutionPolicy Undefined    -Scope LocalMachine -Force

# Using Set-UserExecutionPolicy.ps1 (Admin required)
.\Set-UserExecutionPolicy.ps1 -Policy RemoteSigned -Scope LocalMachine
.\Set-UserExecutionPolicy.ps1 -Reset -Scope LocalMachine
```

---

### 10. Unblock-Only — Remove Internet Block (`Zone.Identifier`) Without Changing Policy (No Admin)

```powershell
# Pure PowerShell: Unblock a single downloaded script
Unblock-File -Path "C:\Sciezka\Do\Twojego\skryptu.ps1"

# Pure PowerShell: Check if a file is blocked (has Zone.Identifier stream)
Get-Item -Path "C:\Sciezka\Do\Twojego\skryptu.ps1" -Stream "Zone.Identifier" -ErrorAction SilentlyContinue

# Pure PowerShell: Recursively unblock all PowerShell files in a folder
Get-ChildItem -Path "C:\Sciezka\Do\Folderu" -Include *.ps1,*.psm1,*.psd1 -Recurse | Unblock-File

# Using Set-UserExecutionPolicy.ps1
.\Set-UserExecutionPolicy.ps1 -UnblockPath "C:\Sciezka\Do\Twojego\skryptu.ps1"
.\Set-UserExecutionPolicy.ps1 -UnblockPath "C:\Sciezka\Do\Folderu" -Recurse
```

---

### 11. Built-In Cheat Sheet & Dry-Run (`-WhatIf`)

```powershell
# Print the built-in copy-paste cheat sheet directly in the console
.\Set-UserExecutionPolicy.ps1 -ShowCommands

# Preview changes without modifying the system
.\Set-UserExecutionPolicy.ps1 -Policy RemoteSigned -UnblockPath "C:\Sciezka\Do\Twojego\skryptu.ps1" -WhatIf
```

---

### 12. Run Directly from GitHub (via `Invoke-GitHubScript.ps1`)

```powershell
.\Invoke-GitHubScript.ps1 -UrlToDownload "https://github.com/romanpindela/Windows-Desktop/blob/main/Set-UserExecutionPolicy/Set-UserExecutionPolicy.ps1" -ScriptArgs "-AuditOnly"
# or
.\Invoke-GitHubScript.ps1 -UrlToDownload "https://github.com/romanpindela/Windows-Desktop/blob/main/Set-UserExecutionPolicy/Set-UserExecutionPolicy.ps1" -ScriptArgs "-Policy RemoteSigned"
```

---

## 📊 Comparison of All ExecutionPolicy Variants

| Policy Variant | Local Scripts | Downloaded Scripts (`Zone.Identifier`) | Warnings / Prompts | Security Level | Best Use Case |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`RemoteSigned`** *(Recommended)* | Allowed (unsigned) | Must be signed **or** unblocked (`Unblock-File`) | None for local/unblocked | High (Balanced) | Daily IT administration & user workstations |
| **`Unrestricted`** | Allowed (unsigned) | Allowed (unsigned) | Prompts before downloaded scripts | Low | Legacy environments with many unsigned downloaded scripts |
| **`Bypass`** | Allowed (unsigned) | Allowed (unsigned) | None (completely silent) | Minimal | Temporary `-Scope Process` / one-shot automation |
| **`AllSigned`** | Must be signed | Must be signed | Prompts for untrusted publishers | Very High | Hardened corporate environments with internal PKI code signing |
| **`Restricted`** | Blocked | Blocked | Error on any `.ps1` execution | Maximum | Windows 10/11 default; lock-down after maintenance |
| **`Default`** | Platform default | Platform default | Depends on OS | Platform default | Resetting to Windows client (`Restricted`) or Server (`RemoteSigned`) |
| **`Undefined`** | Inherits next scope | Inherits next scope | Inherits next scope | Inherited | Cleanly removing a `CurrentUser` / `LocalMachine` override |

---

## 🏗️ Scope Precedence & Architecture

PowerShell evaluates ExecutionPolicy from **highest precedence (1)** to **lowest precedence (5)**. The first scope whose value is not `Undefined` wins:

```mermaid
flowchart TD
    A["1. MachinePolicy (GPO - HKLM)"] -->|Undefined| B["2. UserPolicy (GPO - HKCU)"]
    B -->|Undefined| C["3. Process ($env:PSExecutionPolicyPreference)"]
    C -->|Undefined| D["4. CurrentUser (HKCU Registry - No Admin)"]
    D -->|Undefined| E["5. LocalMachine (HKLM Registry - Admin)"]
    E -->|Undefined| F["Platform Default (Restricted on Client / RemoteSigned on Server)"]
```

| Precedence | Scope | Storage Location | Admin Required? | Notes |
| :---: | :--- | :--- | :---: | :--- |
| **1** | `MachinePolicy` | GPO (`HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell`) | Domain / GPO Admin | Read-only via `Set-ExecutionPolicy`; overrides all local scopes. |
| **2** | `UserPolicy` | GPO (`HKCU:\SOFTWARE\Policies\Microsoft\Windows\PowerShell`) | Domain / GPO Admin | Read-only via `Set-ExecutionPolicy`; overrides `Process`, `CurrentUser`, and `LocalMachine`. |
| **3** | `Process` | Environment variable `$env:PSExecutionPolicyPreference` | **No (User)** | Active only for the current console process; vanishes when closed. |
| **4** | `CurrentUser` | `HKCU:\Software\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell` | **No (User)** | Persistent for the logged-in user; shared by Windows PowerShell 5.1 and PowerShell 7+ on Windows. |
| **5** | `LocalMachine` | `HKLM:\Software\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell` | **Yes (Admin)** | Persistent system-wide fallback for all users on the host. |

> **Important Note on GPO Overrides:** If `Get-ExecutionPolicy -List` shows a value other than `Undefined` in `MachinePolicy` or `UserPolicy`, Group Policy (AD or Intune) controls execution policy on that machine. `Set-UserExecutionPolicy.ps1 -AuditOnly` explicitly highlights active GPO overrides so you immediately know why local changes do not take effect.

---

## Problem Statement

On standard Windows 10/11 workstations, PowerShell defaults to `Restricted`, blocking local and downloaded `.ps1` scripts. Users and support technicians frequently need a reliable, repeatable way to audit active scopes (including GPO overrides), enable local script execution for the active user without Administrator rights (`CurrentUser` or `Process` scope), strip Mark-of-the-Web (`Zone.Identifier`) blocks from downloaded files, and cleanly reset policies afterward.

## Overview

`Set-UserExecutionPolicy.ps1` provides:
- **Read-only auditing (`-AuditOnly`)** of effective policy, all 5 scopes, and GPO override status.
- **All 7 ExecutionPolicy variants** (`RemoteSigned`, `Unrestricted`, `Bypass`, `AllSigned`, `Restricted`, `Default`, `Undefined`) across `CurrentUser`, `Process`, and `LocalMachine` scopes.
- **Integrated `Zone.Identifier` unblocking (`-UnblockPath` / `-Recurse`)** for single scripts or entire folders.
- **Built-in console cheat sheet (`-ShowCommands`)** and full `-WhatIf` / `-Confirm` (`SupportsShouldProcess`) support.
- **Structured `[PSCustomObject]` output** suitable for RMM/automation pipelines.

## Environment & Prerequisites

- **OS:** Windows 10, Windows 11, or Windows Server (English and Polish editions)
- **PowerShell:** Windows PowerShell 5.1 or PowerShell 7.x+
- **Dependencies:** Native `Get-ExecutionPolicy`, `Set-ExecutionPolicy`, and `Unblock-File` cmdlets; no external modules required.

## Permissions Required

- **`-AuditOnly`, `-ShowCommands`, `-Help`, `-UnblockPath`:** **User** (no elevation required)
- **`-Scope CurrentUser` / `-Scope Process`:** **User** (no elevation required)
- **`-Scope LocalMachine`:** **Admin** — Verified using language-independent Administrators SID (`S-1-5-32-544`).

## Safety & Impact

- **Risk Level:** `Read-Only / Non-destructive` (`-AuditOnly`, `-ShowCommands`); `Modifies user/system state` (`-Policy`, `-Reset`, `-UnblockPath`).
- **WhatIf / Confirm:** Full `SupportsShouldProcess` (`-WhatIf` / `-Confirm`) on both `Set-ExecutionPolicy` and `Unblock-File`.
- **Idempotency:** Safe to run repeatedly; skips `Set-ExecutionPolicy` if the target scope already matches the requested policy.

---

## Parameters

| Parameter | Alias | Type | Default | Description |
| :--- | :--- | :--- | :--- | :--- |
| `-AuditOnly` | `-Audit`, `-Status` | `[switch]` | `$false` | Performs a read-only audit of effective policy, all 5 scopes, and GPO overrides. |
| `-Policy` | *(Positional 0)* | `[string]` | — | Target variant: `RemoteSigned`, `Unrestricted`, `Bypass`, `AllSigned`, `Restricted`, `Default`, `Undefined`. |
| `-Scope` | | `[string]` | `CurrentUser` | Target scope: `CurrentUser` (no Admin), `Process` (session only), `LocalMachine` (Admin). |
| `-Reset` | | `[switch]` | `$false` | Shortcut to reset the target `-Scope` (default `CurrentUser`) to `Undefined`. |
| `-UnblockPath` | | `[string]` | `$null` | Optional path to a `.ps1` file or directory to strip `Zone.Identifier` (Mark of the Web). |
| `-Recurse` | | `[switch]` | `$false` | Recursively unblocks `.ps1`, `.psm1`, and `.psd1` files when `-UnblockPath` is a directory. |
| `-Force` | | `[switch]` | `$true` | Suppresses `Set-ExecutionPolicy` confirmation prompts (pass `-Force:$false` to prompt). |
| `-ShowCommands` | `-CheatSheet`, `-Examples` | `[switch]` | `$false` | Prints the ready-to-copy PowerShell command cheat sheet to the console. |
| `-Help` | `-h`, `-HelpMe` | `[switch]` | `$false` | Displays the built-in help menu and exits cleanly. |

---

## Author

- **Roman Pindela**
- **Email:** [roman.pindela@gmail.com](mailto:roman.pindela@gmail.com)
- **GitHub:** [https://github.com/romanpindela](https://github.com/romanpindela)
