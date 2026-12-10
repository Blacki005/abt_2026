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
