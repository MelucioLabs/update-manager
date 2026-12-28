# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2025-2026 MelucioLabs / David Vaupel
# https://github.com/MelucioLabs/update-manager

<#
    Universal Update Manager — Fenster statt Konsole.

    WOFUER (David, 21.09.2026)
    Der Manager kann viel, sah aber aus wie ein Terminal, und genau das ist
    der Punkt, an dem man ihn niemandem weitergeben moechte. Hier liegt
    dieselbe Arbeit hinter einem Fenster: umlegen, einmal druecken, zusehen.

    WAS ER NICHT IST
    Keine zweite Fassung der Logik. Jede Aufgabe startet
    `universal-update-manager.ps1 -Auftrag <name>` als eigenen Prozess und
    zeigt dessen Ausgabe mit. Eine Oberflaeche, die die Update-Schritte selbst
    noch einmal beschreibt, laeuft vom Kern weg — beim Update-Manager ist
    genau das am 20.09.2026 passiert, als zwei Fassungen nebeneinander lagen.

    WARUM EIN EIGENER PROZESS UND KEIN RUNSPACE
    Weil die Update-Funktionen Write-Host benutzen und externe Programme
    aufrufen. Deren Ausgabe faengt man aus einem Kindprozess zuverlaessig ab;
    Write-Host in einen Runspace umzubiegen ist eine Bastelei, die bei jedem
    zweiten Werkzeug bricht.

    ZWEI DINGE, DIE BEIM ERSTEN ANLAUF FALSCH WAREN (21.09.2026, Davids Bild)

    1. DIESE DATEI BRAUCHT EIN BOM. Ohne Byte Order Mark liest Windows
       PowerShell 5.1 eine .ps1 als Windows-1252, und aus "geprüft" wird
       "geprÃ¼ft". Die .bat startet `powershell`, also 5.1 — verlassen kann
       man sich hier nur auf das BOM. Wer die Datei mit einem Werkzeug
       bearbeitet, das BOM-los speichert, bringt den Fehler zurueck.

    2. UMSCHALTER, KEINE HAEKCHEN. Hausregel seit dem 14.08.2026: groessere
       Trefferflaeche, der Zustand ist auf einen Blick da, und es liest sich
       wie eine Entscheidung statt wie Kleingedrucktes.
#>

param(
    # Fuer den Blindtest in der Werkstatt: baut das Fenster auf, prueft, dass
    # alle benannten Elemente da sind, und beendet sich. Oeffnet nichts.
    [switch]$NurPruefen,

    # Hell oder dunkel von Hand. Vorgabe ist 'system': Dann entscheidet die
    # Windows-Einstellung. Die beiden anderen Werte sind fuer den Blindtest da
    # (beide Paletten pruefen, ohne an der Systemeinstellung zu drehen) und
    # fuer den Fall, dass jemand es dauerhaft anders will.
    [ValidateSet('system','hell','dunkel')]
    [string]$Erscheinung = 'system',

    # Legt ein Bild des Fensters ab, ohne es zu oeffnen. Dafuer da, dass man
    # eine Aenderung am Aussehen ansehen kann, ohne den Manager zu starten —
    # und dass sich hell und dunkel nebeneinanderlegen lassen.
    [string]$Abbild,

    # Wie -NurPruefen, aber es wartet auf das Nachladen: Hardware und
    # Aufgabenplanung werden nebenher geholt, und dieser Lauf prueft, dass sie
    # wirklich im Fenster ANKOMMEN. Ohne das waere der einzige automatische
    # Test blind fuer genau den Teil, der zuletzt umgebaut wurde. Oeffnet
    # nichts: Das Fenster bleibt ungezeigt, die Nachrichtenschleife wird von
    # Hand gedreht.
    [switch]$Selbsttest,

    # Sprache der Oberflaeche, de oder en. Leer heisst: aus
    # update-config.local.json / update-config.json lesen, Standard Deutsch.
    # Die Probe ruft das Fenster in beiden Sprachen auf; im Fenster selbst
    # schaltet der Punkt in den Einstellungen um.
    [ValidateSet('', 'de', 'en')]
    [string]$Sprache = '',

    # Restart WITHOUT the opening check (Leiti order, 13.12.2026): set only
    # by Starte-FensterNeu on a language switch. The restarted window shows
    # the cached check stand instead of looking again — the language is
    # cosmetics, the stand is knowledge, and one must not touch the other.
    [switch]$OhneAutoPruefung,

    # Workshop override for the probe ONLY: points the cached-check file at
    # a temp copy, so the opening card can be measured without touching this
    # machine's real stand. Empty (the normal case) means: ProgramData, as
    # installed.
    [string]$PruefstandDatei = '',

    # Workshop override for the probe ONLY (3.3.23): points the log file at
    # a temp copy, so the opening card of the last silent run can be measured
    # without touching this machine's real log. Empty (the normal case)
    # means: ProgramData, as installed.
    [string]$LogDatei = ''
)

# ============================================
# VERSION
# ============================================
# Dieselbe Zahl steht in universal-update-manager.ps1. Der Release-Workflow
# (.github/workflows/release.yml) bricht ab, wenn der Tag v<Version> nicht zu
# BEIDEN Konstanten passt; das Setup bekommt sie von dort. Grundlage fuer das
# spaetere Selbst-Update (SELBST-UPDATE.md).
$UpdaterVersion = '3.3.23'

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$SkriptOrdner = Split-Path -Parent $MyInvocation.MyCommand.Path
$Kern         = Join-Path $SkriptOrdner 'universal-update-manager.ps1'
# Dieselbe PowerShell, die dieses Fenster traegt, startet auch den Kern.
# (In der Arbeits-Sitzung heisst dieselbe Angabe `$Exe`; hier braucht es sie
# auch ausserhalb, fuer die kurzen Abfragen zwischendurch.)
$ExePfad      = (Get-Process -Id $PID).Path
$LogPfad      = Join-Path $env:ProgramData 'UpdateManager\universal-update-manager.log'
# Workshop-Override (-LogDatei, nur fuer die Probe): lenkt ALLE Log-Lese- und
# -Schreibwege auf die angegebene Datei, damit die Oeffnungs-Karte des stillen
# Laufs messbar ist, ohne die echten Protokoll dieser Maschine anzufassen.
if ($LogDatei) { $LogPfad = $LogDatei }

# Marker des Kerns: Das Fenster zaehlt die Zeilen, die der Kern mit
# [Sicherheitsrelevant] schreibt, und zeigt die Zahl in der Ergebniskarte.
# Damit Fensterzaehlung und Protokoll-Warnung des Kerns nicht auseinander-
# laufen, kommt das Suchmuster aus der Sprachtabelle des Kerns selbst
# ($T['check_sicher_kenn'], Deutsch wie Englisch) und steht hier nicht als
# Kopie. Ohne Lesetreffer wird nichts gezaehlt — die Karte sagt dann auch
# nichts, statt eine erfundene Zahl zu zeigen.
try {
    $kernTabelle = Get-Content -LiteralPath $Kern -Raw -ErrorAction Stop
    $kenn = @([regex]::Matches($kernTabelle, '(?m)"check_sicher_kenn"\s*=\s*"\[([^\]]+)\]"') |
        ForEach-Object { [regex]::Escape($_.Groups[1].Value) } | Select-Object -Unique)
    $SicherKennMuster = if ($kenn.Count -gt 0) { '^\s*\[(' + ($kenn -join '|') + ')\]' } else { $null }
} catch {
    $SicherKennMuster = $null
}

# Selbst-Update (SELBST-UPDATE.md): eigene Datei, nur Funktionen. Fehlt sie
# oder laesst sie sich nicht laden, bleibt das Fenster ohne diese Zeile, es
# geht nichts anderes kaputt.
$SelbstUpdateDatei   = Join-Path $SkriptOrdner 'selbst-update.ps1'
$SelbstUpdateZustand = Join-Path $env:ProgramData 'UpdateManager\selbst-update.json'
$SelbstUpdateOrdner  = Join-Path $env:ProgramData 'UpdateManager\setup'
# Stand der letzten Pruefung (Feldtest 26.11.2026), gleiche Sorte Datei wie
# selbst-update.json: kleine Maschine-Sache in ProgramData, nicht im Ordner
# neben den Skripten. Der Workshop-Override (-PruefstandDatei, nur fuer die
# Probe) lenkt sie auf eine Temp-Kopie; der normale Lauf liest ProgramData.
$PruefstandOverride = [bool]$PruefstandDatei
if (-not $PruefstandDatei) {
    $PruefstandDatei = Join-Path $env:ProgramData 'UpdateManager\pruefstand.json'
}
# How old a cached check may be before a start looks again (Leiti order,
# 13.12.2026): the machine stays the same machine, so a start SHOWS the
# stand; only a stale one (older than this many hours, or none at all)
# justifies an automatic check. BtnPruefen and the nightly run always do.
$PruefstandMaxStunden = 24
# Kennung des laufenden Fensters (Feldtest 26.11.2026, Punkt 1): Der Starter
# (.vbs) fragt sonst die Kommandozeile per WMI ab; bei einem ERHOEHTEN
# Fenster liest er die als nicht erhöhter Prozess nicht (CommandLine = NULL),
# wartete vergebens und meldete Fehler, waehrend das Fenster längst offen
# war. Hier schreibt die Oberflaeche selbst ihre Prozess-ID hin und nimmt
# die Datei beim Schließen mit; der Starter liest sie und prueft die PID
# (die bleibt auch bei erhoehten Prozessen sichtbar).
$GuiPidDatei = Join-Path $env:ProgramData 'UpdateManager\gui.pid'
# Protokoll-Ansicht (protokoll-ansicht.ps1): reine Funktionen. Fehlt die Datei,
# bleibt die Karte bei "Wird gelesen" und das Protokoll oeffnet wie frueher.
$AnsichtDatei   = Join-Path $SkriptOrdner 'protokoll-ansicht.ps1'
$AnsichtGeladen = $false
if (Test-Path $AnsichtDatei) {
    try { . $AnsichtDatei; $AnsichtGeladen = $true } catch { }
}
$SelbstUpdateGeladen = $false
if (Test-Path $SelbstUpdateDatei) {
    try { . $SelbstUpdateDatei; $SelbstUpdateGeladen = $true } catch { }
}

# Sprache und lokale Einstellungen (gui-sprache.ps1). Ohne das Modul kann das
# Fenster keine Texte aufbauen: sauber abbrechen statt halb zu rendern.
$SprachDatei = Join-Path $SkriptOrdner 'gui-sprache.ps1'
if (-not (Test-Path $SprachDatei)) {
    [System.Windows.MessageBox]::Show(
        "Language module missing: $SprachDatei", 'Universal Update Manager') | Out-Null
    exit 1
}
. $SprachDatei
if (-not (Test-Path $Kern)) {
    [System.Windows.MessageBox]::Show(($T['kern_fehlt_format'] -f $Kern), 'Universal Update Manager') | Out-Null
    exit 1
}

# Reihenfolge: Parameter schlaegt gespeicherte Wahl, gespeicherte Wahl
# schlaegt Vorgabe Deutsch (die im Seed von update-config.json steht).
$GuiKonfig = Lies-GuiKonfig -Ordner $SkriptOrdner
if (-not $Sprache) { $Sprache = $GuiKonfig.Sprache }
$T = Get-GuiSprachTabelle -Code $Sprache

# ERHOEHUNG ZUR LAUFZEIT PRUEFEN, nicht per `#Requires` (22.09.2026).
#
# Zwei Gruende. Erstens ist `#Requires -RunAsAdministrator` eine Aussage ueber
# die ganze Datei — auch ueber `-NurPruefen`, das nur das Fenster aufbaut und
# nichts anfasst. Der einzige automatische Test dieser Oberflaeche liess sich
# damit ohne erhoehte Sitzung gar nicht starten, und ein Test, den man nicht
# eben laufen lassen kann, laeuft nicht.
#
# Zweitens ist die Meldung von `#Requires` eine rote Konsolenzeile. Die .bat
# startet ohne Konsolenfenster: Wer die Oberflaeche ohne Rechte startet, sieht
# NICHTS. Ein Fenster, das sagt, was fehlt, ist die ehrlichere Antwort.
# Die drei Werkstatt-Laeufe (-NurPruefen, -Abbild, -Selbsttest) aendern
# nichts und duerfen deshalb ohne Rechte laufen. Der Selbsttest hat beim
# ersten Anlauf genau hier gehangen: Er lief in die Meldung hinein, und ein
# MessageBox wartet auf einen Klick, den in einem Testlauf niemand macht.
if (-not $NurPruefen -and -not $Abbild -and -not $Selbsttest) {
    $ich = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $ich.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        [System.Windows.MessageBox]::Show($T['start_rechte_meldung'], 'Universal Update Manager') | Out-Null
        exit 1
    }
}

