## PowerShell providers

### 1.1 Seznam nainstalovaného softwaru (bez WMI/CIM)

#### Koncepce

Žádný jediný zdroj není úplný. Klíče *Uninstall* neobsahují aplikace z Microsoft Store a `Get-Package` nebo winget vidí jiné podmnožiny než registr. Skript proto kombinuje pět nezávislých zdrojů a výsledky spojí. Nepoužívá `Win32_Product` ani jiné WMI/CIM třídy. `Win32_Product` je nevhodná, protože její dotaz spouští kontrolu (opravu) všech MSI balíčků, je pomalá a může měnit stav systému.

| # | Zdroj | Co zachytí | Jak se čte |
|---|---|---|---|
| 1 | **Registry provider** – klíče `Uninstall` | Klasické desktopové aplikace | `Get-ItemProperty` nad `HKLM:` a `HKCU:` |
| 2 | **MSI COM objekt** | Všechny produkty Windows Installeru | `WindowsInstaller.Installer` |
| 3 | **Get-Package** | Pohled správce balíčků (poskytovatelé `Programs` a `msi`) | Windows PowerShell 5.1 přes `New-PSSession -UseWindowsPowerShell` |
| 4 | **winget list** | Aplikace známé nástroji winget (i MSIX) | Parsování textového výstupu |
| 5 | **AppX/MSIX** | Aplikace z Microsoft Store | `Get-AppxPackage` |

#### Zdroj 1 – registr

Odinstalační klíč existuje v několika umístěních podle toho, pro koho a v jaké architektuře byl software nainstalován. Skript čte všechna čtyři:

| Umístění | Význam | Cesta |
|---|---|---|
| HKLM | pro všechny uživatele, 64 bit | `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall` |
| HKLM WOW6432Node | pro všechny uživatele, 32 bit | `HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall` |
| HKCU | pro přihlášeného uživatele, 64 bit | `HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall` |
| HKCU WOW6432Node | pro přihlášeného uživatele, 32 bit | `HKCU:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall` |

Všechny cesty se předají jedinému volání `Get-ItemProperty`. Do výsledku se dostanou jen klíče, které mají `DisplayName`.

#### Další poznámky

- Modul `Appx` a poskytovatelé `Get-Package` `Programs`/`msi` existují jen ve Windows PowerShellu 5.1. V PS 7 se proto volají přes kompatibilní vrstvu (`-UseWindowsPowerShell`).
- Výstup `winget list` je text. Skript najde řádek z pomlček a řádky pod ním rozdělí na sloupce podle dvou a více mezer. Pokud winget chybí, zdroj se přeskočí s varováním.
- Každý zdroj je samostatná funkce vracející stejné objekty (`Name, Version, Publisher, Source`).

#### Odstranění duplicit

Záznamy ze všech zdrojů se seskupí podle dvojice **`Name, Version`** (`Group-Object` nerozlišuje velikost písmen). Z každé skupiny vznikne jeden objekt z prvního záznamu. Registr je ve výčtu první, protože má nejúplnější údaje. `Sources` obsahuje všechny zdroje, které software potvrdily.

#### Skript `Get-InstalledSoftware.ps1`

```powershell
#Requires -Version 7.0
<#
.SYNOPSIS
    Vypíše nainstalovaný software z pěti zdrojů (registr, MSI, Get-Package, winget, AppX)
    a odstraní duplicity. Nepoužívá WMI/CIM.
.EXAMPLE
    .\Get-InstalledSoftware.ps1 | Format-Table -AutoSize
#>

# Každý zdroj vrací objekty stejného tvaru, vytváří je tato funkce.
function New-SoftwareItem($Name, $Version, $Publisher, $Source) {
    [pscustomobject]@{
        Name      = "$Name".Trim()
        Version   = "$Version".Trim()
        Publisher = $Publisher
        Source    = $Source
    }
}

# Zdroj 1: Registr - klíče "Uninstall" (pro všechny uživatele a pro aktuálního uživatele, 64 i 32 bit)
function Get-RegistrySoftware {
    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKCU:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    Get-ItemProperty -Path $keys -ErrorAction SilentlyContinue |
        Where-Object DisplayName |
        ForEach-Object { New-SoftwareItem $_.DisplayName $_.DisplayVersion $_.Publisher 'Registry' }
}

# Zdroj 2: Windows Installer (MSI) přes COM objekt
function Get-MsiSoftware {
    $installer = New-Object -ComObject WindowsInstaller.Installer

    foreach ($code in $installer.Products) {
        $name      = $installer.ProductInfo($code, 'InstalledProductName')
        $version   = $installer.ProductInfo($code, 'VersionString')
        $publisher = $installer.ProductInfo($code, 'Publisher')
        New-SoftwareItem $name $version $publisher 'MSI'
    }
}

# Zdroj 3: Get-Package
# Poskytovatelé "Programs" a "msi" jsou jen ve Windows PowerShellu 5.1, proto ho voláme přes relaci.
function Get-PackageSoftware {
    $session  = New-PSSession -UseWindowsPowerShell
    $packages = Invoke-Command -Session $session -ScriptBlock {
        Get-Package -ProviderName Programs, msi -ErrorAction SilentlyContinue
    }
    Remove-PSSession $session

    foreach ($package in $packages) {
        New-SoftwareItem $package.Name $package.Version $null 'Get-Package'
    }
}

# Zdroj 4: winget list (výstup je text, takže ho rozdělíme na řádky a sloupce)
function Get-WingetSoftware {
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
        Write-Warning 'winget nebyl nalezen, zdroj se přeskočí.'
        return
    }

    [Console]::OutputEncoding = [Text.Encoding]::UTF8    # aby fungovala diakritika
    $lines = winget list --accept-source-agreements

    # Data začínají za řádkem z pomlček (-----)
    $dashLine = ($lines | Select-String -Pattern '-{5,}' | Select-Object -First 1).LineNumber

    foreach ($line in $lines | Select-Object -Skip $dashLine) {
        # Sloupce (Name, Id, Version, ...) jsou oddělené alespoň dvěma mezerami
        $columns = $line -split '\s{2,}'
        if ($columns.Count -ge 3) {
            New-SoftwareItem $columns[0] $columns[2] $null 'winget'
        }
    }
}

# Zdroj 5: AppX / MSIX (aplikace z Microsoft Store)
function Get-AppxSoftware {
    Import-Module Appx -UseWindowsPowerShell -WarningAction SilentlyContinue   # modul je jen ve Windows PowerShellu

    foreach ($package in Get-AppxPackage) {
        New-SoftwareItem $package.Name $package.Version $package.Publisher 'AppX'
    }
}

# Spojení zdrojů (registr je první, protože má nejúplnější údaje)
$all = @(
    Get-RegistrySoftware
    Get-MsiSoftware
    Get-PackageSoftware
    Get-WingetSoftware
    Get-AppxSoftware
)

# Odstranění duplicit: stejný název a verze = jeden záznam, ve sloupci Sources jsou všechny zdroje
$unique = $all | Group-Object Name, Version | ForEach-Object {
    $first = $_.Group[0]
    [pscustomobject]@{
        Name      = $first.Name
        Version   = $first.Version
        Publisher = $first.Publisher
        Sources   = ($_.Group.Source | Sort-Object -Unique) -join ', '
    }
} | Sort-Object Name

Write-Host "Celkem po odstranění duplicit: $(@($unique).Count)" -ForegroundColor Cyan
$unique
```

