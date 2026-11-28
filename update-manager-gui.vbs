' Universal Update Manager - starter without any console flash
' SPDX-License-Identifier: GPL-3.0-or-later
' Copyright (C) 2025-2026 MelucioLabs / David Vaupel
' https://github.com/MelucioLabs/update-manager
'
' WHY THIS FILE EXISTS (Chip 53, 25.11.2026 - starter trick, nutzi A / David:
' keep the proven trick, do not invent a new one)
'
' Every start that goes THROUGH a .bat owns a cmd window, even when it is
' minimized or short-lived: cmd.exe allocates a console the moment it runs,
' so something always blinks before the WPF window shows. wscript.exe runs a
' .vbs WITHOUT ever allocating a console, which makes it the proven
' flash-free starter on Windows.
'
' This starter therefore asks UAC DIRECTLY for the hidden PowerShell that
' carries the window - the same field-verified -Command with & { ... } form
' the .bat uses since Chip 52 (elevated + hidden + a file argument died with exit code
' -196608, never start that way again). Sessions that are already elevated
' start without a second UAC question.
'
' WHAT IT IS NOT
' No replacement of the logic. The .bat stays for everyone who starts from a
' console on purpose; its behavior and the probe (section 5g) are unchanged.
' This starter only changes WHERE the start comes from: the installer
' shortcuts point here, not at the .bat.
'
' FAILURES STAY VISIBLE (Leiti, 25.11.2026): a declined UAC prompt or a
' never-starting carrier cannot always be caught as an error here -
' ShellExecute may simply return with nothing started. So after asking, the
' starter looks (WMI, up to five seconds) for the elevated PowerShell that
' carries the GUI; none showing up means declined or dead: log line plus
' wscript MessageBox, the same channel the .bat uses. While the UAC question
' itself stands open, the user is still deciding and the wait restarts -
' with a hard stop so this starter can never outlive the session. On a
' workshop machine a parallel -NurPruefen launch can satisfy that check; on
' a user desktop nothing else names this file.
'
' FIELD TEST 26.11.2026: the tester saw the failure box naming the log, but
' the log stayed empty. Two causes, both fixed here:
' - The main log grants write access to SYSTEM and Administratoren only
'   (measured ACL); this starter runs unelevated, so its append silently
'   failed and ON ERROR RESUME NEXT swallowed it. A second file beside it
'   (starter-fehler.log) now catches that case: normal users may create
'   files in that folder. The message says which file really holds the
'   entry.
' - Declined question, dead carrier and an open UAC question all showed the
'   SAME generic text. Now each case says what happened and what helps.
'   And a manager already running quits this starter quietly: no second
'   window, no second UAC question.
'
' Encoding: this file must stay ANSI (Windows-1252), wscript does not read
' UTF-8 - the German message texts carry the umlauts as single bytes.
Option Explicit

Dim fso, wsShell, ordner, guiPfad, logPfad, starterLogPfad, pidDatei

Set fso = CreateObject("Scripting.FileSystemObject")
Set wsShell = CreateObject("WScript.Shell")

' The starter carries whatever folder it sits in - the installer copies it
' next to the GUI into {app}, a workshop copy works straight from the repo.
ordner = fso.GetParentFolderName(WScript.ScriptFullName)
guiPfad = fso.BuildPath(ordner, "update-manager-gui.ps1")
logPfad = fso.BuildPath(wsShell.ExpandEnvironmentStrings("%ProgramData%"), _
    "UpdateManager\universal-update-manager.log")
' The fallback for log lines the main log cannot take (ACL, see above).
starterLogPfad = fso.BuildPath(fso.GetParentFolderName(logPfad), _
    "starter-fehler.log")
pidDatei = fso.BuildPath(wsShell.ExpandEnvironmentStrings("%ProgramData%"), _
    "UpdateManager\gui.pid")

Sub Misslinge(nachricht)
    ' Same failure channel as the .bat: log line first, visible message
    ' second (here a wscript MessageBox, because no console exists).
    Dim strom, ziel
    ziel = ""
    On Error Resume Next
    Set strom = fso.OpenTextFile(logPfad, 8, True)
    If Err.Number = 0 Then
        strom.WriteLine "[" & FormatDateTime(Now, vbGeneralDate) & "] [START] [ERROR] " & nachricht
        strom.Close
        ziel = logPfad
    Else
        Err.Clear
        Set strom = fso.OpenTextFile(starterLogPfad, 8, True)
        If Err.Number = 0 Then
            strom.WriteLine "[" & FormatDateTime(Now, vbGeneralDate) & "] [START] [ERROR] " & nachricht
            strom.Close
            ziel = starterLogPfad
        End If
        Err.Clear
    End If
    On Error GoTo 0
    If ziel = "" Then
        MsgBox nachricht, vbExclamation, "Universal Update Manager"
    Else
        MsgBox nachricht & vbCrLf & vbCrLf & "Protokoll: " & ziel, _
            vbExclamation, "Universal Update Manager"
    End If
    WScript.Quit 1
End Sub

If Not fso.FileExists(guiPfad) Then
    Misslinge "Die Datei update-manager-gui.ps1 fehlt neben dem Starter."
End If

' SCHON OFFEN (Feldtest 26.11.2026): Ein Doppelklick auf die Verknuepfung bei
' offenem Manager startete sonst einen zweiten Versuch samt zweiter
' Rechte-Frage. Wem der Manager schon offen ist, braucht keinen zweiten Start.
Dim wmi
Set wmi = GetObject("winmgmts:root\cimv2")

