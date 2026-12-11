#Requires -Version 7.0
<#
.SYNOPSIS
    Sleduje schránku. Každou změnu textu zapíše do souboru,
    text s klíčovým slovem navíc vypíše červeně do terminálu.
.EXAMPLE
    .\Watch-Clipboard.ps1
    .\Watch-Clipboard.ps1 -Keyword 'heslo' -LogFile C:\Temp\clipboard.log
#>
param(
    [string]$Keyword = 'heslo',
    [string]$LogFile = "$PWD\clipboard.log"
)

Write-Host "Sleduji schránku (konec: Ctrl+C). Klíčové slovo: '$Keyword', log: $LogFile"

$last = Get-Clipboard -Raw    # obsah schránky při spuštění se nepočítá jako změna

while ($true) {
    $current = Get-Clipboard -Raw

    # Změna = schránka obsahuje text a ten se liší od posledního zjištěného
    if ($current -and $current -ne $last) {
        $last = $current

        Add-Content -Path $LogFile -Value "$(Get-Date -Format 's')  $current"

        if ($current -like "*$Keyword*") {
            Write-Host "[$(Get-Date -Format 'T')] $current" -ForegroundColor Red
        }
    }

    Start-Sleep -Seconds 1
}
