# Universal Update Manager

Deutsche Version | **[English Version](README.md)**

---

**Plattform:** Windows 10/11
**Sprache:** PowerShell

> Dieses Projekt wurde mit KI-Unterstützung (Claude) entwickelt und dient auch als Lernprojekt zum besseren Verständnis von PowerShell-Automatisierung.

---

## Beschreibung

Ein umfassender Windows-Update-Manager, der Updates aus mehreren Quellen in einem einzigen Tool mit Hardware-Auto-Erkennung, flexibler Konfiguration, lautlosem Hintergrundmodus und Windows-Aufgabenplanung zusammenfasst.

---

## Features

### Update-Verwaltung aus mehreren Quellen:
- **Windows Update** - Offizielle Microsoft-Updates (inkl. optionale Treiber-Updates)
- **Winget** - Microsoft Paketmanager
- **Chocolatey** - Community-Paketmanager
- **Microsoft Store** - UWP-App Updates (öffnet den Store zur manuellen Bestätigung)

### Automatische Hardware-Erkennung:
- **CPU-Hersteller** - Intel, AMD
- **GPU-Hersteller** - NVIDIA (App, sonst GeForce Experience), AMD, Intel
- **Mainboard** - MSI Center Unterstützung
- **Automatische Treiber-Auswahl** - Aktualisiert nur relevante Hardware-Hersteller

### Silent Mode (Hintergrund-Modus):
- Führt Winget + Chocolatey vollständig im Hintergrund aus (keine interaktiven Abfragen)
- **Angeheftete Pakete** (von Winget als "explizite Zielgruppenadressierung" markiert) werden automatisch einzeln per `--id` aktualisiert
- **Internetprüfung mit Wiederholung:** Wartet bis zu 2,5 Minuten auf eine Internetverbindung nach dem Hochfahren (5 Versuche à 30s)
- **Sperrdatei-Schutz (Lock-File):** Verhindert parallele Silent-Mode-Läufe bei mehreren Auslösungspunkten
- Überspringt bei bereits erfolgtem Update am gleichen Tag (Doppellauf-Schutz)
- Ausführliches Protokoll: Zeigt, welche Pakete tatsächlich aktualisiert wurden (Name + Anzahl)
- Kann direkt über den Parameter `-SilentMode` aufgerufen werden

### Automatische Planung (Aufgabenplanung):
- Erstellt einen Windows-Aufgabenplaner-Eintrag für vollautomatische stille Updates
- **Doppelter Trigger:** Läuft täglich zu einer festgelegten Uhrzeit UND 2 Minuten nach jedem Login
- Login-Trigger holt verpasste Ausführungen nach (z. B. wenn der PC zur geplanten Zeit aus war)
- Überspringt bei bereits erfolgtem Lauf am gleichen Tag
- Vorhandene Tasks direkt aus dem Menü anzeigen, bearbeiten und löschen

### Mehrsprachigkeit:
- **Automatische Spracherkennung** anhand der Windows-Systemsprache
- Deutsch (`de`) und Englisch (alle anderen Sprachen) unterstützt
- Keine manuelle Sprachauswahl nötig

### Konfiguration:
- **JSON-basiert** - Einfach anzupassen (`update-config.json`)
- **Flexibel** - Komponenten einzeln aktivieren/deaktivieren
- **KISS-Prinzip** - Nur Einstellungen die tatsächlich genutzt werden

---

## Open Source und Installation

Der Update-Manager ist **Open Source unter der GPL-3.0** (siehe unten). Das
öffentliche Repository ist `github.com/MelucioLabs/update-manager`; es ist ein
Spiegel dieses Ordners, die Hauptquelle bleibt das MelucioLabs-Monorepo.

**Das Zielbild, für alle, die keine Konsole anfassen wollen:**

1. Das Setup einmal von `meluciolabs.de/update` herunterladen.
2. Ausführen. Es installiert nach `C:\Program Files\MelucioLabs Update-Manager`,
   legt einen Eintrag im Startmenü an, auf Wunsch eine Verknüpfung auf dem
   Desktop und die nächtliche Prüfung im Hintergrund (Aufgabenplanung).
3. Danach aktualisiert sich der Manager selbst über die GitHub-Releases.

