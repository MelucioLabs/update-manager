# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2025-2026 MelucioLabs / David Vaupel
# https://github.com/MelucioLabs/update-manager

<#
    Bausteinprobe fuer den Update-Manager (22.09.2026).

    WOFUER
    Der Manager installiert unbeaufsichtigt Software. Getestet wurde er
    bisher, indem man ihn laufen liess — und das ist der einzige Test, den
    man nicht eben mal macht: Er dauert Minuten, braucht Administratorrechte
    und veraendert die Maschine. Deshalb hat er bis heute GAR keinen Test
    gehabt.

    Diese Probe macht das Gegenteil: Sie startet nichts, aendert nichts und
    braucht keine erhoehte Sitzung. Sie liest die Dateien und prueft die
    Dinge, die schon zweimal schiefgegangen sind:

      1. Syntax   — beide Skripte lassen sich ueberhaupt parsen.
      2. BOM      — die .bat starten `powershell` (5.1), und ohne Byte Order
                    Mark liest 5.1 eine .ps1 als Windows-1252. Aus "geprueft"
                    wird dann "geprÃ¼ft" (passiert am 21.09.2026).
      3. Auftrag  — jeder Name, den das Fenster an `-Auftrag` uebergibt, muss
                    im `switch` des Kerns vorkommen. Sonst tut ein Knopf
                    nichts, ohne dass irgendwo etwas rot wird.
      4. Texte    — jeder `$T['schluessel']` steht in BEIDEN Sprachtabellen.
                    Ein fehlender Schluessel wirft nicht, er liefert eine
                    LEERE Zeichenkette: Die Meldung verschwindet einfach.
      5. Fenster   — die Oberflaeche baut sich auf, hell wie dunkel.
      6. Job       — Zeitueberschreitung, Fehler und leeres Ergebnis werden
                     auseinandergehalten (drei Ausgaenge, nicht einer).
      7. Letzter Lauf — die Zeile im Fenster liest das Richtige.
      8. Meldung   — schweigt, wo sie soll, und klagt, wo etwas fehlt.
      9. Konfig    — update-config.json ist lesbar und hat ihre Abschnitte.
     14. Einstellungen — Seed-Vorgaben, Speicher-Roundtrip der Regler
                     (Sprache, Pruefung, Quellen) und die Statuszeile der
                     Selbst-Update-Pruefung in beide Sprachen.
    14c. Oeffnung   — der Start zeigt den gecachten Pruefstand mit Stand-
                     Zeitpunkt statt selbst nachzusehen; nur ein fehlender
                     oder aelterer Stand (24 h) sieht nach, und der Sprach-
                     wechsel-Neustart prueft nie.
     4b. Fenstertexte — gui-sprache.ps1: beide Tabellen voll und stimmig
                     (wie Punkt 4, nur fuer die Oberflaeche); dazu baut
                     Punkt 5 das Fenster in de UND en und liest je eine
                     Stichprobe am Knopf und in der Bereit-Zeile.

    Seit dem 03.10.2026 dazu, jeweils in beide Richtungen (greift, wenn es
    soll; schweigt, wenn nicht) und immer gegen Attrappen:

      3b. Mehrere Auftraege aus dem Fenster kommen als mehrere an.
      3c. Ein Lauf mit Fehlern endet nicht gruen (Kern, Fensterzeile, Fenster).
      9b. Der stille Lauf: keine Liste ist kein "nichts offen", Benutzer-
          Pakete werden nachgeholt, [SILENT-DONE] nur ohne Fehler.
      9c. Windows Update nennt optionale Updates und laedt nichts ungefragt.
      9cb. Sicherheitsrelevante Kennzeichnung: nur, wo die Quelle es selbst sagt.
      9d. Zeitgrenze beendet den ganzen Prozessbaum und sagt, was sie mass.
      9e. Das Protokoll haelt sieben Tage.

    AUFRUF
      pwsh -File probe.ps1            (auch Windows PowerShell 5.1 geht)
      pwsh -File probe.ps1 -Leise     nur die Zusammenfassung

    Im Monorepo NICHT in der CI: Die eigenen Runner sind Linux und haben kein
    pwsh. Im oeffentlichen Repo (MelucioLabs/update-manager) laeuft sie vor
    jedem Release auf einem Windows-Runner (.github/workflows/release.yml).
    Die Probe gehoert trotzdem vor das Weitergeben und hinter jede Aenderung
    von Hand.
#>
param([switch]$Leise)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Ordner = Split-Path -Parent $MyInvocation.MyCommand.Path
$Kern   = Join-Path $Ordner 'universal-update-manager.ps1'
$Gui    = Join-Path $Ordner 'update-manager-gui.ps1'
$Sprach = Join-Path $Ordner 'gui-sprache.ps1'
$Konfig = Join-Path $Ordner 'update-config.json'
$Bat    = Join-Path $Ordner 'update-manager-gui.bat'
$Vbs    = Join-Path $Ordner 'update-manager-gui.vbs'
$Setup  = Join-Path $Ordner 'installer\update-manager.iss'

$Fehler = New-Object System.Collections.Generic.List[string]
$Zeilen = New-Object System.Collections.Generic.List[string]

# Das Sprachmodul der Oberflaeche ist rein (nur Definitionen). Es wird hier
# geladen, weil die Probe einzelne Fenster-Funktionen AUS dem Fenster-Quelltext
# extrahiert und allein ablaesst — die lesen jetzt $T (Sprachtabellen), und
# ohne Beisetzung wuerde der Extrakt unter StrictMode sofort fallen. Deutsch
# reicht: Es ist die Vorgabe, und die Pruefung der Tabellen selbst macht
# Punkt 4b (und Sektion 14 fuer die Statuszeile in beiden Sprachen).
if (Test-Path $Sprach) { . $Sprach; $T = Get-GuiSprachTabelle -Code 'de' }

function Melde($zeichen, $text) {
    $Zeilen.Add("$zeichen $text")
    if (-not $Leise) {
        $farbe = if ($zeichen -eq 'ok') { 'Green' } elseif ($zeichen -eq '--') { 'DarkGray' } else { 'Red' }
        Write-Host ("  {0}  {1}" -f $zeichen, $text) -ForegroundColor $farbe
    }
}
function Schlecht($text) { $Fehler.Add($text); Melde 'ROT' $text }

Write-Host ""
Write-Host "Bausteinprobe Update-Manager" -ForegroundColor Cyan
Write-Host "----------------------------" -ForegroundColor Cyan

# ── 1. Syntax ───────────────────────────────────────────────────────────────
# $GuiParstSauber merkt sich, ob die Oberflaeche oben durchging. Sektion 5
# startet ihre Kindlaeufe nur, wenn sie parst: Ein solcher Lauf schreibt bei
# einem Syntaxfehler nach STDERR, und `2>&1` unter Stop macht daraus einen
# NativeCommandError, der die ganze Probe enthoeppt (Release-Run 45817653148,
# 26.11.2026). Der Befund steht schon hier als ROT; die Folgepruefungen
# fallen dann ersichtlich aus, statt mitten im Lauf zu sterben.
$GuiParstSauber = $false
foreach ($datei in @($Kern, $Gui, $Sprach)) {
    $name = Split-Path -Leaf $datei
    if (-not (Test-Path $datei)) { Schlecht "$name fehlt"; continue }
    $fehlerliste = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($datei, [ref]$null, [ref]$fehlerliste)
    if ($fehlerliste -and $fehlerliste.Count -gt 0) {
        Schlecht "$name hat $($fehlerliste.Count) Syntaxfehler, erster: $($fehlerliste[0].Message)"
    } else {
        Melde 'ok' "$name laesst sich parsen"
        if ($datei -eq $Gui) { $GuiParstSauber = $true }
    }
}

# ── 2. BOM ──────────────────────────────────────────────────────────────────
# Geprueft werden nur die Dateien, die eine .bat mit `powershell` startet.
#
# Im Monorepo prueft das der Pre-Commit ohnehin fuer ALLE .ps1
# (packages/@meluciolabs/backend-utils/scripts/pruefe-ps1-bom.mjs). Hier steht
# es trotzdem, weil dieser Ordner auch ausserhalb des Repos weitergegeben
# wird — dort gibt es keinen Hook, und ohne BOM bricht als Erstes die
# Oberflaeche.
foreach ($datei in @($Kern, $Gui, $Sprach)) {
    $name = Split-Path -Leaf $datei
    if (-not (Test-Path $datei)) { continue }
    $kopf = [System.IO.File]::ReadAllBytes($datei) | Select-Object -First 3
    if ($kopf.Count -ge 3 -and $kopf[0] -eq 0xEF -and $kopf[1] -eq 0xBB -and $kopf[2] -eq 0xBF) {
        Melde 'ok' "$name hat ein BOM (Windows PowerShell 5.1 liest die Umlaute richtig)"
    } else {
        Schlecht "$name hat KEIN BOM — 5.1 liest die Datei als Windows-1252, Umlaute brechen"
    }
}

# ── 3. Auftragsnamen: Fenster gegen Kern ────────────────────────────────────
if ((Test-Path $Kern) -and (Test-Path $Gui)) {
    $kernText = Get-Content $Kern -Raw
    $guiText  = Get-Content $Gui  -Raw

    # Die Zweige des switch in Invoke-Auftrag: Zeilen der Form  'name' { ...
    $anfang = $kernText.IndexOf('function Invoke-Auftrag')
    $block  = if ($anfang -ge 0) { $kernText.Substring($anfang) } else { '' }
    $bekannt = [regex]::Matches($block, "(?m)^\s*'([a-z]+)'\s*\{") | ForEach-Object { $_.Groups[1].Value }
    $bekannt = $bekannt | Select-Object -Unique

    # Was das Fenster schickt: Es baut die Namen als Liste zusammen
    # (`@{ Name = 'winget'; Titel = … }`) und haengt sie an `-Auftrag`. Also
    # werden die Namen dort gelesen, wo sie stehen, statt am Aufrufpunkt —
    # dort steht nur noch eine Variable.
    $geschickt = [regex]::Matches($guiText, "Name\s*=\s*'([a-z]+)'") | ForEach-Object { $_.Groups[1].Value }
    $geschickt = $geschickt | Where-Object { $_ } | Select-Object -Unique

    if (-not $bekannt) {
        Schlecht "im Kern keine Auftragsnamen gefunden — hat sich der Aufbau von Invoke-Auftrag geaendert?"
    } elseif (-not $geschickt) {
        Melde '--' "das Fenster uebergibt keine festen Auftragsnamen (Variable statt Text?) — nicht pruefbar"
    } else {
        foreach ($n in $geschickt) {
            if ($bekannt -contains $n) { Melde 'ok' "Auftrag '$n' gibt es im Kern" }
            else { Schlecht "das Fenster ruft Auftrag '$n', den der Kern nicht kennt" }
        }
    }
}

# ── 3b. Mehrere Auftraege kommen als mehrere an ─────────────────────────────
#
# Bis zum 03.10.2026 haengte das Fenster die Namen ohne Anfuehrungszeichen an
# `-Command`; aus `winget,choco` wurde am `[string]`-Parameter "winget choco",
# und der Kern trennte nur an Komma und Semikolon. Zwei Schalter ergaben
# "Unbekannter Auftrag". Abschnitt 3 oben sah das nicht: Er vergleicht Namen,
# nicht den Weg, auf dem sie ankommen.
#
# Hier wird der Weg selbst gegangen: Die Zeile, die das Fenster baut, startet
# einen echten Prozess — nur gegen eine Attrappe statt gegen den Kern. Die
# Attrappe hat denselben Parameter und dieselbe Zerlegefunktion.
function Hole-Funktion {
    param([string]$Datei, [string[]]$Namen)
    $b = [System.Management.Automation.Language.Parser]::ParseFile($Datei, [ref]$null, [ref]$null)
    $gefunden = @($b.FindAll({
        param($k) $k -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Namen -contains $k.Name
    }.GetNewClosure(), $true))
    if ($gefunden.Count -lt $Namen.Count) { return $null }
    return ($gefunden | ForEach-Object { $_.Extent.Text }) -join "`n"
}

function Starte-Still {
    # Wie das Fenster: ohne Konsole, Ausgabe umgeleitet.
    param([string]$Exe, [string]$Argumente)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName  = $Exe
    $psi.Arguments = $Argumente
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow  = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $fehlerLesen = $p.StandardError.ReadToEndAsync()
    $aus = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    return [pscustomobject]@{ Ausgabe = $aus; Fehler = $fehlerLesen.Result; ExitCode = $p.ExitCode }
}

# Die Shells, mit denen der Manager wirklich laeuft: die .bat startet
# Windows PowerShell 5.1, die Aufgabenplanung pwsh 7, wenn es da ist.
$Shells = @((Get-Process -Id $PID).Path)
$ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
if ((Test-Path $ps51) -and ($Shells -notcontains $ps51)) { $Shells += $ps51 }

