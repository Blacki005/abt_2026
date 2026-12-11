# Monitorování schránky a správce hesel

## 1. Skript `Watch-Clipboard.ps1`

### Koncepce

- **Čtení schránky:** `Get-Clipboard -Raw` vrací text schránky jako jeden řetězec. Pokud je ve schránce něco jiného než text (obrázek, soubory), vrátí prázdnou hodnotu a skript to ignoruje.
- **Zjištění změny:** skript jednou za sekundu schránku přečte a porovná s posledním zjištěným textem.
- **Zápis změn:** každá změna se připojí do souboru příkazem `Add-Content` včetně času.
- **Klíčové slovo:** operátor `-like "*slovo*"` není case=sensitive. Odpovídající text se vypíše červeně. Ostatní změny se do terminálu nevypisují.
- **Počáteční obsah:** obsah schránky při spuštění se zapamatuje, ale nezapisuje. Zapisují se až změny.

Důsledek jednosekundového intervalu: text, který je ve schránce kratší dobu než interval, skript nemusí zachytit.

### Skript

```powershell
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
```
---

## 2. Správce hesel a odolnost vůči monitorování schránky

Heslo zkopírované z KeePass databáze (zabezpečené hlavním heslem) zachytil `Watch-Clipboard.ps1` i přesto, že databáze je zašifrovaná.

![KeePass: zkopírované heslo zachycené monitorem schránky](keepass_password_copy.png)

*Obrázek 1: Po zkopírování hesla v KeePass (soubor `keepass_password_copy.png`) vypsal skript obsah schránky do terminálu.*

Vysvětlení: databáze je šifrovaná jen na disku a v paměti KeePass. Při kopírování program heslo **dešifruje a vloží do schránky jako plaintext**, aby ho mohla vložit cílová aplikace. Schránka je sdílená pro všechny procesy uživatele, takže každý program, který ji čte, heslo vidí.

### Závěr (k potvrzení měřením)

Správce hesel **není odolný proti každému monitorování schránky**. Chrání před ním jen částečně:

1. zkrácením doby, po kterou je heslo ve schránce (automatické vymazání),
2. označením obsahu jako citlivého, aby ho historie Windows a cloudová schránka neukládaly,
3. možností heslo do schránky nedávat vůbec (Auto-Type).