**Stand:** Das Setup (Installer-Skript `installer/update-manager.iss`) und der
Release-Workflow laufen seit dem 28.09.2026; auf `meluciolabs.de/update` liegt
die Anleitung. **Signierte Setups gibt es noch nicht**;
die Code-Signatur über die SignPath Foundation ist geplant. Bis dahin warnt
Windows SmartScreen vor einem unbekannten Herausgeber. Das Fenster fragt beim
Öffnen bei GitHub nach einer neuen Fassung (gedrosselt: höchstens eine Abfrage
je 5 Minuten) und zeigt eine neue Fassung als Banner oben im Fenster; der
Knopf „Neue Version installieren“ ist gebaut, aber AUS, bis das Setup signiert ist
(`SELBST-UPDATE.md`). Für Linux und macOS
gibt es ein eigenes Skript in `linux/` (siehe `linux/LIESMICH.md`).

Eigene Einstellungen gehören in `update-config.local.json` neben den Skripten;
das Setup fasst diese Datei nie an, sie überlebt also jedes Update.

---

## Code signing policy (Code-Signatur-Richtlinie)

Setups sollen mit einem Zertifikat der SignPath Foundation signiert werden.
**Stand: Antrag in Vorbereitung, nichts erteilt**; bis dahin ist jedes Setup
unsigniert. Rollen, Ablauf eines Releases, Datenschutz und der Wortlaut, der
ab dem ersten signierten Release gilt, stehen in
[`CODE-SIGNING-POLICY.md`](CODE-SIGNING-POLICY.md).

---

## Installation & Nutzung

### Voraussetzungen:
- Windows 10/11
- PowerShell 5.1 oder höher
- Administrator-Rechte
- PSWindowsUpdate Modul (wird bei Bedarf automatisch installiert)

### Schnellstart:
1. Alle Dateien in einen Ordner herunterladen
2. Doppelklick auf `update-manager-gui.vbs` für das Fenster: ein
   wscript-Starter ganz ohne Konsolenblitz. Er holt die Admin-Erhöhung selbst,
   und nie nimmt ein cmd- oder PowerShell-Fenster Platz ein.
3. Admin-Erhöhung bestätigen
4. Das Fenster öffnet sich; `universal-update-manager.bat` startet das Konsolenmenü

### Manuelle Ausführung:
```powershell
# Als Administrator ausführen
.\universal-update-manager.ps1

# Direkt im Silent Mode starten (z. B. über die Aufgabenplanung)
.\universal-update-manager.ps1 -SilentMode
```

---

## Menü-Übersicht

| # | Option | Beschreibung |
|---|--------|--------------|
| 1 | Vollständiges Update | Alle Quellen + Hardware-Hersteller |
| 2 | Nur Winget | Winget Paket-Updates |
| 3 | Nur Chocolatey | Chocolatey Paket-Updates |
| 4 | Nur Windows Update | Microsoft-Updates + Treiber |
| 5 | Microsoft Store | Öffnet Store für UWP-Updates |
| 6 | Hardware-Hersteller | NVIDIA / AMD / Intel / MSI Tools |
| 7 | Silent Mode | Hintergrund-Update (Winget + Choco) |
| 8 | Auto-Update Setup | Aufgabenplanung erstellen/bearbeiten/löschen |
| 9 | System-Info | Hardware & installierte Tools Übersicht |
| L | Log-Datei öffnen | Protokoll-Ansicht im Editor, neueste Läufe oben |

> Die meisten Eingaben erfolgen per Einzeltastendruck (kein Enter nötig). Nur die Uhrzeiteingabe bei der Aufgabenplanung benötigt Enter.

---

## Konfiguration

### update-config.json Struktur:

```json
{
  "updateSources": {
    "winget": { "enabled": true, "autoAccept": false, "timeoutSeconds": 1800, "includeUnknown": true },
    "chocolatey": { "enabled": true, "autoAccept": false, "timeoutSeconds": 1800 },
    "windowsUpdate": { "enabled": true, "includeDrivers": true, "includeOptional": false },
    "microsoftStore": { "enabled": true }
  },
  "hardwareVendors": {
    "nvidia": { "enabled": true },
    "amd": { "enabled": true },
    "intel": { "enabled": true },
    "msi": { "enabled": true }
  },
  "silentMode": {
    "scheduledTaskName": "UpdateManager-SilentMode"
  }
}
```

### Komponenten aktivieren/deaktivieren:
- `enabled` auf `true` oder `false` setzen
- Konfiguration bleibt über Ausführungen hinweg erhalten