' ECHTES SIGNAL statt Kommandozeilen-Abfrage (Feldtest 26.11.2026, Fehlalarm
' im Starter-Dialog): WMI liest die Kommandozeile ERHOEHTER Prozesse aus
' einem normalen Aufruf als NULL - die alte LIKE-Abfrage fand das laufende
' Fenster nie und meldete Fehler, woehrend die Oberflaeche schon offen war.
' Die Oberflaeche schreibt ihre Prozess-ID nach ProgramData\UpdateManager\
' gui.pid und nimmt die Datei beim Schliessen wieder mit; hier wird die
' Datei gelesen und die PID per WMI geprueft (Prozessliste und Name bleiben
' auch bei Erhoehung sichtbar).
Function GuiLaeuft
    GuiLaeuft = False
    If Not fso.FileExists(pidDatei) Then Exit Function
    Dim txt, pid, probe, p
    On Error Resume Next
    Set txt = fso.OpenTextFile(pidDatei, 1, False)
    If Err.Number <> 0 Then
        Err.Clear
        On Error GoTo 0
        Exit Function
    End If
    pid = Trim(txt.ReadLine)
    txt.Close
    ' The pid line carries the start time after a "|". Anything after the
    ' first pipe belongs to the timestamp, not to the pid.
    If InStr(pid, "|") > 0 Then pid = Trim(Left(pid, InStr(pid, "|") - 1))
    If pid = "" Or Not IsNumeric(pid) Then
        Err.Clear
        On Error GoTo 0
        Exit Function
    End If
    ' PID-WIEDERVERWENDUNG (field test 28.11.2026): a dead process leaves its
    ' pid behind and Windows hands it to a NEW process later. A plain "some
    ' powershell.exe owns this pid" then answers YES for a stranger, and this
    ' starter quits quietly - the manager never opens and nothing says why.
    ' Fix: the GUI writes the file itself at start, so the file is never
    ' OLDER than its own process. A process YOUNGER than the file inherited
    ' the pid from someone else and is not this window. WMI datetimes are
    ' compared as text (yyyyMMddHHmmss...), locale-independent, the file's
    ' timestamp comes from CIM_DataFile the same way.
    Set probe = wmi.ExecQuery("SELECT ProcessId, Name, CreationDate FROM Win32_Process WHERE ProcessId = " & pid)
    Dim dProzess, dDatei, dateiAbfrage, f
    dProzess = ""
    dDatei = ""
    For Each p In probe
        If LCase(p.Name) = "powershell.exe" Then
            If Not IsNull(p.CreationDate) Then dProzess = Left(p.CreationDate, 14)
            Set dateiAbfrage = wmi.ExecQuery("SELECT LastModified FROM CIM_DataFile WHERE Name = '" & Replace(pidDatei, "\", "\\") & "'")
            For Each f In dateiAbfrage
                If Not IsNull(f.LastModified) Then dDatei = Left(f.LastModified, 14)
            Next
            If dProzess = "" Or dDatei = "" Then
                ' Without both timestamps no verdict is possible: keep the
                ' old behaviour instead of blocking a real window.
                GuiLaeuft = True
            ElseIf dProzess <= dDatei Then
                GuiLaeuft = True
            End If
        End If
    Next
    Err.Clear
    On Error GoTo 0
End Function

If GuiLaeuft Then WScript.Quit 0

Dim shellAnwendung
On Error Resume Next
Set shellAnwendung = CreateObject("Shell.Application")
If Err.Number <> 0 Then
    Misslinge "Die Shell-Erhöhung ist nicht verfügbar: " & Err.Description
End If

Dim argumente
argumente = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command " & _
    """& { Set-Location -LiteralPath '" & ordner & "'; & '" & guiPfad & "' }"""

Dim beschreibung
Err.Clear
shellAnwendung.ShellExecute "powershell.exe", argumente, ordner, "runas", 0
If Err.Number <> 0 Then
    beschreibung = Err.Description
    Err.Clear
    Misslinge "Der Start mit Administratorrechten scheiterte (" & beschreibung & _
        "). Meist wurde die Rechte-Frage abgebrochen oder verweigert: " & _
        "neu starten und die Frage mit Ja beantworten."
End If
On Error GoTo 0

Dim uhr, harteGrenze, frageOffen, erschienen
uhr = Timer
harteGrenze = uhr + 120
frageOffen = False
erschienen = False
' 30 Sekunden statt 5 (Feldtest 26.11.2026): nach der Rechte-Frage bootet
' PowerShell, laedt WPF und baut das Fenster auf; im Feld dauert das bis
' weit ueber fuenf Sekunden. Waehrend die Rechte-Frage offen steht, wird
' weiter gewartet, bis zu 2 Minuten hartes Limit.
Do
    WScript.Sleep 500
    frageOffen = (wmi.ExecQuery("SELECT ProcessId FROM Win32_Process WHERE Name='consent.exe'").Count > 0)
    If frageOffen Then
        uhr = Timer
        harteGrenze = uhr + 120
    End If
    If GuiLaeuft Then
        erschienen = True
        Exit Do
    End If
Loop While Timer < uhr + 30 And Timer < harteGrenze

If erschienen Then WScript.Quit 0

If frageOffen Then
    ' Die harte Grenze ist erreicht, die Rechte-Frage steht aber noch: Nicht
    ' behaupten, der Start sei "gescheitert" (26.11.2026), sondern nur sagen,
    ' was gilt - der Klick auf die Frage entscheidet.
    Misslinge "Die Rechte-Frage steht noch offen. Nach dem Antworten erscheint " & _
        "die Oberflaeche; sonst einfach erneut starten."
End If

Misslinge "Die Oberflaeche erschien nicht (30 Sekunden gewartet). Meist wurde " & _
    "die Rechte-Frage abgelehnt oder verweigert: neu starten und die Frage " & _
    "mit Ja beantworten."