# ============================================================================
#  Fensterbeschreibung
#
#  Linksbuendig, nicht zentriert: Eine Liste mit Beschriftungen wird an ihrer
#  linken Kante gelesen, und fuenf mittig schwebende Zeilen zwingen das Auge
#  bei jeder Zeile neu auf die Suche. Mittig steht nur, was fuer sich steht —
#  hier nichts. Die Knopfreihe bleibt rechts und haelt die Hausregel ein:
#  erst der Rueckzug, dann die bestaetigende Handlung, in dieser Reihenfolge
#  auch im Markup, damit Tabulator und Blick dasselbe finden.
# ============================================================================
$xamlText = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Universal Update Manager" Height="800" Width="820" MinHeight="640" MinWidth="720"
        WindowStartupLocation="CenterScreen" Background="__GRUND__">
  <Window.Resources>
    <!-- Farben an einer Stelle, damit eine Umfaerbung eine Zeile ist;
         hier stehen ALLE Hex-Werte des Fensters, der Rest des XAML liest
         nur noch Ressourcen (das Gegenstueck zu CSS Custom Properties). -->
    <!-- Die Hausmarke von MelucioLabs ist LILA (Davids Klarstellung
         21.09.2026). In melucio-theme.css steht das als Accent-Token
         (#7C6AF5, hell #A99EF8); das Gruen daneben heisst dort zwar
         "primary", meint aber die Aktionsfarbe des Portals, nicht die
         Marke. Wer nur die Token-Namen liest, greift hier daneben.
         (Kein doppelter Bindestrich in XML-Kommentaren, der bricht sie.)

         Die Werte selbst stehen NICHT mehr hier, sondern als Platzhalter:
         Welche Palette eingesetzt wird, entscheidet weiter unten die
         Windows-Einstellung "App-Modus". Siehe den Block "Hell oder
         dunkel". NEU im GUI-Neubau: Rand und AkzentKnopfP kommen
         ebenfalls aus melucio-theme.css, naemlich aus dem Rand-Token
         (border) und aus dem dunkleren Akzent-Token (accent-dark),
         jeweils die Werte der hellen und der dunklen Palette. -->
    <SolidColorBrush x:Key="Akzent"       Color="__AKZENT__"/>
    <SolidColorBrush x:Key="AkzentText"   Color="__AKZENTTEXT__"/>
    <!-- AkzentFlaeche: Banner-Grund des Selbst-Update-Hinweises (Leiti-
         Auftrag 13.12.2026), ein Lila-Schimmer statt der vollen Flaeche:
         Schrift bleibt Schrift (15,5:1 hell / 12,5:1 dunkel), der Akzent-
         Rahmen bleibt Flaeche (3,5:1). -->
    <SolidColorBrush x:Key="AkzentFlaeche" Color="__AKZENTFLAECHE__"/>
    <SolidColorBrush x:Key="AkzentKnopf"  Color="__AKZENTKNOPF__"/>
    <SolidColorBrush x:Key="AkzentKnopfH" Color="__AKZENTKNOPFH__"/>
    <SolidColorBrush x:Key="AkzentKnopfP" Color="__AKZENTKNOPFP__"/>
    <SolidColorBrush x:Key="Schrift"      Color="__SCHRIFT__"/>
    <SolidColorBrush x:Key="SchriftLei"   Color="__SCHRIFTLEI__"/>
    <SolidColorBrush x:Key="Karte"        Color="__KARTE__"/>
    <SolidColorBrush x:Key="Tief"         Color="__TIEF__"/>
    <SolidColorBrush x:Key="Bahn"         Color="__BAHN__"/>
    <SolidColorBrush x:Key="Rand"         Color="__RAND__"/>
    <SolidColorBrush x:Key="RandStark"    Color="__RANDSTARK__"/>
    <SolidColorBrush x:Key="Gut"          Color="__GUT__"/>
    <SolidColorBrush x:Key="Schlecht"     Color="__SCHLECHT__"/>
    <SolidColorBrush x:Key="Warn"         Color="__WARN__"/>

    <Style TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource Schrift}"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
    </Style>

    <!-- Der Umschalter. Haken waeren kleiner und wuerden sich wie
         Kleingedrucktes lesen; hier ist der Zustand die Hauptsache. -->
    <Style x:Key="Schalter" TargetType="CheckBox">
      <Setter Property="Foreground" Value="{StaticResource Schrift}"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border Background="Transparent" Padding="0,9" MinHeight="44">
              <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                <Border x:Name="Bahn" Width="48" Height="26" CornerRadius="13"
                        Background="{StaticResource Bahn}">
                  <Ellipse x:Name="Knauf" Width="20" Height="20" Fill="__KNAUF__"
                           HorizontalAlignment="Left" Margin="3,0,0,0"/>
                </Border>
                <TextBlock x:Name="Symbol" Text="{TemplateBinding Tag}" FontSize="16" Foreground="{StaticResource AkzentText}"
                           FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets"
                           Margin="14,0,8,0" VerticalAlignment="Center"/>
                <ContentPresenter VerticalAlignment="Center"/>
              </StackPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Bahn" Property="Background" Value="{StaticResource Akzent}"/>
                <Setter TargetName="Knauf" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="Knauf" Property="Margin" Value="0,0,3,0"/>
                <Setter TargetName="Knauf" Property="Fill" Value="White"/>
              </Trigger>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bahn" Property="BorderBrush" Value="{StaticResource AkzentText}"/>
                <Setter TargetName="Bahn" Property="BorderThickness" Value="1"/>
              </Trigger>
              <!-- Tastaturfokus bekommt denselben Ring wie der Beruehrungszustand. -->
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Bahn" Property="BorderBrush" Value="{StaticResource AkzentText}"/>
                <Setter TargetName="Bahn" Property="BorderThickness" Value="1"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.65"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Knoepfe: abgerundet, deutliche Flaeche, 44px Mindesthoehe und
         -breite (Touch-Regel). Jede Sorte traegt einen sichtbaren Rand,
         hellt sich bei Beruehrung auf und zeigt beim Tastaturfokus einen
         Fokus-Ring in der Akzentfarbe — ein Knopf, der wie Fliesstext
         aussieht, wird nicht als Knopf gelesen (Davids Befund 25.11.). -->
    <Style x:Key="KnopfLeise" TargetType="Button">
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Foreground" Value="{StaticResource Schrift}"/>
      <Setter Property="Background" Value="__KNOPF__"/>
      <Setter Property="BorderBrush" Value="{StaticResource RandStark}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="MinWidth" Value="44"/>
      <Setter Property="MinHeight" Value="44"/>
      <Setter Property="Margin" Value="8,0,0,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Flaeche" Background="{TemplateBinding Background}"
                    BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}"
                    CornerRadius="8" Padding="20,10">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Flaeche" Property="Background" Value="__KNOPFHOVER__"/>
                <Setter TargetName="Flaeche" Property="BorderBrush" Value="{StaticResource AkzentText}"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Flaeche" Property="BorderBrush" Value="{StaticResource AkzentText}"/>
                <Setter TargetName="Flaeche" Property="BorderThickness" Value="2"/>
              </Trigger>
              <!-- Tastaturfokus: eigener Ring, weil die Standard-Fokuslinie
                   in einer eigenen Vorlage nicht sichtbar ist. -->
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Flaeche" Property="BorderBrush" Value="{StaticResource AkzentText}"/>
                <Setter TargetName="Flaeche" Property="BorderThickness" Value="2"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.65"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Der primaere Knopf ("Aktualisieren", ganz rechts in der Reihe): die
         einzige gefuellte Flaeche in der Reihe, damit von selbst das Auge
         dort landet. -->
    <Style x:Key="KnopfStark" TargetType="Button" BasedOn="{StaticResource KnopfLeise}">
      <Setter Property="Background" Value="{StaticResource AkzentKnopf}"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="BorderBrush" Value="{StaticResource AkzentText}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Flaeche" Background="{TemplateBinding Background}"
                    BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}"
                    CornerRadius="8" Padding="24,10">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Flaeche" Property="Background" Value="{StaticResource AkzentKnopfH}"/>
                <Setter TargetName="Flaeche" Property="BorderBrush" Value="{StaticResource AkzentKnopfH}"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Flaeche" Property="Background" Value="{StaticResource AkzentKnopfP}"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Flaeche" Property="BorderBrush" Value="{StaticResource AkzentText}"/>
                <Setter TargetName="Flaeche" Property="BorderThickness" Value="2"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.65"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Symbole: eine Schrift, ein Strich. Segoe Fluent Icons (Windows 11),
         sonst Segoe MDL2 Assets (Windows 10); keine Emoji. -->
    <Style x:Key="Symbol" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="20"/>
      <Setter Property="Foreground" Value="{StaticResource AkzentText}"/>
    </Style>
    <Style x:Key="SymbolKnopf" TargetType="TextBlock" BasedOn="{StaticResource Symbol}">
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="Foreground" Value="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}"/>
    </Style>

    <!-- Kleine Karte, die sich anklicken laesst. Tastaturfokus: Rahmen in der
         Akzentfarbe (die Standard-Fokuslinie fehlt in einer eigenen Vorlage).
         Bei Beruehrung zusaetzlich ein Rand, damit die Kachel nicht nur
         heller, sondern klar als Angriffsflaeche lesbar ist. -->
    <Style x:Key="Kachel" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="MinWidth" Value="44"/>
      <Setter Property="MinHeight" Value="96"/>
      <Setter Property="Background" Value="{StaticResource Karte}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Flaeche" Background="{TemplateBinding Background}" BorderBrush="Transparent"
                    BorderThickness="2" CornerRadius="12" Padding="14,12">
              <ContentPresenter HorizontalAlignment="Left" VerticalAlignment="Top"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Flaeche" Property="Background" Value="__KNOPFHOVER__"/>
                <Setter TargetName="Flaeche" Property="BorderBrush" Value="{StaticResource RandStark}"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Flaeche" Property="BorderBrush" Value="{StaticResource AkzentText}"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Flaeche" Property="BorderBrush" Value="{StaticResource AkzentText}"/>
              </Trigger>
              <!-- Click lock (Chip 49): a locked tile shows the state. -->
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.65"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid Margin="22">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

  <!-- Banner neue Fassung (Leiti-Auftrag 13.12.2026, Punkt 2): Eine neue
       Fassung darf nicht als Textzeile untergehen. Der Banner steht ganz
       oben ueber allem, in der Marken-Farbe, und bleibt stehen, bis
       installiert oder "Später" gedrueckt wurde. Eingeblendet wird er erst,
       wenn eine neuere Fassung existiert. -->
  <Border x:Name="BannerNeueFassung" Grid.Row="0" CornerRadius="12" Margin="0,0,0,14"
          Background="{StaticResource AkzentFlaeche}" BorderBrush="{StaticResource Akzent}"
          BorderThickness="2" Padding="16,12" Visibility="Collapsed">
    <WrapPanel x:Name="ZeileNeueFassung" Orientation="Horizontal">
      <TextBlock Style="{StaticResource Symbol}" Text="&#xE896;" Foreground="{StaticResource AkzentText}"
                 VerticalAlignment="Center" Margin="0,0,10,0"/>
      <TextBlock x:Name="TxtNeueFassung" FontSize="14" FontWeight="SemiBold"
                 Foreground="{StaticResource Schrift}" VerticalAlignment="Center"
                 Margin="0,0,12,0" TextWrapping="Wrap"/>
      <TextBlock FontSize="12" VerticalAlignment="Center" Margin="0,0,12,0">
        <Hyperlink x:Name="LinkNeueFassung" NavigateUri="https://meluciolabs.de/update"
                   Foreground="{StaticResource AkzentText}">__T_was_ist_neu__</Hyperlink>
      </TextBlock>
      <TextBlock x:Name="TxtLinkSeite" FontSize="12" VerticalAlignment="Center" Margin="0,0,12,0">
        <Hyperlink x:Name="LinkUpdateSeite" NavigateUri="https://meluciolabs.de/update"
                   Foreground="{StaticResource AkzentText}">__T_herunterladen__</Hyperlink>
      </TextBlock>
      <Button x:Name="BtnNeueFassung" Style="{StaticResource KnopfLeise}" Margin="0,0,8,0"
              Content="__T_neue_fassung_knopf__" Visibility="Collapsed"/>
      <Button x:Name="BtnFassungSpaeter" Style="{StaticResource KnopfLeise}" Margin="0" Content="__T_spaeter__"/>
    </WrapPanel>
  </Border>

  <!-- Responsive Fassung (Chip 49, David, 25.11.2026): Der INHALT der
       Seiten 0 bis 4 laeuft in einem ScrollViewer, die Knopfreihe haengt
       AUSSERHALB davon und bleibt dadurch auch auf kleinen Screens (Laptop,
       Querformat) immer sichtbar. Die Fensterhoehe wird beim Aufbau an das
       Arbeitsfeld geklemmt (SystemParameters.WorkArea, siehe unten) - je
       nach Aufloesung, nicht einfach groesser. -->
  <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="0,0,2,0">
  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Kopf: Markenstreifen links, damit die Farbe nicht nur am Knopf hängt -->
    <StackPanel Grid.Row="0" Orientation="Horizontal" Margin="0,0,0,18">
      <Border Width="5" CornerRadius="3" Background="{StaticResource Akzent}" Margin="0,2,14,2"/>
      <StackPanel>
        <!-- WrapPanel, nicht StackPanel: Auf einem schmalen Fenster rutscht
             die Herkunftszeile unter den Titel, statt abgeschnitten zu
             werden. Beide unten ausgerichtet, damit sie auf einer
             Schriftlinie sitzen. -->
        <WrapPanel Orientation="Horizontal">
          <TextBlock Text="Universal Update Manager" FontSize="23" FontWeight="SemiBold"
                     Foreground="{StaticResource AkzentText}" VerticalAlignment="Bottom"/>
          <TextBlock FontSize="12" Foreground="{StaticResource SchriftLei}"
                     Margin="12,0,0,5" VerticalAlignment="Bottom">
            <Run Text="__T_bereitgestellt_von__ "/><Hyperlink x:Name="LinkMelucio"
                 NavigateUri="https://meluciolabs.de"
                 Foreground="{StaticResource AkzentText}">MelucioLabs</Hyperlink>
          </TextBlock>
        </WrapPanel>
        <TextBlock x:Name="TxtHardware" Text="__T_hardware_bekannt__" FontSize="12"
                   Foreground="{StaticResource SchriftLei}" Margin="0,5,0,0" TextWrapping="Wrap"/>
        <!-- Der nächtliche Lauf ist sonst unsichtbar: Er läuft ohne Fenster,
             und wer nicht von sich aus das Protokoll öffnet, erfährt nie, ob
             er etwas getan hat oder seit Wochen scheitert. -->
        <TextBlock x:Name="TxtLetzterLauf" Text="" FontSize="12"
                   Foreground="{StaticResource SchriftLei}" Margin="0,3,0,0" TextWrapping="Wrap"/>
        <!-- Zuletzt geprueft (Feldtest 26.11.2026): jede beendete Pruefung,
             auch die automatische beim Oeffnen, schreibt ihren Stand hier
             hinein. Ungeprueft steht die Zeile nicht da. -->
        <TextBlock x:Name="TxtLetztePruefung" Text="" FontSize="12"
                   Foreground="{StaticResource SchriftLei}" Margin="0,3,0,0" TextWrapping="Wrap"
                   Visibility="Collapsed"/>
      </StackPanel>
    </StackPanel>

    <StackPanel Grid.Row="1">
    <!-- Kurzer Sicherheits-Hinweis (3.3.19): eine Zeile oben, mehr verspricht
         die Uebersicht nicht; Details stehen unten und im Protokoll. -->
    <TextBlock x:Name="TxtHinweisBereit" Text="__T_protokoll_bereit__" FontSize="12"
               Foreground="{StaticResource SchriftLei}" TextWrapping="Wrap" Margin="2,0,0,8"/>
    <!-- Standardansicht kurz (Davids Frage 08.10.2026, ob das Fenster so
         ausfuehrlich zeigen muss, was es tut): eine Zahl, ein Satz. Alles
         Weitere steht unter "Details". Farbe und Zeichen tragen zusammen. -->
    <Grid Margin="0,0,0,10">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <Border x:Name="KarteErgebnis" Grid.Column="0" Background="{StaticResource Karte}" BorderBrush="{StaticResource Rand}" BorderThickness="1"
              CornerRadius="12" Margin="0,0,10,0" MinHeight="96">
        <Grid>
          <Border x:Name="StreifenErgebnis" Width="5" HorizontalAlignment="Left" CornerRadius="11,0,0,11"
                  Background="{StaticResource SchriftLei}"/>
          <StackPanel Margin="18,12,12,12">
            <TextBlock x:Name="TxtIconErgebnis" Style="{StaticResource Symbol}" Text="&#xE895;"/>
            <TextBlock x:Name="TxtZahl" Text="" FontSize="26" FontWeight="SemiBold" Margin="0,6,0,0"
                       Foreground="{StaticResource SchriftLei}" AutomationProperties.Name="__T_ergebnis_zahl__"/>
            <TextBlock Text="__T_updates_letzter_lauf__" FontSize="12" Foreground="{StaticResource SchriftLei}" TextWrapping="Wrap"/>
          </StackPanel>
        </Grid>
      </Border>
      <Button x:Name="KachelEinstellungen" Grid.Column="1" Style="{StaticResource Kachel}" Margin="0,0,10,0"
              AutomationProperties.Name="__T_einstellungen_umschalten__">
        <StackPanel>
          <TextBlock Style="{StaticResource Symbol}" Text="&#xE713;"/>
          <!-- Captions instead of running statistics (Chip 49, David,
               25.11.2026): the tile says WHAT it is, not how many; the
               places to read numbers live behind the tiles. -->
          <TextBlock Text="__T_einstellungen_titel__" FontSize="20" FontWeight="SemiBold" Margin="0,8,0,0" TextWrapping="Wrap" Foreground="{StaticResource Schrift}"/>
          <TextBlock Text="__T_quellen_aktiv__" FontSize="12" Foreground="{StaticResource SchriftLei}"/>
        </StackPanel>
      </Button>
      <Button x:Name="KachelVerlauf" Grid.Column="2" Style="{StaticResource Kachel}"
              AutomationProperties.Name="__T_verlauf_umschalten__">
        <StackPanel>
          <TextBlock Style="{StaticResource Symbol}" Text="&#xE81C;"/>
          <TextBlock Text="__T_verlauf__" FontSize="20" FontWeight="SemiBold" Margin="0,8,0,0" TextWrapping="Wrap" Foreground="{StaticResource Schrift}"/>
          <!-- Tafel 584, Feldtest 596: ONE card for BOTH horizons, so the
               tile row carries a single Verlauf tile; the log lives in the
               same card, there is no second Protokolle tile. -->
          <TextBlock Text="__T_verlauf_zeitraum__" FontSize="12" Foreground="{StaticResource SchriftLei}"/>
        </StackPanel>
      </Button>
    </Grid>
    <StackPanel Margin="2,0,0,14">
      <TextBlock x:Name="TxtErgebnis" Text="__T_wird_gelesen__" FontSize="16" TextWrapping="Wrap"
                 Foreground="{StaticResource Schrift}"/>
      <TextBlock x:Name="TxtErgebnisZeit" Text="" FontSize="12" Margin="0,3,0,0" TextWrapping="Wrap"
                 Foreground="{StaticResource SchriftLei}"/>
    </StackPanel>
    <!-- Kompakte Quellen-Ergebnisse (3.3.19): je Quelle eine Zeile, normale
         Schrift, Farben wie das Ergebnis. Gefuellt wird das Feld am Laufende
         aus den __ERGEBNIS-Zeilen des Kerns; weg aus dem sichtbaren Ablauf
         sind Konfig-/Voraussetzungs-/Hardware-Zeilen und Banner (Filter in
         Schreibe), die Roh-Ausgabe bleibt im Details-Feld unten und im
         Protokoll. -->
    <StackPanel x:Name="PanelQuellenErgebnis" Margin="2,0,0,2"/>
    <Button x:Name="BtnLaufDetails" Style="{StaticResource KnopfLeise}" HorizontalAlignment="Left"
            Margin="2,2,0,12" Visibility="Collapsed"
            AutomationProperties.Name="__T_lauf_details_zeigen__">
      <StackPanel Orientation="Horizontal">
        <TextBlock Style="{StaticResource SymbolKnopf}" Text="&#xE70D;"/>
        <TextBlock x:Name="TxtBtnLaufDetails" Text="__T_lauf_details_zeigen__" Margin="8,0,0,0" VerticalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}"/>
      </StackPanel>
    </Button>
    <!-- Die Schalter stehen vorbelegt auf "alles" und sind selten anzufassen:
         zu, bis jemand sie sucht. -->
    <StackPanel x:Name="PanelEinstellungen" Visibility="Collapsed" Margin="0,0,0,12">
    <!-- Sprachwahl als ERSTES eigenes Feld der Einstellungen (Feldtest
         26.11.2026, Punkt 5); der Rest der Einstellungen folgt darunter. -->
    <Border Background="{StaticResource Karte}" BorderBrush="{StaticResource Rand}" BorderThickness="1"
            CornerRadius="12" Padding="20,14" Margin="0,8,0,0">
      <StackPanel>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <TextBlock Text="__T_sprache_label__" FontSize="14" VerticalAlignment="Center" Foreground="{StaticResource Schrift}"/>
          <Button x:Name="BtnSpracheDe" Style="{StaticResource KnopfLeise}" Margin="14,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="Deutsch"/>
          </Button>
          <Button x:Name="BtnSpracheEn" Style="{StaticResource KnopfLeise}" Margin="8,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="English"/>
          </Button>
        </StackPanel>
        <TextBlock Text="__T_sprache_hinweis__" FontSize="12" Foreground="{StaticResource SchriftLei}"
                   TextWrapping="Wrap" Margin="0,8,0,0"/>
      </StackPanel>
    </Border>

    <Border Background="{StaticResource Karte}" BorderBrush="{StaticResource Rand}" BorderThickness="1"
            CornerRadius="12" Padding="20,14" Margin="0,8,0,0">
      <StackPanel>
        <TextBlock Text="__T_was_pruefen__" FontSize="14" FontWeight="SemiBold"
                   Foreground="{StaticResource SchriftLei}" Margin="0,0,0,4"/>
        <CheckBox x:Name="ChkWinget"  Style="{StaticResource Schalter}" Tag="&#xE8F1;" IsChecked="True"
                  Content="__T_schalter_winget__"/>
        <CheckBox x:Name="ChkChoco"   Style="{StaticResource Schalter}" Tag="&#xE7B8;" IsChecked="True"
                  Content="__T_schalter_choco__"/>
        <CheckBox x:Name="ChkWindows" Style="{StaticResource Schalter}" Tag="&#xE770;" IsChecked="True"
                  Content="__T_schalter_windows__"/>
        <CheckBox x:Name="ChkStore"   Style="{StaticResource Schalter}" Tag="&#xE8A1;" IsChecked="True"
                  Content="__T_schalter_store__"/>
        <CheckBox x:Name="ChkTreiber" Style="{StaticResource Schalter}" Tag="&#xE950;" IsChecked="True"
                  Content="__T_schalter_treiber__"/>
        <!-- Intel-Auto-Install (13.12.2026): gehoert logisch zu den
             Hersteller-Werkzeugen (seit 3.3.19 auch sichtbar: faellt deren
             Zeile weg, faellt dieser Schalter mit weg), steht aber seit
             3.3.19 bündig unter den anderen Schaltern; die 36px-Einrueckung
             brach die Flucht (Davids Screenshot zu 3.3.18). Vorgabe AUS.
             Der DSA-Dienst scannt immer, dieser Schalter entscheidet nur,
             ob der naechtliche Lauf auch INSTALLIERT — Treiber-Installation
             ist kein stiller Vorgang. -->
        <CheckBox x:Name="ChkIntelAuto" Style="{StaticResource Schalter}" Tag="&#xE896;" IsChecked="False"
                  Content="__T_schalter_intel_auto__"/>
        <TextBlock x:Name="TxtQuellenFehlen" Text="__T_quellen_fehlen__" FontSize="12"
                   Foreground="{StaticResource SchriftLei}" TextWrapping="Wrap"
                   Margin="0,4,0,0" Visibility="Collapsed"/>
        <TextBlock Text="__T_schalter_dauerhaft__" FontSize="12" Foreground="{StaticResource SchriftLei}"
                   TextWrapping="Wrap" Margin="0,4,0,0"/>
        <!-- Die nächtliche Uhrzeit gehört hierher und nicht ins alte
             Konsolenmenü: Wer hier steht, will einstellen, was der Manager
             tut — und die Frage "wann von selbst" ist dieselbe Frage wie
             "was". Sie steht am Ende des Blocks, weil sie seltener
             angefasst wird als die Schalter darüber. -->
        <Border Height="1" Background="{StaticResource Bahn}" Opacity="0.35" Margin="0,14,0,10"/>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <TextBlock Text="__T_naechtlich__" FontSize="14" VerticalAlignment="Center" Foreground="{StaticResource Schrift}"/>
          <TextBox x:Name="TxtZeit" Text="04:00" Width="72" Margin="10,0,0,0" MinHeight="36"
                   FontSize="14" MaxLength="5" TextAlignment="Center"
                   VerticalContentAlignment="Center" BorderThickness="1"
                   BorderBrush="{StaticResource RandStark}"
                   Background="{StaticResource Karte}" Foreground="{StaticResource Schrift}"
                   CaretBrush="{StaticResource Schrift}" Padding="6,4"/>
          <TextBlock Text="__T_uhr__" FontSize="14" Margin="8,0,0,0" VerticalAlignment="Center" Foreground="{StaticResource Schrift}"/>
          <Button x:Name="BtnZeit" Style="{StaticResource KnopfLeise}"
                  Margin="14,0,0,0">
          <StackPanel Orientation="Horizontal">
            <TextBlock Style="{StaticResource SymbolKnopf}" Text="&#xE73E;"/>
            <TextBlock x:Name="TxtBtnZeit" Text="__T_uebernehmen__" Margin="8,0,0,0" VerticalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}"/>
          </StackPanel>
        </Button>
        </StackPanel>
        <TextBlock x:Name="TxtAufgabe" Text="" FontSize="12" Margin="0,8,0,0"
                   TextWrapping="Wrap" Foreground="{StaticResource SchriftLei}"/>
      </StackPanel>
    </Border>

    <!-- Bereich Selbst-Update (Feldtest 26.11.2026, Punkt 5): die Aussage
         der Tagespruefung und die installierte Fassung gehoeren HIERHER und
         nicht mehr in den Kopf; sichtbar ist die Zeile, sobald geprueft
         wurde oder die Pruefung ausgeschaltet ist; zeigt die Kopfzeile die
         neue Fassung, tritt sie zurueck. Installieren bekommt keinen
         Regler: ohne Signatur kein Auto-Install
         (CODE-SIGNING-POLICY.md). -->
    <Border Background="{StaticResource Karte}" BorderBrush="{StaticResource Rand}" BorderThickness="1"
            CornerRadius="12" Padding="20,14" Margin="0,12,0,0">
      <StackPanel>
        <TextBlock Text="__T_selbst_titel__" FontSize="14" FontWeight="SemiBold"
                   Foreground="{StaticResource SchriftLei}" Margin="0,0,0,4"/>
        <TextBlock x:Name="TxtSelbstUpdate" Text="" FontSize="12"
                   Foreground="{StaticResource SchriftLei}" Margin="0,3,0,0" TextWrapping="Wrap"/>
        <TextBlock x:Name="TxtSelbstVersion" Text="" FontSize="12"
                   Foreground="{StaticResource SchriftLei}" Margin="0,3,0,0" TextWrapping="Wrap"/>
        <CheckBox x:Name="ChkSelbstPruefen" Style="{StaticResource Schalter}" Tag="&#xE895;" IsChecked="True"
                  Content="__T_schalter_selbst_pruefen__"/>
        <TextBlock Text="__T_selbst_ohne_signatur__" FontSize="12" Foreground="{StaticResource SchriftLei}"
                   TextWrapping="Wrap" Margin="0,4,0,0"/>
      </StackPanel>
    </Border>
    </StackPanel>
    </StackPanel>

    <!-- EINE Karte Verlauf (Chip 49, David, 25.11.2026; Tafel 584): die
         Verlaufs-Kachel und der Verlaufsknopf hier doppeln sich, der
         Umschalter ist weg. Aufklappbares startet zu. Ein Feld, keine zwei
         Loecher mehr: das Sieben-Tage-Protokoll ist die Grundlage, der
         Verlauf dieser Sitzung liegt ganz oben als Abschnitt "Diese
         Sitzung" im selben Feld, darunter folgen die Tage. -->
    <StackPanel x:Name="PanelDetails" Grid.Row="2" Visibility="Collapsed">
      <WrapPanel Orientation="Horizontal" Margin="0,0,0,8">
        <Button x:Name="BtnFilterAlles" Style="{StaticResource KnopfLeise}" Margin="0,0,8,0" Visibility="Collapsed">
          <StackPanel Orientation="Horizontal">
            <TextBlock Style="{StaticResource SymbolKnopf}" Text="&#xE8FD;"/>
            <TextBlock x:Name="TxtBtnFilterAlles" Text="__T_filter_alles__" Margin="8,0,0,0" VerticalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}"/>
          </StackPanel>
        </Button>
        <Button x:Name="BtnFilterFehler" Style="{StaticResource KnopfLeise}" Margin="0,0,8,0" Visibility="Collapsed">
          <StackPanel Orientation="Horizontal">
            <TextBlock Style="{StaticResource SymbolKnopf}" Text="&#xE783;"/>
            <TextBlock x:Name="TxtBtnFilterFehler" Text="__T_filter_fehler_format__" Margin="8,0,0,0" VerticalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}"/>
          </StackPanel>
        </Button>
      </WrapPanel>
      <!-- Eine Karte (Tafel 584, David): Hoehe grob beider frueherer Felder
           zusammen; der ScrollViewer der Details-Ansicht faengt alles auf. -->
      <Border x:Name="PanelVerlauf" Background="{StaticResource Tief}" BorderBrush="{StaticResource Rand}" BorderThickness="1"
              CornerRadius="12" Padding="4" Height="532">
        <RichTextBox x:Name="RtfProtokoll" Background="Transparent" Foreground="__PROTOKOLL__"
                     BorderThickness="0" IsReadOnly="True" FontFamily="Segoe UI" FontSize="13"
                     VerticalScrollBarVisibility="Auto" Padding="8,4"
                     AutomationProperties.Name="__T_verlauf__"/>
      </Border>
    </StackPanel>

    <ProgressBar x:Name="Fortschritt" Grid.Row="3" Height="5" Margin="0,14,0,0"
                 IsIndeterminate="False" Background="{StaticResource Karte}"
                 Foreground="{StaticResource AkzentText}" BorderThickness="0"/>

    <!-- Details des Laufs (3.3.19, ehemals Live-Fenster): die volle
         Roh-Ausgabe des letzten Laufs, zeichentreu in Monoschrift, nur auf
         Knopfdruck (BtnLaufDetails). Waehrend des Laufs bleibt sie zu,
         damit nicht jeder Schritt die Uebersicht zerbroeselt; vollstaendig
         ist alles zusaetzlich im Protokoll (Knopf rechts unten). -->
    <Border x:Name="LiveRahmen" Grid.Row="4" Visibility="Collapsed" Background="{StaticResource Tief}"
            BorderBrush="{StaticResource Rand}" BorderThickness="1"
            CornerRadius="12" Height="260" Margin="0,10,0,0">
      <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="4">
        <TextBlock x:Name="TxtLive" Foreground="__PROTOKOLL__" FontFamily="Cascadia Mono, Consolas"
                   FontSize="12" LineHeight="17" LineStackingStrategy="BlockLineHeight"
                   TextWrapping="NoWrap" Padding="12,8"
                   AutomationProperties.Name="__T_live_ausgabe__"/>
      </ScrollViewer>
    </Border>

  </Grid>
  </ScrollViewer>

  <Grid Grid.Row="2" Margin="0,16,0,0">
      <TextBlock x:Name="TxtStatus" Text="" VerticalAlignment="Center"
                 Foreground="{StaticResource SchriftLei}" FontSize="12" TextWrapping="Wrap"/>
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
        <Button x:Name="BtnProtokoll" Style="{StaticResource KnopfLeise}">
          <StackPanel Orientation="Horizontal">
            <TextBlock Style="{StaticResource SymbolKnopf}" Text="&#xE8A5;"/>
            <TextBlock x:Name="TxtBtnProtokoll" Text="__T_protokoll__" Margin="8,0,0,0" VerticalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}"/>
          </StackPanel>
        </Button>
        <Button x:Name="BtnSchliessen" Style="{StaticResource KnopfLeise}">
          <StackPanel Orientation="Horizontal">
            <TextBlock Style="{StaticResource SymbolKnopf}" Text="&#xE711;"/>
            <TextBlock x:Name="TxtBtnSchliessen" Text="__T_schliessen__" Margin="8,0,0,0" VerticalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}"/>
          </StackPanel>
        </Button>
        <Button x:Name="BtnPruefen" Style="{StaticResource KnopfLeise}">
          <StackPanel Orientation="Horizontal">
            <TextBlock Style="{StaticResource SymbolKnopf}" Text="&#xE7B3;"/>
            <TextBlock x:Name="TxtBtnPruefen" Text="__T_nur_nachsehen__" Margin="8,0,0,0" VerticalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}"/>
          </StackPanel>
        </Button>
        <Button x:Name="BtnStart" Style="{StaticResource KnopfStark}">
          <StackPanel Orientation="Horizontal">
            <TextBlock Style="{StaticResource SymbolKnopf}" Text="&#xE895;"/>
            <TextBlock x:Name="TxtBtnStart" Text="__T_aktualisieren__" Margin="8,0,0,0" VerticalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}"/>
          </StackPanel>
        </Button>
      </StackPanel>
    </Grid>

  </Grid>