---

## Treiber-Updates

| Hersteller | Tool | Hinweise |
|------------|------|----------|
| **NVIDIA** | NVIDIA App (Priorität) oder GeForce Experience | Auto-erkannt |
| **AMD** | Radeon Software | Auto-erkannt |
| **Intel** | Intel Driver & Support Assistant: Scan wird über die lokale DSA-Schnittstelle gelesen; Installation nur mit Schalter `hardwareVendors.intel.autoInstall` (Vorgabe aus, Knopf im Fenster). Antwortet die Schnittstelle nicht, fällt der Manager auf das Starten des DSA-Trays zurück. | Auto-erkannt |
| **MSI** | MSI Center | Mainboard auto-erkannt |

---

## Aufgabenplanung Details

Das Auto-Update Setup (Menüpunkt 8) erstellt einen Aufgabenplaner-Task mit zwei Triggern:

- **Täglicher Trigger** – läuft zur festgelegten Uhrzeit
- **AtLogOn-Trigger** – läuft 2 Minuten nach jedem Login

Der Login-Trigger stellt sicher, dass verpasste Ausführungen nachgeholt werden, wenn der PC zur geplanten Zeit ausgeschaltet war.
Eine Log-basierte Prüfung verhindert, dass der Task mehr als einmal pro Tag ausgeführt wird.

Der Task läuft unter dem eigenen Benutzerkonto mit erhöhten Rechten und erfordert **keine** Passwortabfrage.

**Die Uhrzeit lässt sich auch im Fenster setzen** (seit 22.09.2026): unten im
Block „Was soll geprüft werden?" steht „Nächtlich um HH:MM · Übernehmen", dazu
eine Zeile mit dem nächsten und letzten Lauf. Der Umweg über das Konsolenmenü
entfällt. Das Fenster rechnet dabei nichts selbst aus — es fragt den Kern
(`-AufgabeStatus`) und lässt ihn eintragen (`-AufgabeZeit HH:MM`).

**Der Task zeigt auf die Datei, aus der er eingerichtet wurde.** Wird der Ordner später verschoben oder kopiert, startet die Aufgabenplanung weiter die alte Datei — und dann läuft nachts ein anderer Stand als tagsüber von Hand. Genau das war zwischen dem 21. und 22.09.2026 der Fall (466 Zeilen Unterschied, und der nächtliche Lauf war der ältere). Der Manager prüft das deshalb bei jedem Start selbst und meldet eine Abweichung in Protokoll und Konsole; **ändern tut er nichts** — eine Aufgabe umzuhängen ist eine Entscheidung. Richtigstellen: Menüpunkt 8 aus der Datei aufrufen, die künftig laufen soll.

---

## Eigene Einstellungen und Meldungen

Zwei Dateien nebeneinander:

| Datei | gehört |
|---|---|
| `update-config.json` | zum Werkzeug, liegt im Repo |
| `update-config.local.json` | der **Maschine**, wird nicht versioniert |

Die lokale Fassung gewinnt, abschnittweise — was dort nicht steht, bleibt wie
geliefert. So überlebt eine eigene Einstellung den nächsten `git pull`, und das
Werkzeug lässt sich weitergeben, ohne vorher aufzuräumen.

**Meldung bei einem nächtlichen Lauf mit Fehlern** (und nur dann; ein Lauf, der
drei Programme aktualisiert hat, ist kein Ereignis):

```json
{
  "benachrichtigung": {
    "enabled": true,
    "url": "https://ntfy.example.org/<topic>",
    "authDatei": "%USERPROFILE%\.ntfy-auth"
  }
}
```

Die Zugangsdatei enthält **eine** Zeile `benutzer:passwort` und gehört nicht ins
Repo. Fehlt sie oder fehlt die Adresse, sagt der Manager das im Protokoll,
statt stillschweigend nichts zu tun — eine abgeschaltete Funktion, die so tut
als liefe sie, ist schlimmer als gar keine.

---

## Probe (Test ohne Nebenwirkung)

```
pwsh -File probe.ps1
```

Prüft in Sekunden und ohne Administratorrechte: Syntax beider Skripte, das
BOM (ohne das liest Windows PowerShell 5.1 die Umlaute kaputt), ob jeder
Auftragsname des Fensters im Kern vorkommt, ob jeder Textschlüssel in beiden
Sprachtabellen steht, ob sich das Fenster hell **und** dunkel aufbauen lässt,
und ob die Konfiguration lesbar ist. Gehört vor jede Weitergabe und hinter
jede Änderung von Hand.

