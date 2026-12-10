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