#### Omezení

- Registr se čte jen pro všechny uživatele (HKLM) a pro aktuálního uživatele (HKCU). Software nainstalovaný jen pro jiné uživatele se nezobrazí.
- `Get-AppxPackage` vrací balíčky aktuálního uživatele.

---

### 1.2 NumLock před přihlášením

#### Koncepce

Stav kláves před přihlášením určuje profil **`.DEFAULT`** (Welcome screen běží pod účtem SYSTEM). Je to hodnota registru:

```
HKEY_USERS\.DEFAULT\Control Panel\Keyboard
    InitialKeyboardIndicators   (REG_SZ)
```

Je to bitové pole. **Bit 0x2 = NumLock**. Obvyklé hodnoty:

| Hodnota | Význam |
|---|---|
| `0` | NumLock vypnut |
| `2` | NumLock zapnut |
| `2147483648` (0x80000000) | vypnut (příznak bitu 31 nastavuje systém) |
| `2147483650` (0x80000002) | zapnut |

Postup skriptu:

1. Přečte hodnotu přes Registry provider (`Registry::HKEY_USERS\.DEFAULT\...`, disk `HKU:` v PowerShellu neexistuje).
2. Otestuje `hodnota -band 2`. Pokud je NumLock zapnutý, skončí bez změny.
3. Jinak vypočte `hodnota -bor 2`. Tím se **zachovají ostatní bity** a změní se jen NumLock. Při chybějící hodnotě se vychází z 0.
4. Zapíše ji jako řetězec (`-Type String`) a ověří čtením zpět.

#### Skript `Set-NumLockAtLogon.ps1`

```powershell
#Requires -Version 7.0
<#
.SYNOPSIS
    Zkontroluje a případně zapne NumLock před přihlášením uživatele.
.EXAMPLE
    .\Set-NumLockAtLogon.ps1 -WhatIf     # jen ukáže, co by udělal
    .\Set-NumLockAtLogon.ps1             # (správce) provede změnu
#>
[CmdletBinding(SupportsShouldProcess)]
param()

$key  = 'Registry::HKEY_USERS\.DEFAULT\Control Panel\Keyboard'
$name = 'InitialKeyboardIndicators'

$raw     = (Get-ItemProperty -LiteralPath $key -Name $name -ErrorAction SilentlyContinue).$name
$current = if ($null -ne $raw -and "$raw" -match '^\d+$') { [int64]$raw } else { 0 }
Write-Host "Aktuální hodnota $name = '$raw' (číselně $current)"

if (($current -band 2) -eq 2) {
    Write-Host 'NumLock je před přihlášením ZAPNUTÝ. Není třeba nic měnit.' -ForegroundColor Green
    return
}

Write-Host 'NumLock je před přihlášením VYPNUTÝ.' -ForegroundColor Yellow

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).
    IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $WhatIfPreference) {
    throw 'Zápis do HKEY_USERS\.DEFAULT vyžaduje spuštění jako správce.'
}

$new = $current -bor 2   # zachová ostatní bity (např. bit 31), nastaví jen NumLock
if ($PSCmdlet.ShouldProcess("$key\$name", "Nastavit '$new'")) {
    Set-ItemProperty -LiteralPath $key -Name $name -Value ([string]$new) -Type String
    $check = (Get-ItemProperty -LiteralPath $key -Name $name).$name
    Write-Host "Nastaveno. Nová hodnota: $check" -ForegroundColor Green
}
```
---