Das Fenster selbst kennt dafür zwei Schalter:
`-NurPruefen` (baut auf, öffnet nichts) und `-Abbild <datei.png>`
(zeichnet das Fenster in eine Datei, ohne es zu öffnen).

---

## Hell und dunkel

Das Fenster folgt der Windows-Einstellung **App-Modus**; von Hand geht
`-Erscheinung hell` oder `-Erscheinung dunkel`. Die Farben sind gemessen, nicht
geschätzt: Fließtext erreicht in beiden Fassungen mindestens 4,5:1. Dabei fiel
auf, dass weiße Schrift auf dem Marken-Lila #7C6AF5 nur 4,01:1 erreicht — die
Knopffläche ist deshalb #5B47D6 (6,33:1), das Marken-Lila bleibt für Flächen
und Ränder.

---

## Protokolldatei

Die Protokolldatei wird gespeichert in:
```
C:\ProgramData\UpdateManager\universal-update-manager.log
```

> Dieser Pfad ist für alle Benutzerkonten zugänglich, auch im Kontext der Aufgabenplanung.

Das Protokoll hält **7 Tage** (seit dem 03.10.2026). Bei jedem Start fallen die
Zeilen weg, die älter sind; Altdateien daneben (`.ansi-sicherung`, `.log.1`,
datierte Archive) verschwinden nach derselben Frist. Vorher gab es zwei
Rotationen nach Größe nebeneinander (1 MB und 5 MB), und keine von beiden
sagte, wie weit das Protokoll zurückreicht.

Ein stiller Lauf endet mit `[SILENT-DONE]`, ein gescheiterter mit
`[SILENT-FAILED]`. Nur der erste gilt als „heute schon gelaufen“; einen
gescheiterten holt der nächste Auslöser der Aufgabe nach.

