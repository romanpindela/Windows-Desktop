# Invoke-HardwareDiagnostics

Kompleksowy skrypt PowerShell dla **Windows 10 / 11**, który automatycznie instaluje sprawdzone narzędzia diagnostyczne przez `winget` oraz wykonuje zautomatyzowaną diagnostykę **pamięci RAM**, **płyty głównej (BIOS/UEFI, WHEA, Event Log, PnP)** oraz **dysków SSD M.2 (NVMe) i SATA 3 / HDD**.

## Instalowane narzędzia (`winget`)

| Narzędzie | Winget ID | Przeznaczenie |
| :--- | :--- | :--- |
| **CrystalDiskInfo** | `CrystalDewWorld.CrystalDiskInfo` | Odczyt S.M.A.R.T. dysków SSD M.2 (NVMe) i SATA 3 |
| **CrystalDiskMark** | `CrystalDewWorld.CrystalDiskMark` | Test wydajności odczytu/zapisu dysków |
| **smartmontools** (`smartctl`) | `smartmontools.smartmontools` | Głęboka diagnostyka S.M.A.R.T. i self-testy z linii poleceń |
| **HWiNFO64** | `REALiX.HWiNFO` | Sensory płyty głównej, napięcia (+12V/+5V/+3.3V/Vcore), temperatury VRM, licznik WHEA |
| **OCCT** | `OCBase.OCCT.Personal` | Testy obciążeniowe i stabilności CPU, RAM, VRAM i zasilacza |
| **CPU-Z** | `CPUID.CPU-Z` | Identyfikacja płyty głównej, BIOS, chipsetu i profili SPD/XMP pamięci RAM |
| **Lenovo System Update** *(auto OEM)* | `Lenovo.SystemUpdate` | Instalowany automatycznie na komputerach Lenovo (aktualizacje BIOS/sterowników) |

> **Uwaga:** Przy podejrzeniu subtelnej niekompatybilności RAM (np. po dołożeniu kości lub włączeniu XMP/EXPO) warto dodatkowo użyć **TestMem5 (TM5)** lub bootowalnego **MemTest86 (USB)** — narzędzia te nie występują w oficjalnym repozytorium `winget`.

## Zakres automatycznej diagnostyki

1. **Płyta główna, BIOS/UEFI, CPU i stabilność platformy:**
   - Identyfikacja modelu płyty, wersji i wieku BIOS/UEFI (ostrzeżenie, jeśli BIOS ma ponad 2 lata).
   - Wykrywanie błędów urządzeń/sterowników w Menedżerze Urządzeń (`Win32_PnPEntity`).
   - Skanowanie błędów sprzętowych **WHEA** (`Microsoft-Windows-WHEA-Logger`, ostatnie 14 dni).
   - Analiza krytycznych zdarzeń `System` (ostatnie 7 dni): `Kernel-Power 41`, `BSOD`, błędy kontrolerów `stornvme` / `storahci` / `disk` / `Ntfs`.
2. **Pamięć RAM:**
   - Pełna inwentaryzacja obsadzonych slotów (pojemność, DDR3/DDR4/DDR5, taktowanie, napięcie, producent, `PartNumber`).
   - Automatyczne wykrywanie **mieszanych / potencjalnie niekompatybilnych kości RAM**.
   - Szybki test integralności wzorców bitowych RAM (256 MB) w Windows.
   - Odczyt historii wyników wbudowanej Diagnostyki pamięci Windows (`mdsched.exe`) + możliwość jej wywołania (`-ScheduleMemoryTest`).
3. **Dyski SSD M.2 (NVMe) oraz SATA 3 / HDD:**
   - Rozpoznawanie magistrali (`M.2 / PCIe NVMe` vs `SATA 3 / AHCI`), stanu zdrowia, temperatury, zużycia (`Wear %`), godzin pracy i błędów R/W.
   - Głęboka analiza przez `smartctl` (NVMe Health Log / SATA S.M.A.R.T.) oraz opcjonalny nieinwazyjny **SMART Short Self-Test** (`-RunDiskSelfTest`).
   - Kontrola wolnego miejsca na partycjach (<10% ostrzeżenie dla SSD).

## Przykłady użycia

```powershell
# Domyślne uruchomienie: instalacja brakujących narzędzi + pełna diagnostyka
.\Invoke-HardwareDiagnostics.ps1

# Sama diagnostyka (bez instalacji) + eksport raportu HTML do C:\temp\
.\Invoke-HardwareDiagnostics.ps1 -SkipInstall -ExportHtml

# Pełna diagnostyka + SMART Short Self-Test + otwarcie HWiNFO64/CrystalDiskInfo/CPU-Z/OCCT + raport HTML
.\Invoke-HardwareDiagnostics.ps1 -RunDiskSelfTest -LaunchGuiTools -ExportHtml

# Wyłącznie instalacja pakietu narzędzi
.\Invoke-HardwareDiagnostics.ps1 -InstallOnly

# Zaplanowanie testu pamięci RAM (mdsched.exe) przy restarcie
.\Invoke-HardwareDiagnostics.ps1 -SkipInstall -ScheduleMemoryTest

# Włączenie weryfikacji plików systemowych (sfc /scannow)
.\Invoke-HardwareDiagnostics.ps1 -SkipInstall -RunSystemIntegrity
```
