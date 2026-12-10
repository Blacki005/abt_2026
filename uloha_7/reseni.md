## Konzolový prohlížeč adresářové struktury

#### Koncepce

- **Data:** FileSystem provider (`Get-ChildItem -File` / `-Directory`, `-Force` zahrne skryté a systémové položky). Cesty se předávají přes `-LiteralPath`, takže znaky jako `[` `]` v názvech nejsou považovány za zástupné.
- **Statistiky:** `Measure-Object -Property Length -Minimum -Maximum` nad soubory v aktuálním adresáři.
- **Ovládání:** `Read-Host` vyžaduje Enter, ale U a Q mají fungovat okamžitě stiskem klávesy. Proto se používá `[Console]::ReadKey($true)` a vstup se skládá po znacích:
  - U a Q se vyhodnotí hned (jen je-li rozepsané číslo prázdné),
  - číslice se sbírají do bufferu, potvrdí se Enterem, Backspace maže,
  - vstup je dokončen i bez Enteru, jakmile je jednoznačný (další číslice by překročila počet adresářů).
- **Navigace:** `[IO.Directory]::GetParent()` pro „o úroveň výš“ (v kořeni vrací `$null` a vypíše se hláška). Před vstupem do podadresáře se přístup otestuje (`Get-ChildItem -ErrorAction Stop` v `try/catch`), odepřený přístup program neshodí.
- **Smyčka:** `while ($true)` s překreslením obrazovky (`Clear-Host`) po každé akci. Stav je jediná proměnná `$current`.

#### Skript `Browse-Directories.ps1`

```powershell
#Requires -Version 7.0
<#
.SYNOPSIS
    Konzolový prohlížeč adresářové struktury.
    Číslo + Enter = vstup do podadresáře, U = o úroveň výš, Q = konec.
#>
[CmdletBinding()]
param([string]$Path = (Get-Location).ProviderPath)

function Format-Size([long]$Bytes) {
    $units = 'B', 'KB', 'MB', 'GB', 'TB'
    $v = [double]$Bytes; $i = 0
    while ($v -ge 1024 -and $i -lt 4) { $v /= 1024; $i++ }
    if ($i -eq 0) { "$Bytes B" } else { '{0:N2} {1} ({2:N0} B)' -f $v, $units[$i], $Bytes }
}

function Read-Choice([int]$Count) {
    $buf = ''
    Write-Host -NoNewline "`nVolba [číslo (+Enter) / U = nahoru / Q = konec]: "
    while ($true) {
        $k = [Console]::ReadKey($true)
        switch ($k.Key) {
            'Enter'     { if ($buf) { Write-Host; return $buf } }
            'Backspace' { if ($buf.Length) { $buf = $buf.Substring(0, $buf.Length - 1); Write-Host -NoNewline "`b `b" } }
            default {
                $c = $k.KeyChar
                if (-not $buf -and "$c" -in 'u', 'U', 'q', 'Q') { Write-Host $c; return "$c".ToUpper() }
                if ("$c" -match '^[0-9]$') {
                    $buf += $c; Write-Host -NoNewline $c
                    # další číslice by už překročila počet adresářů -> volba je jednoznačná
                    if ([int]$buf * 10 -gt $Count) { Write-Host; return $buf }
                }
            }
        }
    }
}

$current = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
if (-not (Test-Path -LiteralPath $current -PathType Container)) { throw "'$Path' není adresář." }
$message = ''

while ($true) {
    $files = @(Get-ChildItem -LiteralPath $current -File -Force -ErrorAction SilentlyContinue)
    $dirs  = @(Get-ChildItem -LiteralPath $current -Directory -Force -ErrorAction SilentlyContinue -ErrorVariable listErr |
               Sort-Object Name)

    Clear-Host
    Write-Host "Aktuální cesta: $current" -ForegroundColor Cyan
    Write-Host ('-' * 60)
    Write-Host "Počet souborů:       $($files.Count)"
    if ($files.Count -gt 0) {
        $m = $files | Measure-Object -Property Length -Minimum -Maximum
        Write-Host "Nejmenší soubor:     $(Format-Size $m.Minimum)"
        Write-Host "Největší soubor:     $(Format-Size $m.Maximum)"
    } else {
        Write-Host 'Nejmenší soubor:     -'
        Write-Host 'Největší soubor:     -'
    }
    Write-Host ('-' * 60)
    Write-Host "Podadresáře ($($dirs.Count)):"
    for ($i = 0; $i -lt $dirs.Count; $i++) { Write-Host ('{0,4}. {1}' -f ($i + 1), $dirs[$i].Name) }
    if ($listErr) { Write-Host '(část obsahu není přístupná)' -ForegroundColor Yellow }
    if ($message) { Write-Host "`n$message" -ForegroundColor Yellow; $message = '' }

    $choice = Read-Choice -Count $dirs.Count
    if ($choice -eq 'Q') { Write-Host 'Konec.'; break }
    elseif ($choice -eq 'U') {
        $parent = [IO.Directory]::GetParent($current)
        if ($parent) { $current = $parent.FullName } else { $message = 'Jste v kořenovém adresáři.' }
    }
    else {
        $n = [int]$choice
        if ($n -ge 1 -and $n -le $dirs.Count) {
            $target = $dirs[$n - 1].FullName
            try { $null = Get-ChildItem -LiteralPath $target -Force -ErrorAction Stop; $current = $target }
            catch { $message = "Do adresáře nelze vstoupit: $($_.Exception.Message)" }
        } else { $message = "Neplatné číslo: $choice (platné je 1-$($dirs.Count))." }
    }
}
```
---