**Was der nächtliche Lauf getan hat, steht seit dem 22.09.2026 im Fenster** —
eine Zeile unter der Hardware („Letzter stiller Lauf: … — 3 Updates"), samt
Fehlerzahl, wenn es welche gab. Ein Lauf ohne Fenster ist sonst unsichtbar, bis
jemand von sich aus das Protokoll öffnet.

### Kurzprotokoll und BIOS-Stand (seit 29.10.2026)

**Kürzer:** Routinezeilen (Konfiguration geladen, Internet OK, Hardware,
Winget-Listen) stehen nur noch auf der Konsole. Warnungen und Fehler werden nie
herausgefiltert. Am Ende jedes Laufs steht eine kleine Übersicht:

```
Übersicht (2.1 min)
  Winget      WARNUNG  6 aktualisiert; Winget: nicht aktualisiert, bleibt offen: UltraVNC
  Chocolatey  OK       Aktualisiert: chocolatey (1 Updates)
  Windows     FEHLER   Windows Update antwortet nicht (Timeout) ...  [Neustart nötig]
  BIOS        OK       LENOVO 21MA000RGE, BIOS R2JET48W(1.25 ) ... Aktuell
```

Wieder alles in der Datei: `"protokoll": { "ausfuehrlich": true }` in
`update-config.local.json`. Code: `protokoll-kurz.ps1`.

**BIOS, nur lesen:** `-Auftrag bios` (und jeder volle Lauf) misst Hersteller,
Modell, BIOS-Version und -Datum und fragt bei Lenovo den öffentlichen Katalog
(`download.lenovo.com/catalog/<Typ>_Win11.xml`) nach dem neuesten BIOS. Ein
neueres BIOS erscheint als **Warnung**, nie als Fehler. **Eingespielt wird nie
etwas**, auch nicht nachts: Das bleibt Handarbeit mit Netzteil. Andere
Hersteller als Lenovo (auch MSI/Eigenbau): Der Bericht nennt den Stand und sagt,
dass er die Aktualität nicht prüfen kann, plus den Link zur Support-Seite.
Code: `bios-stand.ps1`.

**Hardware-Stand auf jedem PC:** Dazu meldet der Manager CPU, Mainboard und den
geladenen Intel-Microcode (nur lesend, ohne Administratorrechte) und schreibt
eine **Warnung** ins Kurzprotokoll, wenn der Microcode unter der Schwelle liegt
(Intel Core 13./14. Gen Desktop: `0x12F`) oder das BIOS älter als 12 Monate ist.
Die Schwellen stehen in `update-config.json` unter `hardwareStand` (`microcode`,
`biosMaxAlterMonate`, `supportLinks`); eigene Werte in `update-config.local.json`.
AMD und Mobil-CPUs werden nicht bewertet. Das Einspielen bleibt Handarbeit.

**Store und NVIDIA App:** Store-Updates stößt der Manager schon ohne Fenster an
(MDM-Weg, braucht Administratorrechte). Für die NVIDIA App gibt es keinen
dokumentierten stillen Weg; sie öffnet weiter ihr Fenster.

**Sicherheitsrelevante Kennzeichnung (seit 25.11.2026):** Beim Nachsehen
(Knopf „Was steht an" im Fenster bzw.
`universal-update-manager.ps1 -Auftrag pruefen`) markiert der Manager die
Windows-Updates, die der Update-Dienst **selbst** als Sicherheitsupdates
einstuft. Die Einstufung kommt aus der festen WSUS-Klassifizierungs-GUID und
gilt sprachunabhängig; die Zahl steht auch im Ergebnis des Fensters.
Kennzeichnet wird nur, wo eine Quelle es zuverlässig selbst sagt: Winget und
Chocolatey liefern dazu nichts, dort steht keine Kennzeichnung und es wird
nicht aus dem Namen geraten.

---

## Datei-Struktur

```
update-manager/
├── universal-update-manager.bat    # Starter (Admin-Erhöhung), Konsolenmenü
├── universal-update-manager.ps1    # Haupt-Script
├── update-manager-gui.bat          # Starter für das Fenster (Admin-Erhöhung), Konsolenstart
├── update-manager-gui.vbs          # Blitzfreier wscript-Starter für das Fenster (nie eine Konsole)
├── update-manager-gui.ps1          # Fenster (WPF)
├── update-config.json              # Vorgabe-Konfiguration
├── update-config.local.json        # Eigene Einstellungen (nicht ausgeliefert, übersteht Updates)
├── probe.ps1                       # Test ohne Nebenwirkung
├── diagnose-silent.ps1             # Diagnose für den Silent Mode
├── installer/update-manager.iss    # Inno-Setup-Skript
├── linux/update-manager.sh         # Linux und macOS
├── .github/workflows/release.yml   # Build (wirkt im öffentlichen Repo)
├── LICENSE                         # GPL-3.0
├── NOTICE                          # Urheber, Lizenz, Marke
├── README.md                       # Englische Dokumentation
└── README_DE.md                    # Deutsche Dokumentation
```

---

## Changelog

### v3.3.23 (unveröffentlicht, kommt mit dem Release-Lauf)
- **Kein erneuter Scan nach dem stillen Lauf (David):** Lief der nächtliche Lauf durch, zeigt das Fenster beim Öffnen sein Ergebnis, klar beschriftet als Stand aus diesem Lauf („Aktualisiert um 18.12.2026, 04:10, Werte aus diesem Lauf“), statt noch einmal alles zu durchsuchen. Der Knopf Aktualisieren bleibt der Weg zu einem frischen Scan; ein gescheiterter oder fehlender stiller Lauf lässt die Öffnungs-Prüfung weiter anlaufen.
- **Deutsches Datum im Kopf (David):** „18.12.2026 um 04:10“ statt „2026-12-18 um 04:10:26“; die Sekunden fallen weg, alle Kopf-Datumsangaben lesen sich gleich.
- **Schlankerer Verlauf (David):** Update-Zeilen (mit Häkchen) stehen je Tag vorn und halbfett hervorgehoben; Fehler und Warnungen bleiben sichtbar; die Info-Zeilen (Protokoll gekürzt, Anlaufzeiten, BIOS-Hinweise, Support-Links) folgen in kompakter, leiser Schrift. Nichts wird gelöscht: Der Knopf Protokoll zeigt weiterhin alles vollständig.

### v3.3.7 (unveröffentlicht, kommt mit dem Release-Lauf)
- **Starter-Fehlalarm behoben (Tafel 596):** der Starter las die Kommandozeile des Fensters per WMI; bei einem ERHÖHTEN Fenster ist die für ihn unsichtbar (NULL), also meldete er Fehler, obwohl die Oberfläche längst offen war. Das Fenster schreibt jetzt seine Prozess-ID nach `C:\ProgramData\UpdateManager\gui.pid` und nimmt die Datei beim Schließen mit; der Starter prüft diese Kennung und wartet 30 statt 5 Sekunden.
- **Ein Haken, nicht zwei (Tafel 597):** stand in der Ergebniskarte als Zahl ein Haken (Nachsehen, oder Lauf ohne Updates), erschien daneben noch einmal das Symbol in Hakenform. Das Symbol tritt jetzt zurück.
- **Volle Uhrzeit (Tafel 598):** „Zuletzt geprüft" brach mitten in der Uhrzeit ab („26.11.2026, 14"); die Minuten stehen wieder drin.
- **EIN Bereich Verlauf (Tafel 599):** die zweite Protokoll-Kachel ist weg; Verlauf und Protokoll sind ein Bereich, die Verlauf-Kachel öffnet ihn.
- **Einstellungen sortiert (Tafel 599):** die Sprache steht jetzt als erstes eigenes Feld in den Einstellungen; Selbst-Update-Aussage und installierte Fassung gehören in den Bereich „Selbst-Update" statt in den Kopf.