</Window>
'@

# ============================================================================
#  Hell oder dunkel — was Windows sagt (22.09.2026)
#
#  Das Fenster war fest dunkel. Wer sein Gerät auf Hell gestellt hat, bekam
#  als einziges Fenster auf dem Schirm eine schwarze Fläche, und im
#  Sonnenlicht liest sich das schlecht. Die Hausregel für Webseiten (System
#  ist die Vorgabe, nicht Hell und nicht Dunkel) gilt hier genauso; Windows
#  hält die Antwort in der Registry unter "AppsUseLightTheme".
#
#  Entschieden wird EINMAL beim Öffnen. Ein Fenster, das sich mitten im Lauf
#  umfärbt, ist eine Spielerei, die keiner braucht — und der Lauf dauert
#  Minuten, nicht Stunden.
#
#  GEMESSEN, NICHT GESCHÄTZT (Hausregel: 4,5:1 für Fließtext). Dabei fiel
#  auch ein alter Fehler im dunklen Fenster auf: Weiße Schrift auf dem
#  Marken-Lila #7C6AF5 misst 4,01:1 und reißt die Grenze. Deshalb gibt es
#  jetzt drei Akzente statt einem:
#    Akzent       #7C6AF5   nur Flächen und Ränder, nie Schrift
#    AkzentText   hell #5B47D6 (6,33:1 auf Weiß) / dunkel #A99EF8 (6,72:1)
#    AkzentKnopf  #5B47D6, weiße Schrift darauf misst 6,33:1
# ============================================================================
$AppsHell = $false
if ($Erscheinung -eq 'hell') {
    $AppsHell = $true
} elseif ($Erscheinung -eq 'system') {
    try {
        $reg = Get-ItemProperty -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize' `
                                -Name 'AppsUseLightTheme' -ErrorAction Stop
        $AppsHell = ($reg.AppsUseLightTheme -eq 1)
    } catch {
        # Kein Wert, kein Drama: Ohne Auskunft bleibt es dunkel wie bisher.
    }
}

$Palette = if ($AppsHell) {
    @{ GRUND = '#FFFAFAFC'; KARTE = '#FFFFFFFF'; TIEF = '#FFF1F1F4'
       SCHRIFT = '#FF17171B'; SCHRIFTLEI = '#FF5A5A66'; PROTOKOLL = '#FF2A2A33'
       AKZENT = '#FF7C6AF5'; AKZENTTEXT = '#FF5B47D6'
       AKZENTFLAECHE = '#FFEFEDFC'
       AKZENTKNOPF = '#FF5B47D6'; AKZENTKNOPFH = '#FF4C3AC0'; AKZENTKNOPFP = '#FF4E40B8'
       BAHN = '#FF7A7A8E'; KNAUF = '#FFFFFFFF'; KNOPF = '#FFE8E8EE'; KNOPFHOVER = '#FFDCDCE6'
       RAND = '#FFDDDDDD'; RANDSTARK = '#FF666666'
       GUT = '#FF166534'; SCHLECHT = '#FFB91C1C'; WARN = '#FF92400E' }
} else {
    @{ GRUND = '#FF17171B'; KARTE = '#FF22222A'; TIEF = '#FF101014'
       SCHRIFT = '#FFF2F2F5'; SCHRIFTLEI = '#FF9A9AA8'; PROTOKOLL = '#FFC8C8D2'
       AKZENT = '#FF7C6AF5'; AKZENTTEXT = '#FFA99EF8'
       AKZENTFLAECHE = '#FF2B2750'
       AKZENTKNOPF = '#FF5B47D6'; AKZENTKNOPFH = '#FF6F5BE4'; AKZENTKNOPFP = '#FF6355D0'
       BAHN = '#FF5A5A6C'; KNAUF = '#FFE6E6EC'; KNOPF = '#FF2E2E38'; KNOPFHOVER = '#FF3A3A46'
       RAND = '#FF3D3D5C'; RANDSTARK = '#FFA8A8B8'
       GUT = '#FF4ADE80'; SCHLECHT = '#FFF87171'; WARN = '#FFFBBF24' }
}
# Neuerungen im GUI-Neubau, jede mit ihrer Herkunft aus melucio-theme.css:
#   AKZENTKNOPFP  Druckzustand des primaeren Knopfs: dort --accent-dark
#                 (dunkles Theme #6355D0, helles Theme #4E40B8)
#   RAND          Ränder der Karten: dort --border
#                 (dunkles Theme #3D3D5C, helles Theme #DDDDDD)
#   RANDSTARK     Rand der Knoepfe und des Zeit-Felds: dort --text-muted.
#                 Gemessen statt gefuehlt: Die Flaeche der leisen Knoepfe
#                 hat gegen den Fenstergrund nur 1,2:1 (hell) bis 1,3:1
#                 (dunkel) — unter der Nichttext-Schwelle 3:1. Der Rand in
#                 RandStark misst 5,4:1 (hell) und 7,6:1 (dunkel) gegen den
#                 Grund und macht die Knopfgrenze wieder lesbar.
foreach ($schluessel in $Palette.Keys) {
    $xamlText = $xamlText.Replace("__${schluessel}__", $Palette[$schluessel])
}

# Texte der Oberflaeche aus der Sprachtabelle (gui-sprache.ps1), XML-maskiert
# eingesetzt, damit ein Anfuehrungszeichen im Text nicht das Attribut sprengt.
# Danach darf kein Platzhalter mehr uebrig sein: Ein vergessener Schluessel
# wuerde sonst als Wortlaut "__T_...__" im Fenster stehen.
foreach ($schluessel in $T.Keys) {
    $text = [string]$T[$schluessel]
    $text = $text.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;')
    $xamlText = $xamlText.Replace("__T_${schluessel}__", $text)
}
if ($xamlText -match '__T_[A-Za-z0-9_]+__') {
    throw "Textschluessel ohne Eintrag in der Sprachtabelle ($Sprache): $($Matches[0])"
}
# Ein vergessener Platzhalter faellt sonst erst als XAML-Fehler auf, und der
# nennt nur eine Zeilennummer.
if ($xamlText -match '__[A-Z]+__') {
    throw "Farbe ohne Wert in der Fensterbeschreibung: $($Matches[0])"
}
[xml]$xaml = $xamlText

$fenster = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))

# Responsive Groesse (3.3.21, Punkt 1): Das Fenster passt sich der
# ARBEITSFLAECHE an, nicht einer festen Zahl. Die Klemm-Logik steht hier
# EINMAL und wird beim Aufbau UND bei einer Aufloesungs-Aenderung des
# geoeffneten Fensters (Waechter weiter unten) gleich gebraucht — zwei
# Fassungen desselben Blocks liefen auseinander, siehe Starte-Kette.
# Reserve fuer Titelzeile und Fensterrahmen; nie unter 480, Knopfreihe plus
# eine Ergebniskarte muessen weiterhin hineinpassen.
function Klemme-FensterAnArbeitsfeld {
    $arbeitsfeld = [System.Windows.SystemParameters]::WorkArea
    # Reserve for title bar and window frame; never below 480, the button row
    # plus one result card must still fit.
    $nutzHoehe = [Math]::Max(480.0, $arbeitsfeld.Height - 40)
    if ([double]$fenster.Height -gt $nutzHoehe) { $fenster.Height = $nutzHoehe }
    $fenster.MaxHeight = $nutzHoehe
    $fenster.MinHeight = [Math]::Min(640.0, $nutzHoehe)
    $nutzBreite = [double]$arbeitsfeld.Width
    if ([double]$fenster.Width -gt $nutzBreite) { $fenster.Width = $nutzBreite }
}
Klemme-FensterAnArbeitsfeld

# Aufloesungs-Aenderung sanft nachziehen (3.3.21, Punkt 1): Ist das Fenster
# schon offen und Windows aendert die Arbeitsflaeche (Aufloesung, Andocken,
# Taskleiste), wird NICHT neu gebaut, sondern nur NEU GEKLEMMT - derselbe
# Aufruf wie beim Aufbau, sanft ueber den Dispatcher, ohne dass etwas
# springt oder die laufende Anzeige verlorengeht. Kein Umbau des Inhalts.
[System.Windows.SystemParameters]::add_StaticPropertyChanged({
    param($absender, $ereignis)
    if ($ereignis.PropertyName -ne 'WorkArea') { return }
    try {
        $fenster.Dispatcher.Invoke([action]{ Klemme-FensterAnArbeitsfeld },
            [System.Windows.Threading.DispatcherPriority]::Background)
    } catch { }
})

# Eigenes Symbol: das Setup legt assets\icon.ico als logo.ico neben dieses
# Skript; im Repo-Fall (ohne Setup) liegt die .ico unter assets\icon.ico.
# Fehlt beides, bleibt das Ersatzsymbol von Windows. Nie werfen: Das Icon
# ist Kosmetik, ein kaputter Pfad darf das Fenster nicht verhindern.
$iconDatei = Join-Path $SkriptOrdner 'logo.ico'
if (-not (Test-Path -LiteralPath $iconDatei)) {
    $iconDatei = Join-Path $SkriptOrdner 'assets\icon.ico'
}
if (Test-Path -LiteralPath $iconDatei) {
    try {
        $fenster.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object System.Uri($iconDatei)))
    } catch { }
}

$E = @{}
foreach ($name in @('TxtHardware','TxtLetzterLauf','LinkMelucio','ChkWinget','ChkChoco','ChkWindows','ChkStore','ChkTreiber','ChkIntelAuto','TxtQuellenFehlen',
                    'LiveRahmen','TxtLive','TxtHinweisBereit','PanelQuellenErgebnis','BtnLaufDetails','TxtBtnLaufDetails','Fortschritt','TxtStatus','TxtZeit','TxtAufgabe','BtnZeit',
                    'BtnProtokoll','BtnSchliessen','BtnPruefen','BtnStart',
                    'ZeileNeueFassung','TxtNeueFassung','LinkNeueFassung','TxtLinkSeite','LinkUpdateSeite',
                    'BtnNeueFassung','BtnFassungSpaeter','BannerNeueFassung',
                    'PanelEinstellungen','KarteErgebnis','StreifenErgebnis','TxtZahl','TxtErgebnis','TxtErgebnisZeit','PanelDetails',
                    'TxtIconErgebnis','KachelEinstellungen','KachelVerlauf','TxtBtnFilterFehler',
                    'BtnFilterAlles','BtnFilterFehler',
                    'PanelVerlauf', 'RtfProtokoll',
                    'ChkSelbstPruefen', 'BtnSpracheDe', 'BtnSpracheEn', 'TxtSelbstUpdate', 'TxtBtnStart',
                    'TxtLetztePruefung', 'TxtSelbstVersion')) {
    $E[$name] = $fenster.FindName($name)
    if ($null -eq $E[$name]) { throw "Element fehlt im XAML: $name" }
}

# Gespeicherte Wahl: Quellen-Regler und die Selbst-Update-Pruefung. Es ist
# nichts ausgeschaltet, was nicht der Nutzer selbst ausgeschaltet hat. Kein
# Regler fuer "installieren": ohne Signatur kein Auto-Install
# (CODE-SIGNING-POLICY.md).
$E.ChkWinget.IsChecked = $GuiKonfig.Quellen['winget']
$E.ChkChoco.IsChecked = $GuiKonfig.Quellen['chocolatey']
$E.ChkWindows.IsChecked = $GuiKonfig.Quellen['windowsUpdate']
$E.ChkStore.IsChecked = $GuiKonfig.Quellen['microsoftStore']
$E.ChkTreiber.IsChecked = $GuiKonfig.Quellen['treiber']
$E.ChkIntelAuto.IsChecked = [bool]$GuiKonfig.IntelAuto
$E.ChkSelbstPruefen.IsChecked = $GuiKonfig.Pruefung
# Fassungsangabe im Bereich Selbst-Update (Feldtest 26.11.2026, Punkt 5).
$E.TxtSelbstVersion.Text = ($T['selbst_version_format'] -f $UpdaterVersion)

# Verlauf dieser Sitzung (Tafel 584): die Zeilen sammeln sich hier; die
# zusammengelegte Karte zeigt sie als obersten Abschnitt "Diese Sitzung".
$script:SitzVerlauf = New-Object System.Collections.Generic.List[string]
# 3.3.19: Roh-Ausgabe des Laufs (ungefiltert, fuer das Details-Feld unten),
# kompakte Quellen-Ergebnisse aus den __ERGEBNIS-Zeilen des Kerns, Zustand
# des Details-Umschalters, letzte angezeigte Zeile (Wiederholungsfilter) und
# die beim Oeffnen erkannte Quellen-Verfuegbarkeit (Setze-Quellenzeilen).
$script:LaufRoh = New-Object System.Collections.Generic.List[string]
$script:LaufErgebnisse = @()
$script:LaufDetailsOffen = $false
$script:LetzteAnzeigeZeile = $null
$script:QuellenDa = $null
# Erster Baustein der Tagesliste in der Karte; neue Sitzungszeilen wandern
# davor, die Tage bleiben darunter.
$script:SitzTrenner = $null

# ============================================================================
#  Hilfsmittel
# ============================================================================

function Schreibe {
    param([string]$Zeile)
    # Kompakte Quellen-Ergebnisse (3.3.19): die Maschinenzeile des Kerns wird
    # aufgenommen, aber NIE angezeigt (weder Sitzung noch Roh-Feld) — sie
    # wird am Laufende zu den Ergebniszeilen unter der Karte gebaut.
    if ($Zeile -like '__ERGEBNIS__ *') {
        try {
            $q = ($Zeile.Substring('__ERGEBNIS__ '.Length) | ConvertFrom-Json)
            if ($q -and $q.quelle) {
                $script:LaufErgebnisse = @($script:LaufErgebnisse | Where-Object { $_.quelle -ne $q.quelle })
                $script:LaufErgebnisse += $q
            }
        } catch { }
        return
    }
    if ($Zeile -match '^(Aktualisiert|Updated):.*\((\d+) [^)]*\)\s*$') { $script:LaufAnzahl += [int]$Matches[2] }
    # Security-relevant marker of the core, see $SicherKennMuster above: the
    # pattern is built from the core's own language table, not copied here,
    # so the window count and the core's protocol warning stay together.
    if ($SicherKennMuster -and $Zeile -match $SicherKennMuster) {
        $sicherVar = Get-Variable -Name SicherZahl -Scope Script -ErrorAction SilentlyContinue
        if ($sicherVar) { $sicherVar.Value += 1 }
    }
    # Roh-Ausgabe: IMMER und ungefiltert (Details-Feld unten, zeichentreu);
    # Anzeige im Feld nur, wenn es offen ist, sonst beim Aufklappen gebaut.
    if ($Zeile.Trim()) {
        $script:LaufRoh.Add($Zeile)
        while ($script:LaufRoh.Count -gt 2000) { $script:LaufRoh.RemoveAt(0) }
        if ($script:LaufRoh.Count -eq 1) { $E.BtnLaufDetails.Visibility = 'Visible' }
        if ($script:LaufDetailsOffen) { $E.TxtLive.Text = ($script:LaufRoh -join "`n") }
    }
    # Sichtbarer Ablauf (Sitzungsliste): aufgeraeumt (3.3.19) — Banner,
    # Trennbaender, Voraussetzungs-/Hardware-/Konfig-Zeilen und Wiederholungen
    # bleiben raus; vollstaendig bleibt alles im Details-Feld und im Protokoll.
    if (Zeile-Sichtbar $Zeile) {
        # Eine Karte (Tafel 584): Zeile zuerst in die Liste, dann — wenn die Karte
        # offen ist — sofort als Absatz in den obersten Abschnitt, vor der
        # Tagesliste. Das Feld scrollt nicht hinterher: die Details unten zeigen
        # den Lauf ohnehin, und die Tage unten bleiben ruhig stehen.
        $script:SitzVerlauf.Add($Zeile)
        if ($AnsichtGeladen -and (Details-Offen) -and $null -ne $script:SitzTrenner) {
            $E.RtfProtokoll.Document.Blocks.InsertBefore($script:SitzTrenner, (Neue-SitzZeile $Zeile))
        } elseif ($AnsichtGeladen -and (Details-Offen)) {
            $E.RtfProtokoll.Document.Blocks.Add((Neue-SitzZeile $Zeile))
        }
    }
    # Das Fenster einmal durchatmen lassen, sonst malt Windows waehrend eines
    # laengeren Laufs den Grauschleier "reagiert nicht" darueber. Ein leerer
    # Auftrag auf der Background-Ebene arbeitet alles ab, was an Zeichnen
    # ansteht — das WPF-Gegenstueck zu DoEvents, ohne WinForms zu laden.
    $fenster.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Background)
}

# Sichtbar oder Rauschen? Der Filter fuer den sichtbaren Ablauf (3.3.19):
# Trennbaender aus Gleichheitszeichen, Blockbuchstaben-Banner der Abschnitte,
# Konfigurations-Pfade, Voraussetzungs- und Hardware-Zeilen, und eine Zeile,
# die wortgleich auf die vorige folgt. Die GUI-eigenen Meldungen (Status,
# Abschluss) bestehen aus normalen Saetzen und fallen nicht hinein.
function Zeile-Sichtbar {
    param([string]$Zeile)
    if ([string]::IsNullOrWhiteSpace($Zeile)) {
        if ($script:LetzteAnzeigeZeile -eq '') { return $false }
        $script:LetzteAnzeigeZeile = ''
        return $true
    }
    $z = $Zeile.Trim()
    if ($z -eq $script:LetzteAnzeigeZeile) { return $false }
    $script:LetzteAnzeigeZeile = $z
    if ($z -match '^=+$') { return $false }
    if ($z -cmatch '^[A-ZÄÖÜ0-9][A-ZÄÖÜ0-9\s:&.\-]{3,}$') { return $false }
    if ($z -match '(?i)^(prüfe|pruefe|checking|detect|erkenne|hardware|cpu|gpu|mainboard|konfiguration|config\b|internet|kein internet|no internet|loaded|geladen)') { return $false }
    if ($z -match '\.json') { return $false }
    return $true
}

function Setze-Beschaeftigt {
    param([bool]$Ja, [string]$Text = '', [switch]$Gut, [switch]$Schlecht)
    # Click lock (Chip 49, David, 25.11.2026): during a run EVERY control
    # goes dark, not only the two run buttons. nutzi measured that the
    # protocol button, the tiles and Uebernehmen stayed clickable, and
    # Uebernehmen could start a SECOND core call behind the running one.
    # One list, two directions: it locks at $Ja = $true and lifts the lock
    # when the run ends ($Ja = $false) - same state, same list.
    $E.Fortschritt.IsIndeterminate = $Ja
    if ($Ja) {
        $Live.Clear()
        $script:LaufRoh.Clear()
        $script:LaufErgebnisse = @()
        $script:LetzteAnzeigeZeile = $null
        $E.TxtLive.Text = ''
        $E.PanelQuellenErgebnis.Children.Clear()
        $E.BtnLaufDetails.Visibility = 'Collapsed'
        KlappLaufDetails $false
        $script:LaufAnzahl = 0
        $script:SicherZahl = 0
        # 3.3.20 (Regression aus 3.3.19): Die Klammern fehlten - im Argument-
        # modus wertet PowerShell KEINE Typumwandlung aus, der Rohtext
        # "[string][char]0x2026" landete als grosse Zahl in der Karte.
        Zeige-Ergebnis -Zahl ([string][char]0x2026) -Satz $T['status_laeuft'] -Zeit $T['status_dauert'] -Ton 'neutral'
    }
    Aktualisiere-Kacheln
    $E.TxtStatus.Text = $Text
    $E.TxtStatus.Foreground = if ($Schlecht) { $fenster.FindResource('Schlecht') }
                              elseif ($Gut)  { $fenster.FindResource('Gut') }
                              else           { $fenster.FindResource('SchriftLei') }
    foreach ($n in @('BtnStart','BtnPruefen','BtnProtokoll','BtnSchliessen','BtnZeit',
                     'BtnFilterAlles','BtnFilterFehler','TxtZeit',
                     'KachelEinstellungen','KachelVerlauf',
                     'ChkWinget','ChkChoco','ChkWindows','ChkStore','ChkTreiber','ChkIntelAuto',
                     'ChkSelbstPruefen','BtnSpracheDe','BtnSpracheEn','BtnLaufDetails',
                     'BtnNeueFassung','BtnFassungSpaeter')) {
        $E[$n].IsEnabled = -not $Ja
    }
}

# -- Die Arbeit gehoert NICHT auf den Zeichen-Thread ------------------------
#
# Der erste Anlauf las die Ausgabe des Kindprozesses in einer Schleife direkt
# im Klick-Ereignis. Solange ReadLine wartet - und winget wartet gern eine
# Minute, bevor die erste Zeile kommt - verarbeitet das Fenster keine
# Nachrichten mehr: Windows legt den Grauschleier darueber und schreibt
# "Keine Rueckmeldung" in den Titel (Davids Bild, 21.09.2026). Es lief in
# Wahrheit alles, man sah es nur nicht.
#
# Jetzt laeuft die Prozesskette in einem eigenen Runspace und schiebt ihre
# Zeilen in eine nebenlaeufige Warteschlange. Ein DispatcherTimer im
# Fenster-Thread leert sie alle 150 ms. Nichts blockiert, und die
# WPF-Objekte werden weiterhin nur aus ihrem eigenen Thread angefasst - die
# Warteschlange ist bewusst das einzige Gemeinsame.
$Warteschlange = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
$LIVE_ZEILEN = 10
$Live = New-Object System.Collections.Generic.List[string]
$Lauf = @{ ps = $null; rs = $null; kind = 0; begonnen = $null; art = '' }