if ((Test-Path $Kern) -and (Test-Path $Gui)) {
    $fnBau   = Hole-Funktion $Gui  @('Baue-KernArgumente')
    $fnSplit = Hole-Funktion $Kern @('Split-Auftrag')
    if (-not $fnBau) {
        Schlecht "Baue-KernArgumente fehlt im Fenster — die Argumentzeile ist nicht pruefbar"
    } elseif (-not $fnSplit) {
        Schlecht "Split-Auftrag fehlt im Kern — die Zerlegung ist nicht pruefbar"
    } else {
        # Als Skriptbloecke gerufen, nicht per Punkt eingelesen: Der
        # Aufruf-Waechter im Pre-Commit sieht sonst einen Funktionsnamen, den
        # diese Datei nirgends definiert, und haelt ihn fuer einen Ruf ins
        # Leere.
        $baue    = [scriptblock]::Create($fnBau   + "`nBaue-KernArgumente -KernPfad `$args[0] -Namen `$args[1]")
        $zerlege = [scriptblock]::Create($fnSplit + "`n(Split-Auftrag `$args[0]) -join '|'")

        # Erst die Zerlegung allein, in beide Richtungen.
        $zerlegt = @(
            @{ Ein = 'winget,choco';      Soll = 'winget|choco' }
            @{ Ein = 'winget choco';      Soll = 'winget|choco' }   # so kam es an
            @{ Ein = 'winget; store ,';   Soll = 'winget|store' }
            @{ Ein = 'winget';            Soll = 'winget' }         # einer bleibt einer
        )
        $falsch = @($zerlegt | Where-Object { (& $zerlege $_.Ein) -ne $_.Soll })
        if ($falsch.Count -eq 0) { Melde 'ok' "Auftraege werden an Komma, Semikolon und Leerraum getrennt" }
        else { Schlecht "Zerlegung falsch bei: $(($falsch | ForEach-Object { "'$($_.Ein)'" }) -join ', ')" }

        # Dann der ganze Weg. Der Ordner traegt ein Leerzeichen und ein
        # Hochkomma: beides kommt in Benutzerpfaden vor.
        $probeOrdner = Join-Path ([System.IO.Path]::GetTempPath()) ("um probe's {0}" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $probeOrdner -Force | Out-Null
        $attrappe = Join-Path $probeOrdner 'kern-attrappe.ps1'
        $inhalt = "param([string]`$Auftrag, [string]`$Sprache)`n$fnSplit`n" +
                  "Write-Output ('NAMEN=' + ((Split-Auftrag `$Auftrag) -join '|'))`n"
        [System.IO.File]::WriteAllText($attrappe, $inhalt, (New-Object System.Text.UTF8Encoding $true))
        try {
            foreach ($shell in $Shells) {
                $kurz = [System.IO.Path]::GetFileNameWithoutExtension($shell)
                foreach ($fall in @(
                    @{ Namen = @('winget', 'choco');                              Soll = 'NAMEN=winget|choco' }
                    @{ Namen = @('winget', 'choco', 'windows', 'store', 'treiber'); Soll = 'NAMEN=winget|choco|windows|store|treiber' }
                    @{ Namen = @('pruefen');                                      Soll = 'NAMEN=pruefen' }
                )) {
                    $r = Starte-Still $shell (& $baue $attrappe $fall.Namen)
                    $kam = ($r.Ausgabe -split "`r?`n" | Where-Object { $_ -like 'NAMEN=*' } | Select-Object -Last 1)
                    if ($kam -eq $fall.Soll) {
                        Melde 'ok' "Fensterzeile mit $($fall.Namen.Count) Auftrag/Auftraegen kommt richtig an ($kurz)"
                    } else {
                        Schlecht "Fensterzeile mit '$($fall.Namen -join ',')' kommt falsch an ($kurz): '$kam' $($r.Fehler)"
                    }
                }
            }
        } finally {
            # Datei, dann der leere Ordner: kein rekursives Loeschen ueber
            # eine Variable.
            Remove-Item -LiteralPath $attrappe -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $probeOrdner -ErrorAction SilentlyContinue
        }
    }
}

# ── 3c. Ein Lauf mit Fehlern endet nicht gruen ──────────────────────────────
#
# Bis zum 03.10.2026 endete der Auftragsmodus immer mit `exit 0`, und das
# Fenster las den Exit-Code ohnehin nicht: "Fertig" in Gruen, egal was war.
# Geprueft wird die ganze Kette in beide Richtungen — der Kern zaehlt Fehler
# (und nur Fehler), die Fensterzeile reicht den Code durch, und das Fenster
# macht daraus Gruen oder Rot.
if ((Test-Path $Kern) -and (Test-Path $Gui)) {
    # (a) Der Kern: Fehler zaehlen, Warnungen nicht.
    $fnZaehl = Hole-Funktion $Kern @('Write-Log', 'Get-LaufExitCode')
    if (-not $fnZaehl) {
        Schlecht "Write-Log oder Get-LaufExitCode fehlt im Kern — der Exit-Code haengt an nichts"
    } else {
        $vorspannZ = "`$LogFile = [System.IO.Path]::GetTempFileName()`n" +
                     "`$ColorSuccess='Green'; `$ColorError='Red'; `$ColorWarning='Yellow'; `$ColorInfo='Cyan'`n" +
                     "`$Global:FehlerImLauf = 0`n" +
                     "`$Global:LaufZeilen = [System.Collections.Generic.List[object]]::new(); `$Global:LogQuelle = `$null`n" +
                     "function Test-ProtokollRauschen { param(`$Message, `$Level) `$false }`n" + $fnZaehl + "`n"
        $nachspannZ = "`nRemove-Item -LiteralPath `$LogFile -ErrorAction SilentlyContinue`n`$code"
        $ohne = & ([scriptblock]::Create($vorspannZ + "Write-Log 'a' 'WARNING' 6>`$null; Write-Log 'b' 'SUCCESS' 6>`$null; `$code = Get-LaufExitCode" + $nachspannZ))
        $mit  = & ([scriptblock]::Create($vorspannZ + "Write-Log 'a' 'WARNING' 6>`$null; Write-Log 'b' 'ERROR' 6>`$null; `$code = Get-LaufExitCode" + $nachspannZ))
        if ($ohne -eq 0) { Melde 'ok' "ein Lauf ohne Fehler endet mit 0 (Warnungen faerben nicht rot)" }
        else { Schlecht "ein Lauf ohne Fehler endet mit $ohne statt 0" }
        if ($mit -ne 0) { Melde 'ok' "ein Lauf mit Fehler endet mit $mit statt 0" }
        else { Schlecht "ein Lauf mit protokolliertem Fehler endet trotzdem mit 0 — das falsche Gruen" }
    }

    $kernText3c = Get-Content $Kern -Raw
    if ($kernText3c -match 'Invoke-Auftrag -Namen \$namen\s+exit \(Get-LaufExitCode\)') {
        Melde 'ok' "der Auftragsmodus endet mit dem gezaehlten Code, nicht mit festem 0"
    } else {
        Schlecht "der Auftragsmodus endet nicht mit Get-LaufExitCode — er meldet wieder immer Erfolg"
    }

    # (b) Die Fensterzeile reicht den Code durch.
    $fnBau2 = Hole-Funktion $Gui @('Baue-KernArgumente')
    if ($fnBau2) {
        $baue2 = [scriptblock]::Create($fnBau2 + "`nBaue-KernArgumente -KernPfad `$args[0] -Namen `$args[1]")
        $ordner2 = Join-Path ([System.IO.Path]::GetTempPath()) ("um-exit-{0}" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $ordner2 -Force | Out-Null
        $attrappe2 = Join-Path $ordner2 'kern-attrappe.ps1'
        $inhalt2 = "param([string]`$Auftrag, [string]`$Sprache)`n" +
                   "if (`$Auftrag -match 'choco') { exit 5 }`n" +
                   "if (`$Auftrag -match 'store') { throw 'absichtlich kaputt' }`n" +
                   "exit 0`n"
        [System.IO.File]::WriteAllText($attrappe2, $inhalt2, (New-Object System.Text.UTF8Encoding $true))
        try {
            foreach ($shell in $Shells) {
                $kurz = [System.IO.Path]::GetFileNameWithoutExtension($shell)
                $gut    = (Starte-Still $shell (& $baue2 $attrappe2 @('winget'))).ExitCode
                $fehler5 = (Starte-Still $shell (& $baue2 $attrappe2 @('winget', 'choco'))).ExitCode
                $wurf   = (Starte-Still $shell (& $baue2 $attrappe2 @('store'))).ExitCode
                $fehlt  = (Starte-Still $shell (& $baue2 (Join-Path $ordner2 'gibt-es-nicht.ps1') @('winget'))).ExitCode
                if ($gut -eq 0) { Melde 'ok' "Fensterzeile: gelungener Lauf kommt als 0 an ($kurz)" }
                else { Schlecht "Fensterzeile: gelungener Lauf kommt als $gut an ($kurz)" }
                if ($fehler5 -eq 5) { Melde 'ok' "Fensterzeile: Exit 5 des Kerns kommt als 5 an ($kurz)" }
                else { Schlecht "Fensterzeile: Exit 5 des Kerns kommt als $fehler5 an ($kurz)" }
                if ($wurf -ne 0 -and $fehlt -ne 0) { Melde 'ok' "Fensterzeile: Absturz und fehlende Datei sind nicht 0 (${kurz}: $wurf, $fehlt)" }
                else { Schlecht "Fensterzeile: Absturz ($wurf) oder fehlende Datei ($fehlt) kommt als Erfolg an ($kurz)" }
            }
        } finally {
            Remove-Item -LiteralPath $attrappe2 -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $ordner2 -ErrorAction SilentlyContinue
        }
    }

    # (c) Das Fenster macht daraus Gruen oder Rot.
    $fnSchluss = Hole-Funktion $Gui @('Bilde-Abschluss')
    $guiText3c = Get-Content $Gui -Raw
    if (-not $fnSchluss) {
        Schlecht "Bilde-Abschluss fehlt im Fenster — das Ende eines Laufs ist nicht pruefbar"
    } else {
        $schluss = [scriptblock]::Create($fnSchluss + "`nBilde-Abschluss -Art `$args[0] -ExitCode `$args[1] -Minuten 1.5")
        $f = @(
            @{ Art = 'alles';   Code = 0;  Gut = $true  }
            @{ Art = 'pruefen'; Code = 0;  Gut = $true  }
            @{ Art = 'alles';   Code = 5;  Gut = $false }
            @{ Art = 'alles';   Code = 2;  Gut = $false }
            @{ Art = 'pruefen'; Code = 5;  Gut = $false }
            @{ Art = 'alles';   Code = -1; Gut = $false }
        )
        $daneben = @($f | Where-Object {
            $s = & $schluss $_.Art $_.Code
            ($s.Gut -ne $_.Gut) -or (-not $_.Gut -and $s.Status -notmatch 'Protokoll')
        })
        if ($daneben.Count -eq 0) { Melde 'ok' "Fenster: Code 0 ist gruen, alles andere rot mit Verweis aufs Protokoll" }
        else { Schlecht "Fenster wertet Exit-Codes falsch: $(($daneben | ForEach-Object { "$($_.Art)/$($_.Code)" }) -join ', ')" }
    }
    if ($guiText3c -match 'MARKE_FERTIG \+ \$(prozess\.ExitCode|schlussCode)') {
        Melde 'ok' "das Fenster liest den Exit-Code des Kerns"
    } else {
        Schlecht "das Fenster liest den Exit-Code des Kerns nicht — es meldet wieder immer 'Fertig'"
    }
}

# ── 4. Sprachschluessel ─────────────────────────────────────────────────────
if (Test-Path $Kern) {
    $kernText = Get-Content $Kern -Raw
    $benutzt = [regex]::Matches($kernText, "\`$T\['([a-zA-Z0-9_]+)'\]") | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique

    # Die beiden Tabellen stehen als Zuweisungen "schluessel" = "text" in je
    # einem Block; gezaehlt wird, wie oft ein Schluessel DEFINIERT wird.
    $fehlend = @()
    $halb    = @()
    foreach ($s in $benutzt) {
        $treffer = [regex]::Matches($kernText, "(?m)^\s*`"$s`"\s*=").Count
        if     ($treffer -eq 0) { $fehlend += $s }
        elseif ($treffer -lt 2) { $halb    += $s }
    }
    if ($fehlend) { Schlecht "$($fehlend.Count) Textschluessel fehlen ganz: $($fehlend -join ', ')" }
    if ($halb)    { Schlecht "$($halb.Count) Textschluessel stehen nur in EINER Sprache: $($halb -join ', ')" }
    if (-not $fehlend -and -not $halb) {
        Melde 'ok' "alle $($benutzt.Count) Textschluessel stehen in beiden Sprachtabellen"
    }
}

# ── 4b. Sprachschluessel der Oberflaeche (gui-sprache.ps1) ──────────────────
# Wie Punkt 4, nur fuer das Fenster: Jeder benutzte Schluessel ($T['…'],
# Get-GuiSprachText '…', __T_…__ im XAML) muss in BEIDEN Tabellen des Moduls
# stehen, mit nicht leerem Wortlaut und gleicher Platzhalterzahl ({0}, {1}).
if ((Test-Path $Gui) -and (Test-Path $Sprach)) {
    $guiT4b = Get-Content $Gui -Raw
    $modT4b = Get-Content $Sprach -Raw

    $benutzt4b = @{}
    foreach ($m in [regex]::Matches($guiT4b, "\`$T\['([a-z][a-z0-9_]*)'\]")) { $benutzt4b[$m.Groups[1].Value] = $true }
    # Serif der Protokoll-Ansicht (protokoll-ansicht.ps1): Ihre Funktionen
    # bekommen die Tabelle als $SprachTabelle und müssen dieselben Schluessel
    # wie das Fenster verwenden.
    $ansichtP4b = Join-Path $Ordner 'protokoll-ansicht.ps1'
    if (Test-Path $ansichtP4b) {
        $ansT4b = Get-Content $ansichtP4b -Raw
        foreach ($m in [regex]::Matches($ansT4b, "\`$SprachTabelle\['([a-z][a-z0-9_]*)'\]")) { $benutzt4b[$m.Groups[1].Value] = $true }
    }
    foreach ($m in [regex]::Matches($modT4b, "(?<=Get-GuiSprachText )'([a-z][a-z0-9_]*)'")) { $benutzt4b[$m.Groups[1].Value] = $true }
    foreach ($m in [regex]::Matches($guiT4b, "__T_([a-z][a-z0-9_]*)__")) { $benutzt4b[$m.Groups[1].Value] = $true }

    # check_sicher_kenn kommt aus der Tabelle des Kerns (Konvention im GUI,
    # siehe Kommentar dort) und gehoert nicht in die GUI-Tabellen.
    $benutzt4b.Remove('check_sicher_kenn') | Out-Null

    function Hole-Tabelle4b([string]$Text, [string]$Name) {
        $m = [regex]::Match($Text, "(?s)GuiTabelle$Name = @\{(.*?)\r?\n\}")
        if (-not $m.Success) { return $null }
        $h = @{}
        foreach ($p in [regex]::Matches($m.Groups[1].Value, '(?m)"([a-z][a-z0-9_]*)"\s*=\s*"([^"]*)"')) {
            $h[$p.Groups[1].Value] = $p.Groups[2].Value
        }
        return $h
    }
    $tab4bDe = Hole-Tabelle4b $modT4b 'De'
    $tab4bEn = Hole-Tabelle4b $modT4b 'En'
    if (-not $tab4bDe -or -not $tab4bEn) {
        Schlecht 'Sprachtabellen im Modul nicht auffindbar (gui-sprache.ps1 umgebaut?)'
    } else {
        $fehlt4b = @()
        foreach ($s in $benutzt4b.Keys) {
            $deDa = $tab4bDe.ContainsKey($s) -and $tab4bDe[$s]
            $enDa = $tab4bEn.ContainsKey($s) -and $tab4bEn[$s]
            if (-not ($deDa -and $enDa)) { $fehlt4b += $s; continue }
            # Platzhalter wie {0} muessen in beiden Sprachen gleich oft stehen,
            # sonst frisst -f den einen Satz und den anderen nicht.
            $anzDe = ([regex]::Matches($tab4bDe[$s], '\{\d\}')).Count
            $anzEn = ([regex]::Matches($tab4bEn[$s], '\{\d\}')).Count
            if ($anzDe -ne $anzEn) { $fehlt4b += "$s (Platzhalter $anzDe gegen $anzEn)" }
        }
        if ($fehlt4b) { Schlecht "Fenster: $($fehlt4b.Count) Textschluessel unvollstaendig: $($fehlt4b -join ', ')" }
        else { Melde 'ok' "alle $($benutzt4b.Count) Fenstertextschluessel stehen in beiden Sprachtabellen (gui-sprache.ps1)" }

        # Ungenutzte Schluessel: Ballast faellt beim naechsten Umbau auf.
        $leer4b = @($tab4bDe.Keys + $tab4bEn.Keys | Select-Object -Unique | Where-Object { -not $benutzt4b.ContainsKey($_) })
        if ($leer4b) { Schlecht "Fenster: ungenutzte Textschluessel: $($leer4b -join ', ')" }
    }
}

# ── 5. Das Fenster baut sich auf, hell wie dunkel ───────────────────────────
# Der Blindtest der Oberflaeche (`-NurPruefen`) oeffnet nichts und braucht
# seit dem 22.09.2026 keine erhoehte Sitzung mehr — vorher stand `#Requires
# -RunAsAdministrator` in der Datei und sperrte damit auch den Test aus.
#
# Die Kindlaeufe hier laufen alle durch ein Netz: `2>&1` verwandelt unter
# $ErrorActionPreference = 'Stop' die erste STDERR-Zeile des Kindes in einen
# NativeCommandError, der die ganze Probe enthoeppt, statt als ROT zu
# zaehlen (Run 45817653148, 26.11.2026). Rufe-Gui fängt das und liefert
# Code und Ausgabe ordentlich zurück; die Meldung unten sagt dann, WAS
# scheiterte, und die Probe läuft zu Ende.
function Rufe-Gui {
    param([string[]]$GuiArgumente)
    try {
        $roh = & (Get-Process -Id $PID).Path -NoProfile @GuiArgumente 2>&1
        return @{ Code = $LASTEXITCODE; Aus = $roh }
    } catch {
        # NativeCommandError o. a.: der Lauf selbst traegt den Befund.
        return @{ Code = -1; Aus = @(($_ | Out-String).Trim()) }
    }
}

if (Test-Path $Gui) {
    if (-not $GuiParstSauber) {
        # Parse-Fehler ist schon in Schritt 1 als ROT gezaehlt; die Kindlaeufe
        # koennen dazu nichts mehr beitragen und scheitern nur laut.
        Schlecht 'Blindtests des Fensters fallen aus: update-manager-gui.ps1 parst nicht (Befund in Schritt 1)'
    } else {
        foreach ($art in @('hell', 'dunkel')) {
            $r = Rufe-Gui -GuiArgumente @('-File', $Gui, '-NurPruefen', '-Erscheinung', $art)
            if ($r.Code -eq 0) {
                Melde 'ok' "Fenster baut sich auf ($art): $($r.Aus | Select-Object -First 1)"
            } else {
                Schlecht "Fenster laesst sich nicht aufbauen ($art): $($r.Aus | Select-Object -Last 1)"
            }
        }

        # Und einmal MIT Nachladen: Hardware und Aufgabenplanung holt das Fenster
        # seit dem 23.09.2026 nebenher (vorher stand es dafuer 4,4 s still). Der
        # Blindtest oben endet vor diesem Teil und waere blind fuer genau den
        # Umbau; `-Selbsttest` dreht die Nachrichtenschleife von Hand und prueft,
        # dass beide Zeilen wirklich ankommen.
        $stR = Rufe-Gui -GuiArgumente @('-File', $Gui, '-Selbsttest')
        if ($stR.Code -eq 0) {
            Melde 'ok' "Nachladen kommt im Fenster an ($(($stR.Aus | Select-Object -First 1)))"
        } else {
            Schlecht "Nachladen kommt nicht an: $($stR.Aus -join ' / ')"
        }

        # Beide Sprachen (Davids Wunsch, 25.11.2026): Das Fenster baut sich auch
        # auf Englisch, und die Stichprobe liest die Kern-Texte am sichtbarsten
        # Ort: der Primaer-Knopf und die Bereit-Zeile. Das linke Feld nach dem
        # Auffangnetz steht: Ein fehlender Schluessel wuerde hier als Wortlaut
        # "__T_...__" oder als Abbruch erscheinen.
        $deR = Rufe-Gui -GuiArgumente @('-File', $Gui, '-NurPruefen', '-Sprache', 'de')
        $enR = Rufe-Gui -GuiArgumente @('-File', $Gui, '-NurPruefen', '-Sprache', 'en')
        $knopfDe = ($deR.Aus | Where-Object { "$_" -like 'Knopf: *' }) -join ''
        $knopfEn = ($enR.Aus | Where-Object { "$_" -like 'Knopf: *' }) -join ''
        if ($deR.Code -eq 0 -and $knopfDe -match 'Aktualisieren' -and $knopfDe -notmatch '__T_') {
            Melde 'ok' "Fenster auf Deutsch: $knopfDe"
        } else {
            Schlecht "Fenster deutsch nicht sauber aufgebaut: $knopfDe"
        }
        if ($enR.Code -eq 0 -and $knopfEn -match 'Update' -and $knopfEn -notmatch 'Aktualisieren' -and $knopfEn -notmatch '__T_') {
            Melde 'ok' "Fenster auf Englisch: $knopfEn"
        } else {
            Schlecht "Fenster englisch nicht sauber aufgebaut: $knopfEn"
        }
        if ("$knopfDe" -eq "$knopfEn") {
            Schlecht 'Sprachumschaltung zeigt keinerlei Wirkung (beide Stichproben gleich)'
        }
    }
}

# ── 5b. Fenster-Darstellung: Knöpfe lesbar, Fokus, Touch ────────────────────
# Davids Befund (25.11.2026): Die Knöpfe oben wirkten wie Text, nicht wie
# Fläche. Hier wird geprüft, was der Screenshot nicht zeigen kann: dass JEDE
# Knopfsorte einen sichtbaren Rand, einen Hover-Zustand und einen
# Tastaturfokus-Zustand in der eigenen Vorlage trägt, dass der primäre Knopf
# seine eigene Sorte behält und dass die Farb-Platzhalter des XAML alle
# versorgt sind.
if (Test-Path $Gui) {
    $guiText5b = Get-Content $Gui -Raw

    # Jede eigene Knopfvorlage zeichnet nach: Hover UND Tastaturfokus UND
    # Rand. Faellt eine Sorte hinterher, liest sie wieder wie Fliesstext.
    $fokus = ([regex]::Matches($guiText5b, 'IsKeyboardFocused')).Count
    $hover = ([regex]::Matches($guiText5b, 'IsMouseOver')).Count
    $vorlagen = @('x:Key="KnopfLeise"', 'x:Key="KnopfStark"', 'x:Key="Kachel"', 'x:Key="Schalter"') |
        Where-Object { $guiText5b -notmatch [regex]::Escape($_) }
    if ($vorlagen) {
        Schlecht "Knopfsorte(n) fehlen im Fenster: $($vorlagen -join ', ')"
    } elseif ($fokus -ge 4 -and $hover -ge 4) {
        Melde 'ok' "alle vier Knopfsorten haben Beruehrungszustand und Tastaturfokus ($hover Hover-, $fokus Fokus-Anzeigen)"
    } else {
        Schlecht "Zustandsanzeige duenn: $hover Hover- und $fokus Fokus-Anzeigen (je 4 noetig)"
    }

    # Knöpfe mit Rand: die leisen Knoepfe tragen RandStark, nicht mehr die
    # randlose Flaeche, die wie Text las.
    if ($guiText5b -match 'x:Key="KnopfLeise"(?s).{0,600}RandStark' -and $guiText5b -match 'x:Key="RandStark"') {
        Melde 'ok' "leise Knoepfe tragen einen sichtbaren Rand (RandStark)"
    } else {
        Schlecht "leise Knoepfe haben keinen sichtbaren Rand mehr (RandStark fehlt in der Vorlage)"
    }

    # Der primaere Knopf: eigene Sorte, damit 'Aktualisieren' von selbst
    # das Auge faengt.
    if ($guiText5b -match '(?s)x:Name="BtnStart.{0,200}KnopfStark') {
        Melde 'ok' "'Aktualisieren' ist der eine hervorgehobene Knopf (KnopfStark)"
    } else {
        Schlecht "'Aktualisieren' traegt nicht mehr die hervorgehobene Sorte (KnopfStark)"
    }

    # Touch: Knopfflaechen mindestens 44 px.
    if ($guiText5b -match '(?s)x:Key="KnopfLeise".{0,800}Property="MinHeight" Value="44"' -and
        $guiText5b -match '(?s)x:Key="KnopfLeise".{0,800}Property="MinWidth" Value="44"') {
        Melde 'ok' "Knoepfe kommen auf mindestens 44 px Kantenlaenge (Touch)"
    } else {
        Schlecht "Touch-Groesse fehlt: MinHeight/MinWidth 44 nicht mehr in der Knopfvorlage"
    }

    # Farben nur ueber die Palette: Im XAML-Block steht kein harter Hex-Wert
    # (der Tausch '__TASTE__' -> Farbe passiert nur an EINEM Ort).
    $anfang = $guiText5b.IndexOf("`$xamlText = @'")
    $ende   = if ($anfang -ge 0) { $guiText5b.IndexOf("'@", $anfang) } else { -2 }
    if ($anfang -lt 0 -or $ende -lt 0) {
        Schlecht "XAML-Block nicht auffindbar — Aufbau der Fensterbeschreibung geaendert?"
    } elseif ($guiText5b.Substring($anfang, $ende - $anfang) -match 'Color="#"') {
        Schlecht "im XAML steht ein harter Hex-Wert — Farben gehoeren in die Palette"
    } else {
        Melde 'ok' "Farben laufen nur durch die Palette (kein Hex-Wert im XAML)"
    }

    # Neue Platzhalter-Tasten der Palette sind versorgt (hell UND dunkel),
    # sonst faengt der Lauf mit 'Farbe ohne Wert' an.
    foreach ($taste in @('RANDSTARK', 'AKZENTKNOPFP')) {
        $anzahl = ([regex]::Matches($guiText5b, "(?m)\b$taste\s*=\s*'#FF")).Count
        if ($anzahl -ge 2) { Melde 'ok' "Palette: $taste ist fuers helle und dunkle Aussehen hinterlegt" }
        else { Schlecht "Palette: $taste steht nur $anzahl-mal (hell und dunkel noetig)" }
    }
}

# ── 5c. Tastaturkürzel: fünf Wege auf bestehende Knöpfe ─────────────────────
# Leitis Auftrag (24.11.2026): Strg+S Aktualisieren, Strg+N Nur nachsehen,
# Strg+P Protokoll, Strg+F Einstellungen, Strg+Q Schliessen. Geprüft wird am
# Quelltext: Der Handler hängt am Fenster, die Zuordnung nennt genau die
# bestehenden Elemente (die ihren Klick-Handler tragen), keine Taste ist
# doppelt belegt, und Eingabefelder bleiben unangetastet.
if (Test-Path $Gui) {
    $guiText5c = Get-Content $Gui -Raw

    if ($guiText5c -match '\$fenster\.Add_PreviewKeyDown') {
        Melde 'ok' "Kürzel-Handler hängt am Fenster (PreviewKeyDown)"
    } else {
        Schlecht "kein Kürzel-Handler am Fenster (Add_PreviewKeyDown fehlt)"
    }

    if ($guiText5c -match 'ModifierKeys\]::Control' -and
        $guiText5c -match "TypeNames -contains 'System\.Windows\.Controls\.Primitives\.TextBoxBase'") {
        Melde 'ok' "Kürzel greifen nur mit Strg und treten in Eingabefeldern zurück"
    } else {
        Schlecht "Kürzel-Handler prüft Strg oder Eingabefeld-Fokus nicht (Tippen darf nicht behindert werden)"
    }

    # Audit-Runde 1, NIEDRIG (Go-Kommentar 8149220563): Das TypeNames-Muster
    # allein darf nicht irgendwo im File stehen. Gefordert wird der ganze
    # Wächter als zusammenhängender Ausdruck: Bindung an
    # Keyboard.FocusedElement, Null-Guard ($null -ne ...) vor der
    # TypeNames-Pruefung, beides an derselben Variablen (Rueckverweis im
    # Regex). Ohne Null-Guard wuerde $null.PSObject unter StrictMode werfen.
    $waechterRegex5c = '\$(\w+)\s*=\s*\[System\.Windows\.Input\.Keyboard\]::FocusedElement[\s\S]{0,300}?if \(\$null -ne \$\1 -and \$\1\.PSObject\.TypeNames -contains ''System\.Windows\.Controls\.Primitives\.TextBoxBase'''
    if ($guiText5c -match $waechterRegex5c) {
        Melde 'ok' 'Fokus-Wächter hängt zusammen: FocusedElement-Bindung, Null-Guard und TypeNames-Pruefung an derselben Variablen'
    } else {
        Schlecht 'Fokus-Wächter unvollständig: FocusedElement-Bindung, Null-Guard und TypeNames-Pruefung müssen an derselben Variablen hängen (Audit NIEDRIG, Go-Kommentar 8149220563)'
    }

    # Ohne ContainsKey-Wächter liefert die Zuordnungs-Abfrage für eine NICHT
    # belegte Taste $null, und der Index mit $null-Schlüssel wirft unter
    # StrictMode: Strg+C auf einem Knopf hätte das Fenster abgeworfen.
    if ($guiText5c -match 'if \(-not \$Shortcuts\.ContainsKey\(\$keyEvent\.Key\)\)\s*\{ return \}') {
        Melde 'ok' "nicht belegte Kürzel werden abgefangen (ContainsKey-Wächter vor dem Index)"
    } else {
        Schlecht "kein ContainsKey-Wächter im Kürzel-Handler — Strg plus belegungsfremde Taste wirft unter StrictMode"
    }

    $sollZuordnung = @{ S = 'BtnStart'; P = 'BtnProtokoll'; Q = 'BtnSchliessen'; N = 'BtnPruefen'; F = 'KachelEinstellungen' }
    $zuordnung = [regex]::Matches($guiText5c, "\[System\.Windows\.Input\.Key\]::(\w+)\s*=\s*'(\w+)'") |
        ForEach-Object { [pscustomobject]@{ Taste = $_.Groups[1].Value; Element = $_.Groups[2].Value } }

    $doppelt = @($zuordnung | Group-Object Taste | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
    $falsch  = @($zuordnung | Where-Object { $sollZuordnung[$_.Taste] -ne $_.Element })
    $fehlt   = @($sollZuordnung.Keys | Where-Object { @($zuordnung | ForEach-Object { $_.Taste }) -notcontains $_ })
    if ($doppelt.Count -eq 0 -and $falsch.Count -eq 0 -and $fehlt.Count -eq 0) {
        Melde 'ok' "alle fünf Kürzel sitzen am richtigen Element, keine Taste doppelt"
    } else {
        if ($doppelt.Count -gt 0) { Schlecht "doppelt belegte Kürzel: $($doppelt -join ', ')" }
        if ($falsch.Count -gt 0)  { Schlecht "falsch zugeordnete Kürzel: $(($falsch | ForEach-Object { "Strg+$($_.Taste) -> $($_.Element)" }) -join ', ')" }
        if ($fehlt.Count -gt 0)   { Schlecht "fehlende Kürzel: $(($fehlt | ForEach-Object { "Strg+$_" }) -join ', ')" }
    }

    $ohneKlick = @($sollZuordnung.Values | Where-Object { $e = $_; $guiText5c -notmatch [regex]::Escape("`$E.$e.Add_Click") })
    if ($ohneKlick.Count -eq 0) {
        Melde 'ok' "jedes Kürzel-Ziel ruft über seinen bestehenden Klick-Handler auf"
    } else {
        Schlecht "Kürzel-Ziele ohne eigenen Klick-Handler: $($ohneKlick -join ', ')"
    }
    # Befund 28.12.2026 (GUI-Absturz im Kürzel-Handler): Der Fokus-Wächter
    # nutzte das Literal [System.Windows.Controls.TextBoxBase], einen Typ,
    # den es nie gab (der echte heißt ...Primitives.TextBoxBase). Literale
    # wertet PowerShell erst zur Laufzeit aus, im Event-Handler erst beim
    # Tastendruck: Der Blindtest in Sektion 5 sieht so einen Fehler nicht,
    # und der Regex oben hat das falsche Literal sogar eingefordert. Darum
    # jetzt für ALLE Typ-Literale des Fenster-Skripts: Jedes muss auflösbar
    # sein (dieselben drei Assemblys, die das Skript selbst lädt). Geprüft
    # am geparsten AST, damit nur echte Literale zählen, keine Log-Tags
    # wie [GUI] in Strings.
    try {
        Add-Type -AssemblyName PresentationFramework -ErrorAction Stop
        Add-Type -AssemblyName PresentationCore -ErrorAction Stop
        Add-Type -AssemblyName WindowsBase -ErrorAction Stop
        $tokens5c = $null
        $parseFehler5c = $null
        $ast5c = [System.Management.Automation.Language.Parser]::ParseFile($Gui, [ref]$tokens5c, [ref]$parseFehler5c)
        $literale5c = @($ast5c.FindAll({ $args[0] -is [System.Management.Automation.Language.TypeExpressionAst] }, $true) |
            ForEach-Object { $_.TypeName.FullName } | Select-Object -Unique)
        $unaufloesbar5c = @()
        foreach ($name5c in $literale5c) {
            try { $null = Invoke-Expression "[$name5c]" } catch { $unaufloesbar5c += $name5c }
        }
        if ($unaufloesbar5c.Count -eq 0) {
            Melde 'ok' "alle $($literale5c.Count) Typ-Literale im Fenster-Skript lösen auf"
        } else {
            Schlecht "Typ-Literal(e) im Fenster-Skript nicht auflösbar: $($unaufloesbar5c -join ', ')"
        }
        # Die Semantik des neuen Fokus-Wächters selbst: TextBox und
        # RichTextBox melden die Basisklasse über TypeNames, ein Knopf nicht.
        $waechter5c = @(
            (New-Object System.Windows.Controls.TextBox).PSObject.TypeNames -contains 'System.Windows.Controls.Primitives.TextBoxBase'
            (New-Object System.Windows.Controls.RichTextBox).PSObject.TypeNames -contains 'System.Windows.Controls.Primitives.TextBoxBase'
            -not ((New-Object System.Windows.Controls.Button).PSObject.TypeNames -contains 'System.Windows.Controls.Primitives.TextBoxBase')
        )
        if ($waechter5c -notcontains $false) {
            Melde 'ok' 'Textfeld-Wächter: TextBox und RichTextBox erkannt, Knopf nicht'
        } else {
            Schlecht 'Textfeld-Wächter: TypeNames-Semantik trägt nicht (TextBox/RichTextBox/Knopf)'
        }
    } catch {
        # Kein WPF in diesem Host (Linux): Die Prüfung entfällt, die
        # Blindläufe in Sektion 5 tragen dort ohnehin den Befund.
        Melde '--' 'Typ-Literal-Prüfung entfällt (kein WPF in diesem Host)'
    }
}

# ── 5d. Klicksperre waehrend eines Laufs (Chip 49, David 25.11.2026) ────────
# nutzis Messung: während eines Laufs blieben Protokoll-Knopf, Kacheln und
# Uebernehmen klickbar, und Uebernehmen konnte einen ZWEITEN Kern-Aufruf
# starten. Geprüft am Quelltext: JEDES schaltbare Element des Fensters
# (Knöpfe, Kacheln, Schalter, das Zeit-Feld) steht in der Sperrliste von
# Setze-Beschaeftigt; dieselbe Liste spricht am Laufende wieder frei.
if (Test-Path $Gui) {
    $guiText5d = Get-Content $Gui -Raw
    $m5d = [regex]::Match($guiText5d, '(?s)function Setze-Beschaeftigt\s*\{.*?\r?\n\}')
    $sperrblock5d = if ($m5d.Success) { $m5d.Value } else { '' }
    $klickbar5d = [regex]::Matches($guiText5d, 'x:Name="(Btn[A-Za-z0-9]+|Kachel[A-Za-z]+|Chk[A-Za-z]+|TxtZeit)"') |
        ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique
    if (-not $sperrblock5d -or $klickbar5d.Count -eq 0) {
        Schlecht 'Setze-Beschaeftigt oder schaltbare Elemente nicht auffindbar - Klicksperre nicht pruefbar'
    } else {
        $durch5d = @($klickbar5d | Where-Object { $sperrblock5d -notmatch ("'" + [regex]::Escape($_) + "'") })
        if ($durch5d.Count -eq 0) {
            Melde 'ok' "Klicksperre: alle $($klickbar5d.Count) schaltbaren Elemente stehen in der Sperrliste (zuschreiben und wieder freigeben derselbe Weg)"
        } else {
            Schlecht "Klicksperre: beim Lauf nicht gesperrt: $($durch5d -join ', ')"
        }
        # Sichtbare Rueckmeldung: gesperrte Kacheln dunkeln ab.
        $kachel5d = [regex]::Match($guiText5d, '(?s)x:Key="Kachel".*?\r?\n\s{4}\}')
        if ($kachel5d.Success -and $kachel5d.Value -match 'Property="IsEnabled"') {
            Melde 'ok' 'gesperrte Kacheln zeigen den Zustand (Abdunkeln bei IsEnabled False)'
        } else {
            Schlecht 'Kachel-Vorlage zeigt keinen gesperrten Zustand (IsEnabled-Ausloeser fehlt)'
        }

        # Auch der Fehler-Weg gibt frei (Leiti-Befund, 25.11.2026): Der
        # Takt-Catch raeumt auf und hebt die Klicksperre auf, sonst bliebe
        # die FERTIG-Marke unbehandelt und ALLE Elemente dauerhaft gesperrt.
        $takt5d = [regex]::Match($guiText5d, '(?s)\$Takt\.Add_Tick\(\{.*?\r?\n\}\)')
        # Auch der Fehler-Weg gibt frei (Leiti-Befund, 25.11.2026, nach-
        # geschaeft in Pruefrunde 2): Gematcht wird der CATCH-Abschnitt des
        # Taktgebers, nicht der ganze Handler - Raeume-Lauf-Auf und
        # Setze-Beschaeftigt stehen sonst auch im FERTIG-Zweig, die Pruefung
        # waere hohl. Die Freigabe MUSS vor beiden Schreibe-Aufrufen stehen
        # (jeweils eigenes try/catch): Ein zweiter Fehler im Catch darf das
        # Freigeben nicht verhindern.
        $takt5d = [regex]::Match($guiText5d, '(?s)\$Takt\.Add_Tick\(\{.*?\r?\n\}\)')
        $taktCatch5d = [regex]::Match($takt5d.Value, '(?s)catch \{.*')
        if ($takt5d.Success -and $taktCatch5d.Success -and
            $taktCatch5d.Value -match 'Raeume-Lauf-Auf' -and
            $taktCatch5d.Value -match 'Setze-Beschaeftigt \$false' -and
            ($taktCatch5d.Value.IndexOf('Setze-Beschaeftigt $false') -lt $taktCatch5d.Value.IndexOf('Schreibe'))) {
            Melde 'ok' 'Takt-Catch: Freigabe der Klicksperre ist der erste Aufruf, Raeumen und Meldung danach'
        } else {
            Schlecht 'Takt-Catch: Freigabe nicht erster Aufruf (Setze-Beschaeftigt $false vor Schreibe) oder Raeumen fehlt'
        }
    }
}

# ── 5e. Eine Verlauf-Karte: Sitzung oben, Tage darunter ─────────────────────
# Chip 49 (David, 25.11.2026): die Verlaufs-Kachel und der Verlaufsknopf der
# Details-Ansicht doppeln sich; "8 Laeufe" hing als Statistik an der
# Protokoll-Kachel; "5 von 5" belegte den Platz der Einstellungen-Kachel.
# Tafel 584 (David): aus den beiden Feldern "Verlauf (dieser Sitzung)" und
# "Protokoll (Sieben Tage)" wurde EINE Karte; der Sitzungs-Abschnitt liegt im
# selben Feld, er hat kein Loch mehr.
if (Test-Path $Gui) {
    $guiText5e = Get-Content $Gui -Raw

    # Der gedoppelte Verlaufsknopf ist weg und EINE Karte traegt beides; die
    # alten Felder (eigene TextBox der Sitzung, eigener Protokoll-Container)
    # duerfen keine Ueberbleibsel hinterlassen.
    $doppel5e = @('BtnAnsichtVerlauf', 'BtnAnsichtProtokoll', 'x:Name="PanelProtokoll"',
                  'x:Name="TxtProtokoll"', 'x:Name="ScrollProtokoll"') |
        Where-Object { $guiText5e -match [regex]::Escape($_) }
    $zusammen5e = ($guiText5e -match 'x:Name="PanelVerlauf"') -and ($guiText5e -match 'x:Name="RtfProtokoll"')
    if (-not $doppel5e -and $zusammen5e) {
        Melde 'ok' 'eine Verlauf-Karte statt zweier Felder (Sitzung und Tage im selben Feld)'
    } else {
        if ($doppel5e) { Schlecht "Alte Felder oder gedoppelter Verlaufsknopf stehen noch da: $($doppel5e -join ', ')" }
        if (-not $zusammen5e) { Schlecht 'Verlauf-Karte unvollstaendig (PanelVerlauf/RtfProtokoll fehlt)' }
    }

    # Der Sitzungs-Abschnitt liegt GANZ OBEN in derselben Karte: der Aufbau
    # merkt sich den ersten Tageskopf, neue Zeilen laufen vor ihm ein.
    $abschnitt5e = $guiText5e -match 'sitz_kopf' -and
        $guiText5e -match [regex]::Escape('InsertBefore($script:SitzTrenner') -and
        $guiText5e -match [regex]::Escape('$script:SitzTrenner = $kopf')
    if ($abschnitt5e) {
        Melde 'ok' 'Sitzungs-Abschnitt oben in derselben Karte, neue Zeilen vor dem ersten Tageskopf'
    } else {
        Schlecht 'Sitzungs-Abschnitt fehlt oder ist fest vermauert (kein Tageskopf-Trenner)'
    }

    # EINE Verlauf-Kachel (Feldtest 596-599, 26.11.2026): Verlauf und
    # Protokoll sind ein Bereich; eine zweite Protokoll-Kachel gibt es
    # nicht mehr. Der Aufruf schaltet Zeige-Details.
    $gemeinsam5e = $guiText5e -match [regex]::Escape('$E.KachelVerlauf.Add_Click') -and
        $guiText5e -match '(?s)KachelVerlauf\.Add_Click.{0,120}Zeige-Details' -and
        $guiText5e -notmatch 'KachelProtokolle'
    if ($gemeinsam5e) {
        Melde 'ok' 'EINE Verlauf-Kachel oeffnet den einen Bereich (Verlauf und Protokoll); keine zweite Protokoll-Kachel'
    } else {
        Schlecht 'Verlauf-Kachel fehlt, oeffnet nicht Zeige-Details, oder eine zweite Protokoll-Kachel lebt noch'
    }

    # Keine laufende Statistik mehr auf den Kacheln (XAML-Platzhalter oder
    # $T-Lesezugriff); stattdessen "Einstellungen" statt "5 von 5".
    $statistik5e = @('aktive_quellen_format', 'im_protokoll', 'laeufe_eins', 'laeufe_zahl_format', 'kachel_zeit_format', 'lief_gerade') |
        Where-Object { $guiText5e -match "__T_$_\b" -or $guiText5e -match [regex]::Escape("`$T['$_']") }
    if (-not $statistik5e) {
        Melde 'ok' 'Kacheln tragen Beschriftungen, keine laufende Statistik mehr ("8 Laeufe", "5 von 5" entfallen)'
    } else {
        Schlecht "Kacheln zaehlen noch: $($statistik5e -join ', ')"
    }
    if ($guiText5e -match '__T_einstellungen_titel__' -and $guiText5e -match '__T_verlauf_zeitraum__') {
        Melde 'ok' "'Einstellungen' steht auf der Einstellungen-Kachel; die Verlauf-Kachel nennt den ganzen Zeitraum (verlauf_zeitraum)"
    } else {
        Schlecht 'Einstellungen-Kachel traegt nicht ihren Namen (einstellungen_titel) oder die Verlauf-Kachel keinen Zeitraum (verlauf_zeitraum)'
    }
}

# ── 5f. Fenster im Arbeitsfeld responsive (Chip 49, David 25.11.2026) ──────
# Kleine Screens rutschten die Knopfreihe unterm Rand. Gebaut, wie David es
# verlangt hat: abhaengig von Fenster-/Bildschirmgroesse, nicht einfach
# groesser - Hoehe an WorkArea geklemmt, Inhalt ScrollViewer, Knopfreihe
# ausserhalb des scrollenden Bereichs.
if (Test-Path $Gui) {
    $guiText5f = Get-Content $Gui -Raw
    $klemme5f = $guiText5f -match 'SystemParameters\]::WorkArea' -and
        $guiText5f -match '\$fenster\.MaxHeight' -and
        $guiText5f -match '\$fenster\.MinHeight'
    if ($klemme5f) {
        Melde 'ok' 'Fensterhoehe klemmt beim Aufbau am Arbeitsfeld (SystemParameters.WorkArea)'
    } else {
        Schlecht 'keine Klemmung an das Arbeitsfeld (WorkArea/MaxHeight/MinHeight fehlt)'
    }

    # Struktur: Der ScrollViewer umschliesst den Inhalt (PanelDetails drin),
    # die Knopfreihe (BtnStart) liegt AUSSERHALB und bleibt dadurch immer
    # sichtbar, wie hoch auch gescrollt wird. Das ENDE des AEUSSEREN
    # ScrollViewer suchen: Das Fenster hat im Verlaufsfeld noch einen
    # eigenen, dessen erstes Ende waere der falsche Anker.
    $svAnfang5f = $guiText5f.IndexOf('<ScrollViewer Grid.Row="1"')
    $svEnde5f   = if ($svAnfang5f -ge 0) { $guiText5f.LastIndexOf('</ScrollViewer>') } else { -1 }
    $panel5f    = if ($svAnfang5f -ge 0) { $guiText5f.IndexOf('x:Name="PanelDetails"', $svAnfang5f) } else { -1 }
    $knopf5f    = if ($svAnfang5f -ge 0) { $guiText5f.IndexOf('x:Name="BtnStart"', $svAnfang5f) } else { -1 }
    if ($svAnfang5f -ge 0 -and $svEnde5f -gt $svAnfang5f -and
        $panel5f -gt $svAnfang5f -and $panel5f -lt $svEnde5f -and
        ($knopf5f -lt 0 -or $knopf5f -gt $svEnde5f)) {
        Melde 'ok' 'Inhalt laeuft im ScrollViewer, die Knopfreihe haengt ausserhalb und verschwindet nicht unterm Rand'
    } else {
        Schlecht 'ScrollViewer umschliesst den Inhaltsbereich nicht - Knopfreihe kann unterm Rand landen'
    }
}

# ── 5g. Erhoehung ohne Konsolen-Blitz (Chip 49); Start per -Command (Chip 52)
# Chip 52 (25.11.2026): Die Kombination erhoeht + -WindowStyle Hidden + -File
# stirbt sofort mit Exit-Code -196608. Beide Zweige der .bat starten deshalb
# ueber -Command mit einem & { ... }-Block; kein -File darf uebrig bleiben.
if (Test-Path $Bat) {
    $batText5g = Get-Content $Bat -Raw
    $direkt5g = ($batText5g -match 'Verb RunAs') -and
        ($batText5g -match 'WindowStyle.{0,3}Hidden') -and
        ($batText5g -match [regex]::Escape('& { Set-Location -LiteralPath')) -and
        ($batText5g -notmatch '-File\b')
    $neu5g = $batText5g -match '%~f0'
    if ($direkt5g -and -not $neu5g) {
        Melde 'ok' 'Erhoehung startet direkt die versteckte Oberflaeche (powershell -Command mit & statt -File)'
    } else {
        if ($neu5g) { Schlecht 'Erhoehung startet die .bat selbst neu (%~f0) - das Konsolenfenster blitzt' }
        if (-not $direkt5g) { Schlecht 'Erhoehung ohne den direkten Weg (Verb RunAs / WindowStyle Hidden / -Command mit & statt -File)' }
    }

    # Verweigern-Fall sichtbar (Leiti, 25.11.2026): UAC abgelehnt oder das
    # erhoehte PowerShell stirbt beim Start - der Fehler gehoert ins
    # bat-Fenster (echo plus pause) UND in die Protokolldatei.
    $ablehnen5g = ($batText5g -match '-ErrorAction Stop') -and
        ($batText5g -match 'Add-Content') -and
        ($batText5g -match 'if errorlevel 1') -and
        ($batText5g -match 'universal-update-manager\.log') -and
        ($batText5g -match 'pause')
    if ($ablehnen5g) {
        Melde 'ok' 'verweigerte UAC oder sterbendes erhoehtes PowerShell ist sichtbar (echo plus pause) und landet im Protokoll'
    } else {
        Schlecht 'verweigern-Fall unsichtbar oder ungeloggt (ErrorAction Stop / Add-Content / errorlevel-Pruefung / pause fehlt)'
    }
}

# ── 5h. Starter ohne jeden Konsolen-Blitz (Chip 53, nutzi A / David 25.11.2026) ─
# Durch eine .bat zu starten heisst immer: Irgendein cmd-Fenster steht kurz
# da, auch minimiert. Der bewaehrte Starter-Trick ist wscript: Eine .vbs
# besitzt NIE eine Konsole, und sie holt die Erhoehung direkt gegen das
# versteckte Fenster der Oberflaeche (derselbe field-verified -Command-Weg
# wie in 5g, denn erhoeht + versteckt + -File endet im -196608-Exit).
# Der Verweigern-Fall bleibt sichtbar (Leiti, 25.11.2026): Protokollzeile
# plus Meldung, weil wscript KEIN Konsolenfenster zum Lesen hat. Die .vbs
# muss ANSI bleiben: wscript liest kein UTF-8, die Umlaute wuerden brechen.
$vbsDa = Test-Path $Vbs
if ($vbsDa) {
    # Explizit als Windows-1252 dekodieren: wscript liest die Datei als ANSI,
    # und 'Default' meint in Windows PowerShell 5.1 ANSI, in pwsh aber UTF-8.
    $vbsText5h = [System.Text.Encoding]::GetEncoding(1252).GetString([System.IO.File]::ReadAllBytes($Vbs))

    $direct5h = ($vbsText5h -match 'ShellExecute') -and
        ($vbsText5h -match 'runas') -and
        ($vbsText5h -match 'WindowStyle.{0,3}Hidden') -and
        ($vbsText5h -match 'Set-Location -LiteralPath') -and
        ($vbsText5h -match "\& '") -and
        ($vbsText5h -match 'update-manager-gui\.ps1')
    if ($direct5h) {
        Melde 'ok' 'Starter holt die Erhoehung direkt gegen das versteckte GUI-PowerShell (-Command mit &), ganz ohne Konsolenfenster'
    } else {
        Schlecht 'Starter ohne den direkten Erhoehungsweg (ShellExecute runas / WindowStyle Hidden / -Command Immutable-&-Aufruf von update-manager-gui.ps1 fehlt)'
    }
    if ($vbsText5h -match '\-File') {
        Schlecht 'Starter startet ueber -File - erhoeht plus versteckt stirbt mit -196608, nur der -Command-Weg geht'
    }

    $sichtbar5h = ($vbsText5h -match 'MsgBox') -and
        ($vbsText5h -match 'OpenTextFile') -and
        ($vbsText5h -match 'universal-update-manager\.log') -and
        ($vbsText5h -match 'WScript\.Quit 1')
    if ($sichtbar5h) {
        Melde 'ok' 'verweigerte UAC oder sterbendes erhoehtes PowerShell bleibt sichtbar (Protokollzeile plus Meldung) und endet mit Fehler'
    } else {
        Schlecht 'Verweigern-Fall im Starter unsichtbar oder ungeloggt (MsgBox / Protokoll-Schreibweise / Quit fehlt)'
    }

    if (($vbsText5h -match 'Erhöhung') -and ($vbsText5h -match 'verweigert')) {
        Melde 'ok' 'die .vbs ist ANSI und traegt echte Umlaute, nicht Kaestchen'
    } else {
        Schlecht 'die .vbs ist nicht ANSI (Encoding gebrochen) oder die Meldungstexte tragen keine Umlaute'
    }
} else {
    Schlecht 'der Starter update-manager-gui.vbs fehlt - der Start geht wieder durch ein .bat-Konsolenfenster'
}

# Kennungs-Kette Starter gegen Oberflaeche (Feldtest 26.11.2026, Bild 143):
# WMI liest die Kommandozeile eines ERHOEHTEN Fensters als nicht erhöhter
# Aufrufer nicht (CommandLine = NULL); der alte Starter meldete deshalb
# Fehlalarm, waehrend die Oberflaeche laengst offen war. Jetzt schreibt die
# Oberflaeche vor ShowDialog ihre PID nach ProgramData\UpdateManager\gui.pid
# und nimmt die Datei beim Schliessen mit (Add_Closed plus finally); der
# Starter liest sie und prueft die PID per WMI.
if (Test-Path $Vbs) {
    $vbsText5h2 = [System.Text.Encoding]::GetEncoding(1252).GetString([System.IO.File]::ReadAllBytes($Vbs))
    $guiText5h2 = Get-Content $Gui -Raw
    $kennung5h = ($vbsText5h2 -match 'gui\.pid') -and
        ($vbsText5h2 -match 'GuiLaeuft') -and
        ($vbsText5h2 -notmatch "CommandLine LIKE '%update-manager-gui") -and
        ($guiText5h2 -match 'Schreibe-GuiKennung') -and
        ($guiText5h2 -match 'Add_Closed\(\{ Entferne-GuiKennung \}\)') -and
        ($guiText5h2 -match '(?s)Schreibe-GuiKennung\r?\ntry \{\r?\n    \[void\]\$fenster\.ShowDialog')
    if ($kennung5h) {
        Melde 'ok' 'Starter erkennt das erhoehte Fenster ueber die PID-Kennung (gui.pid), nicht mehr ueber die unlesbare Kommandozeile'
    } else {
        Schlecht 'Kennungs-Kette Starter/Oberflaeche gebrochen (gui.pid wird nicht beidseitig gefuehrt oder Kommandozeilen-Abfrage lebt noch)'
    }
}

# Der Installer muss denselben Weg fahren: Verknuepfungen und der
# Postinstall-Start zeigen auf wscript mit der .vbs, nicht auf die .bat.
# Die Pruefung liest den Installer nur, wenn er im Repo liegt; sie schweigt,
# wenn die Datei fehlt.
if (Test-Path $Setup) {
    $setupText5h = Get-Content $Setup -Raw
    $aufStarter5h = ($setupText5h -match 'wscript\.exe') -and
        ($setupText5h -match 'update-manager-gui\.vbs')
    $aufBat5h = $setupText5h -match 'Filename: ".*update-manager-gui\.bat"'
    if ($aufStarter5h -and -not $aufBat5h) {
        Melde 'ok' 'Installer-Verknuepfungen zeigen auf den starter-ohne-Blitz (wscript plus .vbs), nicht mehr auf die .bat'
    } else {
        if ($aufBat5h) { Schlecht 'Installer-Verknuepfung zeigt noch direkt auf update-manager-gui.bat - das Konsolenfenster blitzt weiter' }
        if (-not $aufStarter5h) { Schlecht 'Installer kennt den Starter nicht (wscript.exe mit update-manager-gui.vbs fehlt)' }
    }

}
# ── 5i. Release-Lauf: die pwsh-Blocks der release.yml lassen sich parsen ──
# Der Spiegel-Release startet seit dem 26.11.2026 bei jedem Sync. Sein
# PowerShell-Code lebt in den run-Blocks dieser Datei — ein Parserfehler
# ("$f: ..." liest pwsh als Variablenbereich) bricht dort erst auf dem
# Runner auf. Diese Probe liest die pwsh-Blocks und parst sie im Vorbeigehen;
# GitHub-Ausdruecke {{ }} ersetzt der Runner vorher: hier steht eine Attrappe.
$ReleaseYml = Join-Path $Ordner '.github\workflows\release.yml'
if (Test-Path $ReleaseYml) {
    $releaseText5i = [IO.File]::ReadAllText($ReleaseYml)
    # GitHub-Ausdruecke {{ }} ersetzt der Runner vorher: Attrappe einsetzen.
    $releaseText5i = [regex]::Replace($releaseText5i, '\{\{[^}]*\}\}', 'ATTRAPPE')
    $pwshBlocks5i = [regex]::Matches($releaseText5i, '(?ms)^        run: \|\r?\n(.*?)(?=^      - name:|^      - uses:|^      # )')
    if ($pwshBlocks5i.Count -eq 0) {
        Schlecht 'release.yml ohne run-Blocks - Schrittstruktur geaendert?'
    } else {
        $parsefehler5i = @()
        foreach ($b in $pwshBlocks5i) {
            $text5i = ($b.Groups[1].Value -replace '(?m)^          ', '')
            $fehler5i = $null
            [void][System.Management.Automation.Language.Parser]::ParseInput($text5i, [ref]$null, [ref]$fehler5i)
            if ($fehler5i) {
                $zeilen5i = ($text5i -split '\\r?\n')
                $parsefehler5i += @($fehler5i | ForEach-Object {
                    ($zeilen5i[$_.Extent.StartLineNumber - 1].Trim()) + ' -> ' + $_.Message
                })
            }
        }
        if ($parsefehler5i.Count -eq 0) {
            Melde 'ok' "alle $($pwshBlocks5i.Count) pwsh-Blocks der release.yml lassen sich parsen"
        } else {
            Schlecht "release.yml: pwsh-Block unlesbar, der Release-Lauf faellt an: $($parsefehler5i -join ' | ')"
        }
    }
}

# ── 5j. Regression 3.3.19 und 3.3.20-Wuensche (David, 16.12.2026) ──────────
# Drei Stellen, ein Chip: (1) Die grossen Zahl der Ergebniskarte zeigte im
# Lauf den Rohtext "[string][char]0x2026" - ein unklammerter Cast im
# Argumentmodus. (2) Die FERTIG-Marke muss den Takt IMMER erreichen, sonst
# bleibt die Klicksperre ewig. (3) Akkordeon der Abschnitte und normale
# Schrift im Verlauf ("Diese Sitzung"), Details-/Protokoll-Ausgaben bleiben
# zeichentreu in Monoschrift.
if (Test-Path $Gui) {
    $guiText5j = Get-Content $Gui -Raw

    # (1) Kein unklammerter Cast mehr in einem -Zahl-Argument; die Lauf-Zeile
    #     klammert ihn ausdruecklich.
    $rohCast5j = [regex]::Matches($guiText5j, 'Zeige-Ergebnis -Zahl \[string\]').Count
    $klammert5j = $guiText5j -match 'Zeige-Ergebnis -Zahl \(\[string\]\[char\]0x2026\)'
    if ($rohCast5j -eq 0 -and $klammert5j) {
        Melde 'ok' 'Ergebniskarte: der Lauf-Punkt ist ein geklammerter Cast, kein Rohtext mehr'
    } else {
        Schlecht "Ergebniskarte: unklammerter Cast in -Zahl ($rohCast5j Treffer) oder Lauf-Zeile ohne Klammern"
    }

    # (2) Starte-Kette schreibt die FERTIG-Marke im finally - auch wenn das
    #     Lesen der Ausgabe selbst stirbt. Hole-Funktion liest per AST, die
    #     verschachtelten Klaemmerren stoeren den Textschnitt nicht.
    $fnKette5j = Hole-Funktion $Gui @('Starte-Kette')
    if ($fnKette5j -and $fnKette5j -match 'finally' -and
        $fnKette5j -match 'MARKE_FERTIG \+ \$schlussCode') {
        Melde 'ok' 'FERTIG-Marke steht im finally von Starte-Kette: die Klicksperre endet in jedem Fall'
    } else {
        Schlecht 'Starte-Kette schreibt die FERTIG-Marke nicht garantiert (finally fehlt) - Klicksperre kann ewig bleiben'
    }

    # (3a) Akkordeon: Zeige-Details klappt beim Oeffnen den Einstellungs-
    #      Bereich zu; die Einstellungs-Kachel klappt beim Oeffnen die
    #      Verlauf-Karte zu (ueber Zeige-Details $false, damit die Filter
    #      mitgehen).
    $fnDetails5j = Hole-Funktion $Gui @('Zeige-Details')
    $kachelKlick5j = [regex]::Match($guiText5j, '(?s)\$E\.KachelEinstellungen\.Add_Click\(\{.*?\r?\n\}\)')
    $akkordeon5j = $fnDetails5j -match "PanelEinstellungen\.Visibility = 'Collapsed'" -and
        $kachelKlick5j.Success -and $kachelKlick5j.Value -match 'Zeige-Details \$false'
    if ($akkordeon5j) {
        Melde 'ok' 'Akkordeon: Einstellungen und Verlauf-Karte schliessen sich gegenseitig aus'
    } else {
        Schlecht 'Akkordeon fehlt: Zeige-Details oder die Einstellungs-Kachel klappt den anderen Bereich nicht zu'
    }

    # (3b) Schrift: die Sitzungszeilen erben die Oberflaechenschrift; die
    #      Monoschrift darf in Neue-SitzZeile nicht mehr stehen (sie gehoert
    #      nur ins Lauf-Details-Feld und in die zeichentreuen Ausgaben).
    $fnSitzZeile5j = Hole-Funktion $Gui @('Neue-SitzZeile')
    if ($fnSitzZeile5j -and $fnSitzZeile5j -notmatch 'Cascadia Mono|Consolas') {
        Melde 'ok' 'Verlauf (Diese Sitzung) erbt die normale Oberflaechenschrift wie die Tageseintraege'
    } else {
        Schlecht 'Neue-SitzZeile setzt noch Monospace - der Verlauf liest sich wie die Shell'
    }
}

# ── 6. Verhalten: die drei Ausgaenge eines Jobs ─────────────────────────────
#
# Die einzige Stelle im Manager, die wirklich LAEUFT statt gelesen zu werden.
# Sie ist es wert: Bis zum 22.09.2026 gab `Run-JobWithTimeout` fuer
# Zeitueberschreitung, Fehler und leeres Ergebnis dasselbe `$null` zurueck,
# und die Aufrufer nannten alles "Timeout" — 74-mal im Protokoll, obwohl
# zwischen Start und Meldung teils 15 Sekunden lagen.
#
# Geholt werden die beiden Funktionen ueber den Parser aus der Datei, damit
# der Manager selbst nicht startet (er wuerde sein Menue oeffnen).
if (Test-Path $Kern) {
    $baum = [System.Management.Automation.Language.Parser]::ParseFile($Kern, [ref]$null, [ref]$null)
    $gesucht = @('Run-JobWithTimeout', 'Lies-JobAusgabe')
    $quelle = ($baum.FindAll({
        param($k) $k -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $gesucht -contains $k.Name
    }, $true) | ForEach-Object { $_.Extent.Text }) -join "`n"

    if (($quelle -split 'function ').Count - 1 -lt 2) {
        Schlecht "Run-JobWithTimeout oder Lies-JobAusgabe nicht gefunden — Aufbau geaendert?"
    } else {
        $pruefblock = @'
$T = @{ job_fehler = 'Abfrage fehlgeschlagen'; job_grenze = 'Zeitgrenze'; test = 'Zeit' }
$script:Gemeldet = @()
function Write-Log { param($t, $s) $script:Gemeldet += "$s|$t" }
__FUNKTIONEN__
$e = @{}
$e.ok    = Run-JobWithTimeout -ScriptBlock { 'hallo' }              -TimeoutSeconds 30
$e.leer  = Run-JobWithTimeout -ScriptBlock { }                      -TimeoutSeconds 30
$e.fehl  = Run-JobWithTimeout -ScriptBlock { throw 'absichtlich' }  -TimeoutSeconds 30
$e.zeit  = Run-JobWithTimeout -ScriptBlock { Start-Sleep -Seconds 8 } -TimeoutSeconds 2
$aus = @{}
foreach ($k in 'ok','leer','fehl','zeit') { $aus[$k] = Lies-JobAusgabe $e[$k] $T['test'] 2 }
[pscustomobject]@{
    Zustaende   = ($e.Keys | Sort-Object | ForEach-Object { "$_=$($e[$_].Zustand)" }) -join ' '
    LeerIstKeinAbbruch = ($null -ne $aus['leer'])
    FehlerBricht       = ($null -eq $aus['fehl'])
    ZeitBricht         = ($null -eq $aus['zeit'])
    FehlerTextDrin     = [bool]($script:Gemeldet -match 'absichtlich')
    Meldungen          = $script:Gemeldet -join ' / '
} | ConvertTo-Json -Compress
'@
        $pruefblock = $pruefblock.Replace('__FUNKTIONEN__', $quelle)
        $datei = Join-Path ([System.IO.Path]::GetTempPath()) ("um-jobprobe-{0}.ps1" -f [guid]::NewGuid())
        Set-Content -LiteralPath $datei -Value $pruefblock -Encoding UTF8
        try {
            $roh = & (Get-Process -Id $PID).Path -NoProfile -File $datei 2>&1
            $r = $roh | Select-Object -Last 1 | ConvertFrom-Json
            $soll = 'fehl=fehler leer=leer ok=ok zeit=zeit'
            if ($r.Zustaende -eq $soll) { Melde 'ok' "Job-Zustaende unterschieden: $($r.Zustaende)" }
            else { Schlecht "Job-Zustaende falsch: $($r.Zustaende) (erwartet: $soll)" }

            if ($r.LeerIstKeinAbbruch) { Melde 'ok' "leeres Ergebnis ist kein Abbruch (heisst: nichts offen)" }
            else { Schlecht "leeres Ergebnis wird als Abbruch behandelt — das war der alte Fehler" }

            if ($r.FehlerBricht -and $r.FehlerTextDrin) { Melde 'ok' "ein Fehler bricht ab UND nennt seinen Text" }
            else { Schlecht "Fehler wird verschluckt oder ohne Text gemeldet: $($r.Meldungen)" }

            if ($r.ZeitBricht) { Melde 'ok' "Zeitueberschreitung bricht ab" }
            else { Schlecht "Zeitueberschreitung bricht nicht ab" }
        } catch {
            Schlecht "Job-Probe liess sich nicht auswerten: $($_.Exception.Message)"
        } finally {
            Remove-Item -LiteralPath $datei -ErrorAction SilentlyContinue
        }
    }
}

# ── 7. Die Zeile über den letzten stillen Lauf ──────────────────────────────
# Gegen ein erfundenes Protokoll, nicht gegen das echte: Das echte sieht
# heute so aus und morgen anders, und ein Test, der vom Tag abhängt, ist
# keiner.
if (Test-Path $Gui) {
    $baum2 = [System.Management.Automation.Language.Parser]::ParseFile($Gui, [ref]$null, [ref]$null)
    $fn = ($baum2.FindAll({
        param($k) $k -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $k.Name -eq 'Lies-LetztenLauf'
    }, $true) | ForEach-Object { $_.Extent.Text })

    if (-not $fn) {
        Schlecht "Lies-LetztenLauf nicht gefunden — Aufbau des Fensters geaendert?"
    } else {
        $probelog = Join-Path ([System.IO.Path]::GetTempPath()) ("um-log-{0}.log" -f [guid]::NewGuid())
        @(
            '[2026-09-01 04:00:00] [INFO] Silent Mode gestartet',
            '[2026-09-01 04:00:10] [ERROR] uralter Fehler, gehoert NICHT in die Zeile',
            '[2026-09-01 04:01:00] [INFO] [SILENT-DONE] Silent Mode abgeschlossen. Dauer: 1 Minuten',
            '[2026-09-02 04:00:00] [INFO] Silent Mode gestartet',
            '[2026-09-02 04:03:00] [SUCCESS] Aktualisiert: Werkzeug A, Werkzeug B (2 Updates)',
            '[2026-09-02 04:04:00] [INFO] [SILENT-DONE] Silent Mode abgeschlossen. Dauer: 4 Minuten'
        ) | Set-Content -LiteralPath $probelog -Encoding UTF8
        try {
            $zeile = & ([scriptblock]::Create($fn + "`nLies-LetztenLauf '$probelog'"))
            # 3.3.23 (David): deutsches Datum ohne Sekunden im Kopf.
            if ($zeile -match '02\.09\.2026 um 04:04(?!\d)' -and $zeile -match 'Werkzeug A') {
                Melde 'ok' "letzter Lauf wird gelesen: $zeile"
            } else {
                Schlecht "letzter Lauf falsch gelesen: $zeile"
            }
            if ($zeile -notmatch '04:04:\d\d') {
                Melde 'ok' "Kopf-Datum ohne Sekunden: $zeile"
            } else {
                Schlecht "Kopf-Datum traegt noch Sekunden: $zeile"
            }
            if ($zeile -notmatch 'Fehler') {
                Melde 'ok' "ein Fehler aus einem AELTEREN Lauf faerbt die Zeile nicht"
            } else {
                Schlecht "Fehler aus einem frueheren Lauf steht in der Zeile: $zeile"
            }

            # Ein GESCHEITERTER Lauf ist auch der letzte Lauf: Er schreibt
            # [SILENT-FAILED], und die Zeile darf dann nicht den guten Lauf
            # von davor zeigen.
            Add-Content -LiteralPath $probelog -Encoding UTF8 -Value @(
                '[2026-09-03 04:00:00] [INFO] Silent Mode gestartet',
                '[2026-09-03 04:01:00] [ERROR] Winget antwortet nicht (Timeout)',
                '[2026-09-03 04:02:00] [ERROR] [SILENT-FAILED] Silent Mode mit Fehlern beendet. Dauer: 2 Minuten'
            )
            $zeile2 = & ([scriptblock]::Create($fn + "`nLies-LetztenLauf '$probelog'"))
            if ($zeile2 -match '03\.09\.2026' -and $zeile2 -match 'gescheitert' -and $zeile2 -notmatch 'Werkzeug A') {
                Melde 'ok' "ein gescheiterter Lauf steht als solcher in der Zeile: $zeile2"
            } else {
                Schlecht "gescheiterter Lauf wird uebergangen oder schoengefaerbt: $zeile2"
            }
        } finally {
            Remove-Item -LiteralPath $probelog -ErrorAction SilentlyContinue
        }
    }
}

# ── 8. Meldung: schweigt richtig, klagt richtig ─────────────────────────────
# Kein Netz noetig: Geprueft werden die drei Wege VOR dem Senden. Der
# gefaehrlichste ist der letzte — eine eingeschaltete Meldung ohne
# Zugangsdatei darf nicht stillschweigend nichts tun.
if (Test-Path $Kern) {
    $baum3 = [System.Management.Automation.Language.Parser]::ParseFile($Kern, [ref]$null, [ref]$null)
    $fnSend = ($baum3.FindAll({
        param($k) $k -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $k.Name -eq 'Send-Meldung'
    }, $true) | ForEach-Object { $_.Extent.Text })

    if (-not $fnSend) {
        Schlecht "Send-Meldung nicht gefunden — Aufbau geaendert?"
    } else {
        $vorspann = @'
$T = @{ push_ohne_adresse = 'ohne Adresse'; push_ohne_zugang = 'ohne Zugangsdatei'; push_fehler = 'Meldung fehlgeschlagen' }
$script:Gemeldet = @()
function Write-Log { param($m, $l) $script:Gemeldet += "$l|$m" }
'@
        $faelle = @(
            @{ Name = 'aus';        Cfg = '@{ benachrichtigung = [pscustomobject]@{ enabled = $false } }'; Soll = 'still' }
            @{ Name = 'fehlt ganz'; Cfg = '@{ }';                                                          Soll = 'still' }
            @{ Name = 'ohne Adresse'; Cfg = '@{ benachrichtigung = [pscustomobject]@{ enabled = $true; url = "" } }'; Soll = 'meldet' }
            @{ Name = 'ohne Zugangsdatei'; Cfg = '@{ benachrichtigung = [pscustomobject]@{ enabled = $true; url = "http://127.0.0.1:1/x"; authDatei = "C:\gibtesnicht\.ntfy-auth" } }'; Soll = 'meldet' }
        )
        foreach ($f in $faelle) {
            $code = $vorspann + "`n" + $fnSend + "`n" +
                    '$Global:Config = [pscustomobject]' + $f.Cfg + "`n" +
                    '$r = Send-Meldung -Titel "t" -Text "t"' + "`n" +
                    '[pscustomobject]@{ Ergebnis = $r; Meldungen = ($script:Gemeldet -join " / ") } | ConvertTo-Json -Compress'
            try {
                $a = & ([scriptblock]::Create($code)) | ConvertFrom-Json
                $geredet = -not [string]::IsNullOrWhiteSpace($a.Meldungen)
                if ($f.Soll -eq 'still' -and -not $a.Ergebnis -and -not $geredet) {
                    Melde 'ok' "Meldung '$($f.Name)': schweigt, wie sie soll"
                } elseif ($f.Soll -eq 'meldet' -and -not $a.Ergebnis -and $geredet) {
                    Melde 'ok' "Meldung '$($f.Name)': sagt Bescheid statt still zu versagen"
                } else {
                    Schlecht "Meldung '$($f.Name)' verhaelt sich falsch (Ergebnis=$($a.Ergebnis), Log='$($a.Meldungen)')"
                }
            } catch {
                Schlecht "Meldung '$($f.Name)' liess sich nicht pruefen: $($_.Exception.Message)"
            }
        }
    }
}

# ── 9. Eine Zeitueberschreitung zaehlt als Fehler ───────────────────────────
#
# In der Nacht auf den 24.09.2026 wurde winget nach 300 s abgeschnitten, drei
# Pakete blieben offen — und es kam KEINE Meldung, weil der Abbruch nur eine
# Warnung war. Genau dieser Fall ist der, fuer den die Meldung existiert.
# Geprueft wird am Quelltext: Jeder `TimedOut`-Zweig im stillen Lauf muss die
# Fehlerliste fuellen, denn nur sie loest die Meldung aus.
if (Test-Path $Kern) {
    # NICHT `$zeilen` nennen: PowerShell unterscheidet keine Gross- und
    # Kleinschreibung bei Variablen, und `$Zeilen` ist die Sammelliste dieser
    # Probe. Der erste Anlauf hat sie damit ueberschrieben, und die Probe starb
    # mit "Collection was of a fixed size".
    $kernZeilen = Get-Content $Kern
    $stellen = @()
    for ($i = 0; $i -lt $kernZeilen.Count; $i++) {
        if ($kernZeilen[$i] -notmatch '\.TimedOut\)\s*\{') { continue }
        # `-not ….TimedOut` ist der GEGENTEILIGE Zweig (der Normalfall) und
        # braucht keinen Fehlereintrag. Ohne diese Zeile meldete der Pruefer
        # ihn als Fund.
        if ($kernZeilen[$i] -match '-not\s+\$\w+\.TimedOut') { continue }

        # GENAU DER ZWEIG, nicht "die naechsten N Zeilen". Ein festes Fenster
        # war beim zweiten Anlauf zu kurz (der Begruendungs-Kommentar passte
        # nicht hinein, falscher Alarm) und beim dritten zu lang: Es fand das
        # `$errors +=` aus dem FOLGENDEN Block und meldete gruen, obwohl die
        # Zeile fehlte. Also Klammern zaehlen und beim Ausgleich aufhoeren.
        $tiefe = 0; $rumpf = @(); $j = $i
        do {
            $zeile = $kernZeilen[$j]
            $tiefe += ([regex]::Matches($zeile, '\{')).Count
            $tiefe -= ([regex]::Matches($zeile, '\}')).Count
            $rumpf += $zeile
            $j++
        } while ($tiefe -gt 0 -and $j -lt $kernZeilen.Count -and ($j - $i) -lt 60)

        if (($rumpf -join "`n") -notmatch '\$errors\s*\+=') { $stellen += ($i + 1) }
    }
    if ($stellen.Count -eq 0) {
        Melde 'ok' "jede Zeitueberschreitung fuellt die Fehlerliste (und loest damit die Meldung aus)"
    } else {
        Schlecht "Zeitueberschreitung ohne Eintrag in die Fehlerliste, Zeile(n): $($stellen -join ', ') — ein stiller Stillstand"
    }
}

# ── 9b. Der stille Lauf sagt die Wahrheit ───────────────────────────────────
#
# Der einzige Teil, der nachts ohne Zuschauer laeuft, hatte keinen einzigen
# Verhaltenstest. Am 03.10.2026 stand deshalb im Protokoll "Winget antwortet
# nicht" und eine Zeile darunter "Keine Updates verfuegbar" in Gruen; stripe
# wurde 35-mal gefunden und nie aktualisiert, und unter einem gescheiterten
# Lauf stand trotzdem [SILENT-DONE].
#
# Invoke-SilentUpdate laeuft hier WIRKLICH — aber gegen Attrappen: Keine der
# Funktionen, die winget, choco, die Aufgabenplanung oder das Netz anfassen,
# ist die echte. Geprueft wird, was im Protokoll landet.
if (Test-Path $Kern) {
    $fnStill = Hole-Funktion $Kern @('Invoke-SilentUpdate', 'Lies-JobAusgabe')
    if (-not $fnStill) {
        Schlecht "Invoke-SilentUpdate oder Lies-JobAusgabe nicht gefunden — Aufbau geaendert?"
    } else {
        $texte = ([regex]::Matches($fnStill, "\`$T\['([a-zA-Z0-9_]+)'\]") | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique |
                  ForEach-Object { "`$T['$_'] = '$_'" }) -join "`n"
        $stillblock = @'
param([string]$Fall)
$T = @{}
__TEXTE__
$LogFile = Join-Path ([System.IO.Path]::GetTempPath()) ("um-still-{0}.log" -f [guid]::NewGuid())
$Global:Config = $null
$script:Log = New-Object System.Collections.Generic.List[string]
$script:AllGerufen = 0; $script:Gemeldet = 0; $script:NachlaufMit = $null
$script:BenutzerIds = @(); $script:NachlaufErgebnis = @()
function Write-Log { param($m, $l = 'INFO')
    $script:Log.Add("$l|$m")
    Add-Content -Path $LogFile -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] [$l] $m" -Encoding UTF8 }
function Test-AufgabeZeigtHierher { $true }
function Write-Anlauf { }
function Set-LogQuelle { param($Name) }
function Show-BiosStand { $null }
function Write-LaufUebersicht { param($Minuten) }
function Get-ZeitgrenzeHinweis { param($Ergebnis) '' }
function Test-WingetAvailable { $true }
function Test-ChocoAvailable { $true }
function Send-Meldung { $script:Gemeldet++; $false }
function Run-JobWithTimeout { param($ScriptBlock, $TimeoutSeconds) $script:Liste }
function Invoke-ProcessWithTimeout { param($FilePath, $ArgumentList, $TimeoutSeconds)
    if ($FilePath -like 'choco*') { return @{ TimedOut = $false; Output = @('Chocolatey upgraded 0/3 packages.'); ExitCode = 0 } }
    if ($ArgumentList -like 'upgrade --all*') { $script:AllGerufen++; return $script:All }
    return @{ TimedOut = $false; Output = @(); ExitCode = 0 } }
function Test-WingetBenutzerPaket { param($Id) $script:BenutzerIds -contains $Id }
function Update-BenutzerPakete { param($Ids) $script:NachlaufMit = @($Ids); return @($script:NachlaufErgebnis) }
function Get-Service { param($Name, $ErrorAction) if ($script:DsaDa -and $Name -eq 'DSAService') { [pscustomobject]@{ Name = 'DSAService' } } else { $null } }
function Get-IntelDsaPort { if ($script:DsaDa) { 24444 } else { $null } }
function Get-IntelDsaScan { if ($script:DsaDa) { [pscustomobject]@{ Verfuegbar = @($script:DsaUpdates); Stand = '2026-12-13 11:51'; NeustartAusstehend = $false } } else { $null } }
function Install-IntelDsaUpdates { param($Port, $Updates, $Konfig, $Beginn, $HistoriePfad)
    $script:InstallMit = (@($Updates) | ForEach-Object { $_.Id }) -join ','
    @{ Ok = @('Intel Wi-Fi'); Fehler = @() } }
__FUNKTIONEN__
$zeile = { param($n, $i) '{0,-7}{1,-11}{2,-8}{3,-10}{4}' -f $n, $i, '1.0', '1.1', 'winget' }
$tabelle = @(
    ('{0,-7}{1,-11}{2,-8}{3,-10}{4}' -f 'Name', 'ID', 'Version', 'Verfuegbar', 'Quelle'),
    ('-' * 45),
    (& $zeile 'Alpha' 'Test.Alpha'),
    (& $zeile 'Beta' 'Test.Beta'),
    '2 Aktualisierungen verfuegbar.')
$zwei = [pscustomobject]@{ Zustand = 'ok'; Ausgabe = $tabelle; Fehler = $null; Sekunden = 3 }
$script:All = @{ TimedOut = $false; ExitCode = -1978335188; Output = @(
    '(1/2) Gefunden Alpha [Test.Alpha] Version 1.1', 'Erfolgreich installiert',
    '(2/2) Gefunden Beta [Test.Beta] Version 1.1', 'Installation fehlgeschlagen') }
switch ($Fall) {
    'zeit'     { $script:Liste = [pscustomobject]@{ Zustand = 'zeit'; Ausgabe = $null; Fehler = $null; Sekunden = 60 } }
    'nichts'   { $script:Liste = [pscustomobject]@{ Zustand = 'ok'; Ausgabe = @('Es wurden keine installierten Pakete gefunden.'); Fehler = $null; Sekunden = 3 } }
    'benutzer' { $script:Liste = $zwei; $script:BenutzerIds = @('Test.Beta'); $script:NachlaufErgebnis = @('Test.Beta') }
    'rest'     { $script:Liste = $zwei; $script:BenutzerIds = @('Test.Beta'); $script:NachlaufErgebnis = @() }
    'maschine' { $script:Liste = $zwei }
    'intel'    { $script:Liste = [pscustomobject]@{ Zustand = 'ok'; Ausgabe = @('Es wurden keine installierten Pakete gefunden.'); Fehler = $null; Sekunden = 3 }
                 $script:DsaDa = $true
                 $script:DsaUpdates = @([pscustomobject]@{ Id = 932855; Name = 'Intel Wi-Fi'; Version = '24.90.0.3' },
                                        [pscustomobject]@{ Id = 932829; Name = 'Intel Bluetooth'; Version = '24.90.0.3' }) }
    'intelauto'{ $script:Liste = [pscustomobject]@{ Zustand = 'ok'; Ausgabe = @('Es wurden keine installierten Pakete gefunden.'); Fehler = $null; Sekunden = 3 }
                 $script:DsaDa = $true
                 $script:DsaUpdates = @([pscustomobject]@{ Id = 932855; Name = 'Intel Wi-Fi'; Version = '24.90.0.3' })
                 $Global:Config = '{"hardwareVendors":{"intel":{"enabled":true,"autoInstall":true}}}' | ConvertFrom-Json }
}
try { Invoke-SilentUpdate 6>$null | Out-Null } finally { Remove-Item -LiteralPath $LogFile -ErrorAction SilentlyContinue }
[pscustomobject]@{
    Log = ($script:Log -join "`n"); AllGerufen = $script:AllGerufen
    Gemeldet = $script:Gemeldet; NachlaufMit = (@($script:NachlaufMit) -join ',')
    InstallMit = ($script:InstallMit)
} | ConvertTo-Json -Compress
'@
        $stillblock = $stillblock.Replace('__TEXTE__', $texte).Replace('__FUNKTIONEN__', $fnStill)
        $stilldatei = Join-Path ([System.IO.Path]::GetTempPath()) ("um-stillprobe-{0}.ps1" -f [guid]::NewGuid())
        [System.IO.File]::WriteAllText($stilldatei, $stillblock, (New-Object System.Text.UTF8Encoding $true))
        $laufe = {
            param($fall)
            $roh = & (Get-Process -Id $PID).Path -NoProfile -File $stilldatei -Fall $fall 2>&1
            $roh | Where-Object { "$_".TrimStart().StartsWith('{') } | Select-Object -Last 1 | ConvertFrom-Json
        }
        try {
            # Keine Liste: Fehler, kein "nichts offen", keine Erledigt-Marke.
            $z = & $laufe 'zeit'
            if ($z.Log -notmatch 'silent_no_updates' -or $z.Log -notmatch 'SUCCESS\|silent_winget_done') {
                if ($z.Log -match 'ERROR\|.*silent_winget_liste_fehlt') { Melde 'ok' "stiller Lauf: ohne winget-Liste steht ein Fehler da, kein 'Keine Updates'" }
                else { Schlecht "stiller Lauf: ohne winget-Liste fehlt der Fehler im Protokoll" }
            } else { Schlecht "stiller Lauf: winget-Abfrage lief in die Zeitgrenze und wird als 'Keine Updates' gemeldet" }
            if ($z.Log -notmatch '\[SILENT-DONE\]' -and $z.Log -match '\[SILENT-FAILED\]' -and $z.Gemeldet -eq 1) {
                Melde 'ok' "stiller Lauf: nach einem Fehler keine Erledigt-Marke, aber eine Meldung"
            } else { Schlecht "stiller Lauf: ein gescheiterter Lauf traegt [SILENT-DONE] oder meldet nicht — er wird nie nachgeholt" }

            # Wirklich nichts offen: gruen, Marke, keine Meldung.
            $n = & $laufe 'nichts'
            if ($n.Log -match 'SUCCESS\|silent_winget_done - silent_no_updates' -and $n.Log -match '\[SILENT-DONE\]' -and
                $n.Log -notmatch 'SILENT-FAILED' -and $n.Gemeldet -eq 0 -and $n.AllGerufen -eq 0 -and -not $n.NachlaufMit) {
                Melde 'ok' "stiller Lauf: nichts offen bleibt gruen, mit Erledigt-Marke und ohne Meldung"
            } else { Schlecht "stiller Lauf: ein Lauf ohne offene Updates wird nicht mehr sauber abgeschlossen: $($n.Log -replace "`n", ' / ')" }

            # Benutzer-Paket: wird nachgeholt, und nur dieses.
            $b = & $laufe 'benutzer'
            if ($b.NachlaufMit -eq 'Test.Beta' -and $b.Log -match 'SUCCESS\|silent_updated: Alpha, Beta' -and $b.Log -notmatch 'silent_winget_rest') {
                Melde 'ok' "stiller Lauf: Benutzer-Paket wird ohne erhoehte Rechte nachgeholt"
            } else { Schlecht "stiller Lauf: Benutzer-Paket wird nicht nachgeholt (Nachlauf mit '$($b.NachlaufMit)')" }

            # Nachlauf erfolglos: Der Rest wird genannt, der Lauf gilt trotzdem.
            $r = & $laufe 'rest'
            if ($r.Log -match 'WARNING\|silent_winget_rest: Beta' -and $r.Log -match 'SUCCESS\|silent_updated: Alpha \(') {
                Melde 'ok' "stiller Lauf: was nach einem Teilerfolg offen bleibt, steht als Warnung im Protokoll"
            } else { Schlecht "stiller Lauf: offene Pakete nach einem Teilerfolg werden still verworfen" }

            # Maschinen-Paket: KEIN Nachlauf (sonst UAC-Rueckfrage in der Nacht).
            $m = & $laufe 'maschine'
            if (-not $m.NachlaufMit -and $m.Log -match 'WARNING\|silent_winget_rest: Beta') {
                Melde 'ok' "stiller Lauf: Maschinen-Pakete gehen nicht in den Nachlauf"
            } elseif ($m.NachlaufMit) {
                Schlecht "stiller Lauf: ein Maschinen-Paket ging in den unerhoehten Nachlauf ('$($m.NachlaufMit)')"
            } else { Schlecht "stiller Lauf: ein offen gebliebenes Maschinen-Paket wird nicht genannt" }

            # Intel offen, Schalter aus: Zaehlt als Warnung, installiert NICHT.
            $i = & $laufe 'intel'
            if ($i.Log -match 'WARNING\|intel_api_offen' -and $i.Log -match 'intel_auto_aus' -and
                -not $i.InstallMit -and $i.Log -match '\[SILENT-DONE\]') {
                Melde 'ok' "stiller Lauf: offene Intel-Treiber ohne Schalter werden genannt, nicht installiert"
            } else { Schlecht "stiller Lauf: Intel ohne Schalter verhaelt sich falsch (Install '$($i.InstallMit)')" }

            # Intel offen, Schalter an: Installation laeuft, Erfolg aus der Buchhaltung.
            $ia = & $laufe 'intelauto'
            if ($ia.InstallMit -eq '932855' -and $ia.Log -match 'SUCCESS\|intel_install_ok' -and
                $ia.Log -match '\[SILENT-DONE\]' -and $ia.Gemeldet -eq 0) {
                Melde 'ok' "stiller Lauf: mit Schalter werden Intel-Treiber installiert und erzaehlt"
            } else { Schlecht "stiller Lauf: Intel mit Schalter installiert nicht oder meldet falsch (Install '$($ia.InstallMit)')" }
        } catch {
            Schlecht "Probe des stillen Laufs liess sich nicht auswerten: $($_.Exception.Message)"
        } finally {
            Remove-Item -LiteralPath $stilldatei -ErrorAction SilentlyContinue
        }
    }

    # Der Nachlauf sagt je Paket, ob es durchging.
    $fnErl = Hole-Funktion $Kern @('Get-NutzerlaufErledigt')
    if (-not $fnErl) {
        Schlecht "Get-NutzerlaufErledigt fehlt — der Nachlauf kann nicht sagen, was er erreicht hat"
    } else {
        $erl = & ([scriptblock]::Create($fnErl + "`n(Get-NutzerlaufErledigt -Zeilen `$args[0]) -join ','")) @(
            'Gefunden stripe [Test.Eins]', '##EXIT Test.Eins 0', '##EXIT Test.Zwei -1978335212', 'FERTIG')
        if ($erl -eq 'Test.Eins') { Melde 'ok' "Nachlauf: nur Pakete mit Exit 0 gelten als aktualisiert" }
        else { Schlecht "Nachlauf wertet die Exit-Zeilen falsch: '$erl'" }
    }
}

# ── 9c. Windows Update: nichts verschweigen, nichts ungefragt nachladen ─────
#
# Zwei Dinge vom 03.10.2026. Erstens zeigte der Manager ein grosses
# Windows-Update nicht an: Funktions- und Vorschau-Updates gibt Windows als
# OPTIONALE Installation frei, und die uebliche Suche findet sie nicht.
# Zweitens beantwortete sich die Frage "Modul PSWindowsUpdate nachladen?"
# aus dem Fenster heraus von selbst mit Ja.
#
# Gegen Attrappen: Die Suche beim Windows-Update-Dienst selbst laeuft hier
# nicht (sie braucht Netz und bis zu einer Minute).
if (Test-Path $Kern) {
    $fnWu = Hole-Funktion $Kern @('Write-WindowsWeitereUpdates', 'Select-WeitereUpdates')
    if (-not $fnWu) {
        Schlecht "Write-WindowsWeitereUpdates oder Select-WeitereUpdates fehlt — optionale Windows-Updates bleiben unsichtbar"
    } else {
        $wuVorspann = @'
$T = @{ wu_weitere = 'WEITERE'; wu_weitere_wo = 'wo'; wu_weitere_unbekannt = 'UNBEKANNT' }
$ColorInfo = 'Cyan'
$script:Gemeldet = @()
function Write-Log { param($m, $l) $script:Gemeldet += "$l|$m" }
function Search-WindowsUpdateTitel { param([switch]$Optional, [int]$TimeoutSeconds) $script:Antwort }
'@
        $wuFall = {
            param($antwort, $bekannt)
            $code = $wuVorspann + "`n" + $fnWu + "`n" +
                    '$script:Antwort = $args[0]' + "`n" +
                    'Write-WindowsWeitereUpdates -Bekannt $args[1] 6>$null' + "`n" +
                    '$script:Gemeldet -join " / "'
            & ([scriptblock]::Create($code)) $antwort $bekannt
        }
        $angebot = [pscustomobject]@{ Zustand = 'ok'; Fehler = $null; Ausgabe = @('Treiber A', 'Windows 11, version 99H9') }
        $neu = & $wuFall $angebot @('Treiber A')
        if ($neu -match 'WARNING\|WEITERE Windows 11, version 99H9' -and $neu -notmatch 'Treiber A') {
            Melde 'ok' "Windows Update: ein optionales Update, das die Liste nicht zeigt, wird als Warnung genannt"
        } else { Schlecht "Windows Update: optionales Update wird verschwiegen ('$neu')" }

        $still = & $wuFall $angebot @('Treiber A', 'Windows 11, version 99H9')
        if ([string]::IsNullOrWhiteSpace($still)) { Melde 'ok' "Windows Update: ist alles Angebotene schon in der Liste, bleibt es still" }
        else { Schlecht "Windows Update: warnt, obwohl nichts Weiteres ansteht ('$still')" }

        $blind = & $wuFall ([pscustomobject]@{ Zustand = 'zeit'; Fehler = $null; Ausgabe = $null }) @()
        if ($blind -match 'WARNING\|UNBEKANNT') { Melde 'ok' "Windows Update: laesst sich die Frage nicht klaeren, steht das da" }
        else { Schlecht "Windows Update: eine gescheiterte Suche nach optionalen Updates bleibt stumm ('$blind')" }
    }

    $fnTaste = Hole-Funktion $Kern @('Read-SingleKey')
    $kernText9c = Get-Content $Kern -Raw
    if (-not $fnTaste) {
        Schlecht "Read-SingleKey nicht gefunden — Aufbau geaendert?"
    } else {
        $taste = & ([scriptblock]::Create("`$ColorInfo = 'Cyan'; `$Global:OhneRueckfrage = `$true`n" + $fnTaste +
                 "`n(Read-SingleKey 'x' -Vorgabe 'n' 6>`$null) + (Read-SingleKey 'x' 6>`$null)`n`$Global:OhneRueckfrage = `$false"))
        $fragtNein = $kernText9c -match "Read-SingleKey\s+`"\`$\(\`$T\['wu_module_prompt'\]\)[^`r`n]*-Vorgabe\s+`"n`""
        if ($taste -eq 'nj' -and $fragtNein) {
            Melde 'ok' "PSWindowsUpdate wird ohne Tastatur nicht nachgeladen (Vorgabe nein), andere Fragen bleiben bei ja"
        } else {
            Schlecht "die Rueckfrage zum Nachladen von PSWindowsUpdate beantwortet sich ohne Tastatur mit Ja (Antworten: '$taste', Vorgabe gesetzt: $fragtNein)"
        }
    }
}

# ── 9cb. Sicherheitsrelevante Kennzeichnung: nur, wo die Quelle es sagt ─────
#
# Der Windows-Update-Dienst stuft jedes Update selbst ein — über stabile
# WSUS-Klassifizierungs-GUIDs, unabhängig von der Systemsprache. Winget und
# Chocolatey liefern dazu NICHTS; über die wird nicht geraten. Gegen Attrappen:
# die echte Suche beim Dienst läuft hier nicht (Netz, bis zu einer Minute).
if (Test-Path $Kern) {
    $fnSicher = Hole-Funktion $Kern @('Split-WindowsUpdateSecurity')
    if (-not $fnSicher) {
        Schlecht "Split-WindowsUpdateSecurity fehlt — Sicherheitsupdates werden nicht ausgezeichnet"
    } else {
        $g = & ([scriptblock]::Create($fnSicher + "`n" +
                '(Split-WindowsUpdateSecurity -Entries @(' +
                "[pscustomobject]@{ Titel = 'Defender-Signatur'; Sicherheit = `$true }," +
                "[pscustomobject]@{ Titel = 'Treiber A'; Sicherheit = `$false }," +
                "[pscustomobject]@{ Titel = 'Ohne Angabe' }" +
                ')) | ForEach-Object { "{0}:{1}" -f $_.Titel.Count, $_.Sicher.Count }' ))
        if ($g -eq '3:1') {
            Melde 'ok' "Kennzeichnung: nur die Angabe des Dienstes zaehlt, Eintraege ohne Angabe werden nicht geraten"
        } else { Schlecht "Kennzeichnung: die Trennung stimmt nicht ('$g', erwartet '3:1')" }

        $leer = & ([scriptblock]::Create($fnSicher + "`n" +
                '(Split-WindowsUpdateSecurity -Entries @() | ForEach-Object { $_.Sicher.Count })'))
        if ("$leer" -eq '0') { Melde 'ok' "Kennzeichnung: eine leere Suche meldet keine Sicherheitsupdates" }
        else { Schlecht "Kennzeichnung: eine leere Suche wird falsch bewertet ('$leer')" }
    }

    $kernText9cb = Get-Content $Kern -Raw
    if ($kernText9cb -match '0FA1201D-4330-4FA8-8AE9-B877473B6441') {
        Melde 'ok' "die Einstufung kommt aus der festen Klassifizierungs-GUID des Dienstes, nicht aus dem Namen"
    } else { Schlecht "die Einstufung basiert nicht auf der Dienst-Klassifizierung (GUID fehlt)" }

    $fnOffen = Hole-Funktion $Kern @('Show-OffeneUpdates')
    if ($fnOffen) {
        if ($fnOffen -match 'Search-WindowsUpdateEntries' -and $fnOffen -match 'check_sicher_kenn') {
            Melde 'ok' "'Was steht an' setzt die Kennzeichnung vor jedes Sicherheitsupdate und nennt die Zahl"
        } else { Schlecht "'Was steht an' nutzt die Kennzeichnung nicht (Entries oder Marker fehlen)" }
    } else { Schlecht "Show-OffeneUpdates nicht im Kern gefunden — Aufbau geaendert?" }

    if (Test-Path $Gui) {
        $guiText9cb = Get-Content $Gui -Raw
        # Eingehaengt, nicht kopiert: Das Fenster baut sein Suchmuster aus der
        # Sprachtabelle des Kerns (Konstante check_sicher_kenn). Steht der
        # Marker nur noch im Fenster, laufen Fensterzaehlung und Protokoll-
        # Warnung auseinander, sobald einer von beiden sich aendert.
        # Das Wort "Sicherheitsupdate" steht seit dem Sprach-Umbau in der
        # Tabelle des Moduls (gui-sprache.ps1), nicht mehr fest im Fenster.
        if ($guiText9cb -match 'check_sicher_kenn' -and $guiText9cb -match 'SicherKennMuster' -and
            ($guiText9cb -match 'Sicherheitsupdate' -or ((Test-Path $Sprach) -and ((Get-Content $Sprach -Raw) -match 'Sicherheitsupdate')))) {
            Melde 'ok' "Fenster: das Suchmuster kommt aus der Sprachtabelle des Kerns, der Lauf zaehlt mit und sagt die Zahl"
        } else { Schlecht "Fenster: Suchmuster nicht mehr an des Kerns Konstante gebunden oder Kennzeichnung wird nicht gezaehlt" }
    }
}

# ── 9d. Zeitgrenze: ganzer Prozessbaum, ehrliche Meldung ────────────────────
#
# `Process.Kill()` beendete nur den einen Prozess; ein Installer, den winget
# oder choco gestartet hatte, lief nach der "abgebrochenen" Zeitgrenze weiter.
# Hier laeuft ein echter kleiner Prozessbaum (PowerShell startet PowerShell,
# beide schlafen), und nach der Zeitgrenze darf keiner mehr da sein.
if (Test-Path $Kern) {
    $fnZeit = Hole-Funktion $Kern @('Invoke-ProcessWithTimeout', 'Stop-Prozessbaum')
    if (-not $fnZeit) {
        Schlecht "Invoke-ProcessWithTimeout oder Stop-Prozessbaum fehlt — nach einer Zeitgrenze bleiben Kindprozesse stehen"
    } else {
        $exeHier = (Get-Process -Id $PID).Path
        $pidDatei = Join-Path ([System.IO.Path]::GetTempPath()) ("um-kind-{0}.txt" -f [guid]::NewGuid())
        $eltern = "`$k = Start-Process -FilePath '$exeHier' -ArgumentList '-NoProfile','-Command','Start-Sleep 120' -PassThru -WindowStyle Hidden; " +
                  "Set-Content -LiteralPath '$pidDatei' -Value `$k.Id; Start-Sleep 120"
        $kodiert = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($eltern))
        $kindPid = 0
        $zeitBeginn = Get-Date
        try {
            $lauf =[scriptblock]::Create($fnZeit + "`nInvoke-ProcessWithTimeout -FilePath `$args[0] -ArgumentList `$args[1] -TimeoutSeconds 12")
            $erg = & $lauf $exeHier "-NoProfile -EncodedCommand $kodiert"
            if (Test-Path $pidDatei) { $kindPid = [int](Get-Content -LiteralPath $pidDatei -Raw).Trim() }
            if (-not $erg.TimedOut) {
                Schlecht "Zeitgrenze: der schlafende Prozess wurde nicht als Zeitueberschreitung gemeldet"
            } elseif ($kindPid -le 0) {
                Melde '--' "Zeitgrenze: der Kindprozess kam nicht zustande — Prozessbaum nicht pruefbar"
            } else {
                Start-Sleep -Milliseconds 800
                $lebt = Get-Process -Id $kindPid -ErrorAction SilentlyContinue
                if (-not $lebt) { Melde 'ok' "Zeitgrenze: mit dem Prozess enden auch seine Kindprozesse" }
                else { Schlecht "Zeitgrenze: ein Kindprozess (PID $kindPid) lief nach dem Abbruch weiter" }
            }
            if ($erg.TimedOut -and $null -ne $erg.StartSeconds -and $null -ne $erg.CpuSeconds) {
                Melde 'ok' "Zeitgrenze: Startdauer und Rechenzeit werden mitgemessen ($($erg.StartSeconds) s, $($erg.CpuSeconds) s)"
            } else { Schlecht "Zeitgrenze: Startdauer oder Rechenzeit fehlt im Ergebnis" }
        } catch {
            Schlecht "Zeitgrenze liess sich nicht pruefen: $($_.Exception.Message)"
        } finally {
            # Aufraeumen, falls doch etwas uebrig ist: nur die EINE gemerkte
            # PID, und nur, wenn darunter noch UNSER Schlaefer laeuft (eine
            # PowerShell, gestartet nach Beginn dieser Pruefung). Windows
            # vergibt PIDs neu; ohne den Blick trifft es sonst einen Fremden.
            if ($kindPid -gt 0) {
                $rest = Get-Process -Id $kindPid -ErrorAction SilentlyContinue
                if ($rest -and $rest.ProcessName -match '^(pwsh|powershell)$' -and $rest.StartTime -ge $zeitBeginn) {
                    Stop-Process -Id $kindPid -Force -ErrorAction SilentlyContinue
                }
            }
            Remove-Item -LiteralPath $pidDatei -ErrorAction SilentlyContinue
        }
    }

    $fnHinweis = Hole-Funktion $Kern @('Get-ZeitgrenzeHinweis', 'Test-AnlaufLang', 'Test-PrioritaetNiedrig')
    if (-not $fnHinweis) {
        Schlecht "Get-ZeitgrenzeHinweis, Test-AnlaufLang oder Test-PrioritaetNiedrig fehlt"
    } else {
        $h = & ([scriptblock]::Create(
            "`$T = @{ zeit_start = 'START'; zeit_rechenzeit = 'CPU'; zeit_ausgelastet = 'AUSGELASTET' }`n" + $fnHinweis + "`n" +
            "[pscustomobject]@{`n" +
            "  Traege = Get-ZeitgrenzeHinweis @{ StartSeconds = 58.0; CpuSeconds = 0.4 }`n" +
            "  Flink  = Get-ZeitgrenzeHinweis @{ StartSeconds = 0.2; CpuSeconds = 41.0 }`n" +
            "  Anlauf = '' + (Test-AnlaufLang 420) + (Test-AnlaufLang 3) + (Test-AnlaufLang `$null)`n" +
            "  Prio   = '' + (Test-PrioritaetNiedrig 7) + (Test-PrioritaetNiedrig 4) + (Test-PrioritaetNiedrig `$null)`n" +
            "}"))
        if ($h.Traege -match 'AUSGELASTET' -and $h.Traege -match 'START 58' -and $h.Flink -notmatch 'AUSGELASTET' -and $h.Flink -match 'CPU 41') {
            Melde 'ok' "Zeitgrenze: 'ausgelastet' steht nur da, wenn schon der Start lange dauerte"
        } else { Schlecht "Zeitgrenze: der Hinweis stimmt nicht ('$($h.Traege)' / '$($h.Flink)')" }
        if ($h.Anlauf -eq 'TrueFalseFalse' -and $h.Prio -eq 'TrueFalseFalse') {
            Melde 'ok' "langer Anlauf und niedrige Prioritaet werden erkannt, der Normalfall nicht"
        } else { Schlecht "Anlauf oder Prioritaet falsch bewertet (Anlauf $($h.Anlauf), Prioritaet $($h.Prio))" }
    }

    if ((Get-Content $Kern -Raw) -match 'New-ScheduledTaskSettingsSet[^\r\n]*-Priority 4') {
        Melde 'ok' "die geplante Aufgabe wird mit normaler Prioritaet (4) eingetragen"
    } else {
        Schlecht "die geplante Aufgabe wird ohne Prioritaet eingetragen — die Vorgabe ist 7 (niedrig)"
    }
}

# ── 9e. Das Protokoll haelt sieben Tage ─────────────────────────────────────
#
# Zwei Rotationen nach Groesse lagen nebeneinander (5 MB und 1 MB), und die
# Sicherung vom Umkodieren blieb fuer immer liegen. Jetzt gilt eine Frist.
# Geprueft wird in einem eigenen Ordner mit festem "Jetzt": Was aelter ist,
# faellt weg — und was juenger ist, bleibt Byte fuer Byte, wie es war.
if (Test-Path $Kern) {
    $fnLog = Hole-Funktion $Kern @('Invoke-LogPflege')
    $kernText9e = Get-Content $Kern -Raw
    if (-not $fnLog) {
        Schlecht "Invoke-LogPflege fehlt — das Protokoll wird nicht nach Zeit gehalten"
    } else {
        $logOrdner = Join-Path ([System.IO.Path]::GetTempPath()) ("um-logprobe-{0}" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $logOrdner -Force | Out-Null
        $jetzt = [datetime]'2026-10-03T12:00:00'
        $pflege = [scriptblock]::Create(
            "`$T = @{ log_gekuerzt = 'GEKUERZT'; log_tage = 'Tage'; log_altdatei = 'ALTDATEI'; log_pflege_fehler = 'PFLEGEFEHLER' }`n" +
            "`$script:Gemeldet = @()`nfunction Write-Log { param(`$m, `$l) `$script:Gemeldet += `"`$l|`$m`" }`n" + $fnLog +
            "`nInvoke-LogPflege -Pfad `$args[0] -Tage 7 -Jetzt `$args[1]`n`$script:Gemeldet -join ' / '")
        $angelegt = @()
        try {
            # Fall A: Altes faellt weg, Junges bleibt.
            $logA = Join-Path $logOrdner 'universal-update-manager.log'
            [System.IO.File]::WriteAllLines($logA, [string[]]@(
                '[2026-09-20 04:00:00] [INFO] uralt',
                '   Fortsetzung der uralten Zeile ohne Zeitstempel',
                '[2026-09-26 11:59:59] [ERROR] eine Sekunde zu alt',
                '[2026-09-26 12:00:00] [INFO] genau sieben Tage',
                '   Fortsetzung, die bleiben muss',
                '[2026-10-03 04:00:00] [INFO] heute, mit Umlaut ü'
            ), (New-Object System.Text.UTF8Encoding $true))
            $alteNeben = @("$logA.ansi-sicherung", "$logA.1", (Join-Path $logOrdner 'universal-update-manager_20260901_040000.log'))
            foreach ($d in $alteNeben) { Set-Content -LiteralPath $d -Value 'alt'; (Get-Item -LiteralPath $d).LastWriteTime = $jetzt.AddDays(-12) }
            $fremd = Join-Path $logOrdner 'anderes-werkzeug.log'
            Set-Content -LiteralPath $fremd -Value 'gehoert nicht dazu'; (Get-Item -LiteralPath $fremd).LastWriteTime = $jetzt.AddDays(-90)
            $angelegt += $logA; $angelegt += $alteNeben; $angelegt += $fremd; $angelegt += "$logA.neu"

            $meldA = & $pflege $logA $jetzt
            $nachA = [System.IO.File]::ReadAllLines($logA, [System.Text.Encoding]::UTF8)
            $sollA = @('[2026-09-26 12:00:00] [INFO] genau sieben Tage', '   Fortsetzung, die bleiben muss', '[2026-10-03 04:00:00] [INFO] heute, mit Umlaut ü')
            if (($nachA -join '|') -eq ($sollA -join '|') -and $meldA -match 'GEKUERZT: 3') {
                Melde 'ok' "Protokoll: Zeilen aelter als 7 Tage fallen weg, samt ihren Fortsetzungszeilen"
            } else { Schlecht "Protokoll: nach der Pflege stehen die falschen Zeilen da: $($nachA -join ' | ') [$meldA]" }
            $nochDa = @($alteNeben | Where-Object { Test-Path -LiteralPath $_ })
            if ($nochDa.Count -eq 0 -and (Test-Path -LiteralPath $fremd)) {
                Melde 'ok' "Protokoll: .ansi-sicherung, .1 und datierte Archive gehen nach 7 Tagen, fremde Dateien bleiben"
            } else { Schlecht "Protokoll: Altdateien bleiben liegen oder Fremdes wurde entfernt (noch da: $($nochDa.Count), fremde Datei da: $(Test-Path -LiteralPath $fremd))" }

            # Fall B: Nichts ist alt — nichts wird angefasst.
            $logB = Join-Path $logOrdner 'frisch.log'
            [System.IO.File]::WriteAllLines($logB, [string[]]@(
                '[2026-09-30 04:00:00] [INFO] drei Tage alt',
                '[2026-10-03 04:00:00] [INFO] heute'
            ), (New-Object System.Text.UTF8Encoding $false))
            Set-Content -LiteralPath "$logB.ansi-sicherung" -Value 'jung'; (Get-Item -LiteralPath "$logB.ansi-sicherung").LastWriteTime = $jetzt.AddDays(-2)
            $angelegt += $logB; $angelegt += "$logB.ansi-sicherung"; $angelegt += "$logB.neu"
            $vorB = [System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($logB))
            $meldB = & $pflege $logB $jetzt
            $nachB = [System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($logB))
            if ($vorB -eq $nachB -and [string]::IsNullOrWhiteSpace($meldB) -and (Test-Path -LiteralPath "$logB.ansi-sicherung")) {
                Melde 'ok' "Protokoll: ist nichts aelter als 7 Tage, bleibt alles unberuehrt (auch eine junge Sicherung)"
            } else { Schlecht "Protokoll: ein frisches Protokoll wurde veraendert oder eine junge Sicherung entfernt [$meldB]" }

            # Fall C: Unter dem Namen der Zwischendatei liegt schon etwas, das
            # keine gewoehnliche Datei ist (hier ein Ordner; ein Link waere
            # derselbe Zweig). Der erhoehte Lauf schreibt dann NICHT hinein,
            # sagt es, und das Protokoll bleibt, wie es war.
            $logC = Join-Path $logOrdner 'belegt.log'
            [System.IO.File]::WriteAllLines($logC, [string[]]@(
                '[2026-09-01 04:00:00] [INFO] alt',
                '[2026-10-03 04:00:00] [INFO] heute'
            ), (New-Object System.Text.UTF8Encoding $true))
            New-Item -ItemType Directory -Path "$logC.neu" -Force | Out-Null
            $angelegt += $logC; $angelegt += "$logC.neu"
            $vorC = [System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($logC))
            $meldC = & $pflege $logC $jetzt
            $nachC = [System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($logC))
            if ($vorC -eq $nachC -and $meldC -match 'WARNING\|PFLEGEFEHLER' -and (Test-Path -LiteralPath "$logC.neu" -PathType Container)) {
                Melde 'ok' "Protokoll: liegt unter dem Namen der Zwischendatei ein Ordner oder Link, wird nichts ueberschrieben und es steht da"
            } else { Schlecht "Protokoll: eine belegte Zwischendatei wird ueberschrieben oder verschwiegen [$meldC]" }
        } catch {
            Schlecht "Protokollpflege liess sich nicht pruefen: $($_.Exception.Message)"
        } finally {
            foreach ($d in $angelegt) { Remove-Item -LiteralPath $d -ErrorAction SilentlyContinue }
            Remove-Item -LiteralPath $logOrdner -ErrorAction SilentlyContinue
        }
    }
    if ($kernText9e -notmatch 'MaxLogSizeMB' -and $kernText9e -notmatch 'function Invoke-LogUmbruch') {
        Melde 'ok' "es gibt nur noch eine Protokollpflege (die beiden Rotationen nach Groesse sind weg)"
    } else {
        Schlecht "eine der alten Rotationen nach Groesse steht noch im Kern — zwei Regeln fuer ein Protokoll"
    }
}

# ── 9b. Protokoll-Ansicht: neueste Laeufe oben ──────────────────────────────
# Die Datei bleibt chronologisch (Leser wie der Tagesmarker des stillen Laufs
# setzen das voraus); angezeigt wird eine Kopie mit umgekehrten LAEUFEN.
# Innerhalb eines Laufs bleibt die Reihenfolge, der Laeufe-Wechsel wird am
# Dreiklang "====", Titel, "====" erkannt.
if (Test-Path $Kern) {
    $fnAnsicht = Hole-Funktion $Kern @('Get-ProtokollNeuestZuerst')
    if (-not $fnAnsicht) {
        Schlecht "Get-ProtokollNeuestZuerst fehlt - das Protokoll laesst sich nicht neueste-zuerst zeigen"
    } else {
        $tr = '[2026-10-08 01:00:00] [INFO] ========================================'
        $eingabe = @('[x] [GUI] [ERROR] vorab', $tr, '[t] [INFO] Start A', $tr, '[t] [INFO] a1', '   Fortsetzung a1', $tr,
                     $tr, '[t] [INFO] Start B', $tr, '[t] [INFO] b1', '[t] [INFO] b2', $tr, '[t] [INFO] [SILENT-DONE] fertig', $tr)
        $ordnung = & ([scriptblock]::Create($fnAnsicht + "`nGet-ProtokollNeuestZuerst -Zeilen `$args[0]")) $eingabe
        $namen = @($ordnung | Where-Object { $_ -match 'Start|a1|b1|vorab|Fortsetzung|SILENT|b2' } | ForEach-Object { ($_ -replace '^\[[^\]]*\] (\[[A-Za-z]+\] )?', '').Trim() })
        $soll = 'Start B|b1|b2|[SILENT-DONE] fertig|Start A|a1|Fortsetzung a1|[ERROR] vorab'
        if (($namen -join '|') -eq $soll -and @($ordnung).Count -eq $eingabe.Count) {
            Melde 'ok' "Protokoll-Ansicht: neueste Laeufe oben, innerhalb eines Laufs in Reihenfolge, nichts geht verloren"
        } else { Schlecht "Protokoll-Ansicht: falsche Reihenfolge: $($namen -join '|')" }
    }
}

# ── 11. Selbst-Update (SELBST-UPDATE.md) ────────────────────────────────────
#
# Alles gegen gespeicherte Antworten und Attrappen: kein Netz, kein echtes
# Setup. Bei AUS (Vorgabe) ist die Probe gruen, wenn das Fenster nichts
# installieren kann, solange der Schalter nicht gesetzt ist.
$SelbstUpdate = Join-Path $Ordner 'selbst-update.ps1'
if (-not (Test-Path $SelbstUpdate)) {
    Schlecht "selbst-update.ps1 fehlt"
} else {
    $f = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($SelbstUpdate, [ref]$null, [ref]$f)
    $kopf = [System.IO.File]::ReadAllBytes($SelbstUpdate) | Select-Object -First 3
    if ($f -and $f.Count -gt 0) { Schlecht "selbst-update.ps1 hat Syntaxfehler: $($f[0].Message)" }
    elseif (-not ($kopf.Count -ge 3 -and $kopf[0] -eq 0xEF -and $kopf[1] -eq 0xBB -and $kopf[2] -eq 0xBF)) { Schlecht "selbst-update.ps1 hat KEIN BOM" }
    else { Melde 'ok' "selbst-update.ps1 laesst sich parsen, mit BOM" }

    $iss = Join-Path $Ordner 'installer\update-manager.iss'
    if ((Test-Path $iss) -and ((Get-Content $iss -Raw) -notmatch 'selbst-update\.ps1')) {
        Schlecht "installer\update-manager.iss nimmt selbst-update.ps1 nicht mit - das Fenster zeigte nach dem Setup keine neue Fassung"
    }

    # Die Funktionen in einem Kindbereich laden (nichts leckt in die Probe).
    $ergebnisse = & {
        . $SelbstUpdate
        $r = New-Object System.Collections.Generic.List[string]
        function Pruefe($ok, $text) { if (-not $ok) { $r.Add($text) } }

        # Versionsvergleich als Zahl, nicht als Text.
        Pruefe (Test-FassungNeuer 'v3.10.0' '3.9.0') '3.10.0 muss neuer sein als 3.9.0'
        Pruefe (-not (Test-FassungNeuer 'v3.2.0' '3.2.0')) 'gleiche Version ist nicht neuer'
        Pruefe (-not (Test-FassungNeuer 'v3.1.9' '3.2.0')) 'aeltere Version ist nicht neuer'
        Pruefe (Test-FassungNeuer 'v3.3.0-rc1' '3.2.0') 'Vorabteil hinter - wird abgeschnitten'
        Pruefe (-not (Test-FassungNeuer 'abc' '3.2.0')) 'Unsinn ist nicht neuer'
        Pruefe (-not (Test-FassungNeuer '' '3.2.0')) 'leeres Tag ist nicht neuer'

        # Adresspruefung: fester Anfang.
        $gut = 'https://github.com/MelucioLabs/update-manager/releases/download/v3.3.0/update-manager-setup.exe'
        Pruefe (Test-SelbstUpdateAdresse $gut) 'die richtige Adresse wird abgelehnt'
        foreach ($schlecht in @(
            'http://github.com/MelucioLabs/update-manager/releases/download/v3.3.0/a.exe',
            'https://github.com/Fremd/update-manager/releases/download/v3.3.0/a.exe',
            'https://github.com.evil.example/MelucioLabs/update-manager/releases/download/v1/a.exe',
            'https://github.com/MelucioLabs/update-manager/releases/download/../../x/a.exe',
            'https://github.com/MelucioLabs/update-manager/releases/download/v1/a.exe@evil.example',
            '', $null)) {
            Pruefe (-not (Test-SelbstUpdateAdresse $schlecht)) "Adresse ohne Pruefung durchgelassen: $schlecht"
        }

        # Pruefsummenliste.
        $h = ('ab' * 32)
        $liste = "$h  update-manager-setup.exe`r`n" + ('cd' * 32) + "  update-manager.sh`r`n"
        Pruefe ((Lies-Pruefsumme $liste 'update-manager-setup.exe') -eq $h) 'Pruefsumme nicht gefunden'
        Pruefe ($null -eq (Lies-Pruefsumme $liste 'andere.exe')) 'Pruefsumme fuer fremden Namen geliefert'
        Pruefe ($null -eq (Lies-Pruefsumme 'kaputt' 'x.exe')) 'kaputte Liste liefert eine Summe'

        # Waehle-Fassung gegen gespeicherte Antworten.
        function Antwort($tag, $draft, $pre, $setupUrl, $name, $veroeffentlicht = '2026-12-01T12:00:00Z') {
            $json = @{
                tag_name = $tag; draft = $draft; prerelease = $pre; published_at = $veroeffentlicht
                html_url = "https://github.com/MelucioLabs/update-manager/releases/tag/$tag"
                assets = @(
                    @{ name = $name; browser_download_url = $setupUrl },
                    @{ name = 'SHA256SUMS.txt'; browser_download_url = 'https://github.com/MelucioLabs/update-manager/releases/download/v3.3.0/SHA256SUMS.txt' }
                )
            } | ConvertTo-Json -Depth 5
            $json | ConvertFrom-Json
        }
        $n = 'update-manager-setup.exe'
        $a1 = Waehle-Fassung (Antwort 'v3.3.0' $false $false $gut $n)
        Pruefe ($a1 -and $a1.SetupName -eq $n -and $a1.Version -eq [version]'3.3.0') 'gueltige Antwort wird nicht erkannt'
        $sollDatum = [datetime]::Parse('2026-12-01T12:00:00Z', [Globalization.CultureInfo]::InvariantCulture,
                                      [Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime()
        Pruefe ($a1 -and $a1.Datum -eq $sollDatum) 'Release-Datum (published_at) kommt nicht mit in die Fassung'
        Pruefe ($null -eq (Waehle-Fassung (Antwort 'v3.3.0' $true $false $gut $n))) 'Entwurf wird angeboten'
        Pruefe ($null -eq (Waehle-Fassung (Antwort 'v3.3.0' $false $true $gut $n))) 'Vorabfassung wird angeboten'
        Pruefe ($null -eq (Waehle-Fassung (Antwort 'v3.3.0' $false $false 'https://evil.example/a.exe' $n))) 'fremde Adresse wird angeboten'
        Pruefe ($null -eq (Waehle-Fassung (Antwort 'v3.3.0' $false $false $gut 'anderer-name.exe'))) 'Setup mit falschem Namen wird angeboten'
        Pruefe ($null -eq (Waehle-Fassung $null)) 'keine Antwort ergibt etwas'
        # Downgrade-Mischung: hohes Tag, Dateien eines alten Releases. Der
        # Dateiname ist jetzt fest, der Tag in der Adresse muss nonetheless passen.
        $alt310 = 'https://github.com/MelucioLabs/update-manager/releases/download/v3.1.0/update-manager-setup.exe'
        Pruefe ($null -eq (Waehle-Fassung (Antwort 'v3.3.0' $false $false $alt310 $n))) 'Setup eines anderen Release-Tags wird angeboten'
        $kaputt = [pscustomobject]@{ fassung = 'nur ein Text' }
        Pruefe ($null -eq (Lies-GemerkteFassung $kaputt)) 'unvollstaendige gemerkte Fassung wirft oder wird geglaubt'
        Pruefe ($null -eq (Lies-GemerkteFassung ([pscustomobject]@{ fassung = [pscustomobject]@{ tag = 'v9.9.9' } }))) 'gemerkte Fassung ohne Felder wird geglaubt'

        # Zustand: Abfrage-Drossel gegen Haemmern (Leiti-Auftrag 13.12.2026),
        # gemerkte Fassung wird neu geprueft.
        $jetzt = [datetime]::UtcNow
        Pruefe (-not (Test-SelbstUpdateDrossel $null)) 'ohne Zustand gilt als gedrosselt'
        Pruefe (Test-SelbstUpdateDrossel ([pscustomobject]@{ geprueft = $jetzt.AddMinutes(-3).ToString('o') }) -Jetzt $jetzt) 'vor 3 Minuten gefragt wird nicht als gedrosselt erkannt'
        Pruefe (-not (Test-SelbstUpdateDrossel ([pscustomobject]@{ geprueft = $jetzt.AddMinutes(-7).ToString('o') }) -Jetzt $jetzt)) 'vor 7 Minuten gefragt bleibt gedrosselt'
        Pruefe (Test-SelbstUpdateDrossel ([pscustomobject]@{ geprueft = $jetzt.AddMinutes(-25).ToString('o') }) -Minuten 30 -Jetzt $jetzt) 'eigener Mindestabstand (30 Minuten) wird ignoriert'
        Pruefe (-not (Test-SelbstUpdateDrossel ([pscustomobject]@{ geprueft = $jetzt.AddHours(5).ToString('o') }) -Jetzt $jetzt)) 'Zeitpunkt in der Zukunft wird geglaubt'
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ("um-probe-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tmp | Out-Null
        try {
            $zp = Join-Path $tmp 'selbst-update.json'
            Schreibe-SelbstUpdateZustand $zp $a1 ''
            $g = Lies-GemerkteFassung (Lies-SelbstUpdateZustand $zp)
            Pruefe ($g -and $g.Tag -eq 'v3.3.0' -and $g.SetupUrl -eq $gut) 'gemerkte Fassung kommt nicht heil zurueck'
            Pruefe ($g -and $g.Datum -eq $sollDatum) 'gemerktes Release-Datum kommt nicht heil zurueck'
            # Toast-Marker (einmaliger Start-Hinweis): ein normaler
            # Schreibvorgang ohne Gemeldet-Angabe vergisst ihn nicht.
            Schreibe-SelbstUpdateZustand $zp $a1 '' 'v3.3.0'
            Schreibe-SelbstUpdateZustand $zp $null ''
            Pruefe ("$((Lies-SelbstUpdateZustand $zp).gemeldet)" -eq 'v3.3.0') 'Toast-Marker geht beim normalen Schreiben verloren'
            Schreibe-SelbstUpdateZustand $zp $null '' 'v9.9.9'
            Pruefe ("$((Lies-SelbstUpdateZustand $zp).gemeldet)" -eq 'v9.9.9') 'Toast-Marker laesst sich nicht neu setzen'
            $text = Get-Content $zp -Raw
            Set-Content -LiteralPath $zp -Value ($text -replace 'github\.com/MelucioLabs', 'evil.example/MelucioLabs') -Encoding UTF8
            Pruefe ($null -eq (Lies-GemerkteFassung (Lies-SelbstUpdateZustand $zp))) 'veraenderte gemerkte Adresse wird geglaubt'

            # Schalter: Vorgabe aus dem Repo und Ueberschreiben.
            $s0 = Lies-SelbstUpdateSchalter $tmp
            Pruefe ($s0.Pruefen -eq $true -and $s0.Installieren -eq $false) 'ohne Konfiguration muss Pruefen an und Installieren AUS sein'
            Set-Content -LiteralPath (Join-Path $tmp 'update-config.local.json') -Value '{"selbstUpdate":{"installieren":true}}' -Encoding UTF8
            Pruefe ((Lies-SelbstUpdateSchalter $tmp).Installieren -eq $true) 'eigener Schalter installieren=true greift nicht'
            Set-Content -LiteralPath (Join-Path $tmp 'update-config.local.json') -Value '{kaputt' -Encoding UTF8
            Pruefe ((Lies-SelbstUpdateSchalter $tmp).Installieren -eq $false) 'kaputte Konfiguration muss bei AUS bleiben'

            # Installieren gegen eine Attrappe (whoami.exe als "Setup").
            $echt = Join-Path $env:SystemRoot 'System32\whoami.exe'
            if (Test-Path $echt) {
                $fake = Join-Path $tmp 'Setup.exe'
                Copy-Item $echt $fake
                $summe = (Get-FileHash -LiteralPath $fake -Algorithm SHA256).Hash.ToLower()
                $x = Installiere-Setup -Pfad $fake -ErwarteteSumme ('0' * 64) -UnsigniertErlaubt -Argumente @('/?')
                Pruefe (-not $x.Gestartet) 'falsche Pruefsumme darf nichts starten'
                $x = Installiere-Setup -Pfad $fake -ErwarteteSumme 'zzz' -UnsigniertErlaubt -Argumente @('/?')
                Pruefe (-not $x.Gestartet) 'ungueltige Pruefsumme darf nichts starten'
                $x = Installiere-Setup -Pfad $fake -ErwarteteSumme $summe -Argumente @('/?')
                Pruefe (-not $x.Gestartet) 'unsigniertes Setup ohne Bestaetigung darf nichts starten'
                $x = Installiere-Setup -Pfad $fake -ErwarteteSumme $summe -UnsigniertErlaubt -Argumente @('/?')
                Pruefe ($x.Gestartet -and $x.ExitCode -eq 0) "bestaetigtes Setup mit richtiger Summe wird nicht gestartet: $($x.Meldung)"
                # Sobald ein Aussteller hinterlegt ist, hilft die Bestaetigung nicht mehr.
                $script:SU_SignaturAussteller = 'MelucioLabs'
                $x = Installiere-Setup -Pfad $fake -ErwarteteSumme $summe -UnsigniertErlaubt -Argumente @('/?')
                Pruefe (-not $x.Gestartet) 'mit hinterlegtem Aussteller darf ein unsigniertes Setup nie starten'
                $script:SU_SignaturAussteller = ''
            }
        } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
        , $r
    }
    $liste = @($ergebnisse | ForEach-Object { $_ })
    if ($liste.Count -eq 0) { Melde 'ok' "Selbst-Update: Versionsvergleich, Adresspruefung, Antwortauswahl (mit Release-Datum), Abfrage-Drossel, Toast-Marker, Schalter (Vorgabe AUS) und Setup-Pruefung bestehen" }
    else { foreach ($l in $liste) { Schlecht "Selbst-Update: $l" } }

    # Die Vorgabe im Repo: Installieren AUS, solange nicht signiert.
    try {
        $vorgabe = (Get-Content $Konfig -Raw | ConvertFrom-Json).selbstUpdate
        if ($vorgabe -and $vorgabe.installieren -eq $false) { Melde 'ok' "update-config.json: selbstUpdate.installieren steht auf false (Vorgabe AUS)" }
        else { Schlecht "update-config.json: selbstUpdate.installieren muss false sein, bis das Setup signiert ist" }
    } catch { Schlecht "update-config.json: selbstUpdate nicht lesbar" }
}

# ── 12. Protokoll-Ansicht und Ergebniskarte (protokoll-ansicht.ps1) ─────────
#
# Die Datei universal-update-manager.log bleibt chronologischer Text; die
# Ansicht im Fenster ordnet nur um. Geprueft wird mit Text, nicht mit einer
# echten Protokolldatei.
$Ansicht = Join-Path $Ordner 'protokoll-ansicht.ps1'
if (-not (Test-Path $Ansicht)) {
    Schlecht "protokoll-ansicht.ps1 fehlt"
} else {
    $f = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($Ansicht, [ref]$null, [ref]$f)
    $kopf = [System.IO.File]::ReadAllBytes($Ansicht) | Select-Object -First 3
    if ($f -and $f.Count -gt 0) { Schlecht "protokoll-ansicht.ps1 hat Syntaxfehler: $($f[0].Message)" }
    elseif (-not ($kopf.Count -ge 3 -and $kopf[0] -eq 0xEF -and $kopf[1] -eq 0xBB -and $kopf[2] -eq 0xBF)) { Schlecht "protokoll-ansicht.ps1 hat KEIN BOM" }
    else { Melde 'ok' "protokoll-ansicht.ps1 laesst sich parsen, mit BOM" }

    $iss2 = Join-Path $Ordner 'installer\update-manager.iss'
    if ((Test-Path $iss2) -and ((Get-Content $iss2 -Raw) -notmatch 'protokoll-ansicht\.ps1')) {
        Schlecht "installer\update-manager.iss nimmt protokoll-ansicht.ps1 nicht mit - das Protokoll bliebe nach dem Setup unformatiert"
    }

    $ergebnisse2 = & {
        . $Ansicht
        $r = New-Object System.Collections.Generic.List[string]
        function Pruefe($ok, $text) { if (-not $ok) { $r.Add($text) } }

        $zeilen = @(
            '[2026-10-07 04:00:01] [INFO] ========================================',
            '[2026-10-07 04:00:01] [INFO] Silent Mode gestartet',
            '[2026-10-07 04:00:02] [ERROR] Winget Zeit ueberschritten',
            '   Fortsetzung der Fehlerzeile',
            '[2026-10-07 04:05:00] [INFO] [SILENT-FAILED] Lauf nicht beendet',
            '[2026-10-08 04:00:01] [INFO] ========================================',
            '[2026-10-08 04:00:01] [INFO] Silent Mode gestartet',
            '[2026-10-08 04:01:00] [WARNING] Rest offen: D',
            '[2026-10-08 04:02:00] [SUCCESS] Aktualisiert: A, B (2 Updates)',
            '[2026-10-08 04:02:30] [SUCCESS] Aktualisiert: C (1 Updates)',
            '[2026-10-08 04:03:00] [GUI] [ERROR] Fenster meldet etwas',
            '[2026-10-08 04:03:10] [INFO] [SILENT-DONE] Silent Mode beendet',
            ''
        )
        $e = ConvertTo-ProtokollEintraege $zeilen
        Pruefe (@($e).Count -eq 9) "Eintraege: $(@($e).Count) statt 9 (Trenner und Leerzeilen fallen weg, Fortsetzung haengt an)"
        Pruefe ($e[1].Text -like "*Zeit ueberschritten*Fortsetzung der Fehlerzeile*") 'Fortsetzungszeile haengt nicht an der Zeile davor'
        $gui = @($e | Where-Object { $_.Text -like 'Fenster meldet*' })[0]
        Pruefe ($gui -and $gui.Stufe -eq 'ERROR') '[GUI] [ERROR]: die Stufe wird nicht erkannt'
        $done = @($e | Where-Object { $_.Text -like '*SILENT-DONE*' })[0]
        Pruefe ($done -and $done.Stufe -eq 'INFO') '[INFO] [SILENT-DONE]: Marke geht verloren'

        $tage = Gruppiere-ProtokollTage $e
        Pruefe (@($tage).Count -eq 2 -and $tage[0].Datum -eq '2026-10-08') 'neuester Tag steht nicht oben'
        Pruefe ($tage[0].Eintraege[0].Zeit -eq '04:00' -and $tage[0].Eintraege[-1].Zeit -eq '04:03') 'Zeilen eines Tages nicht in zeitlicher Reihenfolge'
        $nurF = Gruppiere-ProtokollTage $e -NurFehler
        $anzF = (@($nurF | ForEach-Object { $_.Eintraege }) | Measure-Object).Count
        Pruefe ($anzF -eq 2) "Filter Fehler liefert $anzF statt 2"
        $z = Get-ProtokollZaehler $e
        Pruefe ($z.Fehler -eq 2 -and $z.Warnungen -eq 1) "Zaehler: $($z.Fehler) Fehler, $($z.Warnungen) Warnungen"

        # Kein Get-LaufAnzahl mehr: Mit dem Chip-49-Umbau (Kacheln sind
        # Beschriftung) ist der Laufzaehler aus dem Fenster und die Funktion
        # aus protokoll-ansicht.ps1 entfernt.
        $heute = [datetime]'2026-10-08 12:00'
        Pruefe ((Get-TagesKopf '2026-10-08' $heute -SprachTabelle $T) -eq 'Heute, 8. Oktober 2026') "Tageskopf heute: $(Get-TagesKopf '2026-10-08' $heute -SprachTabelle $T)"
        Pruefe ((Get-TagesKopf '2026-10-07' $heute -SprachTabelle $T) -eq 'Gestern, 7. Oktober 2026') 'Tageskopf gestern'
        Pruefe ((Get-TagesKopf '2026-10-05' $heute -SprachTabelle $T) -like 'Montag, 5. Oktober 2026') "Tageskopf Wochentag: $(Get-TagesKopf '2026-10-05' $heute -SprachTabelle $T)"

        # Ergebniskarte: die Faelle aus dem Entwurf.
        $lauf = Get-LetzterLauf $e
        $k = Bilde-ErgebnisKarte $lauf -SprachTabelle $T
        Pruefe ($lauf.Anzahl -eq 3 -and $lauf.Fehler -eq 1) "Letzter Lauf: $($lauf.Anzahl) Updates, $($lauf.Fehler) Fehler (erwartet 3 und 1)"
        Pruefe ($k.Ton -eq 'warn' -and $k.Zahl -eq '3') "3 Updates mit Fehler muss gelb sein, ist $($k.Ton)"
        $k = Bilde-ErgebnisKarte @{ Gefunden = $true; Gescheitert = $false; Fehler = 0; Anzahl = 5 } -SprachTabelle $T
        Pruefe ($k.Ton -eq 'gut' -and $k.Satz -eq 'Es gab 5 Updates, alle erfolgreich installiert.') "5 Updates ohne Fehler: $($k.Satz)"
        $k = Bilde-ErgebnisKarte @{ Gefunden = $true; Gescheitert = $false; Fehler = 0; Anzahl = 1 } -SprachTabelle $T
        Pruefe ($k.Satz -eq 'Es gab 1 Update, erfolgreich installiert.') "1 Update: $($k.Satz)"
        $k = Bilde-ErgebnisKarte @{ Gefunden = $true; Gescheitert = $true; Fehler = 2; Anzahl = 0 } -SprachTabelle $T
        Pruefe ($k.Ton -eq 'schlecht') 'gescheiterter Lauf muss rot sein'
        $k = Bilde-ErgebnisKarte @{ Gefunden = $true; Gescheitert = $false; Fehler = 0; Anzahl = 0 } -SprachTabelle $T
        Pruefe ($k.Ton -eq 'neutral' -and $k.Satz -like 'Alles aktuell*') 'nichts zu tun muss grau und "Alles aktuell" sein'
        $k = Bilde-ErgebnisKarte @{ Gefunden = $false; Gescheitert = $false; Fehler = 0; Anzahl = 0 } -SprachTabelle $T
        Pruefe ($k.Ton -eq 'neutral') 'ohne Lauf im Protokoll muss die Karte grau sein'
        # Englisch (Davids Befund 25.11.2026): die Ergebniskarte durfte im
        # englischen Fenster keinen deutschen Satz mehr zeigen.
        $T4bEn = Get-GuiSprachTabelle -Code 'en'
        $k = Bilde-ErgebnisKarte @{ Gefunden = $true; Gescheitert = $false; Fehler = 0; Anzahl = 0 } -SprachTabelle $T4bEn
        Pruefe ($k.Satz -eq $T4bEn['ergeb_alles_aktuell']) "Ergebniskarte auf Englisch zeigt deutschen Wortlaut: $($k.Satz)"
        Pruefe ((Get-LetzterLauf (ConvertTo-ProtokollEintraege @('[2026-10-08 04:00:01] [INFO] nichts'))).Gefunden -eq $false) 'Lauf ohne Marke wird als letzter Lauf gelesen'
        , $r
    }
    $liste2 = @($ergebnisse2 | ForEach-Object { $_ })
    if ($liste2.Count -eq 0) { Melde 'ok' "Protokoll-Ansicht: Eintraege, Tage neueste zuerst, Fehlerfilter, Tageskopf und Ergebniskarte (gruen, gelb, rot, grau) stimmen" }
    else { foreach ($l in $liste2) { Schlecht "Protokoll-Ansicht: $l" } }
}

# ── 13. Kurzprotokoll und BIOS-Stand (protokoll-kurz.ps1, bios-stand.ps1) ──
#
# Beide Dateien werden vom Kern per Punkt-Aufruf geladen; fehlt eine, startet
# der Kern nicht. BIOS wird nur GELESEN: Die Probe prueft deshalb auch, dass in
# bios-stand.ps1 kein Aufruf steht, der etwas einspielt oder laedt.
foreach ($datei in 'protokoll-kurz.ps1', 'bios-stand.ps1') {
    $pfad13 = Join-Path $Ordner $datei
    if (-not (Test-Path $pfad13)) { Schlecht "$datei fehlt"; continue }
    $f = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($pfad13, [ref]$null, [ref]$f)
    $kopf = [System.IO.File]::ReadAllBytes($pfad13) | Select-Object -First 3
    if ($f -and $f.Count -gt 0) { Schlecht "$datei hat Syntaxfehler: $($f[0].Message)" }
    elseif (-not ($kopf.Count -ge 3 -and $kopf[0] -eq 0xEF -and $kopf[1] -eq 0xBB -and $kopf[2] -eq 0xBF)) { Schlecht "$datei hat KEIN BOM" }
    else { Melde 'ok' "$datei laesst sich parsen, mit BOM" }
    $iss13 = Join-Path $Ordner 'installer\update-manager.iss'
    if ((Test-Path $iss13) -and ((Get-Content $iss13 -Raw) -notmatch [regex]::Escape($datei))) {
        Schlecht "installer\update-manager.iss nimmt $datei nicht mit - der Manager startete nach dem Setup nicht"
    }
}
$kern13 = Get-Content (Join-Path $Ordner 'universal-update-manager.ps1') -Raw
if ($kern13 -notmatch "'bios'") { Schlecht "universal-update-manager.ps1: Auftrag 'bios' fehlt" }
$bios13 = Get-Content (Join-Path $Ordner 'bios-stand.ps1') -Raw
if ($bios13 -match '(?i)Start-Process|winuptp|Invoke-WebRequest[^\r\n]*-OutFile|Install-|msiexec|Start-BitsTransfer') {
    Schlecht "bios-stand.ps1 enthaelt einen Aufruf, der etwas starten oder laden koennte: BIOS wird nur gemessen"
}

$ergebnisse13 = & {
    function Write-Log { param($Message, $Level = 'INFO') }
    . (Join-Path $Ordner 'protokoll-kurz.ps1')
    . (Join-Path $Ordner 'bios-stand.ps1')
    $r = New-Object System.Collections.Generic.List[string]
    function Pruefe($ok, $text) { if (-not $ok) { $r.Add($text) } }

    # BIOS-Versionen vergleichen (Lenovo-Schreibweise aus Win32_BIOS).
    Pruefe ((ConvertTo-BiosZahl 'R2JET48W(1.25 )') -eq [version]'1.25') 'ConvertTo-BiosZahl liest R2JET48W(1.25 ) nicht'
    Pruefe ((ConvertTo-BiosZahl '1.9') -lt (ConvertTo-BiosZahl '1.25')) 'Version 1.9 muss kleiner sein als 1.25 (Zahlen, nicht Text)'
    Pruefe ($null -eq (ConvertTo-BiosZahl 'F.1b')) 'unlesbare Version muss $null geben'

    # Hardware-Stand: Schwelle aus der Konfiguration, nicht aus dem Code.
    $hk = (Get-Content (Join-Path $Ordner 'update-config.json') -Raw | ConvertFrom-Json).hardwareStand
    Pruefe ($null -ne $hk) 'update-config.json hat keinen Abschnitt hardwareStand'
    $cpu13 = '13th Gen Intel(R) Core(TM) i7-13700F'
    $t = Test-MicrocodeSchwelle -Cpu $cpu13 -Anbieter 'GenuineIntel' -Microcode 0x12B -Regeln $hk.microcode
    Pruefe ($t -and $t.Unterschritten -and $t.Minimum -eq 0x12F) '0x12B muss bei i7-13700F unter 0x12F liegen'
    $t = Test-MicrocodeSchwelle -Cpu $cpu13 -Anbieter 'GenuineIntel' -Microcode 0x12F -Regeln $hk.microcode
    Pruefe ($t -and -not $t.Unterschritten) '0x12F darf nicht unterschreiten (Gleichstand ist in Ordnung)'
    Pruefe ($null -eq (Test-MicrocodeSchwelle -Cpu 'Intel(R) Core(TM) Ultra 5 125U' -Anbieter 'GenuineIntel' -Microcode 0x28 -Regeln $hk.microcode)) 'Core Ultra darf keine 13./14.-Gen-Schwelle bekommen'
    Pruefe ($null -eq (Test-MicrocodeSchwelle -Cpu '13th Gen Intel(R) Core(TM) i9-13980HX' -Anbieter 'GenuineIntel' -Microcode 0x10 -Regeln $hk.microcode)) 'Mobil-CPU (HX) darf keine Desktop-Schwelle bekommen'
    Pruefe ($null -eq (Test-MicrocodeSchwelle -Cpu 'AMD Ryzen 7 7700' -Anbieter 'AuthenticAMD' -Microcode 0x12B -Regeln $hk.microcode)) 'AMD darf nie gegen Intel-Schwellen laufen'
    Pruefe ((ConvertTo-MicrocodeZahl '0x12F') -eq 303) 'ConvertTo-MicrocodeZahl 0x12F'
    Pruefe ((Get-BiosAlterMonate -Datum '2024-10-28' -Heute ([datetime]'2026-10-29')) -eq 24) 'BIOS-Alter 28.10.2024 bis 29.10.2026 sind 24 Monate'
    Pruefe ((Get-BiosAlterMonate -Datum '2025-10-30' -Heute ([datetime]'2026-10-29')) -eq 11) 'BIOS-Alter: angebrochener Monat zaehlt nicht'
    Pruefe ($null -eq (Get-BiosAlterMonate -Datum 'unlesbar')) 'unlesbares BIOS-Datum gibt $null'
    $msi = [pscustomobject]@{ Hersteller = 'Micro-Star International Co., Ltd.'; Mainboard = 'Micro-Star International Co., Ltd. PRO H610M-G (MS-7D46)'; Produkt = 'PRO H610M-G (MS-7D46)'; BiosDatum = '2024-10-28' }
    $hb = Get-HardwareBericht -Geraet $msi -Cpu ([pscustomobject]@{ Cpu = $cpu13; Anbieter = 'GenuineIntel'; Microcode = [uint32]0x12B }) -Konfig $hk -Heute ([datetime]'2026-10-29')
    Pruefe ($hb.Warnungen.Count -eq 2) "MSI-Beispiel: erwartet 2 Warnungen (Microcode, BIOS-Alter), gefunden $($hb.Warnungen.Count)"
    Pruefe ($hb.Link -eq 'https://www.msi.com/Motherboard/PRO-H610M-G/support') "MSI-Link: $($hb.Link)"
    $hb = Get-HardwareBericht -Geraet $msi -Cpu ([pscustomobject]@{ Cpu = $cpu13; Anbieter = 'GenuineIntel'; Microcode = [uint32]0x12F }) -Konfig $hk -Heute ([datetime]'2025-03-01')
    Pruefe ($hb.Warnungen.Count -eq 0) 'aktueller Microcode und junges BIOS duerfen keine Warnung geben'
    $hb = Get-HardwareBericht -Geraet $msi -Cpu ([pscustomobject]@{ Cpu = $cpu13; Anbieter = 'GenuineIntel'; Microcode = [uint32]0x12B }) -Konfig $null
    Pruefe ($hb.Warnungen.Count -eq 0 -and $hb.Zeile -match 'nichts bewertet') 'ohne Konfiguration darf nichts bewertet werden'

    # Rauschfilter: Routine raus, Warnungen und Fehler NIE.
    Pruefe (Test-ProtokollRauschen 'Internetverbindung OK' 'SUCCESS') 'Routinezeile wird nicht herausgefiltert'
    Pruefe (-not (Test-ProtokollRauschen 'Internetverbindung OK' 'ERROR')) 'ein Fehler darf nie gefiltert werden'
    Pruefe (-not (Test-ProtokollRauschen 'Winget: nicht aktualisiert' 'WARNING')) 'eine Warnung darf nie gefiltert werden'
    Pruefe (-not (Test-ProtokollRauschen 'Aktualisiert: A (1 Updates)' 'SUCCESS')) 'Aktualisiert-Zeile darf nicht gefiltert werden'
    $Global:ProtokollAusfuehrlich = $true
    Pruefe (-not (Test-ProtokollRauschen 'Internetverbindung OK' 'SUCCESS')) 'ausfuehrlich=true muss alles durchlassen'
    $Global:ProtokollAusfuehrlich = $false

    # Uebersicht
    $z = @(
        [pscustomobject]@{ Level = 'SUCCESS'; Text = 'Aktualisiert: A, B (2 Updates)'; Quelle = 'Winget' },
        [pscustomobject]@{ Level = 'WARNING'; Text = 'Winget: nicht aktualisiert, bleibt offen: C'; Quelle = 'Winget' },
        [pscustomobject]@{ Level = 'SUCCESS'; Text = 'Keine Updates verfuegbar'; Quelle = 'Chocolatey' },
        [pscustomobject]@{ Level = 'ERROR'; Text = 'Windows Update antwortet nicht'; Quelle = 'Windows' },
        [pscustomobject]@{ Level = 'WARNING'; Text = 'Neustart erforderlich fuer KB1'; Quelle = 'Windows' }
    )
    $t = @(Get-LaufUebersicht -Zeilen $z)
    Pruefe ($t.Count -eq 3) "Uebersicht: $($t.Count) Zeilen statt 3"
    Pruefe ($t[0].Quelle -eq 'Winget' -and $t[0].Status -eq 'WARNUNG' -and $t[0].Hinweis -like '2 aktualisiert*') "Winget-Zeile: $($t[0].Status) / $($t[0].Hinweis)"
    Pruefe ($t[1].Status -eq 'OK') 'Chocolatey ohne Fund muss OK sein'
    Pruefe ($t[2].Status -eq 'FEHLER' -and $t[2].Neustart) 'Windows: Fehler und Neustart muessen erkannt werden'
    Pruefe (@(Get-LaufUebersicht -Zeilen @()).Count -eq 0) 'leerer Lauf muss eine leere Uebersicht geben'
    , $r
}
$liste13 = @($ergebnisse13 | ForEach-Object { $_ })
if ($liste13.Count -eq 0) { Melde 'ok' "Kurzprotokoll und BIOS: Versionsvergleich, Rauschfilter (Warnung/Fehler nie), Uebersicht mit Neustart" }
else { foreach ($l in $liste13) { Schlecht "Kurzprotokoll/BIOS: $l" } }

# ── 14. Setup-Name und eigenes Symbol (Wunsch 40b) ──────────────────────────
#
# Die Setup-Datei heisst ueberall gleich: update-manager-setup.exe, ohne
# Versionszusatz. Weicht EINE Stelle ab, findet das Selbst-Update oder die
# Download-Seite die Datei nicht. Deshalb hier die ganze Kette gegenlesen.
$selbstText14 = if (Test-Path $SelbstUpdate) { Get-Content $SelbstUpdate -Raw } else { '' }
$issText14 = ''
$issPfad14 = Join-Path $Ordner 'installer\update-manager.iss'
if (Test-Path $issPfad14) { $issText14 = Get-Content $issPfad14 -Raw }

# Keine Fundstelle des alten Namens mehr, Nirgends (auszer in dieser Zeile).
$spuren = @(Get-ChildItem $Ordner -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -notmatch '\\assets\\|probe\.ps1$' } |
    Where-Object { (Get-Content $_.FullName -Raw -ErrorAction SilentlyContinue) -match 'MelucioLabs-Update-Manager-Setup' })
if ($spuren.Count -eq 0) {
    Melde 'ok' "der alte Setup-Name MelucioLabs-Update-Manager-Setup steht nirgends mehr"
} else { Schlecht "alter Setup-Name steht noch in: $(($spuren | ForEach-Object { $_.Name }) -join ', ')" }

# Der feste Name steht in der Kette: Kern, Installer, Bau, Download-Seite.
if ($selbstText14 -match "\`$script:SU_SetupName\s*=\s*'update-manager-setup\.exe'") {
    Melde 'ok' "selbst-update.ps1: fester Setup-Name update-manager-setup.exe"
} else { Schlecht "selbst-update.ps1 traegt nicht den festen Namen update-manager-setup.exe" }
if ($issText14 -match 'OutputBaseFilename=update-manager-setup\r?\n' -and
    $issText14 -notmatch 'OutputBaseFilename=update-manager-setup\.exe') {
    # Ohne Endung: Inno haengt .exe selbst an, eine Endung im Wert ergaebe
    # update-manager-setup.exe.exe (Leak des Release-Baus v3.3.1, 25.11.2026).
    Melde 'ok' "installer: OutputBaseFilename=update-manager-setup (Inno haengt .exe an)"
} else { Schlecht "installer: OutputBaseFilename traegt nicht den festen Namen update-manager-setup (ohne .exe-Endung)" }
$seite14 = Join-Path $Ordner '..\..\apps\meluciolabs\update.html'
if (Test-Path $seite14) {
    $seiteText = Get-Content $seite14 -Raw
    if ($seiteText -match 'releases/latest/download/update-manager-setup\.exe' -and
        $seiteText -match 'Get-FileHash \.\\update-manager-setup\.exe') {
        Melde 'ok' "Download-Seite: Knopf und Pruefsummen-Befehl nennen update-manager-setup.exe"
    } else { Schlecht "Download-Seite: Download-Adresse oder Pruefsummen-Befehl nennt den falschen Namen" }
} else {
    Melde 'ok' "Download-Seite nicht im selben Baum (oeffentliches Repo): dort von Hand abgleichen"
}

# Fenster-Icon gesetzt: das Fenster nimmt die .ico aus dem Installationsordner,
# das Setup kopiert sie mit, die Datei liegt im Repo.
$guiText14 = Get-Content $Gui -Raw
if ($guiText14 -match '\$fenster\.Icon\s*=\s*\[System\.Windows\.Media\.Imaging\.BitmapFrame\]::Create' -and
    $guiText14 -match "logo\.ico") {
    Melde 'ok' "Fenster-Icon gesetzt: das Fenster laedt logo.ico aus dem Installationsordner"
} else { Schlecht "Fenster-Icon gesetzt: das Fenster setzt kein eigenes Icon" }
if ($guiText14 -match 'if \(Test-Path -LiteralPath \$iconDatei\)') {
    Melde 'ok' "Fenster-Icon mit Waechter: fehlt die Datei, bleibt das Ersatzsymbol, nichts wirft"
} else { Schlecht "Fenster-Icon ungeschuetzt: ein fehlendes Icon darf das Fenster nicht verhindern" }
if ($issText14 -match 'SetupIconFile=' -and $issText14 -match 'DestName: "logo\.ico"') {
    Melde 'ok' "installer: SetupIconFile gesetzt, icon.ico wandert als logo.ico in den Installationsordner"
} else { Schlecht "installer: Setup-Icon oder die mitkopierte logo.ico fehlen" }
$svgPfad14 = Join-Path $Ordner 'assets\logo.svg'
$icoPfad14 = Join-Path $Ordner 'assets\icon.ico'
if ((Test-Path $svgPfad14) -and (Test-Path $icoPfad14)) {
    # Das ico als Datei lesen: die Kopfbytes *00 00 01 00* kennzeichnen .ico,
    # die Groessenliste folgt im Verzeichnis-Eintrag.
    $icoKopf = [System.IO.File]::ReadAllBytes($icoPfad14) | Select-Object -First 4
    if ($icoKopf[0] -eq 0 -and $icoKopf[1] -eq 0 -and $icoKopf[2] -eq 1 -and $icoKopf[3] -eq 0) {
        Melde 'ok' "eigenes Symbol liegt vor: assets\logo.svg als Quelle, assets\icon.ico mit allen Groessen"
    } else { Schlecht "assets\icon.ico ist keine ICO-Datei (Kopfbyte falsch)" }
} else { Schlecht "eigenes Symbol fehlt: assets\logo.svg oder assets\icon.ico nicht gefunden" }

# ── 10. Konfiguration ───────────────────────────────────────────────────────
if (-not (Test-Path $Konfig)) {
    Schlecht "update-config.json fehlt"
} else {
    try {
        $k = Get-Content $Konfig -Raw | ConvertFrom-Json
        $noetig = @('updateSources')
        $fehlt = $noetig | Where-Object { -not ($k.PSObject.Properties.Name -contains $_) }
        if ($fehlt) { Schlecht "update-config.json fehlt der Abschnitt: $($fehlt -join ', ')" }
        else { Melde 'ok' "update-config.json ist lesbar und vollstaendig" }
    } catch {
        Schlecht "update-config.json laesst sich nicht lesen: $($_.Exception.Message)"
    }
}

# ── 14. Einstellungen: Regler, Speicher-Roundtrip, Statuszeile ──────────────
# Davids Auftrag (25.11.2026): die Regler der Oberflaeche muessen gesetzte
# Werte behalten (Vorgaben im Seed, eigene Werte in der lokalen Datei) und
# die Statuszeile der Selbst-Update-Pruefung muss in beiden Sprachen dasselbe
# sagen. Alles gegen Temp-Ordner, nichts an der echten Konfiguration. Das
# Modul ist rein (nur Definitionen) und darf direkt hier geladen werden.
if (Test-Path $Sprach) {
    . $Sprach

    if (Test-Path $Konfig) {
        # (a) Seed-Defaults: Deutsch, Pruefung als Schaltwert, alle Quellen
        #     erfasst, und installieren bleibt AUS (CODE-SIGNING-POLICY.md).
        try {
            $seed14 = Get-Content $Konfig -Raw | ConvertFrom-Json
            $sprache14 = $seed14.PSObject.Properties['gui']
            if ($sprache14 -and $sprache14.Value -and "$($sprache14.Value.sprache)" -eq 'de') {
                Melde 'ok' 'update-config.json: Vorgabe der Sprache ist de'
            } else { Schlecht 'update-config.json: gui.sprache fehlt oder ist nicht de' }
            $p14 = $seed14.PSObject.Properties['selbstUpdate']
            if ($p14 -and $p14.Value.PSObject.Properties['pruefen'] -and $p14.Value.pruefen -is [bool]) {
                Melde 'ok' 'update-config.json: selbstUpdate.pruefen liegt als Schaltwert vor'
            } else { Schlecht 'update-config.json: selbstUpdate.pruefen fehlt oder ist kein Schaltwert' }
            if ($p14 -and $p14.Value.PSObject.Properties['installieren'] -and $p14.Value.installieren -eq $true) {
                Schlecht 'update-config.json: installieren steht auf true — ohne Signatur verboten (CODE-SIGNING-POLICY.md)'
            } else {
                Melde 'ok' 'update-config.json: installieren bleibt aus (kein Auto-Install ohne Signatur)'
            }
            $ohneQuelle = @('winget', 'chocolatey', 'windowsUpdate', 'microsoftStore') | Where-Object {
                $q = $seed14.updateSources.PSObject.Properties[$_]
                -not ($q -and $q.Value -and $q.Value.PSObject.Properties['enabled'] -and $q.Value.enabled -is [bool])
            }
            if ($ohneQuelle) { Schlecht "update-config.json: updateSources ohne enabled-Schalter: $($ohneQuelle -join ', ')" }
            else { Melde 'ok' 'update-config.json: alle vier Quellen tragen enabled' }
        } catch {
            Schlecht "update-config.json (Seed) unlesbar: $($_.Exception.Message)"
        }
    }

    # (b) Speicher-Roundtrip: schreiben, neu lesen, gleiche Werte; und die
    #     mitgelieferte Datei (Seed) bleibt bytegleich unangetastet.
    $probe14 = Join-Path ([System.IO.Path]::GetTempPath()) ("um-einst-{0}" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        New-Item -ItemType Directory -Path $probe14 -Force | Out-Null
        $basis14 = Join-Path $probe14 'update-config.json'
        [IO.File]::WriteAllText($basis14, '{"gui":{"sprache":"de"},"updateSources":{"winget":{"enabled":true,"timeoutSeconds":1800}}}', (New-Object System.Text.UTF8Encoding $true))
        $quellen14 = @{ winget = $false; chocolatey = $true; windowsUpdate = $true; microsoftStore = $false; treiber = $false }
        $schrieb14 = Schreibe-GuiKonfig -Ordner $probe14 -Sprache 'en' -Pruefung:$false -Quellen $quellen14
        if (-not $schrieb14) { Schlecht 'Schreibe-GuiKonfig meldet Fehlschlag beim ersten Schreiben' }
        else {
            $runde14 = Lies-GuiKonfig -Ordner $probe14
            $stimmt14 = ($runde14.Sprache -eq 'en') -and (-not $runde14.Pruefung) -and
                        (-not $runde14.Quellen['winget']) -and $runde14.Quellen['chocolatey'] -and
                        (-not $runde14.Quellen['treiber'])
            if ($stimmt14) { Melde 'ok' 'Speicher-Roundtrip: Sprache, Pruefung und Quellen-Regler behalten ihre Werte' }
            else { Schlecht "Speicher-Roundtrip falsch: Sprache=$($runde14.Sprache) Pruefung=$($runde14.Pruefung) winget=$($runde14.Quellen['winget']) treiber=$($runde14.Quellen['treiber'])" }

            $basis14Neu = [IO.File]::ReadAllText($basis14)
            if ($basis14Neu -match '"timeoutSeconds"\s*:\s*1800' -and $basis14Neu -match '"sprache"\s*:\s*"de"') {
                Melde 'ok' 'update-config.json (Seed) blieb beim Schreiben unangetastet'
            } else {
                Schlecht 'update-config.json wurde beim Speichern angefasst — eigene Werte gehoeren nur in die lokale Datei'
            }
        }

        # Datei unlesbar: nichts schreiben, sauberer Fehlschlag statt
        # stiller Zerstoerung der lokalen Einstellungen.
        Set-Content -LiteralPath (Join-Path $probe14 'update-config.local.json') -Value '{kaputt' -Encoding UTF8
        if (Schreibe-GuiKonfig -Ordner $probe14 -Sprache 'en' -Pruefung:$true -Quellen @{}) {
            Schlecht 'Schreibe-GuiKonfig schrieb in eine beschaedigte lokale Datei statt zu verweigern'
        } else {
            Melde 'ok' 'beschaedigte update-config.local.json: Schreiben wird verweigert, nichts ueberschrieben'
        }
    } finally {
        Remove-Item -LiteralPath $probe14 -Recurse -Force -ErrorAction SilentlyContinue
    }

    # (c) Statuszeile der Selbst-Update-Pruefung: beide Sprachen, alle Faelle.
    $rein14 = [datetime]::UtcNow.ToString('o')
    $zustand14 = [pscustomobject]@{ geprueft = $rein14 }
    $zeitpunkt14 = Get-SelbstUpdateZeitpunkt -Zustand $zustand14
    if ($zeitpunkt14) {
        Melde 'ok' "Statuszeile: Zeitpunkt der letzten Pruefung laesst sich lesen ($zeitpunkt14)"
    } else {
        Schlecht 'Statuszeile: Zeitpunkt der letzten Pruefung nicht lesbar'
    }
    $soll14 = @(
        @{ Pruefen = $true;  Zeitpunkt = $zeitpunkt14; Neu = $false; Schluessel = 'self_zeile_aktuell_format' }
        @{ Pruefen = $true;  Zeitpunkt = '';            Neu = $false; Schluessel = 'self_zeile_erreicht_nicht' }
        @{ Pruefen = $false; Zeitpunkt = $zeitpunkt14; Neu = $false; Schluessel = 'self_zeile_aus_stand_format' }
        @{ Pruefen = $false; Zeitpunkt = '';            Neu = $false; Schluessel = 'self_zeile_aus' }
    )
    foreach ($fall14 in $soll14) {
        foreach ($code14 in 'de', 'en') {
            $text14 = Text-SelbstUpdateHinweis -PruefenAn $fall14.Pruefen -Zeitpunkt $fall14.Zeitpunkt -NeueFassung:$fall14.Neu -Version '3.2.0' -Sprache $code14
            $erwartet14 = (Get-GuiSprachText $fall14.Schluessel $code14)
            $gefalloren = $false
            if ($fall14.Schluessel -eq 'self_zeile_aktuell_format' -or $fall14.Schluessel -eq 'self_zeile_aus_stand_format') {
                $erwartet14 = $erwartet14 -f $fall14.Zeitpunkt, '3.2.0'
            }
            if ("$text14" -ne "$erwartet14" -or -not $text14) { $gefalloren = $true }
            if ($gefalloren) {
                Schlecht "Statuszeile ($code14, $($fall14.Schluessel)): '$text14' statt '$erwartet14'"
            }
        }
    }
    # Ohne Cutting: die drei Faelle, zwei Sprachen, alles gruen?
    $statusFaelle = @($soll14 | ForEach-Object { "$($_.Schluessel)" }).Count * 2
    if (-not ($Fehler | Where-Object { $_ -match 'Statuszeile' })) {
        Melde 'ok' "Statuszeile in $statusFaelle Faellen (de und en) wie erwartet"
    }
    # Mit einer neuen Fassung traetzt die Statuszeile (die Zeile darueber meldet).
    $leer14 = Text-SelbstUpdateHinweis -PruefenAn $true -Zeitpunkt $zeitpunkt14 -NeueFassung:$true -Version '3.2.0' -Sprache 'de'
    if ($leer14 -eq '') { Melde 'ok' 'Statuszeile tritt zurueck, solange die Zeile mit der neuen Fassung da ist' }
    else { Schlecht "Statuszeile bleibt neben der Fassungszeile stehen: '$leer14'" }
} else {
    Schlecht 'gui-sprache.ps1 fehlt fuer die Einstellungs-Pruefung (Sektion 14)'
}

# ── 14c. Start-Karte aus dem Pruefstand, Oeffnungs-Pruefung, Sprachwechsel ──
# Leiti-Auftrag 13.12.2026: Ein Start ZEIGT den gecachten Pruefstand (Karte
# mit Stand-Zeitpunkt) statt sofort wieder nachzusehen; von selbst geprueft
# wird nur bei fehlendem oder aelterem Stand ($PruefstandMaxStunden), und der
# Neustart nach dem Sprachwechsel prueft GAR nicht. Drei Sorten Pruefung:
#   (a) die reinen Funktionen gegen Temp-Dateien (Roundtrip, Frische),
#   (b) die Verdrahtung im Quelltext (Sprachwechsel hat keinen eigenen Lauf),
#   (c) das ECHTE Fenster: -Selbsttest mit -PruefstandDatei dreht die
#       Oeffnungs-Sequenz von Hand und macht Karte, Stand-Zeitpunkt und das
#       Ausbleiben der Pruefung messbar — ohne den echten Stand dieser
#       Maschine anzufassen.
if (Test-Path $Gui) {
    $guiText14c = Get-Content $Gui -Raw

    # (b) Verdrahtung: Der Sprachwechsel-Neustart traegt den Schalter (genau
    #     einmal; der Selbst-Update-Neustart bleibt ohne ihn), die Oeffnung
    #     ruft die Pruefstand-Karte vor der Lauf-Karte, und die 24-h-Grenze
    #     steht als benannte Konstante da, nicht als Zahl im Nirgendwo.
    $mitSchalter14c = ([regex]::Matches($guiText14c, 'Starte-FensterNeu -OhneAutoPruefung')).Count
    # Nur echte Aufrufe zaehlen (eingerueckte Zeilen): Definition und
    # Kommentare erwaehnen den Namen ebenfalls.
    $aufrufe14c     = ([regex]::Matches($guiText14c, '(?m)^\s*Starte-FensterNeu\b')).Count
    if ($mitSchalter14c -eq 1 -and $aufrufe14c -eq 2) {
        Melde 'ok' "Sprachwechsel-Neustart traegt -OhneAutoPruefung (1 von 2 Aufrufen; Selbst-Update ohne)"
    } else {
        Schlecht "Sprachwechsel-Neustart falsch verdrahtet: $mitSchalter14c x mit Schalter, $aufrufe14c Aufrufe gesamt"
    }
    if ($guiText14c -match 'Zeige-LetztePruefung; if \(-not \(Zeige-PruefstandKarte\)\) \{ Zeige-LetztenLaufKarte \}') {
        Melde 'ok' 'Oeffnung zeigt zuerst den gecachten Pruefstand, erst ohne ihn die Karte des stillen Laufs'
    } else {
        Schlecht 'Oeffnung ruft die Pruefstand-Karte nicht vor der Lauf-Karte auf'
    }
    if ($guiText14c -match '\$PruefstandMaxStunden = 24') {
        Melde 'ok' 'Oeffnungs-Grenze steht als benannte Konstante ($PruefstandMaxStunden = 24)'
    } else {
        Schlecht '$PruefstandMaxStunden fehlt im Fenster — die 24-h-Grenze waere Magie'
    }

    # (a) Reine Funktionen: Schreiben -> Lesen (Ergebnis, Sicherzahl,
    #     Fehlertext) und die Frische in allen Lagen — frisch, alt, fehlend,
    #     beschaedigt, altes Format ohne Ergebnis. Nur gegen Temp-Dateien.
    $fnStand14c = Hole-Funktion $Gui @('Schreibe-Pruefstand', 'Lese-Pruefstand', 'Test-PruefstandFrisch')
    if (-not $fnStand14c) {
        Schlecht 'Pruefstand-Funktionen fehlen im Fenster (Schreibe-/Lese-/Test-PruefstandFrisch)'
    } else {
        $temp14c = Join-Path ([System.IO.Path]::GetTempPath()) ("um-stand-{0}" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $temp14c -Force | Out-Null
        try {
            $stand14c = Join-Path $temp14c 'pruefstand.json'
            $alt14c = (Get-Date).AddHours(-25).ToString('yyyy-MM-dd HH:mm')
            $block14c = [scriptblock]::Create($fnStand14c + @'

$sea = @{ d = $args[0]; alt = $args[1] }
$jetzt = (Get-Date).ToString('yyyy-MM-dd HH:mm')
$ergebnis = @()
Schreibe-Pruefstand -Datei $sea.d -Gut:$true -Sicher 2
$r = Lese-Pruefstand -Datei $sea.d
$ergebnis += 'r1=' + $(if ($r -and $r.Gut -and $r.Sicher -eq 2 -and $r.FehlerText -eq '') { 'ok' } else { 'schlecht' })
Schreibe-Pruefstand -Datei $sea.d -Gut:$false -Sicher 0 -FehlerText 'Testfehler: Rechte fehlen'
$r2 = Lese-Pruefstand -Datei $sea.d
$ergebnis += 'r2=' + $(if ($r2 -and (-not $r2.Gut) -and $r2.FehlerText -eq 'Testfehler: Rechte fehlen') { 'ok' } else { 'schlecht' })
$ergebnis += 'frisch=' + (Test-PruefstandFrisch -Datei $sea.d -MaxStunden 24)
@{ zeit = $sea.alt; gut = $true; sicher = 0; fehlertext = '' } | ConvertTo-Json -Compress | Set-Content -LiteralPath $sea.d -Encoding UTF8
$ergebnis += 'alt24=' + (Test-PruefstandFrisch -Datei $sea.d -MaxStunden 24)
Remove-Item -LiteralPath $sea.d -Force
$ergebnis += 'weg=' + (Test-PruefstandFrisch -Datei $sea.d -MaxStunden 24)
Set-Content -LiteralPath $sea.d -Value '{kaputt' -Encoding UTF8
$ergebnis += 'kaputt=' + (Test-PruefstandFrisch -Datei $sea.d -MaxStunden 24)
@{ zeit = $jetzt } | ConvertTo-Json -Compress | Set-Content -LiteralPath $sea.d -Encoding UTF8
$r3 = Lese-Pruefstand -Datei $sea.d
$ergebnis += 'altformat=' + $(if (-not $r3) { 'ok' } else { 'schlecht' }) + '/' + (Test-PruefstandFrisch -Datei $sea.d -MaxStunden 24)
Schreibe-Pruefstand -Datei $sea.d -Gut:$true -Sicher 0
$ergebnis += 'stunde=' + (Test-PruefstandFrisch -Datei $sea.d -MaxStunden 1)
$ergebnis
'@)
            $wert14c = @{}
            foreach ($z14c in (& $block14c $stand14c $alt14c)) {
                $p14c = "$z14c" -split '=', 2
                if ($p14c.Count -eq 2) { $wert14c[$p14c[0]] = $p14c[1] }
            }
            $standFalsch = @()
            if ($wert14c['r1'] -ne 'ok')        { $standFalsch += "r1=$($wert14c['r1'])" }
            if ($wert14c['r2'] -ne 'ok')        { $standFalsch += "r2=$($wert14c['r2'])" }
            if ($wert14c['frisch'] -ne 'True')  { $standFalsch += "frisch=$($wert14c['frisch'])" }
            if ($wert14c['alt24'] -ne 'False')  { $standFalsch += "alt24=$($wert14c['alt24'])" }
            if ($wert14c['weg'] -ne 'False')    { $standFalsch += "weg=$($wert14c['weg'])" }
            if ($wert14c['kaputt'] -ne 'False') { $standFalsch += "kaputt=$($wert14c['kaputt'])" }
            if ($wert14c['altformat'] -ne 'ok/True') { $standFalsch += "altformat=$($wert14c['altformat'])" }
            if ($wert14c['stunde'] -ne 'True')  { $standFalsch += "stunde=$($wert14c['stunde'])" }
            if ($standFalsch) {
                Schlecht "Pruefstand-Funktionen falsch: $($standFalsch -join ', ')"
            } else {
                Melde 'ok' 'Pruefstand: Roundtrip (Ergebnis, Sicherzahl, Fehlertext) und die 24-h-Frische in allen Lagen'
            }
        } finally {
            Remove-Item -LiteralPath $temp14c -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # (a2) Die Oeffnungs-Pruefung selbst: frisch schweigt, alt/fehlend sieht
    #      nach, der Sprachwechsel-Neustart (Schalter) schweigt immer. Der
    #      Aufruf geht gegen einen Attrappen-Nachsehen, nichts läuft echt.
    $fnAuto14c = Hole-Funktion $Gui @('Starte-AutoPruefung', 'Test-PruefstandFrisch')
    if (-not $fnAuto14c) {
        Schlecht 'Starte-AutoPruefung oder Test-PruefstandFrisch fehlt im Fenster'
    } else {
        $temp14d = Join-Path ([System.IO.Path]::GetTempPath()) ("um-auto-{0}" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $temp14d -Force | Out-Null
        try {
            $stand14d = Join-Path $temp14d 'pruefstand.json'
            # Der Block DEFINIERT den Attrappen-Nachsehen und die Oeffnungs-
            # pruefung und RUFT sie danach — definieren allein wuerde nichts
            # messen (der erste Anlauf fiel genau darauf herein).
            $blockAuto14c = [scriptblock]::Create(@'
function Starte-Nachsehen { $global:um14Nachgesehen += 1 }
'@ + "`n" + $fnAuto14c + @'

Starte-AutoPruefung
'@)
            # Die Skript-Variablen, die das Fenster mitbringt: hierAttrappen,
            # damit der Extrakt unter StrictMode laeuft wie im Fenster.
            $Lauf = @{ ps = $null; rs = $null; kind = 0; begonnen = $null; art = '' }
            $Takt = [pscustomobject]@{ IsEnabled = $false }
            $PruefstandDatei = $stand14d
            $PruefstandMaxStunden = 24
            $faelle14d = @(
                @{ Name = 'frischer Stand'; Schalter = $false; Zeit = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Soll = $false }
                @{ Name = 'Stand vor 25 h'; Schalter = $false; Zeit = (Get-Date).AddHours(-25).ToString('yyyy-MM-dd HH:mm'); Soll = $true }
                @{ Name = 'Stand vor 25 h, Sprachwechsel-Neustart'; Schalter = $true; Zeit = (Get-Date).AddHours(-25).ToString('yyyy-MM-dd HH:mm'); Soll = $false }
                @{ Name = 'kein Stand'; Schalter = $false; Zeit = $null; Soll = $true }
            )
            $autoFalsch = @()
            foreach ($f14d in $faelle14d) {
                if ($f14d.Zeit) {
                    @{ zeit = $f14d.Zeit; gut = $true; sicher = 0; fehlertext = '' } | ConvertTo-Json -Compress |
                        Set-Content -LiteralPath $stand14d -Encoding UTF8
                } else {
                    Remove-Item -LiteralPath $stand14d -Force -ErrorAction SilentlyContinue
                }
                $OhneAutoPruefung = $f14d.Schalter
                $global:um14Nachgesehen = 0
                & $blockAuto14c
                if ([bool]$global:um14Nachgesehen -ne $f14d.Soll) {
                    $autoFalsch += "$($f14d.Name): nachgesehen=$global:um14Nachgesehen statt $($f14d.Soll)"
                }
            }
            if ($autoFalsch) {
                Schlecht "Oeffnungs-Pruefung greift falsch: $($autoFalsch -join '; ')"
            } else {
                Melde 'ok' 'Oeffnungs-Pruefung: frisch schweigt, alt/fehlend sieht nach, Sprachwechsel-Neustart schweigt immer'
            }
        } finally {
            Remove-Variable -Name OhneAutoPruefung, Lauf, Takt, PruefstandDatei, PruefstandMaxStunden -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $temp14d -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # (a3) Oeffnungs-Stand aus dem stillen Lauf (3.3.23, David): Nur ein
    #      ABGESCHLOSSENER, frischer Lauf ([SILENT-DONE] innerhalb der
    #      24-h-Grenze) gilt als Stand; gescheitert, alt und fehlend lesen
    #      als "kein Stand", damit die Oeffnung weiter nachsieht.
    $fnStill14c = Hole-Funktion $Gui @('Hole-StillerLaufStand')
    if (-not $fnStill14c) {
        Schlecht 'Hole-StillerLaufStand fehlt im Fenster (Oeffnung nach stillem Lauf)'
    } else {
        $temp14g = Join-Path ([System.IO.Path]::GetTempPath()) ("um-stiller-fn-{0}" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $temp14g -Force | Out-Null
        try {
            $blockStill14c = [scriptblock]::Create(". '$Ansicht'`n" + $fnStill14c + @'

$AnsichtGeladen = $true
$PruefstandMaxStunden = 24
$jetzt = (Get-Date).AddMinutes(-2)
$alt   = (Get-Date).AddHours(-25)
function Schreibe-Log14c($Datei, $Zeit, $Marke, $Zeilen) {
    $alle = @("[{0}] [INFO] Silent Mode gestartet" -f $Zeit) + $Zeilen +
            @("[{0}] [{1}] Silent Mode abgeschlossen. Dauer: 4 Minuten" -f $Zeit, $Marke)
    Set-Content -LiteralPath $Datei -Value $alle -Encoding UTF8
}
$ergebnis = @()
$frisch = Join-Path $args[0] 'frisch.log'
Schreibe-Log14c $frisch ($jetzt.ToString('yyyy-MM-dd HH:mm:ss')) 'SILENT-DONE' @("[{0}] [SUCCESS] Aktualisiert: A, B (2 Updates)" -f $jetzt.ToString('yyyy-MM-dd HH:mm:ss'))
$r = Hole-StillerLaufStand -Datei $frisch
$ergebnis += 'frisch=' + $(if ($r -and $r.Lauf.Anzahl -eq 2) { 'ok' } else { 'schlecht' })
$gescheitert = Join-Path $args[0] 'gescheitert.log'
Schreibe-Log14c $gescheitert ($jetzt.ToString('yyyy-MM-dd HH:mm:ss')) 'SILENT-FAILED' @("[{0}] [ERROR] Winget antwortet nicht" -f $jetzt.ToString('yyyy-MM-dd HH:mm:ss'))
$ergebnis += 'gescheitert=' + $(if (-not (Hole-StillerLaufStand -Datei $gescheitert)) { 'ok' } else { 'schlecht' })
$alter = Join-Path $args[0] 'alt.log'
Schreibe-Log14c $alter ($alt.ToString('yyyy-MM-dd HH:mm:ss')) 'SILENT-DONE' @()
$ergebnis += 'alt=' + $(if (-not (Hole-StillerLaufStand -Datei $alter)) { 'ok' } else { 'schlecht' })
$ergebnis += 'weg=' + $(if (-not (Hole-StillerLaufStand -Datei (Join-Path $args[0] 'fehlt.log'))) { 'ok' } else { 'schlecht' })
Set-Content -LiteralPath (Join-Path $args[0] 'kaputt.log') -Value '[kaputt' -Encoding UTF8
$ergebnis += 'kaputt=' + $(if (-not (Hole-StillerLaufStand -Datei (Join-Path $args[0] 'kaputt.log'))) { 'ok' } else { 'schlecht' })
$ergebnis
'@)
            $stillFalsch = @()
            foreach ($z14g in (& $blockStill14c $temp14g)) {
                if ("$z14g" -notmatch '=(ok|schlecht)$') { continue }
                if ("$z14g" -notmatch '=ok$') { $stillFalsch += "$z14g" }
            }
            if ($stillFalsch) {
                Schlecht "Oeffnungs-Stand stiller Lauf falsch: $($stillFalsch -join ', ')"
            } else {
                Melde 'ok' 'Oeffnungs-Stand: frischer SILENT-DONE zaehlt, gescheitert/alt/fehlend/kaputt sieht weiter nach'
            }
        } finally {
            Remove-Item -LiteralPath $temp14g -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # (c) Das ECHTE Fenster: -Selbsttest mit -PruefstandDatei laesst die
    #     Oeffnungs-Sequenz gegen einen frischen Attrappen-Stand laufen und
    #     meldet Karte, Stand-Zeitpunkt und das Ausbleiben der Pruefung.
    if ($GuiParstSauber) {
        foreach ($code14c in @('de', 'en')) {
            $temp14e = Join-Path ([System.IO.Path]::GetTempPath()) ("um-oeffnet-{0}-{1}" -f $code14c, [guid]::NewGuid().ToString('N').Substring(0, 8))
            New-Item -ItemType Directory -Path $temp14e -Force | Out-Null
            try {
                $stand14e = Join-Path $temp14e 'pruefstand.json'
                $zeit14e = (Get-Date).ToString('yyyy-MM-dd HH:mm')
                @{ zeit = $zeit14e; gut = $true; sicher = 2; fehlertext = '' } | ConvertTo-Json -Compress |
                    Set-Content -LiteralPath $stand14e -Encoding UTF8
                # 3.3.23: Auch das Log faehrt mit einer Attrappe - ein alter
                # stiller Lauf darf die frische Pruefstand-Karte nicht
                # ueberschreiben, das echte Protokoll dieser Maschine nicht
                # hereinfunken.
                $log14e = Join-Path $temp14e 'verlauf.log'
                $altZeit14e = (Get-Date).AddDays(-3).ToString('yyyy-MM-dd HH:mm:ss')
                @(
                    "[$altZeit14e] [INFO] Silent Mode gestartet",
                    "[$altZeit14e] [INFO] [SILENT-DONE] Silent Mode abgeschlossen. Dauer: 3 Minuten"
                ) | Set-Content -LiteralPath $log14e -Encoding UTF8
                $r14e = Rufe-Gui -GuiArgumente @('-File', $Gui, '-Selbsttest', '-Sprache', $code14c, '-PruefstandDatei', $stand14e, '-LogDatei', $log14e)
                $karte14e = (($r14e.Aus | Where-Object { "$_" -like 'Karte:*' }) -join '').Trim()
                $standZeile14e = (($r14e.Aus | Where-Object { "$_" -like 'Karte-Zeit:*' }) -join '').Trim()
                $satz14e = if ($code14c -eq 'de') { 'Nachgesehen. Nichts verändert; 2 Sicherheitsupdates offen.' } else { 'Checked. Nothing changed; 2 security updates pending.' }
                $vorspann14e = if ($code14c -eq 'de') { 'Stand: ' } else { 'As of: ' }
                $datum14e = [datetime]::ParseExact($zeit14e, 'yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture).ToString('dd.MM.yyyy, HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
                if ($r14e.Code -eq 0 -and $karte14e -like "*$satz14e" -and $standZeile14e -like "*$vorspann14e$datum14e") {
                    Melde 'ok' "Oeffnung ($code14c): gecachte Karte mit Stand-Zeitpunkt ($standZeile14e), Pruefung blieb aus"
                } else {
                    Schlecht "Oeffnung ($code14c) falsch: Code=$($r14e.Code) Karte='$karte14e' Stand='$standZeile14e'"
                }
            } finally {
                Remove-Item -LiteralPath $temp14e -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        # (f) Oeffnung nach stillem Lauf (3.3.23, David): frischer
        #     SILENT-DONE im Log, alter Pruefstand - die Karte zeigt das
        #     Ergebnis DIESES Laufs, klar beschriftet, und sieht nicht von
        #     selbst nach. In beiden Sprachen wie in (c).
        foreach ($code14f in @('de', 'en')) {
            $temp14f = Join-Path ([System.IO.Path]::GetTempPath()) ("um-stiller-{0}-{1}" -f $code14f, [guid]::NewGuid().ToString('N').Substring(0, 8))
            New-Item -ItemType Directory -Path $temp14f -Force | Out-Null
            try {
                $stand14f = Join-Path $temp14f 'pruefstand.json'
                $altZeit14f = (Get-Date).AddHours(-25).ToString('yyyy-MM-dd HH:mm')
                @{ zeit = $altZeit14f; gut = $true; sicher = 0; fehlertext = '' } | ConvertTo-Json -Compress |
                    Set-Content -LiteralPath $stand14f -Encoding UTF8
                $log14f = Join-Path $temp14f 'verlauf.log'
                $laufZeit14f = (Get-Date).AddMinutes(-2)
                $laufIso14f = $laufZeit14f.ToString('yyyy-MM-dd HH:mm:ss')
                @(
                    "[$laufIso14f] [INFO] Silent Mode gestartet",
                    "[$laufIso14f] [SUCCESS] Aktualisiert: Werkzeug A, Werkzeug B (2 Updates)",
                    "[$laufIso14f] [INFO] [SILENT-DONE] Silent Mode abgeschlossen. Dauer: 4 Minuten"
                ) | Set-Content -LiteralPath $log14f -Encoding UTF8
                $r14f = Rufe-Gui -GuiArgumente @('-File', $Gui, '-Selbsttest', '-Sprache', $code14f, '-PruefstandDatei', $stand14f, '-LogDatei', $log14f)
                $karte14f = (($r14f.Aus | Where-Object { "$_" -like 'Karte:*' }) -join '').Trim()
                $standZeile14f = (($r14f.Aus | Where-Object { "$_" -like 'Karte-Zeit:*' }) -join '').Trim()
                $satz14f = if ($code14f -eq 'de') { 'Es gab 2 Updates, alle erfolgreich installiert.' } else { 'There were 2 updates, all installed successfully.' }
                $vorspann14f = if ($code14f -eq 'de') { 'Aktualisiert um ' } else { 'Updated at ' }
                $datum14f = $laufZeit14f.ToString('dd.MM.yyyy, HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
                if ($r14f.Code -eq 0 -and $karte14f -like "*$satz14f" -and $standZeile14f -like "*$vorspann14f$datum14f*") {
                    Melde 'ok' "Oeffnung nach stillem Lauf ($code14f): Karte zeigt das Ergebnis des Laufs ($standZeile14f), Pruefung blieb aus"
                } else {
                    Schlecht "Oeffnung nach stillem Lauf ($code14f) falsch: Code=$($r14f.Code) Karte='$karte14f' Stand='$standZeile14f'"
                }
            } finally {
                Remove-Item -LiteralPath $temp14f -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

# ── 14d. Selbst-Update beim Oeffnen: Abgleich, Drossel, Banner-Zustaende ─────
# Leiti-Auftrag 13.12.2026: Der Abgleich laeuft beim OEFFNEN sofort (nicht
# erst nach 24 Stunden), aber gedrosselt (hoechstens eine Abfrage je 5
# Minuten, Zustand in ProgramData); die Karte zeigt bis dahin den gemerkten
# Stand. Eine neue Fassung steht als BANNER oben im Fenster mit Datum und
# Installations-Knopf, dazu EIN Toast je Fassung. Drei Sorten Pruefung:
#   (a) die Entscheidung in Pruefe-Neue-Fassung gegen Attrappen und
#       Temp-Dateien (der echte Netz-Aufruf ist eine Attrappe: kein Netz),
#   (b) die Banner-Zustaende (neu / aktuell / aus) mit den echten Anzeige-
#       Funktionen gegen Attrappen der Fenster-Elemente,
#   (c) die Verdrahtung im Quelltext.
if (Test-Path $Gui) {
    $guiText14d = Get-Content $Gui -Raw
    # Das Modul selbst-update.ps1 ist rein (nur Definitionen, kein Netz beim
    # Laden): es darf hier direkt geladen werden, die Anzeige-Funktionen des
    # Fensters arbeiten damit gegen Temp-Dateien.
    if (-not (Test-Path $SelbstUpdate)) { Schlecht 'selbst-update.ps1 fehlt fuer die Oeffnungs-Pruefung (Sektion 14d)' }
    else { . $SelbstUpdate }

    # (c) Verdrahtung: Oeffnung ruft den Abgleich, der Schalter in den
    #     Einstellungen erzwingt ihn trotz Drossel, Banner und Toast sind
    #     echte Elemente des Fensters, und die Drossel ist eine benannte
    #     Konstante im Modul (nicht eine Zahl im Nirgendwo).
    #     3.3.23 (David): Nach dem Abgleich entscheidet die Karte des
    #     stillen Laufs (Zeige-StillerLaufKarte), ob die Oeffnung selbst
    #     nachsieht - der Abgleich bleibt in der Kette davor.
    $verdrahtet14d = @()
    if ($guiText14d -notmatch 'Pruefe-Neue-Fassung; if \(-not \(Zeige-StillerLaufKarte\)\) \{ Starte-AutoPruefung \}') {
        $verdrahtet14d += 'die Oeffnung ruft den Selbst-Update-Abgleich nicht auf'
    }
    if ($guiText14d -notmatch 'Pruefe-Neue-Fassung -Erzwungen') {
        $verdrahtet14d += 'der Schalter im Einstellungen-Bereich erzwingt den Abgleich nicht'
    }
    if ($guiText14d -notmatch 'Test-SelbstUpdateDrossel \$zustand') {
        $verdrahtet14d += 'die Abfrage-Drossel fehlt im Oeffnungs-Abgleich'
    }
    if ($guiText14d -match 'Test-HeuteSchonGefragt') {
        $verdrahtet14d += 'die alte 24-h-Grenze ist noch im Fenster verdrahtet'
    }
    # 3.3.22 (David): der Toast ist weg, nur der Banner bleibt. Die Probe
    #     verlangt den Banner und dafuer, dass keine Toast-Reste stehen.
    foreach ($element14d in @('BannerNeueFassung')) {
        if ($guiText14d -notmatch ('x:Name="' + $element14d + '"') -or
            $guiText14d -notmatch ("'$element14d'")) {
            $verdrahtet14d += "Element $element14d fehlt im XAML oder in der Element-Liste"
        }
    }
    foreach ($toastRest14d in @('ToastNeueFassung', 'TxtToastNeueFassung')) {
        if ($guiText14d -match $toastRest14d) {
            $verdrahtet14d += "der kleine Toast ($toastRest14d) steht noch da - Doppel-Hinweis beim Start"
        }
    }
    $modulText14d = if (Test-Path $SelbstUpdate) { Get-Content $SelbstUpdate -Raw } else { '' }
    if ($modulText14d -notmatch '\$script:SU_MindestAbstandMinuten = 5') {
        $verdrahtet14d += 'die Drossel steht nicht als benannte Konstante (SU_MindestAbstandMinuten = 5) im Modul'
    }
    if ($verdrahtet14d) { foreach ($v14d in $verdrahtet14d) { Schlecht "Selbst-Update-Oeffnung: $v14d" } }
    else { Melde 'ok' 'Selbst-Update-Oeffnung: Oeffnung, erzwungener Schalter-Klick, Drossel-Konstante und Banner verdrahtet, kein Toast mehr' }

    # (a) Entscheidung: Pruefe-Neue-Fassung mit Attrappen fuer Anzeige und
    #     Abfrage. Gezaehlt wird, welcher Weg genommen wurde - NICHT ins Netz.
    $fnPruefe14d = Hole-Funktion $Gui @('Pruefe-Neue-Fassung')
    if (-not $fnPruefe14d) {
        Schlecht 'Pruefe-Neue-Fassung fehlt im Fenster'
    } else {
        $temp14f = Join-Path ([IO.Path]::GetTempPath()) ("um-su-{0}" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $temp14f -Force | Out-Null
        try {
            $stand14f = Join-Path $temp14f 'selbst-update.json'
            $fass14f = [pscustomobject]@{
                Tag = 'v3.3.17'; Version = [version]'3.3.17'
                Datum = [datetime]::Parse('2026-12-01T12:00:00Z', [Globalization.CultureInfo]::InvariantCulture,
                                          [Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime()
                Notizen = 'https://github.com/MelucioLabs/update-manager/releases/tag/v3.3.17'
                SetupName = 'update-manager-setup.exe'
                SetupUrl = 'https://github.com/MelucioLabs/update-manager/releases/download/v3.3.17/update-manager-setup.exe'
                SummenUrl = 'https://github.com/MelucioLabs/update-manager/releases/download/v3.3.17/SHA256SUMS.txt'
            }
            # Faelle: Schalter, Alter des Stempels, gemerkte neue Fassung,
            # erzwungener Klick - und was passieren SOLL.
            $faelle14f = @(
                @{ Name = 'Schalter aus';                       Aus = $true;  Frisch = $true;  Gemerkt = $false; Erzwingen = $false; Soll = 'status0' }
                @{ Name = 'gedrosselt, kein Stand';             Aus = $false; Frisch = $true;  Gemerkt = $false; Erzwingen = $false; Soll = 'status0' }
                @{ Name = 'gedrosselt, Schalter-Klick';         Aus = $false; Frisch = $true;  Gemerkt = $false; Erzwingen = $true;  Soll = 'status1' }
                @{ Name = 'Stempel vor 7 Minuten';              Aus = $false; Frisch = $false; Gemerkt = $false; Erzwingen = $false; Soll = 'status1' }
                @{ Name = 'gedrosselt, gemerkte neue Fassung';  Aus = $false; Frisch = $true;  Gemerkt = $true;  Erzwingen = $false; Soll = 'neu0' }
            )
            $entschieden14f = @()
            foreach ($f14f in $faelle14f) {
                if ($f14f.Aus) {
                    Set-Content -LiteralPath (Join-Path $temp14f 'update-config.local.json') -Value '{"selbstUpdate":{"pruefen":false}}' -Encoding UTF8
                } else {
                    Remove-Item -LiteralPath (Join-Path $temp14f 'update-config.local.json') -Force -ErrorAction SilentlyContinue
                }
                Remove-Item -LiteralPath $stand14f -Force -ErrorAction SilentlyContinue
                $merker14f = if ($f14f.Gemerkt) { $fass14f } else { $null }
                $stempel14f = if ($f14f.Frisch) { [datetime]::UtcNow.ToString('o') } else { [datetime]::UtcNow.AddMinutes(-7).ToString('o') }
                Schreibe-SelbstUpdateZustand $stand14f $merker14f '' $null $stempel14f
                $global:su14Status = 0; $global:su14Neu = 0; $global:su14Abfrage = 0
                $blockPruefe14f = [scriptblock]::Create(@'
Set-StrictMode -Version Latest
function Zeige-SelbstUpdateStatus { $global:su14Status += 1 }
function Zeige-NeueFassung { $global:su14Neu += 1 }
function Starte-FassungsAbfrage { $global:su14Abfrage += 1 }
'@ + "`n" + $fnPruefe14d + @'

$SelbstUpdateGeladen = $true
$SkriptOrdner = $args[0]
$SelbstUpdateZustand = $args[1]
$UpdaterVersion = '3.3.16'
if ($args[2]) { Pruefe-Neue-Fassung -Erzwungen } else { Pruefe-Neue-Fassung }
'@)
                & $blockPruefe14f $temp14f $stand14f $f14f.Erzwingen
                # Erwartung: status/neu zaehlt die Sofort-Anzeige, die letzte
                # Ziffer dahinter die Abfrage (0 = gedrosselt, 1 = lief).
                $ist14f = $(if ($global:su14Neu) { 'neu' } else { 'status' }) + "$($global:su14Abfrage)"
                if ($ist14f -ne $f14f.Soll) {
                    $entschieden14f += "$($f14f.Name): status=$($global:su14Status) neu=$($global:su14Neu) abfrage=$($global:su14Abfrage) statt Soll $($f14f.Soll)"
                }
            }
            if ($entschieden14f) { foreach ($e14f in $entschieden14f) { Schlecht "Oeffnungs-Abgleich greift falsch: $e14f" } }
            else { Melde 'ok' 'Oeffnungs-Abgleich: aus zeigt den Stand, Drossel schweigt, Klick erzwingt, alt/gemerkte Fassung zeigt sofort' }
        } finally {
            Remove-Item -LiteralPath $temp14f -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # (b) Banner-Zustaende mit den echten Anzeige-Funktionen gegen Attrappen
    #     der Fenster-Elemente. 3.3.22: ohne Toast, "Spaeter" nur fuer die
    #     Sitzung. WindowsBase fuer den alten Takt nicht mehr noetig, schadet
    #     aber nicht.
    $fnZeige14d = Hole-Funktion $Gui @('Zeige-NeueFassung', 'Format-FassungDatum')
    $fnStatus14d = Hole-Funktion $Gui @('Zeige-SelbstUpdateStatus')
    if (-not $fnZeige14d -or -not $fnStatus14d) {
        Schlecht 'Zeige-NeueFassung oder Zeige-SelbstUpdateStatus fehlt im Fenster'
    } else {
        Add-Type -AssemblyName WindowsBase
        $temp14g = Join-Path ([IO.Path]::GetTempPath()) ("um-su-anz-{0}" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $temp14g -Force | Out-Null
        try {
            $stand14g = Join-Path $temp14g 'selbst-update.json'
            $fass14g = [pscustomobject]@{
                Tag = 'v3.3.17'; Version = [version]'3.3.17'
                Datum = [datetime]::Parse('2026-12-01T12:00:00Z', [Globalization.CultureInfo]::InvariantCulture,
                                          [Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime()
                Notizen = 'https://github.com/MelucioLabs/update-manager/releases/tag/v3.3.17'
                SetupName = 'update-manager-setup.exe'
                SetupUrl = 'https://github.com/MelucioLabs/update-manager/releases/download/v3.3.17/update-manager-setup.exe'
                SummenUrl = 'https://github.com/MelucioLabs/update-manager/releases/download/v3.3.17/SHA256SUMS.txt'
            }
            $schalter14g = [pscustomobject]@{ Pruefen = $true; Installieren = $false }
            $blockZeige14d = [scriptblock]::Create(@'
Set-StrictMode -Version Latest
function Neu-Element { param($x = @{}) [pscustomobject](@{ Text = ''; Visibility = 'Collapsed'; NavigateUri = $null } + $x) }
$E = @{
    TxtNeueFassung      = Neu-Element
    LinkNeueFassung     = Neu-Element
    BtnNeueFassung      = Neu-Element
    TxtLinkSeite        = Neu-Element
    BannerNeueFassung   = Neu-Element
    TxtSelbstUpdate     = Neu-Element
}
$script:NeueFassung = $null
$script:AusgeblendetSitzung = ''
$Sprache = 'de'
$UpdaterVersion = '3.3.16'
$T = Get-GuiSprachTabelle -Code 'de'
$SelbstUpdateZustand = $args[0]
'@ + "`n" + $fnZeige14d + "`n" + $fnStatus14d + @'

# neu: Banner mit Fassung und Datum, Knopf ohne installieren
Zeige-NeueFassung $args[1] $args[2]
$ergebnis = @()
$ergebnis += 'banner=' + $E.BannerNeueFassung.Visibility
$ergebnis += 'text=' + $E.TxtNeueFassung.Text
$ergebnis += 'knopf=' + $E.BtnNeueFassung.Visibility
$ergebnis += 'seite=' + $E.TxtLinkSeite.Visibility
# "Spaeter" fuer die laufende Sitzung: Banner bleibt in dieser Sitzung weg
$script:AusgeblendetSitzung = 'v3.3.17'
$E.BannerNeueFassung.Visibility = 'Collapsed'
Zeige-NeueFassung $args[1] $args[2]
$ergebnis += 'spaeter=' + $E.BannerNeueFassung.Visibility
# Schalter-Wechsel / Neustart: neue Sitzung, Marke leer - Banner kehrt zurueck
$script:AusgeblendetSitzung = ''
Zeige-NeueFassung $args[1] $args[2]
$ergebnis += 'spaeterZurueck=' + $E.BannerNeueFassung.Visibility
# aktuell: Statuszeile sagt ist aktuell, Banner bleibt zu (der Banner
# zaehlt als neue Fassung, die Statuszeile tritt zurueck - hier steht
# keine mehr, deshalb vorher den Merker loeschen wie ohne Banner)
$script:NeueFassung = $null
Schreibe-SelbstUpdateZustand $args[0] $null ''
Zeige-SelbstUpdateStatus -Schalter $args[2] -Zustand (Lies-SelbstUpdateZustand $args[0])
$ergebnis += 'aktuell=' + $E.TxtSelbstUpdate.Text
$ergebnis += 'aktuellSichtbar=' + $E.TxtSelbstUpdate.Visibility
# aus: Karte zeigt den letzten Stand weiter (Leiti-Auftrag, Punkt 3)
Zeige-SelbstUpdateStatus -Schalter ([pscustomobject]@{ Pruefen = $false; Installieren = $false }) -Zustand (Lies-SelbstUpdateZustand $args[0])
$ergebnis += 'aus=' + $E.TxtSelbstUpdate.Text
# ganz ohne Stand: nur der Ausschalt-Hinweis
Zeige-SelbstUpdateStatus -Schalter ([pscustomobject]@{ Pruefen = $false; Installieren = $false }) -Zustand $null
$ergebnis += 'ausOhneStand=' + $E.TxtSelbstUpdate.Text
$ergebnis
'@)
            # Zustand frisch anlegen, damit der Stand-Zeitpunkt lesbar ist.
            Schreibe-SelbstUpdateZustand $stand14g $fass14g
            $werte14g = @{}
            foreach ($z14g in (& $blockZeige14d $stand14g $fass14g $schalter14g)) {
                $p14g = "$z14g" -split '=', 2
                if ($p14g.Count -eq 2) { $werte14g[$p14g[0]] = $p14g[1] }
            }
            $anzFalsch = @()
            if ($werte14g['banner'] -ne 'Visible') { $anzFalsch += "banner=$($werte14g['banner'])" }
            if ($werte14g['text'] -notmatch '3\.3\.17' -or $werte14g['text'] -notmatch '01\.12\.2026') { $anzFalsch += "text='$($werte14g['text'])'" }
            if ($werte14g['knopf'] -ne 'Collapsed' -or $werte14g['seite'] -ne 'Visible') { $anzFalsch += "knopf/seite=$($werte14g['knopf'])/$($werte14g['seite'])" }
            if ($werte14g['spaeter'] -ne 'Collapsed') { $anzFalsch += "spaeter=$($werte14g['spaeter'])" }
            if ($werte14g['spaeterZurueck'] -ne 'Visible') { $anzFalsch += "spaeterZurueck=$($werte14g['spaeterZurueck'])" }
            if ($werte14g['aktuell'] -notmatch 'ist aktuell' -or $werte14g['aktuellSichtbar'] -ne 'Visible') { $anzFalsch += "aktuell='$($werte14g['aktuell'])'/$($werte14g['aktuellSichtbar'])" }
            if ($werte14g['aus'] -notmatch 'ausgeschaltet' -or $werte14g['aus'] -notmatch 'ist aktuell') { $anzFalsch += "aus='$($werte14g['aus'])'" }
            if ($werte14g['ausOhneStand'] -notmatch 'ausgeschaltet' -or $werte14g['ausOhneStand'] -match 'ist aktuell') { $anzFalsch += "ausOhneStand='$($werte14g['ausOhneStand'])'" }
            if ($anzFalsch) { foreach ($a14g in $anzFalsch) { Schlecht "Banner-Zustand falsch: $a14g" } }
            else { Melde 'ok' 'Banner-Zustaende: neu (Banner mit Datum), Spaeter nur fuer die Sitzung, zurueck nach Schalter-Wechsel, aktuell, aus (mit und ohne Stand)' }
        } finally {
            Remove-Item -LiteralPath $temp14g -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# ── 15. Intel DSA: Port-Fallback, Scan-Parsen, Install-Buchhaltung ───────────
# Die Intel-Schnittstelle ist kein Netz-Call ins Blaue: Der DSA-Dienst laeuft
# lokal. Geprueft wird gegen erfundene Antworten (Mock), nicht gegen den
# echten Dienst — ein Test, der davon abhaengt, dass DSA heute laeuft, ist
# keiner. Der echte Lauf auf dieser Maschine ist der Probe-Scan im Protokoll.
$fns = @('Test-IntelDsaPing', 'Get-IntelDsaPort', 'Invoke-IntelDsaApi', 'Get-IntelDsaScan',
             'Wait-IntelDsaDownload', 'Get-IntelDsaVerdict', 'Wait-IntelDsaInstallation', 'Install-IntelDsaUpdates')
$baum15 = [System.Management.Automation.Language.Parser]::ParseFile($Kern, [ref]$null, [ref]$null)
$quelle15 = ''
    foreach ($name15 in $fns) {
        $gesucht15 = $name15
        $f = $baum15.FindAll({ param($k) $k -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $k.Name -eq $gesucht15 }, $true) | ForEach-Object { $_.Extent.Text }
        if (-not $f) { Schlecht "Intel-Funktion fehlt im Kern: $gesucht15" } else { $quelle15 += "$f`n" }
    }
    if ($quelle15 -and -not ($Fehler | Where-Object { $_ -match 'Intel-Funktion' })) {
        $temp15 = Join-Path ([System.IO.Path]::GetTempPath()) ("um-intel-{0}" -f [guid]::NewGuid())
        New-Item -ItemType Directory -Path $temp15 | Out-Null
        try {
            # Mock-Umgebung: Origin-Header wie der echte Dienst verlangt,
            # Ping nur auf dem Port aus dem Protokoll-Fallback, die API
            # antwortet mit erfundenen, aber realistischen Koerpern.
            $Script:IntelDsaOrigin = 'https://www.intel.com'
            $Script:IntelDsaLogOrdner = $temp15
            $script:IntelMockPort = 29999
            function Invoke-RestMethod {
                param($Uri, $Method, $Body, $ContentType, $Headers, $TimeoutSec)
                if ($Uri -match "localhost:29999/intel/v1\.0/ping") { return @{ id = 200 } }
                throw "403 (erfunden): $Uri"
            }
            $T = @{
                'intel_lade' = 'Lade {0} Intel-Treiber-Update(s) herunter ...'
                'intel_installiere' = 'Installiere {0} Intel-Treiber-Update(s) ...'
                'intel_install_ok' = 'Intel-Treiber installiert: {0}'
                'intel_install_fehler' = 'Intel-Treiber fehlgeschlagen: {0}'
                'intel_error' = 'Fehler bei Intel-Update'
            }
            function Write-Log { param($Message, $Level = 'INFO') }
            $ColorInfo = 'Cyan'

            # (a) Port-Fallback misst aus dem DSA-Dienstprotokoll
            Set-Content -LiteralPath (Join-Path $temp15 'Service20261213.log') -Encoding UTF8 -Value @(
                '12/13/2026 05:28:08.197 +01:00  4428:07  Information  DSARestService.RestHttpListener  StartListening  ()  Started listening on port 28111  {  }',
                '12/13/2026 07:00:00.000 +01:00  4428:07  Information  DSARestService.RestHttpListener  StartListening  ()  Started listening on port 29999  {  }'
            )
            $port15 = & ([scriptblock]::Create($quelle15 + "`n" + 'Get-IntelDsaPort -Konfig $null'))
            if ($port15 -eq 29999) { Melde 'ok' "Port-Fallback: der LETZTE Eintrag im Dienstprotokoll gewinnt ($port15)" }
            else { Schlecht "Port-Fallback: $port15 statt 29999 (letzter Protokolleintrag)" }

            # Ohne erreichbaren Dienst (Protokoll weg, Ping geht daneben)
            $leeres15 = Join-Path $temp15 'leer'
            New-Item -ItemType Directory -Path $leeres15 | Out-Null
            $Script:IntelDsaLogOrdner = $leeres15
            $kein15 = & ([scriptblock]::Create($quelle15 + "`n" + 'Get-IntelDsaPort -Konfig $null'))
            if ($null -eq $kein15) { Melde 'ok' 'ohne erreichbaren DSA-Dienst: kein Port, kein Raten' }
            else { Schlecht "ohne DSA-Dienst kommt ein Port zurueck: $kein15" }
            $Script:IntelDsaLogOrdner = $temp15

            # (b) Scan-Antwort parsen: zwei offen, Stand, Neustart-Flag
            $antwort15 = [pscustomobject]@{
                AvailableUpdates = @(
                    [pscustomobject]@{ Id = 932855; Name = 'Intel Wi-Fi 24.90.0'; Version = '24.90.0.3' }
                    [pscustomobject]@{ Id = 932829; Name = 'Intel Bluetooth 24.90.0'; Version = '24.90.0.3' }
                )
                LastUpdatedDate = '2026-12-13T11:51:03+01:00'
                IsWaitingForReboot = $true
            }
            function Invoke-RestMethod {
                param($Uri, $Method, $Body, $ContentType, $Headers, $TimeoutSec)
                if ($Uri -match 'ping') { return @{ id = 200 } }
                if ($Uri -match 'getproductsanddownloads') { return $antwort15 }
                throw "404 (erfunden): $Uri"
            }
            $scan15 = & ([scriptblock]::Create($quelle15 + "`n" + 'Get-IntelDsaScan -Port 29999'))
            if ($scan15 -and @($scan15.Verfuegbar).Count -eq 2 -and $scan15.Verfuegbar[0].Id -eq 932855 -and $scan15.NeustartAusstehend) {
                Melde 'ok' "Scan-Antwort: 2 Updates, Neustart-Flag erkannt (Stand $($scan15.Stand))"
            } else { Schlecht "Scan-Antwort falsch gelesen: $(($scan15 | ConvertTo-Json -Compress))" }

            # (c) Install: Download an Bytes messen, Urteil nur aus der
            # DSA-Buchhaltung; alte Eintraege zaehlen nicht.
            $script:IntelMockApi = @{}
            function Invoke-RestMethod {
                param($Uri, $Method, $Body, $ContentType, $Headers, $TimeoutSec)
                if ($Uri -match 'ping') { return @{ id = 200 } }
                if ($Uri -match '/download$') { $script:IntelMockApi['download'] = $Body; return $null }
                if ($Uri -match 'download/progress') {
                    return [pscustomobject]@{ Downloads = @(
                        [pscustomobject]@{ Id = 932855; Size = 66323056; BytesDownloaded = 66323056; ErrorCode = $null }
                        [pscustomobject]@{ Id = 932829; Size = 72017120; BytesDownloaded = 72017120; ErrorCode = $null }
                    ) }
                }
                if ($Uri -match '/install$') { $script:IntelMockApi['install'] = $Body; return $null }
                if ($Uri -match 'install/progress') {
                    return [pscustomobject]@{ Installs = @(
                        [pscustomobject]@{ Id = 932855; Status = 7; ErrorCode = $null }
                        [pscustomobject]@{ Id = 932829; Status = 7; ErrorCode = $null }
                    ) }
                }
                if ($Uri -match 'getproductsanddownloads') { return $antwort15 }
                throw "404 (erfunden): $Uri"
            }
            $historie15 = Join-Path $temp15 'install-history.json'
            $jetzt15 = [datetime]::UtcNow
            @(
                @{ Id = 932855; Timestamp = $jetzt15.ToString('o'); Status = 'Success' },
                @{ Id = 932829; Timestamp = $jetzt15.AddDays(-2).ToString('o'); Status = 'Success' },
                @{ Id = 932829; Timestamp = $jetzt15.ToString('o'); Status = 'Failed' }
            ) | ConvertTo-Json | Set-Content -LiteralPath $historie15 -Encoding UTF8
            # Beginn VOR die Attrappe legen: Der echte Dienst schreibt die
            # Historie erst NACH dem Installationsbeginn, die Attrappe liegt
            # schon fertig da, bevor der Versuch anlaeuft.
            $ergebnis15 = & ([scriptblock]::Create($quelle15 + "`n" + 'Install-IntelDsaUpdates -Port 29999 -Updates $antwort15.AvailableUpdates -Konfig $null -Beginn ([datetime]::Now.AddSeconds(-30)) -HistoriePfad ' + "'$historie15'"))
            if (@($ergebnis15.Ok).Count -eq 1 -and @($ergebnis15.Fehler).Count -eq 1) {
                Melde 'ok' 'Install-Buchhaltung: Erfolg und Fehlschlag aus der DSA-Historie, alte Eintraege zaehlen nicht'
            } else { Schlecht "Install-Buchhaltung falsch: Ok=$(@($ergebnis15.Ok).Count) Fehler=$(@($ergebnis15.Fehler).Count)" }
            if ($script:IntelMockApi['download'] -match '932855' -and $script:IntelMockApi['install'] -match '932829') {
                Melde 'ok' 'Download und Installation wurden beide an die DSA-Schnittstelle gegeben'
            } else { Schlecht "DSA-Aufrufe fehlen: $($script:IntelMockApi | ConvertTo-Json -Compress)" }
        } finally {
            Remove-Item -LiteralPath $temp15 -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item Function:\Invoke-RestMethod -ErrorAction SilentlyContinue
        }
    }

# ── 5k. 3.3.21 (David, 16.12.2026): die vier Punkte am Quelltext ────────────
# Gegen Attrappen: geprueft wird der Wortlaut der Dateien, nicht das Laufen
# des Fensters. (1) Klemme-FensterAnArbeitsfeld existiert genau einmal und
# wird beim Aufbau UND bei Aufloesungs-Aenderung gerufen. (2) Verlauf-Eintraege
# mit 2 px Abstand in beiden Absaetzen, Tageskoepfe unveraendert. (3)
# Starte-Nachsehen im Fuehre-Sicher-Aus-Netz. (4) Zeitgrenzen-Waechter und
# Streams.Error-Mitlesen in den Catches.
if (Test-Path $Gui) {
    $guiText5k = Get-Content $Gui -Raw

    # (1) Fenster an Arbeitsflaeche: Klemmfunktion genau einmal, gerufen beim
    #     Aufbau und vom Waechter der StaticPropertyChanged-Kette.
    #     NIEDRIG 3 (Leiti, Pruefrunde 2): GEZAEHLT werden nur ECHTE Rufe,
    #     nicht die Funktionsdefinition - der Regex ohne das Wort
    #     'function ' trifft die Rufstellen allein, und es werden ZWEI
    #     verlangt (Aufbau UND WorkArea-Waechter). Zählt man die
    #     Definition mit (der alte Regex), besteht der Attrappen-Fall
    #     schon mit Definition plus EINEM echten Ruf - die Probe würde
    #     grün, wo keine zwei Rufe stehen.
    $klemm5k = [regex]::Matches($guiText5k, 'function Klemme-FensterAnArbeitsfeld').Count
    $klemmRufe5k = [regex]::Matches($guiText5k, '(?<!function )Klemme-FensterAnArbeitsfeld').Count
    $waechter5k = $guiText5k -match 'add_StaticPropertyChanged'
    if ($klemm5k -eq 1 -and $klemmRufe5k -ge 2 -and $waechter5k) {        Melde 'ok' 'Fenster folgt der Arbeitsflaeche: Klemmfunktion einmal definiert, gerufen beim Aufbau und beim WorkArea-Wechsel'
    } else {
        if ($klemm5k -ne 1) { Schlecht "Klemme-FensterAnArbeitsfeld steht $klemm5k-mal statt einmal (Doppel-Fassungen laufen auseinander)" }
        if ($klemmRufe5k -lt 2) { Schlecht 'Klemme-FensterAnArbeitsfeld wird nicht beim Aufbau UND vom WorkArea-Waechter gerufen' }
        if (-not $waechter5k) { Schlecht 'kein Waechter auf SystemParameters.StaticPropertyChanged - Aufloesungs-Aenderung zieht nicht nach' }
    }

    # (2) Verlauf-Typografie: Eintraege 2 px, Sitzungszeilen 2 px, Tageskoepfe
    #     bleiben 12/4 - und die Monoschrift nur im Lauf-Details-Feld.
    #     Der Funktionsumfang zaehlt (Hole-Funktion), nicht der gierige Text
    #     bis zur naechsten 'Cascadia Mono'-Stelle weit ausserhalb: Die
    #     Zeitschrift der Protokoll-Eintraege (Zeige-ProtokollAnsicht, $mono)
    #     ist die VORGEGEBENE Monoschrift der Protokoll-Ansicht und gehoert
    #     NICHT zur Sitzungszeile - sonst meldet die Probe einen Fund, der
    #     keiner ist (Probe-Fehler, nicht GUI-Fehler).
    $abstandEintrag5k = [regex]::Matches($guiText5k, 'Thickness\(0, 2, 0, 2\)').Count
    $abstandAlt5k = [regex]::Matches($guiText5k, 'Thickness\(0, 1, 0, 1\)').Count
    $fnSitzZeile5k = Hole-Funktion $Gui @('Neue-SitzZeile')
    $monoImVerlauf5k = if ($fnSitzZeile5k) { $fnSitzZeile5k -match 'Cascadia Mono|Consolas' } else { $false }
    if ($abstandEintrag5k -ge 2 -and $abstandAlt5k -eq 0) {
        Melde 'ok' 'Verlauf-Abstaende: Eintraege und Sitzungszeilen stehen mit 2 px, keine 1 px-Zeile mehr'
    } else {
        if ($abstandEintrag5k -lt 2) { Schlecht "Verlauf-Eintraege kleben: nur $abstandEintrag5k Absaetze mit 2 px" }
        if ($abstandAlt5k -gt 0) { Schlecht "alte 1 px-Abstaende noch da ($abstandAlt5k Stellen)" }
    }
    if (-not $monoImVerlauf5k) {
        Melde 'ok' 'Monoschrift bleibt auf Lauf-Details und zeichentreue Ausgaben beschraenkt, der Verlauf liest sich wie die Oberflaeche'
    } else {
        Schlecht 'Neue-SitzZeile setzt noch Monospace im Verlauf'
    }

    # (3) Netz um das Nachsehen: Starte-Nachsehen ruft Fuehre-Sicher-Aus.
    $fnNachsehen5k = Hole-Funktion $Gui @('Starte-Nachsehen')
    if ($fnNachsehen5k -and $fnNachsehen5k -match 'Fuehre-Sicher-Aus -Was') {
        Melde 'ok' 'Nachsehen steht im Netz: scheitert der Start, gibt Fuehre-Sicher-Aus die Klicksperre frei'
    } else {
        Schlecht 'Starte-Nachsehen ohne Fuehre-Sicher-Aus-Netz - Klicksperre kann ewig bleiben (Prueferfund GUI:2690)'
    }

    # (4) Waechter und Diagnose: Zeitgrenze als Konstante mit Kommentar, die
    #     Catches lesen Streams.Error und schreiben den Fehlertext weiter.
    $zeitgrenze5k = [regex]::Matches($guiText5k, '\$ZeitgrenzeMinuten\s*=\s*\d+').Count
    $streamsLesen5k = ([regex]::Matches($guiText5k, '\$n\.Ps\.Streams\.Error')).Count
    if ($zeitgrenze5k -ge 1 -and $streamsLesen5k -ge 2) {
        Melde 'ok' "Waechter steht: Zeitgrenze $zeitgrenze5k-mal als Konstante, $streamsLesen5k Catches lesen Streams.Error mit"
    } else {
        if ($zeitgrenze5k -lt 1) { Schlecht 'Zeitgrenze fehlt - haengender Kern blockiert weiter ohne Waechter' }
        if ($streamsLesen5k -lt 2) { Schlecht "Streams.Error wird nur in $streamsLesen5k Catches gelesen - Diagnose-Luecke offen" }
    }
}

# ── 5l. 3.3.22 (David, 16.12.2026): ein Hinweis, der wiederkehrt ────────────
# Gegen Attrappen, nach dem Muster von 5j/5k: geprueft wird der Wortlaut der
# Dateien. (1) Der kleine Toast ist weg, der Banner bleibt der einzige
# Hinweis. (2) Die "Spaeter"-Marke lebt nur in der Sitzung - der alte
# dauerhafte Eintrag im Zustand hat den Hinweis nach Schalter-Wechsel und
# Neustart fuer immer weggehalten (Davids Meldung). (3) Der Schalter aus
# lasst den letzten gemerkten Stand lesbar (kein -Zustand $null mehr).
if (Test-Path $Gui) {
    $guiText5l = Get-Content $Gui -Raw

    # (1) Toast weg, Banner da: kein Toast-Name, kein Takt, keine Meldungs-
    #     Funktion mehr - sonst plopt der Doppel-Hinweis beim Start wieder.
    $toastReste5l = @('ToastNeueFassung', 'TxtToastNeueFassung', 'ToastTakt', 'Zeige-FassungMeldung', 'Verstecke-Toast') |
        Where-Object { $guiText5l -match [regex]::Escape($_) }
    if (-not $toastReste5l -and $guiText5l -match 'x:Name="BannerNeueFassung"') {
        Melde 'ok' 'Doppel-Hinweis aus: nur der Banner bleibt, das kleine Feld ist weg'
    } else {
        if ($toastReste5l) { Schlecht "Toast-Reste im GUI: $($toastReste5l -join ', ')" }
        if (-not ($guiText5l -match 'x:Name="BannerNeueFassung"')) { Schlecht 'BannerNeueFassung fehlt im XAML - gar kein Hinweis mehr' }
    }
    # Textschluessel des Toasts in BEIDEN Tabellen weg.
    $toastSchluessel5l = ([regex]::Matches((Get-Content $Sprach -Raw -Encoding UTF8), '"toast_weg"')).Count
    if ($toastSchluessel5l -eq 0) {
        Melde 'ok' 'Textschluessel des Toasts aus beiden Sprachtabellen entfernt'
    } else {
        Schlecht "toast_weg steht noch $toastSchluessel5l-mal in gui-sprache.ps1"
    }

    # (2) Spaeter nur fuer die Sitzung: die Anzeige prueft die Sitzungsmarke,
    #     der Zustand bekommt sie nicht mehr, der Schreibpfad raeumt alte
    #     Dauer-Eintraege weg.
    $fnZeige5l = Hole-Funktion $Gui @('Zeige-NeueFassung')
    if ($fnZeige5l -and $fnZeige5l -match 'AusgeblendetSitzung' -and $fnZeige5l -notmatch "Properties\['ausgeblendet'\]") {
        Melde 'ok' 'Hinweis kehrt zurueck: Zeige-NeueFassung prueft die Sitzungsmarke, nicht den dauerhaften Zustand'
    } else {
        Schlecht 'Zeige-NeueFassung liest noch die Dauer-Marke aus dem Zustand - Hinweis bleibt nach Schalter-Wechsel weg'
    }
    $spaeterSitzung5l = $guiText5l -match '\$script:AusgeblendetSitzung\s*=\s*\$script:NeueFassung\.Tag'
    $spaeterStaat5l = $guiText5l -match 'Schreibe-SelbstUpdateZustand[^\r\n]*\$script:NeueFassung\.Tag'
    if ($spaeterSitzung5l -and -not $spaeterStaat5l) {
        Melde 'ok' 'Spaeter blendet nur die laufende Sitzung aus; der Zustand traegt keine Dauer-Marke mehr'
    } else {
        if (-not $spaeterSitzung5l) { Schlecht 'Spaeter-Knopf setzt keine Sitzungsmarke' }
        if ($spaeterStaat5l) { Schlecht 'Spaeter-Knopf schreibt noch die Dauer-Marke in den Zustand' }
    }
    $stempelLeer5l = Hole-Funktion $Gui @('Ende-FassungsAbfrage')
    if ($stempelLeer5l -and $stempelLeer5l -match '\$aus\s*=\s*''''') {
        Melde 'ok' 'Prueflauf raeumt alte Dauer-Eintraege weg (ausgeblendet wird leer geschrieben)'
    } else {
        Schlecht 'Ende-FassungsAbfrage schreibt die alte Dauer-Marke weiter'
    }

    # (3) Schalter aus: der letzte Stand bleibt lesbar - der Handler uebergibt
    #     den echten Zustand, nicht $null.
    $ausZustand5l = [regex]::Matches($guiText5l, 'Zeige-SelbstUpdateStatus -Schalter \@{ Pruefen = \$false } -Zustand \$null').Count
    if ($ausZustand5l -eq 0) {
        Melde 'ok' 'Schalter aus zeigt den letzten gemerkten Stand weiter'
    } else {
        Schlecht "Schalter-aus-Zweig wirft den letzten Stand weg ($ausZustand5l Stelle(n) mit -Zustand `$null)"
    }
}

Write-Host ""
if ($Fehler.Count -eq 0) {
    Write-Host "Alles gruen ($($Zeilen.Count) Pruefungen)." -ForegroundColor Green
    exit 0
}
Write-Host "$($Fehler.Count) Fund(e):" -ForegroundColor Red
foreach ($f in $Fehler) { Write-Host "  - $f" -ForegroundColor Red }
exit 1