### v3.3.5 (unveröffentlicht, kommt mit dem Release-Lauf)
- **Fensterstart ganz ohne Konsole:** der Starter `update-manager-gui.vbs` (wscript) baut das Fenster direkt.
- **Eine Karte Verlauf:** der Verlauf der laufenden Sitzung und das Sieben-Tage-Protokoll liegen in einem Feld: die Sitzung oben als Abschnitt „Diese Sitzung", darunter die Tage.
- **Proaktive Prüfung (Feldtest 26.11.2026):** beim Öffnen sieht der Manager einmal selbst nach, ob Updates anstehen (ohne nichts zu installieren); der Kopf sagt seitdem auch, wann zuletzt geprüft wurde.
- **Knopfdruck ins Protokoll (Feldtest 26.11.2026):** Aktualisieren und Nachsehen klappen die Protokollansicht sofort auf, der Lauf ist damit sichtbar.
- **Schließen während eines Laufs (Feldtest 26.11.2026):** der alte Schlusshänger trat auf, solange der Hintergrundlauf noch lief; das Fenster schließt jetzt sofort und räumt den ganzen Prozessbaum des Laufs ab.
- **Weißes Symbol beim Herunterladen:** das Setup trägt Symbol und Versionsinfo; solange es nicht signiert ist, wertet Windows die Datei nach dem Download erst spät aus und zeigt kurz ein weißes Blatt. Erst die Signatur (SignPath, in Vorbereitung) hebt das dauerhaft auf.

### v3.3.4 (25.11.2026)
- **GUI-Starter:** die Administratorerhöhung läuft über `-Command` mit `&` statt `-File`.

### v3.3.3 (25.11.2026)
- **Klicksperre:** während eines Laufs sind alle Steuerelemente gesperrt, nicht nur die Laufknöpfe.
- **Zusammengelegte Verlaufs-Protokoll-Ansicht** statt eines Umschalters zwischen Verlauf und Protokoll.
- **Fehlerpflege:** der Takt-Ausnahmefall räumt auf, die Freigabe der Klicksperre kommt zuerst und die Warteschlange wird restlos geleert; eine verweigerte Administratorerhöhung wird sichtbar gemeldet.

### v3.3.2 (25.11.2026)
- **Setup:** Ausgabename ohne doppelte Endung; `gui-sprache.ps1` liegt im Paket bei; doppelte Direktive im Installer aufgelöst.

### v3.3.1 (25.11.2026)
- **Kurzprotokoll mit Übersicht** am Ende jedes Laufs und **BIOS-Stand nur lesend** samt Microcode- und BIOS-Alter-Warnung (29.10.2026).
- **Sicherheitsrelevante Kennzeichnung** der Windows-Updates beim Nachsehen.
- **Tastaturkürzel** Strg+S/N/P/F/Q auf bestehende Knöpfe; Knöpfe mit Rand, Fokus und Berührungszustand.
- **Einstellungs-Punkt Selbst-Update** mit Statuszeile; das Fenster ist zweisprachig.
- Schlichter Setup-Name mit eigenem Symbol und Fassung nach Setup-Name.