# Marken, die der Hintergrund durch die Warteschlange schickt. Als Text, weil
# die Warteschlange nur Text traegt und ein zweiter Kanal mehr kosten wuerde,
# als er einbraechte.
$MARKE_FERTIG = '::fertig::'
$MARKE_KIND   = '::kind::'

function Baue-KernArgumente {
    <#
        Die Argumentzeile fuer den Kindprozess, an EINER Stelle und pruefbar.

        -Command statt -File, und die Kodierung als ERSTE Anweisung.

        Ein Kindprozess OHNE Konsole schreibt seine Fehler in der
        OEM-Codepage (hier 850), waehrend die Ausgaben des Skripts selbst
        UTF-8 sind, sobald es [Console]::OutputEncoding gesetzt hat. Die
        Oberflaeche las alles als UTF-8 - daher Umlaute mal richtig, mal
        als Kaestchen (Davids Befund 21.09.2026).

        Nachgemessen, ohne Konsole, dieselbe Meldung dreimal gelesen:
          -File,    gelesen UTF-8  -> "ausgef?hrt"   (kaputt)
          -File,    gelesen OEM850 -> "ausgefuehrt"  (gut, aber dann waeren
                                      die Skripttexte kaputt)
          -Command mit Kodierung zuerst, gelesen UTF-8 -> alles gut

        Der Grund: Mit -Command laeuft das Setzen der Kodierung, BEVOR das
        Skript geladen wird. Meldungen, die dabei entstehen (fehlende
        Erhoehung, Parameterfehler), sind dann schon UTF-8.

        DIE NAMEN STEHEN IN ANFUEHRUNGSZEICHEN (03.10.2026). Ohne sie liest
        PowerShell `winget,choco` in einer -Command-Zeile als Liste, und
        `[string]$Auftrag` bekommt "winget choco". Der Kern kannte diesen
        einen Namen nicht: Zwei umgelegte Schalter ergaben "Unbekannter
        Auftrag", und das Fenster meldete trotzdem "Fertig". Die Probe
        (probe.ps1) startet genau diese Zeile gegen eine Attrappe.
    #>
    param([string]$KernPfad, [string[]]$Namen, [string]$Sprache = '')

    $vorlauf = '[Console]::OutputEncoding=[System.Text.Encoding]::UTF8; '
    # Ein Hochkomma im Pfad oder Namen wuerde die Zeichenkette beenden.
    $pfad  = $KernPfad.Replace("'", "''")
    $liste = (@($Namen) -join ',').Replace("'", "''")
    # `exit $LASTEXITCODE` am Ende: Mit -Command reicht PowerShell den
    # Exit-Code eines gerufenen Skripts nicht verlaesslich durch (je nach
    # Fassung kommt 0 oder 1 an). Das Fenster braucht aber genau diese Zahl,
    # um zwischen "fertig" und "mit Fehlern" zu unterscheiden.
    #
    # Kam das Skript gar nicht bis zu einem `exit` (Datei fehlt, Syntax- oder
    # Parameterfehler), gibt es keinen Code. Das ist dann 1 und nicht 0:
    # Ein Lauf, der nicht stattfand, ist kein gelungener.
    # -Sprache: Die Ausgabe des Kerns (Section-Header, Meldungen) folgt
    # derselben Sprache wie das Fenster, nicht der Windows-Anzeigesprache.
    # Leer (Attrappen-Testlaeufe) faellt der Schalter weg, nicht der Wert.
    $sprachTeil = if ($Sprache) { " -Sprache $Sprache" } else { '' }
    return '-NoProfile -ExecutionPolicy Bypass -Command "' + $vorlauf +
           "& '" + $pfad + "'" + $sprachTeil + " -Auftrag '" + $liste + "'; " +
           'if ($null -eq $LASTEXITCODE) { exit 1 }; exit $LASTEXITCODE' + '"'
}

function Starte-Kette {
    param([object[]]$Auftraege, [string]$Art)

    $Lauf.begonnen = Get-Date
    $Lauf.art = $Art

    # Restlos leeren (Leiti, Pruefrunde 2): Eine ALTE FERTIG-Marke aus dem
    # vorherigen Lauf darf den ersten Takt des neuen Laufs nicht erreichen -
    # sie hob die Klicksperre, waehrend der neue Kern laeuft, und meldete
    # das alte Ende als neues. Genau der Doppellauf, den die Klicksperre
    # (Punkt B) verhindern soll.
    $rest = $null
    while ($Warteschlange.TryDequeue([ref]$rest)) { }

    # Hier und nicht im Hintergrund zusammengebaut: Der Runspace unten kennt
    # die Funktionen dieses Skripts nicht, nur die Variablen, die er bekommt.
    $argumente = Baue-KernArgumente -KernPfad $Kern -Namen @($Auftraege | ForEach-Object { $_.Name }) -Sprache $Sprache

    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('Warteschlange', $Warteschlange)
    $rs.SessionStateProxy.SetVariable('Argumente', $argumente)
    $rs.SessionStateProxy.SetVariable('Exe', (Get-Process -Id $PID).Path)
    $rs.SessionStateProxy.SetVariable('MARKE_FERTIG', $MARKE_FERTIG)
    $rs.SessionStateProxy.SetVariable('MARKE_KIND', $MARKE_KIND)

    $ps = [PowerShell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        # EIN Prozess fuer alle gewaehlten Aufgaben, keine Schleife mehr.
        #
        # Frueher startete die Oberflaeche einen Prozess JE Aufgabe. Dann
        # laufen Konfiguration, Voraussetzungen und Hardware-Erkennung jedes
        # Mal neu, und derselbe achtzeilige Block steht fuenfmal im Protokoll
        # (Davids Befund 21.09.2026). Der Kern kann die Namen jetzt als Liste
        # entgegennehmen und macht die Vorbereitung einmal.
        #
        # Eigene Trenner braucht es dabei nicht: Die Abschnittsueberschriften
        # kommen aus dem Kern selbst ("WINGET UPDATES").
        #
        # Die Argumentzeile kommt fertig herein (Baue-KernArgumente).
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName  = $Exe
        $psi.Arguments = $Argumente
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError  = $true
        $psi.RedirectStandardInput  = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow  = $true
        $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $psi.StandardErrorEncoding  = [System.Text.Encoding]::UTF8

        try {
            $prozess = [System.Diagnostics.Process]::Start($psi)
        } catch {
            $Warteschlange.Enqueue('[Fehler] Start fehlgeschlagen: ' + $_.Exception.Message)
            $Warteschlange.Enqueue($MARKE_FERTIG + '-1')
            return
        }
        $Warteschlange.Enqueue($MARKE_KIND + $prozess.Id)
        # Eingabe sofort schliessen: Fragt der Kern wider Erwarten doch,
        # bekommt er ein Dateiende statt ewiger Stille.
        try { $prozess.StandardInput.Close() } catch { }

        # 3.3.20: Die FERTIG-Marke MUSS immer ankommen, auch wenn das Lesen
        # selbst stirbt (David, 16.12.2026: nach "Nur nachsehen" blieben alle
        # Kacheln gesperrt). Ohne Marke stoppt der Takt nie, die Klicksperre
        # bleibt ewig. Das finally schreibt sie deshalb in JEDEM Fall; der
        # Exit-Code steht erst nach WaitForExit fest, bei frueherem Scheitern
        # wird -1 gemeldet.
        try {
            # stderr ASYNCHRON lesen: Waere es synchron und erst nach dem
            # stdout-Block am Zug, blockt der Kindprozess an voller stderr-Pipe
            # (~4 kB), statt weiter stdout zu schreiben - die Marke bleibt aus,
            # die Oberflaeche wartet endlos (klassische Pipe-Sackgasse).
            # So macht es Starte-Still in probe.ps1 seit je.
            $fehlerFertig = $prozess.StandardError.ReadToEndAsync()

            # Zeitgrenzen-Waechter (3.3.21, Punkt 4, Konstante mit Kommentar):
            # Haengt der Kern - keine neue Ausgabe UND kein Prozess-Ende -
            # blockierte das native ReadLine ewig: keine Marke, keine
            # Sperren-Freigabe, kein Protokoll-Eintrag. Der Waechter bricht
            # nach $ZeitgrenzeMinuten ohne Fortschritt ab: Prozessbaum
            # toeten, Marke mit -1 schreiben, klare Meldung in die
            # Warteschlange (sie landet im Protokoll und im Fenster).
            # WICHTIG: Eine Zeitgrenze ist KEIN Fehler des Laufs - die Marke
            # -1 sagt dem Takt "abgebrochen", und die Meldung sagt, WARUM.
            $ZeitgrenzeMinuten = 5      # gemessen an winget: erste Zeile kann dauern
            # stderr-Blindfleck dokumentiert (NIEDRIG 2): Der Wächter sieht
            # stdout-Zeilen und stderr-Fortschritt, aber NICHT, wenn der Kern
            # nur intern arbeitet (ausholende MSI-Transaktion, Fassungs-
            # abfrage ohne Ausgabe). Ein solcher Kern kann nach $Zeitgrenze-
            # Minuten zu Unrecht als hängend gelten — die Zeitgrenze ist
            # deshalb bewusst großzügig gewählt (5 Minuten ohne irgendeinen
            # sichtbaren Fortschritt), und dieser Kommentar dokumentiert die
            # Grenze statt sie zu verschweigen.
            $letzteZeile = Get-Date
            $stderrLetzte = 0
            $letzteZeile = Get-Date
            $lese = $prozess.StandardOutput.ReadLineAsync()
            while ($true) {
                # Eine fertige Zeile? Dann raus damit und weiter lesen.
                if ($lese.Task.IsCompleted) {
                    $zeile = $null
                    try { $zeile = $lese.Task.Result } catch { $zeile = $null }
                    $lese = $prozess.StandardOutput.ReadLineAsync()
                    if ($null -ne $zeile) {
                        $Warteschlange.Enqueue($zeile)
                        $letzteZeile = Get-Date
                        continue
                    }
                    # Strom zu, ohne Zeile: Prozess-Ende oder gebrochenes
                    # Rohr - Rest aus stderr holen, dann Marke schreiben.
                    break
                }
                # Prozess-Ende geht vor: Auch ohne Zeilen-Ende fertig lesen.
                # NIEDRIG 1 (Leiti, Pruefrunde 2): Der Rest kommt NICHT mehr
                # synchron vom selben Reader, auf dem $lese (ReadLineAsync)
                # laeuft - Sync/Async-Mix auf einem StreamReader ist
                # undefiniert, die letzte Zeile kann verloren gehen. Gelesen
                # wird nur ueber die laufende Async-Task: Solange sie Zeilen
                # liefert, weiter; bricht sie mit Strom-Ende ab (Ergebnis
                # $null), ist der Rest weg und die Marke kommt.
                if ($prozess.HasExited) {
                    while ($lese.Task.IsCompleted) {
                        $z = $null
                        try { $z = $lese.Task.Result } catch { $z = $null }
                        $lese = $prozess.StandardOutput.ReadLineAsync()
                        if ($null -ne $z) { $Warteschlange.Enqueue($z) } else { break }
                    }
                    break
                }
                # Haengt der Kern? Zeitgrenze seit dem letzten FORTSCHRITT.
                # NIEDRIG 2 (Leiti, Pruefrunde 2): Fortschritt ist nicht nur
                # eine stdout-Zeile - ein lebendiger Kern, der ueber 5 Minuten
                # still auf stdout arbeitet oder NUR nach stderr schreibt
                # (grosses MSI), wuerde mitten in der Installation getoetet,
                # halbe Paket-Transaktion. Der laufende stderr-ReadToEndAsync
                # wird MITGEPRUEFT: Ist seine Task fertig und neuer Text
                # vorgelegen, gilt das als Fortschritt. Wo das nicht zu
                # sehen ist, gilt die Zeitgrenze - und der stderr-Blindfleck
                # steht im Kommentar (siehe unten).
                $stderrFortschritt = $false
                try {
                    if ($fehlerFertig.Wait(0) -and $fehlerFertig.IsCompleted) {
                        $stderrText = $fehlerFertig.Result
                        if ($stderrText -and $stderrText.Length -gt $stderrLetzte) {
                            $stderrLetzte = $stderrText.Length
                            $stderrFortschritt = $true
                            $letzteZeile = Get-Date
                        }
                    }
                } catch { }
                if (((Get-Date) - $letzteZeile).TotalMinutes -ge $ZeitgrenzeMinuten -and -not $stderrFortschritt) {
                    # Baum-Kill ueber taskkill (Leiti, Pruefrunde 2): Kill($true)
                    # (ganzer Baum) gibt es erst ab .NET Core 3.0, die
                    # Produktiv-Laufzeit ist Windows PowerShell 5.1 mit .NET
                    # Framework - der Aufruf wuerde dort IMMER eine
                    # MethodException werfen, und der stille Fallback Kill()
                    # toetet nur den Kern selbst: Der haengende Enkel
                    # (winget/choco/msiexec, die haeufigste Hang-Ursache)
                    # ueberlebt mit offenen Sperren, waehrend das Protokoll
                    # "Kern wurde beendet" meldet. taskkill /PID <id> /T /F
                    # toetet den GANZEN Baum - und die Meldung ist sichtbar,
                    # nicht still: Misslingt auch sie, steht es im Protokoll.
                    try {
                        taskkill /PID $($prozess.Id) /T /F 2>&1 | ForEach-Object { "$_" } | Out-Null
                        $Warteschlange.Enqueue('[Fehler] Zeitgrenze: Kern haengt seit ' + $ZeitgrenzeMinuten + ' Minuten ohne Ausgabe und ohne Prozess-Ende - Prozessbaum (PID ' + $prozess.Id + ') wurde per taskkill /T /F beendet')
                    } catch {
                        # Auch der Baum-Kill kann scheitern (Rechte, Prozess
                        # schon weg). Das darf NICHT still bleiben: Meldung
                        # in die Warteschlange, damit es im Protokoll steht.
                        $Warteschlange.Enqueue('[Fehler] Zeitgrenze: Prozessbaum-Kill misslungen (PID ' + $prozess.Id + '): ' + $_.Exception.Message)
                    }
                    $Warteschlange.Enqueue($MARKE_FERTIG + '-1')
                    break
                }
                Start-Sleep -Milliseconds 100
            }
            $fehler = $fehlerFertig.Result
            $prozess.WaitForExit()
            if ($fehler -and $fehler.Trim()) {
                $Warteschlange.Enqueue('[Fehler] ' + $fehler.Trim())
            }
        } finally {
            $schlussCode = -1
            try { $schlussCode = $prozess.ExitCode } catch { }
            $Warteschlange.Enqueue($MARKE_FERTIG + $schlussCode)
        }
    })

    $Lauf.ps = $ps
    $Lauf.rs = $rs
    [void]$ps.BeginInvoke()
}

# Welche Aufgaben sind umgelegt? Die Reihenfolge ist die des Fensters, damit
# das Protokoll so laeuft, wie die Liste aussieht.
#
# Diese Funktion ging beim Umbau auf den Hintergrund-Runspace verloren (sie
# stand im ersetzten Block) - der Klick auf "Aktualisieren" fand sie nicht
# mehr, und weil $ErrorActionPreference auf 'Stop' steht, beendete die
# Ausnahme gleich das ganze Skript: Das Fenster verschwand (21.09.2026).
function Gewaehlte-Auftraege {
    # 3.3.19: Nur Quellen, die es auf diesem Geraet gibt (Erkennung aus dem
    # Nebenlauf). Liegt die Erkennung noch nicht vor ($script:QuellenDa leer),
    # gilt wie bisher die Wahl der Schalter.
    $da = $script:QuellenDa
    $liste = @()
    if ($E.ChkWinget.IsChecked  -and (-not $da -or $da.winget))   { $liste += @{ Name = 'winget';  Titel = 'Winget' } }
    if ($E.ChkChoco.IsChecked   -and (-not $da -or $da.choco))    { $liste += @{ Name = 'choco';   Titel = 'Chocolatey' } }
    if ($E.ChkWindows.IsChecked -and (-not $da -or $da.windows))  { $liste += @{ Name = 'windows'; Titel = 'Windows Update' } }
    if ($E.ChkStore.IsChecked   -and (-not $da -or $da.store))    { $liste += @{ Name = 'store';   Titel = 'Microsoft Store' } }
    if ($E.ChkTreiber.IsChecked -and (-not $da -or $da.hardware)) { $liste += @{ Name = 'treiber'; Titel = 'Hersteller-Werkzeuge' } }
    return $liste
}

function Bilde-Abschluss {
    <#
        Was am Ende eines Laufs im Fenster steht — abhaengig davon, wie der
        Kern ausging.

        WARUM (03.10.2026). Das Fenster schrieb bis dahin IMMER "Fertig" in
        Gruen. Der Exit-Code des Kerns wurde nie gelesen, und der Kern gab im
        Auftragsmodus ohnehin immer 0 zurueck. Ein Lauf, der an "Unbekannter
        Auftrag" scheiterte oder in dem winget nicht antwortete, sah im
        Fenster genauso aus wie ein gelungener. Gruen hiess nur, dass der
        Prozess zu Ende war.

        Die Codes des Kerns: 0 gut · 5 gelaufen, aber mit Fehlern · 2
        unbekannter Auftrag · 4 keine Rechte · 1 abgebrochen. Alles ausser 0
        ist rot und verweist aufs Protokoll.
    #>
    param([string]$Art, [int]$ExitCode, [double]$Minuten)

    if ($ExitCode -eq 0) {
        if ($Art -eq 'pruefen') {
            # A count > 0 lands in this card even though the run changed
            # nothing. Get-Variable, not a direct read: the probe calls
            # Bilde-Abschluss in isolation, under StrictMode.
            $sicherVar = Get-Variable -Name SicherZahl -Scope Script -ErrorAction SilentlyContinue
            $sicher = if ($sicherVar) { [int]$sicherVar.Value } else { 0 }
            $status = if ($sicher -gt 0) {
                if ($sicher -eq 1) { $T['nachgesehen_sicher_eins'] }
                else { $T['nachgesehen_sicher_zahl_format'] -f $sicher }
            } else {
                $T['nachgesehen_ehrlich']
            }
            return @{ Gut = $true; Status = $status
                      Protokoll = $status }
        }
        return @{ Gut = $true; Status = ($T['fertig_minuten_format'] -f $Minuten)
                  Protokoll = ($T['fertig_protokoll_format'] -f $Minuten) }
    }

    $was = switch ($ExitCode) {
        5       { $T['mit_fehlern_beendet'] }
        2       { $T['auftrag_unbekannt'] }
        4       { $T['rechte_fehlen'] }
        default { ($T['abgebrochen_code_format'] -f $ExitCode) }
    }
    if ($Art -eq 'pruefen') { $was = ($T['nachsehen_unvollstaendig_format'] -f $was) }
    return @{ Gut = $false; Status = "$was. $($T['einzelheiten_im_protokoll'])"
              Protokoll = ($T['abschluss_protokoll_format'] -f $was, $Minuten, $ExitCode) }
}

function Raeume-Lauf-Auf {
    if ($Lauf.ps) { try { $Lauf.ps.Dispose() } catch { } ; $Lauf.ps = $null }
    if ($Lauf.rs) { try { $Lauf.rs.Close(); $Lauf.rs.Dispose() } catch { } ; $Lauf.rs = $null }
    $Lauf.kind = 0
}

