# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2025-2026 MelucioLabs / David Vaupel
# https://github.com/MelucioLabs/update-manager

<#
    Meldeweg zur Leitstelle im Portal (Welle 3, PR 3308): derselbe Weg, den
    die Wachen auf dem Host nutzen (infra/ops/wachen-basis.sh, wache_zeile/
    wache_tafel) - Portal-API, nur vom Host, POST
    /api/leitstelle/intern/meldungen, Kopf X-Leitstelle-Token aus der .env
    der portal-api. Keine zweite Infrastruktur.

    Der Aufrufer (Kern: Send-Fehlermeldung) baut und maskiert den Text und
    entscheidet anhand des Rueckgabewerts, ob der zweite Weg (ntfy) dran
    ist. Diese Datei tut nur den Transport und wirft nichts: Eine Meldung,
    die nicht rausgeht, darf den Lauf nicht kippen.

    Das Geheimnis wird nur auf dem Server gelesen (ueber ssh, wie
    leitstelle.sh es haelt): es steht in keiner Kommandozeile auf dieser
    Maschine und in keiner Datei im Repo. Scheitert der Weg (kein ssh,
    kein Host-Eintrag, kein Token), kommt $false zurueck.
#>

Set-StrictMode -Version Latest

function Send-TafelMeldung {
    <#
        Eine fertige (bereits maskierte) Meldung als Zeile auf die Tafel
        der Leitstelle im Portal schieben. Zwei Schritte, wie wache_tafel
        es vorlegt: 1. Body-Datei per scp auf den Host legen, 2. dort per
        curl posten - der Kopf kommt aus stdin (printf | curl -H @-), der
        Body aus der Datei. Rueckgabe: $true nur bei HTTP 200 vom Host.
    #>
    param(
        [string]$Text,
        [string]$Thema = 'update-manager',
        [string]$Bezug = '',
        [switch]$Live
    )

    # ZWEITE SCHLIESSE, VOR ALLEM ANDEREN (Vorfall 28.11.2026): Ohne
    # ausdrueckliches -Live geht NICHTS ans Netz - auch nicht zum Testen.
    # Regel von Leiti: Probe-Versuche landen nie auf der live Tafel. Ohne
    # -Live verhaelt sich der Aufruf wie ein nicht erreichbarer Host
    # (Rueckgabe $false, der Aufrufer faellt auf den zweiten Weg zurueck).
    if (-not $Live) { return $false }

    if ([string]::IsNullOrWhiteSpace($Text)) { return $false }

    # TOKEN BLEIBT AUF DEM HOST (Pruefer-Fund 28.11.2026): Der Wert wird
    # NICHT in eine lokale Variable geholt. Erreichbarkeit und Vorhandensein
    # werden nur gezaehlt (grep -c, Ausgabe ins Leere); der Fernaufruf liest
    # das Geheimnis DORT aus der .env und schiebt es per printf an das curl
    # auf dem Host. Auf dieser Maschine steht der Wert nie.
    $bodyDatei = Join-Path ([System.IO.Path]::GetTempPath()) ("meldung-" + [guid]::NewGuid().ToString('N') + ".json")
    $fernDatei = '/tmp/meldung-body.json'
    try {
        # Erreichbarkeit: nur zaehlen, Ausgabe wegwerfen. 0 Treffer heisst
        # kein Geheimnis auf dem Host, der Weg ist zu (Rueckfall an ntfy).
        & ssh -o BatchMode=yes -o ConnectTimeout=10 hetzner `
            'grep -c ''^LEITSTELLE_TOKEN='' ~/apps/portal-api/.env > /dev/null' 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { return $false }

        @{ text = $Text; thema = $Thema; bezug = $Bezug } |
            ConvertTo-Json -Compress |
            Set-Content -LiteralPath $bodyDatei -Encoding UTF8

        & scp -q $bodyDatei "hetzner:$fernDatei"
        if ($LASTEXITCODE -ne 0) { return $false }

        # Der Fernaufruf haelt das Geheimnis nur in der Shell-Variablen des
        # HOSTS; printf gibt es als Kopfzeile an das curl dort.
        $fern = 'T=$(grep -m1 ''^LEITSTELLE_TOKEN='' ~/apps/portal-api/.env | cut -d= -f2-); ' +
                'if [ -z "$T" ]; then echo KEIN_TOKEN; exit 3; fi; ' +
                'printf ''X-Leitstelle-Token: %s\n'' "$T" | ' +
                'curl -s -m 15 -o /tmp/meldung-antwort.json -w ''%{http_code}'' ' +
                '-H @- -H ''Content-Type: application/json'' -X POST ' +
                "--data-binary @$fernDatei " +
                'http://127.0.0.1:3005/api/leitstelle/intern/meldungen'
        $code = & ssh -o BatchMode=yes -o ConnectTimeout=10 hetzner $fern 2>$null
        if ($LASTEXITCODE -ne 0) { return $false }
        return ("$code".Trim() -eq '200')
    } catch {
        return $false
    } finally {
        Remove-Item -LiteralPath $bodyDatei -Force -ErrorAction SilentlyContinue
    }
}