### v3.2.0 (09.10.2026)
- **Protokoll hält sieben Tage**; alte Rotationen nach Größe ersetzt, Ansicht neueste Läufe oben.
- **Live-Fenster** mit den letzten zehn Zeilen während des Laufs; **Ergebniskarte** sagt das Ergebnis in einem Satz.
- **Selbst-Update vorbereitet:** Tagesabfrage bei GitHub, Hinweis im Fenster, Installieren mit Prüfsumme (Schalter bleibt AUS bis zur Signatur).
- **Seite `/update`** zum Herunterladen, Datenschutzhinweis im Setup, Lizenzangabe.

### v3.1 (26.02.2026)
- **Silent Mode Fix:** Winget-Updates werden jetzt zuverlässig installiert (auch über Aufgabenplanung)
- **Angeheftete Pakete:** Werden automatisch einzeln per `winget upgrade --id` aktualisiert
- **Internet-Retry:** Wartet nach dem Hochfahren bis zu 2,5 Min. auf Internetverbindung
- **Lock-File:** Verhindert parallele Silent-Mode-Läufe bei Doppel-Trigger
- **Einzeltastendruck:** Menüauswahl und Ja/Nein-Abfragen ohne Enter-Taste
- **Detailliertes Logging:** Zeigt welche Pakete tatsächlich aktualisiert wurden
- Winget-Output-Parser für deutsche und englische Locale verbessert

### v3.0 (24.02.2026)
- Silent Mode hinzugefügt (Winget + Chocolatey im Hintergrund, keine Abfragen)
- Aufgabenplanung mit Doppel-Trigger (Täglich + AtLogOn mit 2 Min. Verzögerung)
- Doppellauf-Schutz: Überspringt wenn bereits heute gelaufen
- Automatische DE/EN Spracherkennung anhand der Systemsprache
- Log-Pfad nach `C:\ProgramData\UpdateManager` verschoben (kontenübergreifend)
- Winget `--include-unknown` entfernt (sicherer für den Alltagsbetrieb)
- Winget Silent Mode Timeout auf 300s erhöht
- Menü auf 10 Punkte umstrukturiert
- Aufgabenplanung Status/Bearbeiten/Löschen in Menüpunkt 8 integriert
- UTF-8 mit BOM für korrekte Sonderzeichen-Anzeige in PowerShell 5.1
- Internetverbindungs-Prüfung verbessert (TCP-basiert, schneller)

### v2.2 (23.11.2025)
- NVIDIA App Support hinzugefügt (ersetzt GeForce Experience)
- Hardware-Vendor `enabled`-Flags werden jetzt beachtet
- Config aufgeräumt (KISS-Prinzip)
- Log-Pfad nach `%LOCALAPPDATA%\UpdateManager` verschoben
- Vereinfachte Voraussetzungsprüfung

### v2.1 (02.11.2025)
- Config-Settings werden jetzt tatsächlich genutzt
- PSWindowsUpdate Modul-Check beim Start
- Sonderzeichen-Fixes
- Verbesserte Fehlerbehandlung

---

## Autor

**David Vaupel**
Windows-Automatisierungs-Enthusiast | PowerShell-Lernender

---

## Lizenz

Copyright (C) 2025-2026 MelucioLabs / David Vaupel

Dieses Programm ist freie Software: Es darf unter den Bedingungen der **GNU
General Public License, Version 3 oder (nach Wahl) jeder späteren Version**
weitergegeben und verändert werden (`SPDX-License-Identifier:
GPL-3.0-or-later`). Es wird in der Hoffnung verbreitet, dass es nützlich ist,
aber OHNE JEDE GEWÄHRLEISTUNG. Maßgeblich ist der englische Originaltext in
[`LICENSE`](LICENSE).

Kurz gesagt: benutzen, verändern, weitergeben. Wer eine veränderte Fassung
weitergibt, muss deren Quelltext unter derselben Lizenz offenlegen.

### Name und Marke

Die Lizenz gilt für den Quelltext. Name und Marke „MelucioLabs“ (samt Logos und
Markenfarben) gehören nicht zur freien Lizenz. Veränderte Fassungen dürfen
unter der Lizenz weitergegeben werden, aber nicht unter diesem Namen oder dieser
Marke in einer Weise, die den Eindruck erweckt, sie stammten von MelucioLabs.

---

**Status:** Produktionsreif
**Letzte Aktualisierung:** November 2026