# Der Taktgeber im Fenster-Thread: holt, was da ist, und schreibt es hin.
$Takt = New-Object System.Windows.Threading.DispatcherTimer
$Takt.Interval = [TimeSpan]::FromMilliseconds(150)
$Takt.Add_Tick({
  try {
    $zeile = $null
    # Pro Takt begrenzt viele Zeilen, sonst wird der Taktgeber bei einer sehr
    # gespraechigen Ausgabe selbst zum Blockierer.
    for ($i = 0; $i -lt 200; $i++) {
        if (-not $Warteschlange.TryDequeue([ref]$zeile)) { break }

        if ($zeile -and $zeile.StartsWith($MARKE_FERTIG)) {
            $Takt.Stop()
            Raeume-Lauf-Auf
            $dauer = [math]::Round(((Get-Date) - $Lauf.begonnen).TotalMinutes, 1)
            # Ohne lesbaren Code gilt der Lauf NICHT als gelungen: Wer nicht
            # weiss, wie es ausging, meldet kein Gruen.
            $code = -1
            [void][int]::TryParse($zeile.Substring($MARKE_FERTIG.Length), [ref]$code)
            $schluss = Bilde-Abschluss -Art $Lauf.art -ExitCode $code -Minuten $dauer
            # Stand merken (Feldtest 26.11.2026): Jedes beendete Nachsehen,
            # automatisch wie von Hand, landet als "Zuletzt geprüft" im Kopf.
            # Seit dem 13.12.2026 mit dem Ergebnis dabei, damit der naechste
            # Start die Karte zeigen kann, statt wieder nachzusehen.
            if ($Lauf.art -eq 'pruefen') {
                $sicherVar = Get-Variable -Name SicherZahl -Scope Script -ErrorAction SilentlyContinue
                $sicherStand = if ($sicherVar) { [int]$sicherVar.Value } else { 0 }
                Schreibe-Pruefstand -Gut ([bool]$schluss.Gut) -Sicher $sicherStand `
                    -FehlerText $(if (-not $schluss.Gut) { "$($schluss.Status)" } else { '' })
                Zeige-LetztePruefung
            }
            Schreibe ''
            Schreibe $schluss.Protokoll
            if ($schluss.Gut) { Setze-Beschaeftigt $false $schluss.Status -Gut }
            else              { Setze-Beschaeftigt $false $schluss.Status -Schlecht }
            Zeige-LaufErgebnis $schluss $Lauf.art $script:LaufAnzahl $dauer
            Baue-QuellenErgebnis
            return
        }

        if ($zeile -and $zeile.StartsWith($MARKE_KIND)) {
            $Lauf.kind = [int]$zeile.Substring($MARKE_KIND.Length)
            continue
        }

        Schreibe $zeile
    }
  } catch {
    # Wir sind schon beim Anzeigen kaputt: Der ERSTE Aufruf im Catch ist die
    # Freigabe (Setze-Beschaeftigt $false), BEVOR etwas anderes passieren
    # kann - ein zweiter Fehler beim Schreiben darf das Freigeben nicht
    # verhindern (Leiti, Pruefrunde 2). Beide Schreibe-Aufrufe tragen deshalb
    # je ein eigenes try/catch. Raeumen und Protokollzeile danach.
    try {
        $Takt.Stop()
        Setze-Beschaeftigt $false $T['status_fehlgeschlagen']
        Raeume-Lauf-Auf
        # Restlos leeren: Keine alte Marke darf einen spaeteren Lauf stoeren.
        $rest = $null
        while ($Warteschlange.TryDequeue([ref]$rest)) { }
        try { Schreibe '' } catch { }
        try { Schreibe ($T['status_anzeige_gestoert_format'] -f $_.Exception.Message) } catch { }
        try { Write-EigenesLog $_ } catch { }
    } catch { }
  }
})

# ============================================================================
#  Verhalten
# ============================================================================

# Jede Aktion in einem Netz. Ohne das beendet eine einzige Ausnahme - bei
# $ErrorActionPreference = 'Stop' reicht eine fehlende Funktion - das Skript,
# und das Fenster ist einfach weg, ohne ein Wort. Genau so ist es am
# 21.09.2026 passiert. Ein Werkzeug darf kaputtgehen; es darf nur nicht
# verschwinden, ohne zu sagen, woran.
function Fuehre-Sicher-Aus {
    param([scriptblock]$Tun, [string]$Was)
    try {
        & $Tun
    } catch {
        $Takt.Stop()
        Raeume-Lauf-Auf
        Schreibe ''
        Schreibe ($T['status_fehler_aufruf_format'] -f $Was, $_.Exception.Message)
        if ($_.InvocationInfo) { Schreibe "  $($_.InvocationInfo.PositionMessage.Trim())" }
        Setze-Beschaeftigt $false $T['status_fehlgeschlagen']
        try { Write-EigenesLog $_ } catch { }
    }
}

# Was schiefging, gehoert auch in die Protokolldatei: Wer das Fenster schon
# zugemacht hat, findet es sonst nirgends wieder.
function Write-EigenesLog {
    param($Fehler)
    $ordner = Split-Path $LogPfad
    if (-not (Test-Path $ordner)) { New-Item -ItemType Directory -Force -Path $ordner | Out-Null }
    $zeile = '[{0}] [GUI] [ERROR] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Fehler.Exception.Message
    Add-Content -Path $LogPfad -Value $zeile -Encoding UTF8
}

# Zuletzt geprueft (Feldtest 26.11.2026, Punkt 2): Der Stand wird nach JEDEM
# beendeten Nachsehen weggeschrieben, automatisch wie von Hand. Seit dem
# 13.12.2026 steht im Stand auch das ERGEBNIS (gut, Zahl offener
# Sicherheitsupdates, Fehlertext) — der naechste Start zeigt ihn als Karte,
# statt sofort wieder nachzusehen (Leiti-Auftrag). Ein fehl- oder
# misslungener Schreibvorgang darf das Fenster nicht beruehren: Die Zeile
# fehlt dann einfach einmal, der naechste Lauf schreibt sie wieder.
function Schreibe-Pruefstand {
    param([string]$Datei = $PruefstandDatei, [bool]$Gut, [int]$Sicher = 0, [string]$FehlerText = '')
    try {
        $ordner = Split-Path $Datei
        if (-not (Test-Path $ordner)) { New-Item -ItemType Directory -Force -Path $ordner | Out-Null }
        @{ zeit = (Get-Date).ToString('yyyy-MM-dd HH:mm')
           gut = [bool]$Gut
           sicher = [int]$Sicher
           fehlertext = "$FehlerText" } | ConvertTo-Json -Compress |
            Set-Content -LiteralPath $Datei -Encoding UTF8
    } catch { }
}

# The cached check as values: $null when no readable stand WITH a result
# exists (old entries carry only the time — nothing to show as a card, the
# header line keeps covering them). Never throws; a broken file reads as
# "no stand", the next check rewrites it.
function Lese-Pruefstand {
    param([string]$Datei = $PruefstandDatei)
    try {
        if (-not (Test-Path -LiteralPath $Datei)) { return $null }
        $stand = Get-Content -LiteralPath $Datei -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $stand -or -not "$($stand.zeit)") { return $null }
        if (-not $stand.PSObject.Properties['gut']) { return $null }
        $wann = [datetime]::ParseExact("$($stand.zeit)", 'yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
        # Property checks, not direct reads: under StrictMode a missing field
        # of a hand-written stand would throw, and a broken stand must read
        # as "no stand", never as a broken window.
        $sicherWert = if ($stand.PSObject.Properties['sicher']) { [int]$stand.sicher } else { 0 }
        $fehlerWert = if ($stand.PSObject.Properties['fehlertext']) { "$($stand.fehlertext)" } else { '' }
        return @{ Zeit = $wann; Gut = [bool]$stand.gut; Sicher = $sicherWert; FehlerText = $fehlerWert }
    } catch { return $null }
}

# Fresh enough to skip the opening check? True only for a readable stand
# younger than $PruefstandMaxStunden (default 24 h, Leiti order 13.12.2026).
# Missing, unreadable or old entries read as stale: the start looks again.
function Test-PruefstandFrisch {
    param([string]$Datei = $PruefstandDatei, [int]$MaxStunden = $PruefstandMaxStunden)
    try {
        if (-not (Test-Path -LiteralPath $Datei)) { return $false }
        $stand = Get-Content -LiteralPath $Datei -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $stand -or -not "$($stand.zeit)") { return $false }
        $wann = [datetime]::ParseExact("$($stand.zeit)", 'yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
        return (((Get-Date) - $wann).TotalHours -lt $MaxStunden)
    } catch { return $false }
}

# The opening card from the cache (Leiti order 13.12.2026): a start is not a
# reason to check — the machine is the same one, so the window STATES what
# the last check found, with its Stand-Zeitpunkt in the card's time slot.
# The header line above ("Zuletzt geprueft") says the same time and steps
# back for it (house rule: never twice). Returns $true when a cached result
# was shown; the caller falls back to the last silent run otherwise.
function Zeige-PruefstandKarte {
    param([string]$Datei = $PruefstandDatei)
    $stand = Lese-Pruefstand -Datei $Datei
    if (-not $stand) { return $false }
    $wann = $stand.Zeit.ToString('dd.MM.yyyy, HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
    if ($stand.Gut) {
        # Same wording as the card right after a finished check
        # (Zeige-LaufErgebnis), rebuilt from the stored counts so the card
        # speaks the CURRENT window language, not the one of the check.
        $satz = if ($stand.Sicher -eq 1) { $T['nachgesehen_sicher_eins'] }
                elseif ($stand.Sicher -gt 1) { ($T['nachgesehen_sicher_zahl_format'] -f $stand.Sicher) }
                else { $T['nachgesehen_ehrlich'] }
        Zeige-Ergebnis -Zahl ([string][char]0x2713) -Satz $satz `
            -Zeit ($T['pruefstand_format'] -f $wann) -Ton $(if ($stand.Sicher -gt 0) { 'warn' } else { 'gut' })
    } else {
        Zeige-Ergebnis -Zahl '!' -Satz $stand.FehlerText `
            -Zeit ($T['pruefstand_format'] -f $wann) -Ton 'schlecht'
    }
    $E.TxtLetztePruefung.Visibility = 'Collapsed'
    return $true
}

# Kennung schreiben und wegnehmen: Nur das echte Fenster (vor ShowDialog)
# meldet sich; Werkstattlaeufe (-NurPruefen, -Abbild, -Selbsttest) enden,
# bevor sie hier ankommen. Add_Closed raeumt normal auf, das finally
# darueber auch bei einem Abbruch ausnahmsweise.
function Schreibe-GuiKennung {
    try {
        $ordner = Split-Path $GuiPidDatei
        if (-not (Test-Path $ordner)) { New-Item -ItemType Directory -Force -Path $ordner | Out-Null }
        Set-Content -LiteralPath $GuiPidDatei -Value $PID -Encoding ASCII
    } catch { }
}
function Entferne-GuiKennung {
    try { if (Test-Path -LiteralPath $GuiPidDatei) { Remove-Item -LiteralPath $GuiPidDatei -Force } } catch { }
}
$fenster.Add_Closed({ Entferne-GuiKennung })

function Zeige-LetztePruefung {
    try {
        $stand = $null
        if (Test-Path -LiteralPath $PruefstandDatei) {
            $stand = Get-Content -LiteralPath $PruefstandDatei -Raw -Encoding UTF8 | ConvertFrom-Json
        }
        if ($stand -and "$($stand.zeit)") {
            # Feldtest 26.11.2026 (Bild 598): ohne die Minuten-Gruppe stand
            # dort "26.11.2026, 14" und brach mitten in der Uhrzeit ab.
            if ("$($stand.zeit)" -match '^(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d)$') {
                $wann = "{0}.{1}.{2}, {3}:{4}" -f $Matches[3], $Matches[2], $Matches[1], $Matches[4], $Matches[5]
                $E.TxtLetztePruefung.Text = ($T['letzte_pruefung_format'] -f $wann)
            } else {
                $E.TxtLetztePruefung.Text = ($T['letzte_pruefung_format'] -f "$($stand.zeit)")
            }
            $E.TxtLetztePruefung.Visibility = 'Visible'
        } else {
            $E.TxtLetztePruefung.Visibility = 'Collapsed'
        }
    } catch {
        $E.TxtLetztePruefung.Visibility = 'Collapsed'
    }
}

function Starte-FensterNeu {
    <#
        Neustart aus dem laufenden Fenster (Sprachwechsel, Selbst-Update).
        Chip 49, David, 25.11.2026: Direkt gegen das versteckte
        powershell-Fenster (gleiches Exe, -WindowStyle Hidden -File) statt
        ueber die .bat - deren Konsole blieb bis zum Aufbau des neuen WPF-
        Fensters sichtbar. -WorkingDirectory haelt das Arbeitsverzeichnis;
        die Rueckgabekette bleibt, weil derselbe Exit-Wege gilt wie beim
        Start ueber die .bat (Exit-Codes der GUI, Fehler im Fenster und im
        Protokoll).

        -OhneAutoPruefung (Leiti-Auftrag 13.12.2026): Der Neustart nach dem
        Sprachwechsel darf nicht seinerseits wieder nachsehen — die Sprache
        wechselt nur die Texte, der gezeigte Pruefstand bleibt stehen.
    #>
    param([switch]$OhneAutoPruefung)
    $argumente = @(
        '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden',
        '-File', ("`"{0}`"" -f $PSCommandPath))
    if ($OhneAutoPruefung) { $argumente += '-OhneAutoPruefung' }
    Start-Process -FilePath $ExePfad -WorkingDirectory $SkriptOrdner -ArgumentList $argumente
}

# Ein gemeinsames Nachsehen, manuell und automatisch (Feldtest 26.11.2026):
# Der Auftrag `pruefen` des Kerns sieht NUR nach, er installiert nichts.
# Netz (3.3.21, Prueferfund GUI:2690): Der Start lief bisher OHNE
# Fuehre-Sicher-Aus. Scheiterte Starte-Kette VOR dem BeginInvoke (Runspace
# oeffnen, PowerShell erzeugen), wurde keine FERTIG-Marke geschrieben, der
# Takt lief ins Leere — und die Klicksperre der automatischen Pruefung blieb
# ewig stehen. Derselbe Schutz wie bei BtnStart/BtnPruefen: das ganze
# Nachsehen im Netz, im Fehlerfall Freigabe (Setze-Beschaeftigt $false),
# Raeumen, Fehlermeldung und Log.
function Starte-Nachsehen {
    # Automatisch heisst: ohne die Karte aufzuklappen, das Fenster ist gerade
    # erst offen; der Wechsel in die Protokollansicht gehoert zum Knopf.
    param([switch]$Automatisch)
    if ($Lauf.ps -or $Lauf.kind -gt 0) { return }
    Fuehre-Sicher-Aus -Was 'Nachsehen' -Tun {
        Setze-Beschaeftigt $true $T['status_sieht_nach']
        if (-not $Automatisch) { Zeige-Details $true }
        Starte-Kette -Auftraege @(@{ Name = 'pruefen'; Titel = 'Was steht an' }) -Art 'pruefen'
        $Takt.Start()
    }
}

$E.BtnStart.Add_Click({
    Fuehre-Sicher-Aus -Was 'Aktualisieren' -Tun {
        $auftraege = Gewaehlte-Auftraege
        if ($auftraege.Count -eq 0) {
            $E.TxtStatus.Text = $T['status_nichts_ausgewaehlt']
            return
        }
        Setze-Beschaeftigt $true $T['status_laeuft']
        # Feldtest 26.11.2026: Nach dem Klick direkt in die Protokollansicht,
        # damit zu sehen ist, was der Lauf tut, ohne den Knopf noch einmal zu
        # suchen. Erst sperren, dann aufklappen: Zeige-Details zeigt das
        # Live-Fenster nur bei laufendem Takt an.
        Zeige-Details $true
        Starte-Kette -Auftraege $auftraege -Art 'alles'
        $Takt.Start()
    }
})

$E.BtnPruefen.Add_Click({
    Fuehre-Sicher-Aus -Was 'Nachsehen' -Tun { Starte-Nachsehen }
})

# Proaktive Pruefung (Feldtest 26.11.2026, Punkt 2): Beim Oeffnen sieht der
# Manager einmal selbst nach, ohne dass jemand einen Knopf drueckt. Installiert
# wird dabei nichts, es gilt dieselbe Klicksperre wie bei jedem Lauf.
#
# Leiti-Auftrag 13.12.2026: Ein Start ist KEIN Grund mehr, von selbst
# nachzusehen — das Geraet ist dasselbe geblieben. Der Oeffnungs-Lauf bleibt
# nur fuer einen fehlenden oder veralteten Stand (aelter als
# $PruefstandMaxStunden Stunden); die Karte zeigt den gecachten Stand mit
# Zeitpunkt. Knopfdruck (BtnPruefen) und der naechtliche Lauf pruefen immer.
function Starte-AutoPruefung {
    # -OhneAutoPruefung rides along from the language-switch restart: texts
    # only, the shown stand stays. Get-Variable, not a direct read: the probe
    # calls this function in isolation, under StrictMode.
    $autoAus = Get-Variable -Name OhneAutoPruefung -Scope Script -ErrorAction SilentlyContinue
    if ($autoAus -and $autoAus.Value) { return }
    if (Test-PruefstandFrisch) { return }
    if ($Lauf.ps -or $Lauf.kind -gt 0 -or $Takt.IsEnabled) { return }
    Starte-Nachsehen -Automatisch
}

$E.BtnZeit.Add_Click({
    $zeit = "$($E.TxtZeit.Text)".Trim()
    # Erst hier pruefen, damit die Rueckmeldung sofort im Fenster steht statt
    # erst nach dem Start eines Prozesses. Der Kern prueft trotzdem noch
    # einmal: Er wird auch von woanders gerufen.
    if ($zeit -notmatch '^([01]?\d|2[0-3]):([0-5]\d)$') {
        $E.TxtAufgabe.Text = $T['zeit_format_fehler']
        return
    }
    $E.TxtAufgabe.Text = $T['zeit_wird_eingerichtet']
    try {
        $roh = & $ExePfad -NoProfile -ExecutionPolicy Bypass -File $Kern -AufgabeZeit $zeit 2>&1
        if ($LASTEXITCODE -ne 0) {
            $E.TxtAufgabe.Text = ($T['zeit_misslungen_format'] -f ($roh | Select-Object -Last 1))
            return
        }
        # Nicht die eigene Eingabe zurueckspiegeln, sondern neu nachfragen:
        # Angezeigt wird damit, was WIRKLICH eingetragen ist.
        Zeige-Aufgabe (Hole-Aufgabe)
    } catch {
        $E.TxtAufgabe.Text = ($T['zeit_misslungen_format'] -f $_.Exception.Message)
    }
})

$E.BtnProtokoll.Add_Click({
    # One combined view (Chip 49): the button toggles it like the tiles do.
    if (-not (Test-Path $LogPfad)) { $E.TxtStatus.Text = $T['kein_protokoll']; return }
    if (-not $AnsichtGeladen) {
        # Without the view module as before: a copy in the editor.
        Start-Process -FilePath $ExePfad -WindowStyle Hidden -ArgumentList @(
            '-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$Kern`"",'-ProtokollAnzeigen')
        return
    }
    if (Details-Offen) { Zeige-Details $false } else { Zeige-Details $true }
})
$E.BtnFilterAlles.Add_Click({ $script:FilterFehler = $false; Zeige-ProtokollAnsicht })
$E.BtnFilterFehler.Add_Click({ $script:FilterFehler = $true; Zeige-ProtokollAnsicht })
# Die vier kleinen Karten oben: Einstellungen schaltet ihre Karte, Verlauf
# und Protokoll oeffnen dieselbe Zusammenleg-Ansicht (eine Ansicht fuer
# beides, Chip 49).
$E.KachelEinstellungen.Add_Click({
    # Akkordeon (3.3.20, David): beim Oeffnen klappt der bisherige Abschnitt
    # (Verlauf-Karte) zu; ueber Zeige-Details $false gehen auch die Filter
    # der Protokoll-Ansicht mit zu.
    if ($E.PanelEinstellungen.Visibility -eq 'Visible') {
        $E.PanelEinstellungen.Visibility = 'Collapsed'
    } else {
        if (Details-Offen) { Zeige-Details $false }
        $E.PanelEinstellungen.Visibility = 'Visible'
    }
    Aktualisiere-Kacheln
})
$E.KachelVerlauf.Add_Click({
    if (Details-Offen) { Zeige-Details $false } else { Zeige-Details $true }
})
foreach ($c in @($E.ChkWinget, $E.ChkChoco, $E.ChkWindows, $E.ChkStore, $E.ChkTreiber)) { $c.Add_Click({ Aktualisiere-Kacheln; Speichere-GuiEinstellungen }) }

# Intel-Auto-Install ist keine Quelle, sondern ein Verhalten des naechtlichen
# Laufs: kein Kachel-Zaehler, nur speichern.
$E.ChkIntelAuto.Add_Click({ Speichere-GuiEinstellungen })

# Davids Regler (25.11.2026): selbstUpdate.pruefen an/aus, gespeichert in der
# Maschinen-Konfiguration. Klarheit statt Annahme: die Statuszeile steht im Kopf.
$E.ChkSelbstPruefen.Add_Click({
    Speichere-GuiEinstellungen
    if (-not $E.ChkSelbstPruefen.IsChecked) {
        # Der letzte gemerkte Stand bleibt lesbar (3.3.22, David): der
        # Schalter sagt nur, dass nicht mehr von selbst gefragt wird — der
        # Stand aus dem Zustand zeigt weiter, statt nichts (Frueher stand
        # hier -Zustand $null und der Zeitpunkt fiel weg).
        Zeige-SelbstUpdateStatus -Schalter @{ Pruefen = $false } -Zustand (Lies-SelbstUpdateZustand $SelbstUpdateZustand)
    } else {
        # Manueller Klick prueft TROTZ Drossel (Leiti-Auftrag 13.12.2026,
        # Punkt 3): Der Schalter sagt, was VON SELBST passiert, nicht was ein
        # Klick darf.
        $script:NeueFassung = $null
        $E.BannerNeueFassung.Visibility = 'Collapsed'
        Pruefe-Neue-Fassung -Erzwungen
    }
})

function Speichere-GuiEinstellungen {
    param([string]$SpracheNeu = '')
    $code = if ($SpracheNeu) { $SpracheNeu } else { $Sprache }
    $quellen = @{
        winget         = [bool]$E.ChkWinget.IsChecked
        chocolatey     = [bool]$E.ChkChoco.IsChecked
        windowsUpdate  = [bool]$E.ChkWindows.IsChecked
        microsoftStore = [bool]$E.ChkStore.IsChecked
        treiber        = [bool]$E.ChkTreiber.IsChecked
    }
    return Schreibe-GuiKonfig -Ordner $SkriptOrdner -Sprache $code -Pruefung ([bool]$E.ChkSelbstPruefen.IsChecked) -Quellen $quellen -IntelAuto ([bool]$E.ChkIntelAuto.IsChecked)
}

function Zeige-SelbstUpdateStatus {
    <# Die Statuszeile der Selbst-Update-Pruefung (Davids Wunsch, 25.11.2026):
       Sagt das Ergebnis der Tagespruefung und, dass nichts von selbst
       installiert wird. Zeigt der Kopf schon die Zeile mit der neuen Fassung,
       tritt sie zurueck. #>
    param($Schalter, $Zustand)
    $zeitpunkt = Get-SelbstUpdateZeitpunkt -Zustand $Zustand -Sprache $Sprache
    $hinweis = Text-SelbstUpdateHinweis -PruefenAn ([bool]$Schalter.Pruefen) -Zeitpunkt $zeitpunkt -NeueFassung ([bool]$script:NeueFassung) -Version $UpdaterVersion -Sprache $Sprache
    if ($hinweis) {
        $E.TxtSelbstUpdate.Text = $hinweis
        $E.TxtSelbstUpdate.Visibility = 'Visible'
    } else {
        $E.TxtSelbstUpdate.Visibility = 'Collapsed'
    }
}

function Wechsle-GuiSprache {
    param([string]$Code)
    if ($Code -eq $Sprache -or $Lauf.kind -gt 0) { return }
    if (-not (Speichere-GuiEinstellungen -SpracheNeu $Code)) {
        $E.TxtStatus.Text = $T['sprache_speichern_fehler']
        return
    }
    # Neu bauen heisst hier neu starten (eine Fassung, ein Aufbau; einzelne
    # Texte zu tauschen vergisst drei von vier Stellen, siehe MEHRSPRACHIG.md).
    # -OhneAutoPruefung (Leiti-Auftrag 13.12.2026): Der Sprachwechsel ist
    # Kosmetik — das neue Fenster zeigt den gecachten Pruefstand und prueft
    # NICHT noch einmal von selbst.
    Starte-FensterNeu -OhneAutoPruefung
    $script:SchlussAnlass = 'automatisch'
    $fenster.Close()
}

$E.BtnSpracheDe.Add_Click({ Wechsle-GuiSprache 'de' })
$E.BtnSpracheEn.Add_Click({ Wechsle-GuiSprache 'en' })

# Ein Hyperlink in WPF oeffnet von sich aus GAR NICHTS - ohne diesen Handler
# ist er nur blauer Text. Die Adresse steht fest im Fenster, es kommt nichts
# von aussen hinein, deshalb genuegt hier der direkte Aufruf.
$E.LinkMelucio.Add_RequestNavigate({
    param($absender, $ereignis)
    try { Start-Process $ereignis.Uri.AbsoluteUri } catch { }
    $ereignis.Handled = $true
})

$E.BtnSchliessen.Add_Click({ $fenster.Close() })

# ---------------------------------------------------------------------------
#  Keyboard shortcuts (Leiti order, 24.11.2026)
# ---------------------------------------------------------------------------
# Five Ctrl combos on the EXISTING buttons: raising the WPF Click event on a
# button is exactly what a mouse click does, so there is no second code path
# into the logic. PreviewKeyDown on the window catches the keys whatever
# element holds the focus; everything without Ctrl travels on untouched.
# With the focus inside a text field the handler keeps out of the way
# entirely, so typing is never intercepted. A disabled button (a run is in
# progress) stays silent, just as a click on it would.
$Shortcuts = @{
    [System.Windows.Input.Key]::S = 'BtnStart'
    [System.Windows.Input.Key]::N = 'BtnPruefen'
    [System.Windows.Input.Key]::P = 'BtnProtokoll'
    [System.Windows.Input.Key]::F = 'KachelEinstellungen'
    [System.Windows.Input.Key]::Q = 'BtnSchliessen'
}
$fenster.Add_PreviewKeyDown({
    param($sender, $keyEvent)
    if (([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) -eq 0) { return }
    # Focus in a text field: hands off, the field owns the keys.
    # Deliberately NO type literal here (field report 28.12.2026): PowerShell
    # resolves type literals only at runtime, and inside an event handler not
    # until a key is pressed. The old literal named
    # 'System.Windows.Controls.TextBoxBase' - a type that does not exist (the
    # real TextBoxBase lives in the Primitives namespace) - so EVERY Ctrl
    # keypress threw and took the window down with it. PSObject.TypeNames
    # lists base classes as well (TextBox and RichTextBox both derive from
    # Primitives.TextBoxBase) and cannot throw.
    $fokus = [System.Windows.Input.Keyboard]::FocusedElement
    if ($null -ne $fokus -and $fokus.PSObject.TypeNames -contains 'System.Windows.Controls.Primitives.TextBoxBase') { return }
    # An unmapped combo (say Ctrl+C on a button) must do nothing at all:
    # without this guard the lookup yields $null and the $E index with a
    # $null key throws under StrictMode - the window would go down.
    if (-not $Shortcuts.ContainsKey($keyEvent.Key)) { return }
    $knopf = $E[$Shortcuts[$keyEvent.Key]]
    if (-not $knopf -or -not $knopf.IsEnabled) { return }
    $keyEvent.Handled = $true
    $knopf.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Button]::ClickEvent)))
})

# Beim Schliessen aufraeumen (Feldtest 26.11.2026, Punkt 4): Ein Kindprozess,
# der weiterinstalliert, waehrend sein Fenster weg ist, ist genau die Sorte
# Geist, die man spaeter im Task-Manager sucht.
#
# WARUM DAS FENSTER NUR SEHR VERZOEGERT SCHLOSS (gemessen, 26.11.2026): Der
# alte Schluss rief Raeume-Lauf-Auf auf, und $rs.Close() wartet SYNCHRON auf
# das Ende der Pipeline im Hintergrund-Runspace. Die sitzt wartend in
# StandardOutput.ReadLine() des Kindprozesses; ein Stopp kann einen nativen
# ReadLine-Aufruf nicht abbrechen, es wartet auf die NAECHESTEN Ausgabezeile.
# Im Labor: Kind schweigt 20 s, das Schliessen blockiert genau diese 20 s.
# Stirbt nur der Kern-PowerShell, haelt ein Enkel wie winget den Strom offen;
# stirbt der Verweis ueberhaupt nicht (Kind-PID noch nicht angekommen),
# wartet Close() auf einen noch laufenden Auftrag. Nie synchron warten.
# Stattdessen: der GANZE Baum stirbt (taskkill /T, sonst haelt ein Enkel den
# Strom offen, das Ende kommt nie), die Pipeline mit BeginStop nur
# ANSTOSSEN und den Runspace asynchron schliessen. Gemessen: statt 20 014 ms
# bleiben es 1 052 ms, ohne -Wait am taskkill noch weniger; was uebrig
# bleibt, raeumt der Hintergrund selbst auf und faellt mit dem Prozess fort.
# Der Schluss wird belegt (zurueckportiert aus v3.3.15, PR 5/6):
#
# Ein Abbruch im Fenster-Thread darf das Fenster nicht mehr still sterben
# lassen (Feldfund 29.11.2026): "Index auf ein NULL-Array" in einem Tick
# beendete den ganzen Prozess - ohne Zeile im App-Log, waehrend der Kern-Lauf
# als Kind weiterlief. Genau so starb 3.3.16/3.3.17 beim Starter-Start: das
# Fenster ging zu, gleich nach der Uebersicht. Der Haken hier faengt jede
# unbehandelte Ausnahme im Fenster-Thread, schreibt sie mit Anlass und
# Fundstelle ins App-Log (GUI-Protokoll, Stufe ERROR) und markiert sie als
# behandelt - das Fenster bleibt offen, statt still zu sterben.
$fenster.Dispatcher.add_UnhandledException({
    param($absender, $ereignis)
    $herkunft = ''
    try {
        for ($i = 0; $i -lt $Error.Count; $i++) {
            if ([object]::ReferenceEquals($Error[$i].Exception, $ereignis.Exception)) {
                $herkunft = ("$($Error[$i].InvocationInfo.PositionMessage)" -replace '\s+', ' ').Trim()
                break
            }
        }
    } catch { }
    try {
        Add-Content -Path $LogPfad -Value ('[{0}] [GUI] [ERROR] Abbruch im Fenster: {1}{2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ereignis.Exception.Message, $(if ($herkunft) { " | $herkunft" } else { '' })) -Encoding UTF8
    } catch { }
    $ereignis.Handled = $true
})

# Schluss-Anlass und Schluss-Zeile: Automatische Schliessungen (Sprachwechsel,
# Selbst-Update) tragen ihren Anlass hierher; wer nur am Fenster klickt, ist
# nutzergesteuert. Bleibt am Ende des Prozesses die Zeile aus, schreibt das
# Ende selbst "unbekannt" - genau dann ist das Fenster gestorben, OHNE sich
# regelmaessig zu schliessen (stiller Absturz), und genau das soll im Log
# belegt sein (zurueckportiert aus v3.3.15).
$script:SchlussAnlass = 'unbekannt'
$script:SchlussZeileGeschrieben = $false

$fenster.Add_Closing({
    $Takt.Stop()
    $anlass = if ($script:SchlussAnlass -eq 'automatisch') { 'automatisch' } else { 'nutzergesteuert' }
    try {
        Add-Content -Path $LogPfad -Value ('[{0}] [GUI] [INFO] Fenster schliesst (Anlass: {1})' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $anlass) -Encoding UTF8
        $script:SchlussZeileGeschrieben = $true
    } catch { }
    if ($Lauf.kind -gt 0) {
        try {
            Start-Process -FilePath 'taskkill.exe' -ArgumentList "/PID $($Lauf.kind) /T /F" -WindowStyle Hidden
        } catch {
            try { Stop-Process -Id $Lauf.kind -Force -ErrorAction Stop } catch { }
        }
    }
    if ($Lauf.ps) { try { $null = $Lauf.ps.BeginStop($null, $null) } catch { } }
    if ($Lauf.rs) {
        try { $Lauf.rs.CloseAsync() } catch { try { $Lauf.rs.Close() } catch { } }
    }
})

function Hole-Aufgabe {
    <#
        Fragt den Kern nach dem Zustand der Aufgabenplanung.

        NICHT selbst nachsehen, obwohl es hier zwei Zeilen waeren: Ob eine
        Aufgabe "auf diese Fassung zeigt", ist eine Fachfrage (Pfade
        aufloesen, Gross- und Kleinschreibung, Sonderformen), und die gehoert
        genau einmal beantwortet. Dieselbe Regel wie bei den Auftraegen: Die
        Oberflaeche fragt, der Kern weiss.
    #>
    try {
        $roh = & $ExePfad -NoProfile -ExecutionPolicy Bypass -File $Kern -Sprache $Sprache -AufgabeStatus 2>&1
        $zeile = ($roh | Where-Object { "$_".TrimStart().StartsWith('{') } | Select-Object -Last 1)
        if (-not $zeile) { return $null }
        return $zeile | ConvertFrom-Json
    } catch { return $null }
}

function Zeige-Aufgabe {
    <# Traegt den Zustand in Feld und Zeile ein. #>
    param($a)
    if (-not $a) {
        $E.TxtAufgabe.Text = $T['aufgabe_lesen_fehler']
        return
    }
    if (-not $a.eingerichtet) {
        $E.TxtZeit.Text = '04:00'
        $E.TxtAufgabe.Text = $T['aufgabe_keine']
        return
    }
    if ($a.zeit) { $E.TxtZeit.Text = $a.zeit }
    $text = ($T['aufgabe_naechster_format'] -f $a.naechsterLauf)
    if ($a.letzterLauf) { $text += "  ·  " + ($T['aufgabe_zuletzt_format'] -f $a.letzterLauf) }
    if (-not $a.zeigtHierher) {
        # Der wichtigste Fall, deshalb zuerst und im Klartext: Die Aufgabe
        # startet eine ANDERE Datei, der nächtliche Lauf arbeitet also mit
        # einem anderen Stand als dieses Fenster.
        $text = ($T['aufgabe_andere_fassung'] -f $a.pfad) + "`n" + $text
    }
    # Die Vorgabe der Aufgabenplanung ist Priorität 7 (niedrig). Unter Last
    # kommt der Lauf dann zu kurz, und seine Zeitgrenzen reißen (03.10.2026).
    # Über PSObject.Properties gefragt: Eine ältere Fassung des Kerns kennt
    # das Feld nicht, und unter StrictMode wirft der direkte Zugriff.
    $prio = $a.PSObject.Properties['prioritaet']
    if ($prio -and $null -ne $prio.Value -and [int]$prio.Value -ge 7) {
        $text += "`n" + ($T['aufgabe_prio_format'] -f $prio.Value)
    }
    $E.TxtAufgabe.Text = $text
}

# ---------------------------------------------------------------------------
#  Ergebniskarte (Standardansicht) und Protokoll-Ansicht
# ---------------------------------------------------------------------------
$script:LaufAnzahl = 0
$script:SicherZahl = 0
$script:FilterFehler = $false

function Details-Offen { return ($E.PanelDetails.Visibility -eq 'Visible') }

function Zeige-Details {
    # EINE Karte (Chip 49; ein Feld statt zweier, Tafel 584, David,
    # 25.11.2026): der alte Modus-Umschalter (verlauf gegen protokoll) ist
    # weg, die Karte zeigt den Verlauf dieser Sitzung oben und das
    # Sieben-Tage-Protokoll darunter in einem Feld. Die Filter der
    # Protokoll-Ansicht gehoeren zur Karte und sind mit der Ansicht da. Frisch
    # gelesen wird das Protokoll jedes Mal beim Oeffnen, damit die Ansicht
    # nicht auf altem Stand steht.
    param([bool]$Ja)
    $E.PanelDetails.Visibility = if ($Ja) { 'Visible' } else { 'Collapsed' }
    # Akkordeon (3.3.20, David): es ist immer nur EIN Abschnitt offen. Oeffnet
    # die Verlauf-Karte, klappt der Einstellungs-Bereich zu - nicht mehr
    # beides gleichzeitig untereinander.
    if ($Ja -and $E.PanelEinstellungen.Visibility -eq 'Visible') {
        $E.PanelEinstellungen.Visibility = 'Collapsed'
    }
    $filterSicht = if ($Ja -and $AnsichtGeladen) { 'Visible' } else { 'Collapsed' }
    $E.BtnFilterAlles.Visibility = $filterSicht
    $E.BtnFilterFehler.Visibility = $filterSicht
    if ($Ja) {
        if ($AnsichtGeladen) { Zeige-ProtokollAnsicht }
    }
    # Das Lauf-Details-Feld unten gehoert seit 3.3.19 zum eigenen Umschalter
    # (BtnLaufDetails), nicht mehr zur Verlauf-Karte.
    Aktualisiere-Kacheln
}

function Aktualisiere-Kacheln {
    # Kacheln tragen Beschriftungen, keine laufende Statistik (Chip 49):
    # "Einstellungen", "Verlauf", "Protokoll" - die Zahlen stehen in den
    # Feldern dahinter. Hier bleibt nur die Stellung (aufgeklappt oder zu).
    $rahmen = @{
        KachelEinstellungen = ($E.PanelEinstellungen.Visibility -eq 'Visible')
        KachelVerlauf       = (Details-Offen)
    }
    foreach ($k in $rahmen.Keys) {
        # Der Rahmen steckt in der Vorlage; die Stellung zeigt die Hintergrundfarbe.
        if ($rahmen[$k]) { $E[$k].Background = $fenster.FindResource('Tief') }
        else { $E[$k].ClearValue([System.Windows.Controls.Control]::BackgroundProperty) }
    }
}

function Zeige-Ergebnis {
    param([string]$Zahl, [string]$Satz, [string]$Zeit = '', [string]$Ton = 'neutral')
    $schluessel = switch ($Ton) { 'gut' { 'Gut' } 'warn' { 'Warn' } 'schlecht' { 'Schlecht' } default { 'SchriftLei' } }
    $pinsel = $fenster.FindResource($schluessel)
    $E.TxtZahl.Text = $Zahl
    $E.TxtZahl.Foreground = $pinsel
    $glyph = switch ($Ton) { 'gut' { 0xE73E } 'warn' { 0xE7BA } 'schlecht' { 0xE783 } default { 0xE895 } }
    $E.TxtIconErgebnis.Text = [string][char]$glyph
    $E.TxtIconErgebnis.Foreground = $pinsel
    # Feldtest 26.11.2026 (Bild 144): steht in der grossen Zahl selbst ein
    # Haken (Nachsehen, oder Lauf ohne Updates), steht sonst daneben noch
    # einmal das Symbol in derselben Form: zwei Haekchen uebereinander. Das
    # Symbol tritt dann zurueck, der Haken bleibt einfach da.
    $E.TxtIconErgebnis.Visibility = if ($Zahl -eq [string][char]0x2713) { 'Collapsed' } else { 'Visible' }
    $E.StreifenErgebnis.Background = $pinsel
    $E.TxtErgebnis.Text = $Satz
    $E.TxtErgebnisZeit.Text = $Zeit
    $E.TxtErgebnisZeit.Visibility = if ($Zeit) { 'Visible' } else { 'Collapsed' }
}

# Beim Oeffnen: aus dem Protokoll, was der letzte stille Lauf tat.
function Zeige-LetztenLaufKarte {
    if (-not $AnsichtGeladen) { return }
    try {
        if (-not (Test-Path $LogPfad)) {
            Zeige-Ergebnis -Zahl ([string][char]0x2013) -Satz $T['kein_protokoll'] -Ton 'neutral'
            return
        }
        $zeilen = Get-Content -Path $LogPfad -Tail 400 -Encoding UTF8 -ErrorAction Stop
        $lauf = Get-LetzterLauf (ConvertTo-ProtokollEintraege $zeilen)
        $karte = Bilde-ErgebnisKarte $lauf -SprachTabelle $T
        $zeit = ''
        if ($lauf.Gefunden -and $lauf.Wann -match '^(\d{4})-(\d\d)-(\d\d) (\d\d:\d\d)') {
            $zeit = ($T['letzter_stiller_format'] -f ("$($Matches[3]).$($Matches[2]).$($Matches[1]), $($Matches[4])"))
        }
        Zeige-Ergebnis -Zahl $karte.Zahl -Satz $karte.Satz -Zeit $zeit -Ton $karte.Ton
        # Keine Lauf-Zaehlung mehr auf der Kachel (Chip 49): die Kachel nennt,
        # was sie ist; die Zaehlung war eine Statistik ohne Standort.
        # Die Kopfzeile sagt dasselbe: nicht doppelt zeigen.
        $E.TxtLetzterLauf.Visibility = 'Collapsed'
    } catch {
        Zeige-Ergebnis -Zahl ([string][char]0x2013) -Satz $T['protokoll_lesen_fehler'] -Ton 'neutral'
    }
}

# Oeffnungs-Stand aus dem letzten stillen Lauf (3.3.23, David): Lief der
# naechtliche Lauf und hat er installiert, soll das Fenster sein ERGEBNIS
# zeigen und nicht noch einmal alles durchscannen. Lesbar ist der Lauf nur,
# wenn er ABGESCHLOSSEN ist ([SILENT-DONE], kein [SILENT-FAILED]) und frisch
# ist (innerhalb derselben 24-h-Grenze wie der Pruefstand). Gescheiterte,
# alte und fehlende Laeufe lesen als "kein Stand": Dann sieht die Oeffnung
# weiter von selbst nach, wie bisher. Nie wirft: Ein kaputtes Protokoll
# darf die Oeffnung nicht brechen, sie macht dann einfach weiter wie vorher.
function Hole-StillerLaufStand {
    param([string]$Datei = $LogPfad, [int]$MaxStunden = $PruefstandMaxStunden)
    try {
        if (-not $AnsichtGeladen) { return $null }
        if (-not (Test-Path $Datei)) { return $null }
        $zeilen = Get-Content -Path $Datei -Tail 400 -Encoding UTF8 -ErrorAction Stop
        $lauf = Get-LetzterLauf (ConvertTo-ProtokollEintraege $zeilen)
        if (-not $lauf.Gefunden -or $lauf.Gescheitert) { return $null }
        $wann = [datetime]::ParseExact("$($lauf.Wann)", 'yyyy-MM-dd HH:mm',
            [System.Globalization.CultureInfo]::InvariantCulture)
        if (((Get-Date) - $wann).TotalHours -ge $MaxStunden) { return $null }
        return @{ Lauf = $lauf; Zeit = $wann }
    } catch { return $null }
}

# Die Oeffnungs-Karte dazu: Ergebnis des letzten Laufs, klar beschriftet als
# Stand aus DIESEM Lauf (mit Uhrzeit), nicht als frische Pruefung. Ein noch
# frischerer GUI-Pruefstand (Test-PruefstandFrisch) gewinnt: Er ist die
# juengere Aussage ueber die Maschine. Rueckgabe $true heisst: Es gibt einen
# gueltigen Stand, die Oeffnung braucht nicht selbst nachzusehen. Der Knopf
# Aktualisieren bleibt unberuehrt - er sieht immer frisch nach.
function Zeige-StillerLaufKarte {
    param([string]$Datei = $LogPfad)
    $eintrag = Hole-StillerLaufStand -Datei $Datei
    if (-not $eintrag) { return $false }
    $stand = Lese-Pruefstand
    if ($stand -and (Test-PruefstandFrisch) -and $stand.Zeit -gt $eintrag.Zeit) { return $false }
    $karte = Bilde-ErgebnisKarte $eintrag.Lauf -SprachTabelle $T
    $wann = $eintrag.Zeit.ToString('dd.MM.yyyy, HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
    Zeige-Ergebnis -Zahl $karte.Zahl -Satz $karte.Satz `
        -Zeit ($T['lauf_stand_format'] -f $wann) -Ton $karte.Ton
    return $true
}

# Nach einem Lauf im Fenster: Zahl aus der Ausgabe, sonst Haken oder Ausrufezeichen.
function Zeige-LaufErgebnis {
    param($Schluss, [string]$Art, [int]$Anzahl, [double]$Minuten)
    if ($Schluss.Gut) {
        if ($Art -eq 'pruefen') {
            # A green check can hide urgency: security updates are pending,
            # even though the run changed nothing. A count above zero is a
            # warning, not a success. Get-Variable, not a direct read: the
            # probe calls Zeige-LaufErgebnis in isolation, under StrictMode.
            $sicherVar = Get-Variable -Name SicherZahl -Scope Script -ErrorAction SilentlyContinue
            $sicher = if ($sicherVar) { [int]$sicherVar.Value } else { 0 }
            Zeige-Ergebnis -Zahl ([string][char]0x2713) -Satz $Schluss.Status `
                -Ton $(if ($sicher -gt 0) { 'warn' } else { 'gut' })
        } elseif ($Anzahl -gt 0) {
            $satz = if ($Anzahl -eq 1) { $T['es_gab_eins'] } else { ($T['es_gab_zahl_format'] -f $Anzahl) }
            Zeige-Ergebnis -Zahl "$Anzahl" -Satz $satz -Zeit ($T['fertig_minuten_format'] -f $Minuten) -Ton 'gut'
        } else {
            Zeige-Ergebnis -Zahl ([string][char]0x2713) -Satz $T['fertig_nichts'] -Zeit ($T['nach_minuten_format'] -f $Minuten) -Ton 'gut'
        }
    } else {
        Zeige-Ergebnis -Zahl '!' -Satz $Schluss.Status -Zeit $T['einzelheiten_details'] -Ton 'schlecht'
    }
}

# Details-Feld unten (Roh-Ausgabe, Monospace) auf- und zuklappen. Vorgabe: zu.
function KlappLaufDetails {
    param([bool]$Offen)
    $script:LaufDetailsOffen = $Offen
    $E.LiveRahmen.Visibility = if ($Offen) { 'Visible' } else { 'Collapsed' }
    $E.TxtBtnLaufDetails.Text = if ($Offen) { $T['lauf_details_zu'] } else { $T['lauf_details_zeigen'] }
    if ($Offen) {
        $E.TxtLive.Text = ($script:LaufRoh -join "`n")
        $E.LiveRahmen.BringIntoView()
    }
}

# Kompakte Ergebniszeilen je Quelle (3.3.19): eine Zeile je Quelle aus den
# __ERGEBNIS-Meldungen des Kerns, normale Schrift, Farbe nach Zustand.
# Mehrere Meldungen derselben Quelle ersetzen sich (letzte gewinnt).
function Baue-QuellenErgebnis {
    $E.PanelQuellenErgebnis.Children.Clear()
    foreach ($q in $script:LaufErgebnisse) {
        # Feste Schluessel statt dynamischer Namen: Die Probe zählt jeden
        # $T-Schlüssel und findet keine zusammengesetzten.
        $label = switch ("$($q.quelle)") {
            'winget'     { $T['quelle_winget'] }
            'choco'      { $T['quelle_choco'] }
            'windows'    { $T['quelle_windows'] }
            'store'      { $T['quelle_store'] }
            'dsa'        { $T['quelle_dsa'] }
            'hersteller' { $T['quelle_hersteller'] }
            default      { "$($q.quelle)" }
        }
        $zahl = 0
        [void][int]::TryParse("$($q.zahl)", [ref]$zahl)
        $text = "$($q.text)"
        if ($zahl -gt 0) {
            $anzahl = if ($zahl -eq 1) { $T['erg_eins'] } else { ($T['erg_zahl'] -f $zahl) }
            $anzeige = if ($text) { "$anzahl, $text" } else { $anzahl }
        } elseif ($text) {
            $anzeige = $text
        } else {
            $anzeige = $T['erg_leer']
        }
        $farbe = switch ("$($q.zustand)") {
            'ok'    { 'Gut' }
            'getan' { 'Gut' }
            'offen' { 'Warn' }
            'fehler' { 'Schlecht' }
            default { 'SchriftLei' }
        }
        $tb = New-Object System.Windows.Controls.TextBlock
        $tb.Text = "$($label): $($anzeige)"
        $tb.FontSize = 13
        $tb.Margin = '0,2,0,2'
        $tb.TextWrapping = [System.Windows.TextWrapping]::Wrap
        try { $tb.Foreground = $fenster.FindResource($farbe) } catch { }
        [void]$E.PanelQuellenErgebnis.Children.Add($tb)
    }
}

$E.BtnLaufDetails.Add_Click({ KlappLaufDetails (-not $script:LaufDetailsOffen) })

function Markiere-Knopf {
    # Der gewaehlte Knopf der Gruppe steht in der Aktionsfarbe, die anderen leise.
    param($Knopf, [bool]$Aktiv)
    if ($Aktiv) {
        $Knopf.Background = $fenster.FindResource('AkzentKnopf')
        $Knopf.Foreground = [System.Windows.Media.Brushes]::White
    } else {
        $Knopf.ClearValue([System.Windows.Controls.Button]::BackgroundProperty)
        $Knopf.ClearValue([System.Windows.Controls.Button]::ForegroundProperty)
    }
}

function Neue-SitzZeile {
    # One line of this session as a paragraph, same size as the day entries.
    # 3.3.20 (David): die Sitzungszeilen trugen noch die Monoschrift des alten
    # Protokoll-Felds. Die normale Oberflaechenschrift gehoert in diese
    # Ansicht; zeichentreu bleiben nur das Lauf-Details-Feld und die
    # Ausgabe-Grundlage. Ohne FontFamily/FontSize-Override erben die Zeilen
    # Segoe UI 13 aus dem Dokument, genau wie die Tageseintraege darunter.
    param([string]$Zeile)
    $p = New-Object System.Windows.Documents.Paragraph
    # Einheitliche Abstaende (3.3.21, Punkt 2): 2 px statt 1 px — die Zeilen
    # klebten aneinander, ohne dass die Hierarchie (Tageskoepfe 12/4,
    # Eintraege darunter) sich veraendert.
    $p.Margin = New-Object System.Windows.Thickness(0, 2, 0, 2)
    $p.Padding = New-Object System.Windows.Thickness(4, 1, 4, 1)
    $r = New-Object System.Windows.Documents.Run($Zeile)
    $r.Foreground = $fenster.FindResource('Schrift')
    [void]$p.Inlines.Add($r)
    return $p
}

function Zeige-ProtokollAnsicht {
    if (-not $AnsichtGeladen -or -not (Test-Path $LogPfad)) {
        $E.TxtStatus.Text = $T['kein_protokoll']
        return
    }
    try {
        $zeilen = Get-Content -Path $LogPfad -Tail 2000 -Encoding UTF8 -ErrorAction Stop
        $eintraege = ConvertTo-ProtokollEintraege $zeilen
        $zaehler = Get-ProtokollZaehler $eintraege
        $E.TxtBtnFilterFehler.Text = ($T['filter_fehler_format'] -f $zaehler.Fehler)
        Markiere-Knopf $E.BtnFilterAlles (-not $script:FilterFehler)
        Markiere-Knopf $E.BtnFilterFehler $script:FilterFehler
        $tage = Gruppiere-ProtokollTage $eintraege -NurFehler:$script:FilterFehler

        $doc = New-Object System.Windows.Documents.FlowDocument
        $doc.PagePadding = New-Object System.Windows.Thickness(8, 4, 8, 4)
        $doc.FontFamily = New-Object System.Windows.Media.FontFamily('Segoe UI')
        $mono = New-Object System.Windows.Media.FontFamily('Cascadia Mono, Consolas')
        $schrift = $fenster.FindResource('Schrift'); $lei = $fenster.FindResource('SchriftLei')
        $farbe = @{ SUCCESS = $fenster.FindResource('Gut'); WARNING = $fenster.FindResource('Warn')
                    ERROR = $fenster.FindResource('Schlecht'); INFO = $lei }
        $fehlerFlaeche = New-Object System.Windows.Media.SolidColorBrush(
            [System.Windows.Media.Color]::FromArgb(0x22, ($fenster.FindResource('Schlecht')).Color.R,
                ($fenster.FindResource('Schlecht')).Color.G, ($fenster.FindResource('Schlecht')).Color.B))
        # "Diese Sitzung" ganz oben (Tafel 584): derselbe Kopfstil wie bei den
        # Tagen, aber der Abschnitt ist eher da als die Tage und hat KEIN
        # eigenes Feld mehr. Danach die Tage; der erste Tageskopf wird gemerkt,
        # damit neue Sitzungszeilen beim Lauf zuverlaessig davor landen.
        $script:SitzTrenner = $null
        $sitzKopf = New-Object System.Windows.Documents.Paragraph
        $sitzKopf.Margin = New-Object System.Windows.Thickness(0, 0, 0, 4)
        $sitzKopf.BorderBrush = $lei
        $sitzKopf.BorderThickness = New-Object System.Windows.Thickness(0, 0, 0, 1)
        $sitzWort = New-Object System.Windows.Documents.Run($T['sitz_kopf'].ToUpperInvariant())
        $sitzWort.FontSize = 12; $sitzWort.FontWeight = 'SemiBold'; $sitzWort.Foreground = $lei
        [void]$sitzKopf.Inlines.Add($sitzWort); [void]$doc.Blocks.Add($sitzKopf)
        if (@($script:SitzVerlauf).Count -eq 0) {
            $p = New-Object System.Windows.Documents.Paragraph
            # Einheitliche Abstaende (3.3.21, Punkt 2): wie die Sitzungszeilen
            # oben 2 px statt 1 px - der leere Fall klebt nicht.
            $p.Margin = New-Object System.Windows.Thickness(0, 2, 0, 2)
            $r = New-Object System.Windows.Documents.Run($T['protokoll_bereit'])
            $r.Foreground = $lei; [void]$p.Inlines.Add($r); [void]$doc.Blocks.Add($p)
        } else {
            foreach ($s in @($script:SitzVerlauf)) { [void]$doc.Blocks.Add((Neue-SitzZeile $s)) }
        }
        if (@($tage).Count -eq 0) {
            $p = New-Object System.Windows.Documents.Paragraph
            $r = New-Object System.Windows.Documents.Run($(if ($script:FilterFehler) { $T['keine_fehler_protokoll'] } else { $T['protokoll_leer'] }))
            $r.Foreground = $lei; [void]$p.Inlines.Add($r); [void]$doc.Blocks.Add($p)
        }
        foreach ($tag in $tage) {
            $kopf = New-Object System.Windows.Documents.Paragraph
            $kopf.Margin = New-Object System.Windows.Thickness(0, 12, 0, 4)
            $kopf.BorderBrush = $lei
            $kopf.BorderThickness = New-Object System.Windows.Thickness(0, 0, 0, 1)
            $r = New-Object System.Windows.Documents.Run((Get-TagesKopf $tag.Datum -SprachTabelle $T -Sprache $Sprache).ToUpper())
            $r.FontSize = 12; $r.FontWeight = 'SemiBold'; $r.Foreground = $lei
            [void]$kopf.Inlines.Add($r); [void]$doc.Blocks.Add($kopf)
            # Erster Tageskopf = Grenze des Sitzungs-Abschnitts (Tafel 584).
            if ($null -eq $script:SitzTrenner) { $script:SitzTrenner = $kopf }
            # Verlauf verschlankt (3.3.23, David): Was ein Update bekommen
            # hat, steht vorn und hervorgehoben (Haken, halbfett); Fehler und
            # Warnungen bleiben sichtbar. Die INFO-Zeilen (Protokoll
            # gekuerzt, Anlaufzeiten, BIOS-Hinweise, Support-Links) ruecken
            # ans Tagesende in kompakter Darstellung. Nichts wird geloescht:
            # Vollstaendig bleibt alles im Protokoll (Knopf rechts unten).
            # Ein aufklappbarer Bereich (Expander/Hyperlink) waere in der
            # read-only RichTextBox nicht klickbar - darum die kompakte
            # Variante.
            $aktuell = @($tag.Eintraege | Where-Object { $_.Stufe -eq 'SUCCESS' })
            $wichtig = @($tag.Eintraege | Where-Object { $_.Stufe -eq 'WARNING' -or $_.Stufe -eq 'ERROR' })
            $infos   = @($tag.Eintraege | Where-Object { $_.Stufe -eq 'INFO' })
            foreach ($ein in (@($aktuell) + @($wichtig))) {
                $p = New-Object System.Windows.Documents.Paragraph
                # Gleiche Abstaende wie die Sitzungszeilen oben (3.3.21, Punkt 2).
                $p.Margin = New-Object System.Windows.Thickness(0, 2, 0, 2)
                $p.Padding = New-Object System.Windows.Thickness(4, 1, 4, 1)
                if ($ein.Stufe -eq 'ERROR') { $p.Background = $fehlerFlaeche }
                $zeit = New-Object System.Windows.Documents.Run($ein.Zeit)
                $zeit.FontFamily = $mono; $zeit.FontSize = 12; $zeit.Foreground = $lei
                $zeichen = New-Object System.Windows.Documents.Run('  ' + (Get-StufenZeichen $ein.Stufe) + '  ')
                $zeichen.FontFamily = New-Object System.Windows.Media.FontFamily('Segoe UI Symbol')
                $zeichen.Foreground = $farbe[$ein.Stufe]
                $text = New-Object System.Windows.Documents.Run($ein.Text)
                $text.Foreground = $schrift
                # Update-Zeilen tragen die Bedeutung in der Schrift mit (3.3.23):
                # halbfett, sonst wie gehabt - Farbe bleibt allein beim Zeichen.
                if ($ein.Stufe -eq 'SUCCESS') { $text.FontWeight = 'SemiBold' }
                [void]$p.Inlines.Add($zeit); [void]$p.Inlines.Add($zeichen); [void]$p.Inlines.Add($text)
                [void]$doc.Blocks.Add($p)
            }
            foreach ($ein in $infos) {
                $p = New-Object System.Windows.Documents.Paragraph
                # Kompakt, aber im selben Rhythmus wie die übrigen Eintraege:
                # 2 px Abstand (die Probe waecht ueber die alten 1 px-Zeilen),
                # die Kompaktheit kommt aus der kleineren, leisen Schrift.
                $p.Margin = New-Object System.Windows.Thickness(0, 2, 0, 2)
                $p.Padding = New-Object System.Windows.Thickness(4, 0, 4, 0)
                $zeit = New-Object System.Windows.Documents.Run($ein.Zeit)
                $zeit.FontFamily = $mono; $zeit.FontSize = 11; $zeit.Foreground = $lei
                $text = New-Object System.Windows.Documents.Run($ein.Text)
                $text.FontSize = 11; $text.Foreground = $lei
                [void]$p.Inlines.Add($zeit); [void]$p.Inlines.Add('  '); [void]$p.Inlines.Add($text)
                [void]$doc.Blocks.Add($p)
            }
        }
        $E.RtfProtokoll.Document = $doc
    } catch {
        $E.TxtStatus.Text = ($T['protokoll_anzeige_fehler_format'] -f $_.Exception.Message)
    }
}

function Lies-LetztenLauf {
    <#
        Was der naechtliche Lauf zuletzt getan hat, in einer Zeile.

        WOFUER (22.09.2026): Der stille Lauf laeuft ohne Fenster. Ob er
        gestern etwas aktualisiert hat, ob er scheiterte oder ob die Aufgabe
        seit Wochen gar nicht mehr startet, steht nur im Protokoll — und wer
        das nicht von sich aus oeffnet, erfaehrt es nie. Dieselbe Sorte
        Stille wie ein Dienst, der gruen aussieht und nichts tut.

        Gelesen wird nur das Ende der Datei: Das Protokoll reicht bis in den
        Maerz zurueck, und die letzten Zeilen genuegen.
    #>
    param([string]$Pfad)
    try {
        if (-not (Test-Path $Pfad)) { return $T['kein_protokoll'] }
        $zeilen = Get-Content -Path $Pfad -Tail 400 -ErrorAction Stop
        # Auch der GESCHEITERTE Lauf zaehlt als letzter Lauf (03.10.2026): Er
        # schreibt [SILENT-FAILED] statt [SILENT-DONE]. Suchte die Zeile nur
        # nach dem gelungenen, stuende hier nach einer schlechten Nacht der
        # gute Lauf von vorgestern.
        $fertig = $zeilen | Where-Object { $_ -match '\[SILENT-(DONE|FAILED)\]' } | Select-Object -Last 1
        if (-not $fertig) { return $T['noch_kein_stiller'] }
        $gescheitert = $fertig -match '\[SILENT-FAILED\]'
        # Deutsches Datum im Kopf (3.3.23, David): 18.12.2026 um 04:10 statt
        # 2026-12-18 um 04:10:26 - die Sekunden fallen weg, wie in den
        # uebrigen Kopfzeilen (Zuletzt geprüft, Stand) schon seit dem
        # Feldtest 26.11.2026. Ein unlesbares Datum bleibt, wie es ist.
        $wann = $T['unbekannt']
        if ($fertig -match '^\[([\d\-]+) ([\d:]+)\]') {
            $rohTag = $Matches[1]; $rohUhr = $Matches[2]
            try {
                $tag = [datetime]::ParseExact($rohTag, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
                $uhr = if ($rohUhr -match '^(\d\d:\d\d)') { $Matches[1] } else { $rohUhr }
                $wann = "{0} um {1}" -f $tag.ToString('dd.MM.yyyy', [System.Globalization.CultureInfo]::InvariantCulture), $uhr
            } catch { $wann = "$rohTag um $rohUhr" }
        }

        # Fehler NUR aus dem letzten Lauf, nicht aus der ganzen Datei: Ein
        # Fehler von vor drei Wochen ist keine Aussage ueber heute.
        $ab = [array]::IndexOf($zeilen, ($zeilen | Where-Object { $_ -match 'Silent Mode gestartet' } | Select-Object -Last 1))
        $abschnitt = if ($ab -ge 0) { $zeilen[$ab..($zeilen.Count - 1)] } else { @($fertig) }
        $fehler = @($abschnitt | Where-Object { $_ -match '\[ERROR\]' }).Count
        $getan  = @($abschnitt | Where-Object { $_ -match 'Aktualisiert:' }) | Select-Object -Last 1

        $text = ($T['letzter_stiller_format'] -f $wann)
        if ($getan -match 'Aktualisiert:\s*(.+)$') { $text += ", " + $Matches[1] }
        elseif (-not $gescheitert -and ($abschnitt -match 'Keine Updates')) { $text += ", " + $T['nichts_offen'] }
        if ($gescheitert) { $text += ", " + $T['gescheitert_vermerk'] }
        if ($fehler -gt 0) { $text += "  ·  " + ($T['fehler_im_protokoll_format'] -f $fehler) }
        return $text
    } catch {
        return $T['protokoll_lesen_fehler']
    }
}

# Hardware und Aufgabenplanung beim Oeffnen nachtragen — NEBENHER (22.09.2026).
#
# GEMESSEN, warum: Die Hardware ueber CIM kostet 1,4 s, die Abfrage der
# Aufgabenplanung 3,0 s (eigener Prozess plus `Get-ScheduledTask`, das allein
# 1,7 s braucht). Beides lief bis eben hier, im Faden des Fensters — also
# stand die Oberflaeche nach dem Oeffnen rund viereinhalb Sekunden still,
# bevor man den ersten Schalter umlegen konnte. Das war Davids "laedt
# langsam".
#
# Jetzt laeuft beides in einem eigenen Faden, und die Zeilen fuellen sich,
# wenn die Antwort da ist. Zurueck ins Fenster geht es ueber den Dispatcher:
# Auf ein WPF-Element darf nur sein eigener Faden schreiben.
# Zustand der Nebenher-Laeufe (zurueckportiert aus v3.3.15): solange ein Lauf
# unterwegs ist, stehen hier Ps, Rs, Handle und Warten - sonst $null. Die
# Ticks sind schlichte Skriptbloecke, die eine Skript-Funktion rufen; der
# Zustand liegt hier und nicht in einer Closure (warum, siehe beim Tick).
$script:NebenherZustand = $null
$script:FassungsZustand = $null
$script:InstallZustand = $null

function Lade-Nebenher {
    if ($script:NebenherZustand) { return }   # ein Lauf nebenher reicht
    $E.TxtLetzterLauf.Text = Lies-LetztenLauf $LogPfad   # liest nur Dateiende, schnell
    $E.TxtAufgabe.Text = $T['aufgabe_bekannt']

    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('Kern', $Kern)
    $rs.SessionStateProxy.SetVariable('ExePfad', $ExePfad)
    $rs.SessionStateProxy.SetVariable('HardwareFehler', $T['hardware_fehler'])
    $ps = [PowerShell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        $hardware = try {
            $cpu   = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
            $gpu   = (Get-CimInstance Win32_VideoController | Select-Object -First 1).Name
            $board = (Get-CimInstance Win32_BaseBoard).Manufacturer
            "$cpu  ·  $gpu  ·  $board"
        } catch { $HardwareFehler }

        $aufgabe = try {
            $roh = & $ExePfad -NoProfile -ExecutionPolicy Bypass -File $Kern -Sprache $Sprache -AufgabeStatus 2>&1
            ($roh | Where-Object { "$_".TrimStart().StartsWith('{') } | Select-Object -Last 1)
        } catch { $null }

        # Quellen-Erkennung (3.3.19, nebenlaeufig, nichts wird gestartet):
        # - Winget ueber Get-Command (gleiche Pruefung wie Test-WingetAvailable im Kern).
        # - Chocolatey ueber Get-Command, sonst ueber den Chocolatey-Pfad
        #   (gleiche Logik wie Test-ChocoAvailable im Kern).
        # - Store: anstossbar, solange der Protokoll-Handler ms-windows-store
        #   eingetragen ist (das ist der Rueckfallweg des Kerns; der MDM-Weg
        #   braucht Erhoehung und gehoert in den naechtlichen Lauf).
        # - Windows Update: die COM-Sitzung, mit der der Kern selbst sucht.
        # - Hardware: die Zeile oben ist nicht in den Fehler gelaufen.
        $wingetDa = $false
        try { $null = Get-Command winget -ErrorAction Stop; $wingetDa = $true } catch { }
        $chocoDa = $false
        try {
            $null = Get-Command choco -ErrorAction Stop
            $chocoDa = $true
        } catch {
            $chocoHeim = if ($env:ChocolateyInstall) { $env:ChocolateyInstall } else { Join-Path $env:ProgramData 'chocolatey' }
            if (Test-Path (Join-Path $chocoHeim 'choco.exe')) { $chocoDa = $true }
        }
        $storeDa = $false
        try { $storeDa = [bool](Test-Path 'Registry::HKEY_CLASSES_ROOT\ms-windows-store') } catch { }
        $updateDa = $false
        try { $wuSitzung = New-Object -ComObject Microsoft.Update.Session; $updateDa = ($null -ne $wuSitzung); $wuSitzung = $null } catch { }
        $hwOk = ($hardware -ne $HardwareFehler) -and $hardware

        [pscustomobject]@{
            Hardware = $hardware
            AufgabeJson = $aufgabe
            Quellen = [pscustomobject]@{
                winget = $wingetDa
                choco  = $chocoDa
                store  = $storeDa
                windows = $updateDa
                hardware = [bool]$hwOk
            }
        }
    })
    $handle = $ps.BeginInvoke()

    # Ein Takt statt eines Rueckrufs: Ein `Add_InvocationStateChanged` liefe im
    # fremden Faden, und von dort aus ans Fenster zu greifen ist genau der
    # Fehler, den dieser Umbau vermeiden soll.
    # KEIN GetNewClosure im Tick (zurueckportiert aus v3.3.15, Feldfund
    # 29.11.2026): Ein Tick als Closure sieht beim Start ueber den Starter
    # (-Command "& { ...; & 'gui.ps1' }", .vbs/.bat) weder Skript-Funktionen
    # noch $T zuverlaessig; die Tick-Ausnahme kippte dann unbehandelt und
    # riss das Fenster still mit. Der Tick bleibt ein schlichter Skriptblock,
    # der nur eine Skript-Funktion ruft; der Lauf-Zustand liegt in
    # $script:NebenherZustand.
    $script:NebenherZustand = @{ Ps = $ps; Rs = $rs; Handle = $handle; Warten = $null }
    $warten = New-Object System.Windows.Threading.DispatcherTimer
    $warten.Interval = [TimeSpan]::FromMilliseconds(150)
    $warten.Add_Tick({ Ende-NebenherLaden })
    $script:NebenherZustand.Warten = $warten
    $warten.Start()
}

function Ende-NebenherLaden {
    $n = $script:NebenherZustand
    if (-not $n -or -not $n.Handle.IsCompleted) { return }
    $n.Warten.Stop()
    $script:NebenherZustand = $null
    try {
        $ergebnis = $n.Ps.EndInvoke($n.Handle) | Select-Object -First 1
        if ($ergebnis) {
            $E.TxtHardware.Text = $ergebnis.Hardware
            $a = if ($ergebnis.AufgabeJson) { $ergebnis.AufgabeJson | ConvertFrom-Json } else { $null }
            Zeige-Aufgabe $a
            if ($ergebnis.PSObject.Properties['Quellen']) { Setze-Quellenzeilen $ergebnis.Quellen }
        }
    } catch {
        # Kein stiller Abbruch mehr: der Fehler gehoert ins Log, das Fenster
        # bleibt offen (der Dispatcher-Haken weiter unten faengt den Rest).
        # Diagnose-Luecke geschlossen (3.3.21, Punkt 4): auch hier die
        # Error-Records des Runspace mitlesen, bevor der Lauf als
        # "abgebrochen" endet - der Fehlertext gehoert ins Protokoll.
        try {
            foreach ($fehlerRecord in @($n.Ps.Streams.Error)) {
                $text4 = '[Fehler] ' + $fehlerRecord.Exception.Message
                $Warteschlange.Enqueue($text4)
                try {
                    Add-Content -Path $LogPfad -Value ('[{0}] [GUI] [ERROR] Nebenlauf: {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $fehlerRecord.Exception.Message) -Encoding UTF8
                } catch { }
            }
        } catch { }
        try { Write-EigenesLog $_ } catch { }
        try { $E.TxtHardware.Text = $T['hardware_fehler'] } catch { }
    } finally {
        try { $n.Ps.Dispose(); $n.Rs.Dispose() } catch { }
    }
}

# Zeigt je Geraet nur die Quellen, die es dort gibt (3.3.19). Bis die
# Erkennung aus dem Nebenlauf zurueck ist, bleibt alles sichtbar wie bisher;
# die Schalter behalten ihren gespeicherten Zustand, es verschwinden nur
# Zeilen. Windows Update und Winget gibt es praktisch immer, sie laufen
# trotzdem durch dieselbe Erkennung, damit im Grenzfall die Meldung steht
# statt einer nutzlosen Liste.
function Setze-Quellenzeilen {
    param($Quellen)
    if (-not $Quellen) { return }
    $script:QuellenDa = $Quellen
    $E.ChkWinget.Visibility = if ($Quellen.winget) { 'Visible' } else { 'Collapsed' }
    $E.ChkWindows.Visibility = if ($Quellen.windows) { 'Visible' } else { 'Collapsed' }
    $E.ChkChoco.Visibility = if ($Quellen.choco) { 'Visible' } else { 'Collapsed' }
    $E.ChkStore.Visibility = if ($Quellen.store) { 'Visible' } else { 'Collapsed' }
    $E.ChkTreiber.Visibility = if ($Quellen.hardware) { 'Visible' } else { 'Collapsed' }
    # Intel-DSA haengt logisch an den Hersteller-Werkzeugen: faellt deren
    # Zeile weg, faellt der Auto-Install-Schalter mit weg.
    $E.ChkIntelAuto.Visibility = $E.ChkTreiber.Visibility
    $uebrig = @($Quellen.winget, $Quellen.windows, $Quellen.choco, $Quellen.store, $Quellen.hardware) | Where-Object { $_ }
    if (@($uebrig).Count -gt 0) {
        $E.TxtQuellenFehlen.Visibility = 'Collapsed'
    } else {
        $E.TxtQuellenFehlen.Visibility = 'Visible'
    }
}

# ---------------------------------------------------------------------------
#  Neue Fassung (SELBST-UPDATE.md)
# ---------------------------------------------------------------------------
$script:NeueFassung = $null
# "Später"-Marke NUR für die laufende Sitzung (3.3.22): nie wieder dauerhaft
# im Zustand — die alte Dauer-Marke hielt den Banner fuer immer unten.
$script:AusgeblendetSitzung = ''
$SUStatus = @{ Bestaetigt = $false }

function Format-FassungDatum {
    # Release-Datum lesbar: de dd.MM.yyyy, en yyyy-MM-dd.
    param([datetime]$Datum)
    $muster = if ($Sprache -eq 'en') { 'yyyy-MM-dd' } else { 'dd.MM.yyyy' }
    return $Datum.ToString($muster, [Globalization.CultureInfo]::InvariantCulture)
}

function Zeige-NeueFassung {
    <# Banner statt Textzeile (Leiti-Auftrag 13.12.2026, Punkt 2): Eine neue
       Fassung darf nicht zwischen den Kopfzeilen untergehen. Der Banner
       steht ganz oben, in der Marken-Farbe, mit Fassung, Datum und dem Weg
       zum Installieren; die Bestaetigungslogik bleibt beim Knopf.

       "Später" (3.3.22, David): die Marke gilt nur für die laufende Sitzung
       ($script:AusgeblendetSitzung), nicht mehr dauerhaft im Zustand. Der
       alte dauerhafte Eintrag hat den Hinweis für immer weggehalten — auch
       nach Schalter-Wechsel und Neustart (Davids Meldung 16.12.2026). #>
    param($Fassung, $Schalter)
    if ($script:AusgeblendetSitzung -and $script:AusgeblendetSitzung -eq $Fassung.Tag) { return }
    $script:NeueFassung = $Fassung
    $E.TxtNeueFassung.Text = if ($Fassung.Datum) {
        ($T['fassung_banner_format'] -f $Fassung.Version, (Format-FassungDatum $Fassung.Datum))
    } else {
        ($T['fassung_verfuegbar_format'] -f $Fassung.Version)
    }
    $E.LinkNeueFassung.NavigateUri = [uri]$Fassung.Notizen
    $E.BtnNeueFassung.Visibility = if ($Schalter.Installieren) { 'Visible' } else { 'Collapsed' }
    $E.TxtLinkSeite.Visibility   = if ($Schalter.Installieren) { 'Collapsed' } else { 'Visible' }
    $E.BannerNeueFassung.Visibility = 'Visible'
    $E.TxtSelbstUpdate.Visibility = 'Collapsed'
}

# Beim Oeffnen IMMER nachsehen (Leiti-Auftrag 13.12.2026, Punkt 1): Die
# Abfrage ist billig (releases/latest), aber sie laeuft nicht bei jedem
# Fensterchen neu - die Drossel (Test-SelbstUpdateDrossel, 5 Minuten, Zustand
# in ProgramData) haelt OEffnen in Schach. Der gemerkte Stand steht SOFORT da
# (Sofort-Anzeige), die frische Abfrage ersetzt ihn, wenn sie zurueckkommt.
# -Erzwungen: der Schalter im Einstellungen-Bereich prueft trotz Drossel.
# Der Schalter "pruefen" bleibt Herr der Lage: aus heisst automatisch NICHT
# fragen, aber die Karte zeigt den letzten Stand (Punkt 3).
function Pruefe-Neue-Fassung {
    param([switch]$Erzwungen)
    if (-not $SelbstUpdateGeladen) { return }
    $schalter = Lies-SelbstUpdateSchalter $SkriptOrdner
    $zustand = Lies-SelbstUpdateZustand $SelbstUpdateZustand
    if (-not $schalter.Pruefen) {
        Zeige-SelbstUpdateStatus -Schalter $schalter -Zustand $zustand
        return
    }
    $f = Lies-GemerkteFassung $zustand
    if ($f -and (Test-FassungNeuer $f.Tag $UpdaterVersion)) { Zeige-NeueFassung $f $schalter }
    else { Zeige-SelbstUpdateStatus -Schalter $schalter -Zustand $zustand }
    if (-not $Erzwungen -and (Test-SelbstUpdateDrossel $zustand)) { return }
    Starte-FassungsAbfrage -Schalter $schalter
}

# Die eigentliche Abfrage, in einem eigenen Faden (wie Lade-Nebenher): Das
# Fenster darf dabei nicht stehen.
function Starte-FassungsAbfrage {
    param($Schalter)
    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('Modul', $SelbstUpdateDatei)
    $rs.SessionStateProxy.SetVariable('Ist', $UpdaterVersion)
    $ps = [PowerShell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({ . $Modul; Frage-NeuesteFassung $Ist })
    $handle = $ps.BeginInvoke()
    # Kein GetNewClosure im Tick (siehe Ende-NebenherLaden): Der Zustand des
    # Laufs liegt in $script:FassungsZustand.
    $script:FassungsZustand = @{ Ps = $ps; Rs = $rs; Handle = $handle; Warten = $null; Schalter = $Schalter }
    $warten = New-Object System.Windows.Threading.DispatcherTimer
    $warten.Interval = [TimeSpan]::FromMilliseconds(300)
    $warten.Add_Tick({ Ende-FassungsAbfrage })
    $script:FassungsZustand.Warten = $warten
    $warten.Start()
}

function Ende-FassungsAbfrage {
    $n = $script:FassungsZustand
    if (-not $n -or -not $n.Handle.IsCompleted) { return }
    $n.Warten.Stop()
    $script:FassungsZustand = $null
    $f = $null
    try {
        $f = $n.Ps.EndInvoke($n.Handle) | Select-Object -First 1
    } catch {
        # EndInvoke wirft den Fehler der Pruefkette hier im Fenster-Thread
        # erneut (Netz weg, kaputtes JSON, ein Wurf im Faden). Durchlassen
        # wuerde das Fenster still sterben lassen; der Fehler gehoert ins
        # Log, und der Stempel unten im finally schreibt trotzdem weiter.
        #
        # Diagnose-Luecke geschlossen (3.3.21, Punkt 4): Stirbt das Lesen im
        # Hintergrund, landet die Ausnahme UNGELESEN in $n.Ps.Streams.Error,
        # und der Lauf endet als "abgebrochen (Code -1)" ohne Fehlertext.
        # Die Fehler der Pruefkette werden jetzt MITGELESEN: erst die
        # Error-Records des Runspace (das ist der eigentliche Fehlertext,
        # den sonst keiner sieht), dann die Ausnahme selbst.
        try {
            foreach ($fehlerRecord in @($n.Ps.Streams.Error)) {
                $text4 = '[Fehler] ' + $fehlerRecord.Exception.Message
                $Warteschlange.Enqueue($text4)
                try {
                    Add-Content -Path $LogPfad -Value ('[{0}] [GUI] [ERROR] Pruefkette: {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $fehlerRecord.Exception.Message) -Encoding UTF8
                } catch { }
            }
        } catch { }
        try { Write-EigenesLog $_ } catch { }
    } finally {
        # Der Stempel gehoert ins finally (zurueckportiert aus v3.3.15): er
        # landet nach JEDEM beendeten Prueflauf, auch wenn die Abfrage oder
        # die Anzeige abbricht.
        try {
            if ($f -and -not (Test-FassungNeuer $f.Tag $UpdaterVersion)) { $f = $null }
            $alt = Lies-SelbstUpdateZustand $SelbstUpdateZustand
            # "ausgeblendet" ist seit 3.3.22 ausgetan (David): die Marke lebt
            # nur noch in der Sitzung, der Zustand schreibt immer den leeren
            # Text — ein alter Dauer-Eintrag wird damit beim naechsten Lauf
            # ausgeraeumt, ohne dass er weiter blockiert.
            $aus = ''
            # Eine aufgeraumte Netzantwort (kein Netz, Fehler) ist NICHT das
            # Ergebnis "kein Update": Schriebe man sie weg, ginge die gemerkte
            # Fassung verloren und geprueft staende auf "jetzt" - ein einzelner
            # Fehlschlag versteckte einen verfuegbaren Hinweis fuer 5 Minuten.
            # Ein Fehlschlag schreibt nur den Abfragestempel, die gemerkte
            # Fassung bleibt stehen und zeigt sich beim naechsten Oeffnen.
            $merker = if ($f) { $f } else { Lies-GemerkteFassung $alt }
            Schreibe-SelbstUpdateZustand $SelbstUpdateZustand $merker $aus
            if ($f) { Zeige-NeueFassung $f $n.Schalter }
            else { Zeige-SelbstUpdateStatus -Schalter $n.Schalter -Zustand (Lies-SelbstUpdateZustand $SelbstUpdateZustand) }
        } catch {
            # Auch ein Fehler beim Anzeigen darf den Stempel-Lauf nicht
            # unbehandelt lassen.
            try { Write-EigenesLog $_ } catch { }
        }
        try { $n.Ps.Dispose(); $n.Rs.Dispose() } catch { }
    }
}

$E.BtnFassungSpaeter.Add_Click({
    # "Später" gilt nur für die laufende Sitzung (3.3.22, David): der Banner
    # kehrt beim nächsten Fensterstart zurück, sobald die gemerkte Fassung
    # neuer ist — kein dauerhafter Eintrag im Zustand mehr, der den Hinweis
    # für immer weggehalten hat (Ursache von Davids Meldung 16.12.2026).
    if ($script:NeueFassung) { $script:AusgeblendetSitzung = $script:NeueFassung.Tag }
    $E.BannerNeueFassung.Visibility = 'Collapsed'
})

foreach ($l in @($E.LinkNeueFassung, $E.LinkUpdateSeite)) {
    $l.Add_RequestNavigate({
        param($absender, $ereignis)
        # Die Adresse kommt aus Waehle-Fassung (fester Anfang) oder steht fest im Fenster.
        try { Start-Process $ereignis.Uri.AbsoluteUri } catch { }
        $ereignis.Handled = $true
    })
}

# Installieren: zwei Klicks, solange das Setup unsigniert ist (Rueckfrage im
# Fenster, kein Dialog). Laden, Pruefen und Starten laufen in einem eigenen
# Faden; das Fenster schliesst sich erst, wenn das Setup durch ist, und wird
# danach neu geoeffnet.
$E.BtnNeueFassung.Add_Click({
    if (-not $script:NeueFassung -or $Lauf.kind -gt 0) { return }
    # Nicht nur "Knopf unsichtbar": Der Schalter wird hier noch einmal gelesen.
    if (-not (Lies-SelbstUpdateSchalter $SkriptOrdner).Installieren) { return }
    $signiert = [bool]$script:SU_SignaturAussteller
    if (-not $signiert -and -not $SUStatus.Bestaetigt) {
        $SUStatus.Bestaetigt = $true
        $E.TxtNeueFassung.Text = $T['selbst_unsigniert_hinweis']
        $E.BtnNeueFassung.Content = $T['selbst_ja_installieren']
        return
    }
    $tagNeu = $script:NeueFassung.Tag
    $E.BtnNeueFassung.IsEnabled = $false
    $E.BtnFassungSpaeter.IsEnabled = $false
    $E.TxtNeueFassung.Text = $T['selbst_wird_geladen']
    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('Modul', $SelbstUpdateDatei)
    $rs.SessionStateProxy.SetVariable('Fassung', $script:NeueFassung)
    $rs.SessionStateProxy.SetVariable('Ordner', $SelbstUpdateOrdner)
    $rs.SessionStateProxy.SetVariable('Unsig', (-not $signiert))
    $ps = [PowerShell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        . $Modul
        try {
            $d = Lade-Setup $Fassung $Ordner
            Installiere-Setup -Pfad $d.Pfad -ErwarteteSumme $d.Summe -UnsigniertErlaubt:$Unsig
        } catch {
            @{ Gestartet = $false; ExitCode = $null; Meldung = "Nicht geladen: $($_.Exception.Message)" }
        }
    })
    $handle = $ps.BeginInvoke()
    # Kein GetNewClosure im Tick (siehe Ende-NebenherLaden): Der Zustand des
    # Laufs liegt in $script:InstallZustand.
    $script:InstallZustand = @{ Ps = $ps; Rs = $rs; Handle = $handle; Warten = $null; TagNeu = $tagNeu }
    $warten = New-Object System.Windows.Threading.DispatcherTimer
    $warten.Interval = [TimeSpan]::FromMilliseconds(500)
    $warten.Add_Tick({ Ende-Installation })
    $script:InstallZustand.Warten = $warten
    $warten.Start()
})

function Ende-Installation {
    $n = $script:InstallZustand
    if (-not $n -or -not $n.Handle.IsCompleted) { return }
    $n.Warten.Stop()
    $script:InstallZustand = $null
    $erg = $null
    try {
        $erg = $n.Ps.EndInvoke($n.Handle) | Select-Object -First 1
    } catch {
        # Kein blindes Catch mehr: der Fehler gehoert ins Log, sonst steht
        # spaeter nur die pauschale "keine Antwort"-Zeile ohne Fundstelle.
        # Diagnose-Luecke geschlossen (3.3.21, Punkt 4): auch hier die
        # Error-Records des Runspace mitlesen - der Fehlertext gehoert ins
        # Protokoll, nicht in einen ungelesenen Strom.
        try {
            foreach ($fehlerRecord in @($n.Ps.Streams.Error)) {
                $text4 = '[Fehler] ' + $fehlerRecord.Exception.Message
                $Warteschlange.Enqueue($text4)
                try {
                    Add-Content -Path $LogPfad -Value ('[{0}] [GUI] [ERROR] Installation: {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $fehlerRecord.Exception.Message) -Encoding UTF8
                } catch { }
            }
        } catch { }
        try { Write-EigenesLog $_ } catch { }
    }
    try { $n.Ps.Dispose(); $n.Rs.Dispose() } catch { }
    $ok = $erg -and $erg.Gestartet -and $erg.ExitCode -eq 0
    try {
        $zeile = '[{0}] [GUI] [{1}] Selbst-Update auf {2}: {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),
                 $(if ($ok) { 'INFO' } else { 'ERROR' }), $n.TagNeu, $(if ($erg) { $erg.Meldung } else { $T['selbst_keine_antwort'] })
        Add-Content -Path $LogPfad -Value $zeile -Encoding UTF8
    } catch { }
    if ($ok) {
        Starte-FensterNeu
        $script:SchlussAnlass = 'automatisch'
        $fenster.Close()
        return
    }
    $E.TxtNeueFassung.Text = ($T['selbst_nicht_installiert_format'] -f $(if ($erg) { $erg.Meldung } else { $T['selbst_keine_antwort'] }))
    $E.BtnNeueFassung.Content = $T['neue_fassung_knopf']
    $SUStatus.Bestaetigt = $false
    $E.BtnNeueFassung.IsEnabled = $true
    $E.BtnFassungSpaeter.IsEnabled = $true
}

# Beim Oeffnen (Leiti-Auftrag 13.12.2026): Zuerst der gecachte Pruefstand als
# Karte (mit Stand-Zeitpunkt), erst ohne ihn die Karte des letzten stillen
# Laufs. Die Kopfzeile darunter kommt zuerst (der Fall ohne Karte braucht
# sie); zeigt die Karte, tritt sie zurueck — dieselbe Zeit zweimal waere
# doppelt. Das Nachsehen am Start bleibt nur fuer einen fehlenden oder
# veralteten Stand — Starte-AutoPruefung entscheidet das allein.
# Nach einem abgeschlossenen stillen Lauf zeigt Zeige-StillerLaufKarte sein
# Ergebnis (3.3.23, David) und die Oeffnung sieht nicht noch einmal nach;
# ohne gueltigen Stand (fehlt, gescheitert, aelter als 24 h) bleibt es beim
# bisherigen Weg: Starte-AutoPruefung entscheidet das allein.
$fenster.Add_ContentRendered({ Zeige-LetztePruefung; if (-not (Zeige-PruefstandKarte)) { Zeige-LetztenLaufKarte }; Aktualisiere-Kacheln; Lade-Nebenher; Pruefe-Neue-Fassung; if (-not (Zeige-StillerLaufKarte)) { Starte-AutoPruefung } })

if ($Abbild) {
    # NICHT das Fenster zeichnen, sondern seinen INHALT. Ein Window, das nie
    # gezeigt wurde, hat keine gezeichnete Oberflaeche: `Render` liefert dann
    # ein weisses Bild — ohne Fehler, ohne Hinweis (beim ersten Anlauf am
    # 22.09.2026 genau so passiert, zweimal 2292 Byte Nichts).
    #
    # Der Inhalt dagegen laesst sich messen, anordnen und zeichnen wie jedes
    # Steuerelement. Der Hintergrund des Fensters kommt als Rahmen darum,
    # sonst faellt die Flaeche hinter den Karten weg.
    $breite = [int]$fenster.Width
    $hoehe  = [int]$fenster.Height
    $inhalt = $fenster.Content
    $fenster.Content = $null
    $rahmen = New-Object System.Windows.Controls.Border
    $rahmen.Background = $fenster.Background
    $rahmen.Child = $inhalt
    $rahmen.Width = $breite
    $rahmen.Height = $hoehe
    $rahmen.Measure([System.Windows.Size]::new($breite, $hoehe))
    $rahmen.Arrange([System.Windows.Rect]::new(0, 0, $breite, $hoehe))
    $rahmen.UpdateLayout()
    $bitmap = New-Object System.Windows.Media.Imaging.RenderTargetBitmap(
        $breite, $hoehe, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($rahmen)
    $geber = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $geber.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $strom = [System.IO.File]::Create($Abbild)
    try { $geber.Save($strom) } finally { $strom.Dispose() }
    Write-Host "Abbild geschrieben: $Abbild ($(if ($AppsHell) { 'hell' } else { 'dunkel' }))"
    exit 0
}

if ($Selbsttest) {
    # Mit dem Pruefstand-Override (nur die Probe): die Oeffnungs-Sequenz von
    # Hand drehen, damit MESSBAR ist, was ein Start zeigt — die gecachte
    # Karte und ihren Stand-Zeitpunkt — und dass bei frischem Stand KEINE
    # Pruefung anlaeuft. Ohne Override aendert sich hier nichts: der
    # bestehende Nachlade-Test liest den echten Stand nur-lesend.
    if ($PruefstandOverride) {
        Zeige-LetztePruefung
        if (-not (Zeige-PruefstandKarte)) { Zeige-LetztenLaufKarte }
        if (-not (Zeige-StillerLaufKarte)) { Starte-AutoPruefung }
    }
    Lade-Nebenher
    $frist = [datetime]::UtcNow.AddSeconds(20)
    while ([datetime]::UtcNow -lt $frist -and
           ($E.TxtHardware.Text -eq $T['hardware_bekannt'] -or
            $E.TxtAufgabe.Text  -eq $T['aufgabe_bekannt'])) {
        # Die Nachrichtenschleife von Hand drehen: Ohne ShowDialog laeuft der
        # Dispatcher nicht, und der Takt, der das Ergebnis abholt, kaeme nie.
        [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke(
            [action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
        Start-Sleep -Milliseconds 50
    }
    Write-Host "Hardware:  $($E.TxtHardware.Text)"
    Write-Host "Aufgabe:   $($E.TxtAufgabe.Text)"
    Write-Host "Letzter:   $($E.TxtLetzterLauf.Text)"
    if ($PruefstandOverride) {
        Write-Host "Karte:     $($E.TxtErgebnis.Text)"
        Write-Host "Karte-Zeit: $($E.TxtErgebnisZeit.Text)"
        if ($Lauf.ps -or $Takt.IsEnabled) {
            Write-Host 'Auto-Pruefung lief trotzdem an (Stand war frisch)'
            exit 1
        }
    }
    $offen = @()
    if ($E.TxtHardware.Text -eq $T['hardware_bekannt'])     { $offen += 'Hardware' }
    if ($E.TxtAufgabe.Text  -eq $T['aufgabe_bekannt']) { $offen += 'Aufgabe' }
    if ($offen) { Write-Host "NICHT nachgeladen: $($offen -join ', ')"; exit 1 }
    exit 0
}

if ($NurPruefen) {
    Write-Host "Fenster aufgebaut, alle $($E.Count) Elemente gefunden."
    Write-Host "Erscheinung: $Erscheinung -> $(if ($AppsHell) { 'hell' } else { 'dunkel' })"
    Write-Host "Kern: $Kern"
    Write-Host "Sprache: $Sprache"
    Write-Host ("Knopf: {0} | Verlauf-Karte da: {1}" -f $E.TxtBtnStart.Text, ($null -ne $E.RtfProtokoll))
    exit 0
}

Markiere-Knopf $E.BtnSpracheDe ($Sprache -eq 'de')
Markiere-Knopf $E.BtnSpracheEn ($Sprache -eq 'en')

# Kennung VOR dem Oeffnen schreiben: Der Starter wartet genau auf dieses
# Zeichen, nicht auf eine Kommandozeile, die er bei Erhoehung nicht lesen
# darf (Feldtest 26.11.2026, Punkt 1).
Schreibe-GuiKennung
try {
    [void]$fenster.ShowDialog()
} finally {
    Entferne-GuiKennung
    # Das Ende belegt (zurueckportiert aus v3.3.15, PR 5): Steht hier nur
    # "unbekannt", ohne dass Add_Closing eine Zeile schrieb, ist das Fenster
    # gestorben, OHNE sich regelgerecht zu schliessen - genau der stille
    # Absturz, der im Log belegt sein soll.
    if (-not $script:SchlussZeileGeschrieben) {
        try {
            Add-Content -Path $LogPfad -Value ('[{0}] [GUI] [INFO] Fenster beendet (Anlass: unbekannt)' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -Encoding UTF8
        } catch { }
    }
}
