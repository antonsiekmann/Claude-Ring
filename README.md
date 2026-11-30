<p align="center">
  <img src="docs/icon.png" width="128" alt="Claude Ring Icon">
</p>

<h1 align="center">Claude Ring</h1>

<p align="center">
  <samp>Claude usage limits and Claude Code status in your macOS menu bar</samp>
</p>

<p align="center">
  <a href="https://github.com/antonsiekmann/Claude-Ring/releases/latest"><img src="https://img.shields.io/github/v/release/antonsiekmann/Claude-Ring?style=for-the-badge&label=version" alt="Version"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-000000?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 26+">
  <img src="https://img.shields.io/github/last-commit/antonsiekmann/Claude-Ring?style=for-the-badge&label=last%20update" alt="Last update">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/antonsiekmann/Claude-Ring?style=for-the-badge" alt="License"></a>
</p>

# Claude Ring

[English](README.en.md)

Eine macOS-Menüleisten-App (macOS 26 oder neuer), die zeigt, wie viel vom Claude-Nutzungslimit
noch übrig ist und ob Claude Code gerade arbeitet.

> Claude Ring ist ein inoffizielles Projekt und nicht mit Anthropic verbunden. Claude und Claude Code
> sind Marken von Anthropic.

## Installieren

[**ClaudeRing.dmg herunterladen**](https://github.com/antonsiekmann/Claude-Ring/releases/latest/download/ClaudeRing.dmg)
(neueste Version, Apple Silicon und Intel), öffnen und „Claude Ring“ auf „Programme“ ziehen; das
Fenster des Disk-Images zeigt mit einem Pfeil, wohin. Ältere Versionen und Änderungen stehen unter [Releases](https://github.com/antonsiekmann/Claude-Ring/releases).

Voraussetzungen: macOS 26 oder neuer, Claude Code installiert und angemeldet (einmal `claude` im
Terminal starten).

Die App ist nur ad-hoc signiert, nicht bei Apple notarisiert. Beim ersten Öffnen blockiert macOS sie
deshalb einmal: die Meldung mit „Fertig“ schließen, dann **Systemeinstellungen ▸ Datenschutz &
Sicherheit ▸ Dennoch öffnen** und bestätigen. Alternativ im Terminal:
`xattr -dr com.apple.quarantine "/Applications/Claude Ring.app"`.

Danach öffnet sich ein **Willkommensfenster**. Es prüft, ob Claude Code angemeldet ist, und erkennt
eine Anmeldung im Terminal von selbst. Statuspunkt und Anmeldeobjekt richtet es mit einem Klick ein, und
zum Schluss zeigt es, wo das Symbol in der Menüleiste sitzt. Wurde die App direkt im Disk-Image
geöffnet, bietet es an, sie nach „Programme“ zu verschieben. Später erreichbar über
**Rechtsklick ▸ Einrichtung …** oder **Einstellungen ▸ Allgemein**. Wer die App schon vor dem
Willkommensfenster benutzt hat, bekommt es nach dem Update nicht zu sehen.

## Was sie zeigt

- **Menüleiste:** ein Ring mit dem verbleibenden Anteil der aktuellen 5-Stunden-Sitzung, daneben die
  Zahl, z. B. `◔ 87 %`. Nur der Ring wechselt die Farbe: grün, ab der Warnschwelle orange, ab der
  kritischen Schwelle rot (Standard 80 und 95 % genutzt, einstellbar unter Mitteilungen; dieselben
  Schwellen lösen die Mitteilungen aus). Die Zahl bleibt in der normalen Textfarbe. In der Mitte des Rings sitzt ein **Statuspunkt** für
  Claude Code (bei den Stilen „Zwei Balken“ und „Nur Zahlen“ rechts daneben):
  - korallenfarben, voll und pulsierend: Claude Code arbeitet (ruhig bei „Bewegung reduzieren“ und im
    Stromsparmodus; die Animation läuft im WindowServer und kostet die App keine Rechenzeit)
  - gelb, halb gefüllt: Claude Code wartet auf eine Antwort (Rückfrage oder Berechtigung)
  - grün, als Ring: frei
  - kein Punkt: gerade läuft keine Claude-Code-Sitzung

  Jeder Zustand hat eine eigene Form, damit er auch ohne Farbe lesbar ist; Rot bleibt dem fast
  aufgebrauchten Limit vorbehalten. Bei mehreren Sitzungen gilt Gelb vor Koralle vor Grün.
- **Mitteilung, wenn Claude Code wartet:** Wartet eine Sitzung 10 Sekunden lang auf eine Antwort oder
  Freigabe, kommt eine Mitteilung mit dem Projektordner. Eine offene Freigabe meldet Claude Code selbst
  erst nach 6 Sekunden, die Mitteilung kommt dann also etwa 16 Sekunden nach der Frage. Sie verschwindet
  aus der Mitteilungszentrale, sobald die Sitzung weiterläuft. Ein Klick holt das Terminal oder den
  Editor der Sitzung nach vorn (bei Hintergrundsitzungen öffnet sich das Popover). Abschaltbar unter
  Mitteilungen ▸ Claude Code.
- **Popover (Linksklick):** großer Ring für die Sitzung mit Reset-Countdown, Karten für die
  Wochenlimits (alle Modelle und modellspezifisch), Wochennutzung nach Bereich, der Token-Verbrauch
  von Claude Code mit seinem Wert zu API-Preisen und die laufenden Claude-Code-Sitzungen mit
  Projektordner und Zustand. Sitzungen, die Claude Code im Hintergrund ausführt (Agentenübersicht,
  `claude --bg`), tragen den Hinweis „Hintergrund“.
- **Menü (Rechtsklick):** Einstellungen …, Jetzt aktualisieren, Nach Updates suchen …, Einrichtung …,
  Beenden.

## Einstellungen

| Tab | Inhalt |
|---|---|
| Allgemein | Bei der Anmeldung öffnen, Willkommensfenster, Abrufintervall (1 bis 10 Min., Standard 5 Min.), Updates, vollständig entfernen |
| Menüleiste | Stil (Ring und Zahl, zwei Balken, nur Zahlen), Limit, übrig/genutzt, Farben, Statuspunkt, Live-Vorschau |
| Popover | Abschnitte ein- und ausblenden |
| Mitteilungen | Warn- und kritische Schwelle (färben auch Ring und Balken), Wochenlimit, Meldung nach Sitzungs-Reset, wartendes Claude Code, neue Version |
| Claude Code | Statusanzeige einrichten oder entfernen, Token-Status (Einrichten geht auch direkt im Tab Menüleiste und im Popover) |

## Woher kommen die Daten?

Die App liest das OAuth-Token, das **Claude Code** im Schlüsselbund unter `Claude Code-credentials`
ablegt, und ruft damit denselben Endpunkt ab, den Claude Code für `/usage` verwendet:

```
GET https://api.anthropic.com/api/oauth/usage
Authorization: Bearer <token>
anthropic-beta: oauth-2025-04-20
```

**Keine Passwortabfragen mehr:** Die App liest das Token über `/usr/bin/security`. Mit genau diesem
Werkzeug legt Claude Code den Eintrag an, deshalb erlaubt macOS den Zugriff ohne Rückfrage, auch nach
Neubuilds der App und wenn Claude Code den Eintrag neu schreibt.

**Sicherheit:** Das Token liegt nur im Arbeitsspeicher, wird höchstens einmal pro Minute und nur bei
Ablauf oder Ablehnung neu gelesen und erscheint nie in Logs. Die App speichert, ändert oder erneuert
es nie; das übernimmt Claude Code. Läuft es ab, genügt ein Start von `claude` im Terminal.

**Plan:** Den Namen im Popover, etwa „Ultra“ oder „Max 20x“, liest die App aus dem Kontoprofil, das
Claude Code bei jedem Start abruft und in `~/.claude.json` ablegt (`oauthAccount`, nur gelesen). Die
Angaben im Schlüsselbund stammen von der Anmeldung und kennen spätere Upgrades nicht; sie dienen nur
noch als Rückfall.

### Token-Verbrauch und API-Kosten

Die Karte „Token-Verbrauch“ zeigt, wie viele Tokens Claude Code auf diesem Mac verbraucht hat und was
sie über die API gekostet hätten: für die laufende Sitzung (dasselbe 5-Stunden-Fenster wie der Ring),
heute, die laufende Woche (bis zum Wochen-Reset) und die letzten 30 Tage. Der Tooltip einer Zeile
nennt Eingabe, Ausgabe, Cache-Schreiben und Cache-Lesen sowie die Kosten pro Modell.

- **Quelle:** die Protokolle, die Claude Code ohnehin schreibt (`~/.claude/projects/**/*.jsonl`,
  auch Subagenten und Workflows). Die App liest nur die Zähler aus `message.usage` sowie Modell und
  Zeit einer Antwort, nie Eingaben oder Inhalte, und speichert nichts davon auf der Festplatte. Claude
  Code legt jede Antwort mehrfach ab; sie zählt einmal (`message.id` und `requestId`).
- **Preise:** API-Listenpreise in US-Dollar vom 30. November 2026, wie auf der
  [Preisseite](https://platform.claude.com/docs/en/about-claude/pricing) und in Claude Codes eigenem
  Modellkatalog. Gerechnet wird wie bei Claude Codes `/cost`: Cache-Schreiben für 5 Minuten oder
  1 Stunde und Cache-Lesen je nach Modell, Fast-Modus, Faktor 1,1 für US-Inferenz, 0,01 $ pro
  Websuche und die höheren Preise von Haiku 5.5 ab 100.000 Prompt-Tokens. Unbekannte Modelle schätzt
  die App nach ihrer Familie; der Tooltip weist darauf hin.
- **Grenzen:** Nur Claude Code auf diesem Mac, keine Chats auf claude.ai. Claude Code löscht seine
  Protokolle nach 30 Tagen (`cleanupPeriodDays`); ist das kürzer eingestellt, fehlt entsprechend mehr.
  Der Betrag ist ein Vergleichswert: Mit dem Abo zahlst du ihn nicht.
- **Aufwand:** Beim Start liest die App die Protokolle der letzten 30 Tage einmal parallel (bei 750 MB
  rund eine halbe Sekunde), danach alle zwei Minuten und beim Öffnen des Popovers nur, was neu
  hinzugekommen ist. Ausgeschaltet unter Einstellungen ▸ Popover liest sie gar nichts.

## Claude-Code-Status

Den Statuspunkt einrichten: im Willkommensfenster oder unter **Einstellungen ▸ Claude Code ▸
Einrichten.** Die App

1. legt `~/Library/Application Support/ClaudeRing/claude-ring-hook.sh` an,
2. sichert `~/.claude/settings.json` vor der ersten Änderung einmal nach
   `…/ClaudeRing/Backups/settings-original.json`; diese eine Sicherung wird nie überschrieben, auch
   nicht beim erneuten Entfernen und Einrichten,
3. trägt das Skript als Hook für einige Ereignisse ein. Reihenfolge und Format der Datei sowie alle
   anderen Hooks bleiben unverändert.

Das Skript schreibt pro Sitzung eine kleine Datei nach `…/ClaudeRing/Sessions/`, mit Ereignis,
Sitzungs- und Prozess-ID, Start- und aktuellem Arbeitsordner, Werkzeugname, Art der Mitteilung,
Start- oder Endgrund, dem Fehlercode abgebrochener Antworten und der Sitzungsart (Terminal oder
Hintergrund), ohne Eingaben oder Inhalte. Es gibt nichts aus
und endet immer erfolgreich, kann Claude Code also nicht stören. „Entfernen“ nimmt alles wieder
heraus.

Die Hooks nutzen Ereignisse, die es in aktuellen Claude-Code-Versionen gibt (getestet mit 2.1.294).
Mit deutlich älteren Versionen, etwa über geteilte Dotfiles, besser nicht einrichten.

Grenzen: Für das Genehmigen einer Berechtigung gibt es kein Ereignis. Deshalb wird der Punkt erst
gelb, wenn Claude Code die Berechtigung nach 6 Sekunden als unbeantwortet meldet, und bleibt nach
einer späteren Genehmigung gelb, bis das Werkzeug fertig ist. Nach einem Abbruch mit Esc wird er erst
nach etwa einer Minute wieder grün.

## Updates

Kurz nach dem Start und dann einmal am Tag fragt die App bei GitHub nach dem neuesten Release
(`GET https://api.github.com/repos/antonsiekmann/Claude-Ring/releases/latest`, ohne Anmeldung und
ohne Daten über dich oder deine Nutzung). Abschalten lässt sich das unter **Einstellungen ▸
Allgemein ▸ Automatisch nach Updates suchen**; „Jetzt suchen“ und „Nach Updates suchen …“ im
Rechtsklick-Menü gehen immer.

Gibt es eine neuere Version, zeigen Popover und Einstellungen sie an. Sind Mitteilungen
eingeschaltet, kommt außerdem einmal pro Version eine Mitteilung (abschaltbar unter Mitteilungen ▸
Updates); ein Klick darauf öffnet die Einstellungen. Geladen wird erst nach einem Klick auf
**Installieren**. Die App

1. lädt `ClaudeRing.dmg` aus dem Release und vergleicht sie mit der SHA-256-Prüfsumme, die GitHub
   für die Datei angibt,
2. hängt das Disk-Image unsichtbar ein und prüft die App darin: gleiche Bundle-ID, angekündigte
   Version, intakte Signatur, läuft mit dieser macOS-Version,
3. ersetzt sich in einem Schritt durch die neue App, beendet sich und startet die neue Version.

Einstellungen, Hooks und Anmeldeobjekt bleiben dabei unverändert. Schlägt ein Schritt fehl, bleibt
die alte App, wie sie war. Zurück bleibt nichts: Die alte App wird gelöscht (nicht in den
Papierkorb gelegt), das Disk-Image ausgeworfen, Download und Arbeitsordner
(`~/Library/Caches/eu.siekmann.ClaudeRing/Updates`) gelöscht, die Mitteilung zur neuen Version nach
dem Neustart entfernt. Bricht ein Update durch
Absturz oder Stromausfall ab, räumt die App die Reste beim nächsten Start weg. Selbst ersetzen kann sich nur eine App in „Programme“ (`/Applications`
oder `~/Applications`), in dem du schreiben darfst; sonst öffnet „Herunterladen …“ die Release-Seite.
„Später“ blendet eine Version im Popover aus, bis eine neuere erscheint.

Nach dem Neustart zeigt ein Fenster, was sich geändert hat, auch nach einem Update von Hand über das
Disk-Image. Hast du Versionen übersprungen, stehen deren Änderungen mit darin. Der Text kommt aus
`CHANGELOG.md`, das die App mitbringt, also ohne weitere Abfrage. Nach einer Neuinstallation kommt
stattdessen das Willkommensfenster.

Vertrauensanker ist GitHub, wie beim Download von Hand: Die App ist nur ad-hoc signiert, ohne
Entwickler-Zertifikat. Prüfsumme und Signaturprüfung erkennen beschädigte oder unterwegs veränderte
Dateien, aber nicht, wer das Release gebaut hat. Ein Release aus einem übernommenen GitHub-Konto
würde also ebenfalls angeboten.

## Vollständig entfernen

**Einstellungen ▸ Allgemein ▸ Claude Ring vollständig entfernen** nimmt nach einer Rückfrage alles
wieder heraus, was die App angelegt hat, und beendet sie:

- die Hook-Einträge in `~/.claude/settings.json` (alles andere darin bleibt unverändert)
- `~/Library/Application Support/ClaudeRing` (Hook-Skript, Sitzungsdaten, Sicherung)
- die Einstellungen (`~/Library/Preferences/eu.siekmann.ClaudeRing.plist`)
- das Anmeldeobjekt, zugestellte Mitteilungen
- Caches, HTTP-Speicher und gespeicherte Fensterzustände
- Reste eines abgebrochenen Updates (ein noch eingehängtes Disk-Image wird vorher ausgeworfen)
- die App selbst, wenn sie in „Programme“ liegt (in den Papierkorb)

Lassen sich die Hooks nicht entfernen, etwa weil `settings.json` gerade kein gültiges JSON ist, löscht
die App gar nichts und meldet den Grund. Claude Code und seine Anmeldung im Schlüsselbund bleiben in
jedem Fall unberührt.

Nicht entfernbar, weil macOS selbst sie verwaltet: der Eintrag unter Systemeinstellungen ▸ Mitteilungen
und Einträge im System-Log (die verfallen von selbst).

## Ressourcen

- Abruf im eingestellten Intervall mit Timer-Toleranz. Nach Fehlern wird seltener abgerufen (bis
  15 Min.), `Retry-After` wird respektiert, auch nach dem Aufwachen und beim Ändern des Intervalls.
- Fehlt die Claude-Code-Anmeldung oder ist das Token abgelaufen, wartet die App nicht ab: Sie prüft
  alle 30 Sekunden und beim Öffnen des Popovers nur den Schlüsselbund (ohne Anfrage an Anthropic) und
  ruft ab, sobald die Anmeldung wieder da ist. Ein schon abgelaufenes Token schickt sie gar nicht erst.
- Nach dem Aufwachen wartet eine Anfrage bis zu einer Minute auf das Netz; ohne Verbindung versucht
  die App es nach einer Minute erneut, ohne das als Fehler zu werten.
- Läuft ein Zeitfenster ab (etwa die 5-Stunden-Sitzung), zeigt die App es sofort als zurückgesetzt,
  auch wenn der nächste Abruf noch auf sich warten lässt.
- Pause im Ruhezustand, bei ausgeschaltetem Bildschirm, gesperrtem Bildschirm und Benutzerwechsel.
- Beim Öffnen des Popovers wird nur abgerufen, wenn die Daten älter als 2 Minuten sind.
- Anthropic begrenzt `/api/oauth/usage` sehr streng und antwortet teils lange mit HTTP 429. Dann
  wartet die App erst 5 Minuten, bei weiteren 429 bis zu 30 Minuten, und zeigt so lange den zuletzt
  abgerufenen Stand mit einem ruhigen Hinweis im Popover. Ein „!“ in der Menüleiste und die orange
  Karte erscheinen erst, wenn die Daten älter als 15 Minuten (oder drei Intervalle) sind oder du etwas
  tun kannst, etwa dich anmelden. Der Stand wird gespeichert (nur Prozente und Zeiten) und gleich nach
  dem Start angezeigt.
- Der Claude-Code-Status kommt über Dateisystem-Ereignisse, ohne Abfrageschleife.
- Die Suche nach Updates ist eine kleine Anfrage an GitHub pro Tag (und eine nach dem Start).
- Die Menüleiste wird nur neu gezeichnet, wenn sich etwas Sichtbares ändert.

## Entwickeln

`ClaudeRing.xcodeproj` in Xcode öffnen und mit ⌘R starten. Die App ist ohne Sandbox ad-hoc signiert
(„Sign to Run Locally“). Unter *Signing & Capabilities* lässt sich ein eigenes Team eintragen.

Texte: Quelle ist Deutsch, die englische Übersetzung steht in `ClaudeRing/Localizable.xcstrings`
(dazu `ClaudeRing-InfoPlist.xcstrings`). Neue Texte trägt Xcode beim Bauen in den Katalog ein; die
Übersetzung dort ergänzen. Ein Test schlägt fehl, solange ein Eintrag ohne englischen Text ist. Die
Tests laufen immer auf Deutsch (im Schema eingestellt), weil sie deutsche Texte prüfen.

Tests: ⌘U in Xcode oder

```
xcodebuild -project ClaudeRing.xcodeproj -scheme ClaudeRing -destination 'platform=macOS' test
```

Mit `TEST_RUNNER_SNAPSHOT_DIR=<ordner>` vor dem Befehl rendern die Snapshot-Tests Menüleiste,
Popover, Einstellungen und Willkommensfenster als PNG, jeweils hell und dunkel. `TEST_RUNNER_UPDATE_E2E=1` lädt
zusätzlich das neueste Release von GitHub und installiert es testweise über eine Platzhalter-App in
einem temporären Ordner.

| Skript | Zweck |
|---|---|
| `scripts/install.sh` | Release-Version bauen und nach `/Applications/Claude Ring.app` installieren. Nur eine installierte Kopie kann bei der Anmeldung starten. |
| `scripts/make-dmg.sh` | Universal-Version bauen und `build/dist/ClaudeRing-<Version>.dmg` anlegen: die App, eine Verknüpfung zu „Programme“ und ein Hintergrundbild mit den Schritten für den ersten Start. Prüft das DMG danach mit denselben Optionen wie die Updatefunktion. Braucht python3 ab 3.10 und beim ersten Lauf Netz für dmgbuild (gepinnt mit Prüfsummen in `scripts/dmg-requirements.txt`, venv unter `build/venv`). |
| `scripts/render-dmg-background.swift`, `scripts/dmg-settings.py` | Hintergrundbild (Text, Pfeil) und Fenster des DMG mit den Icon-Positionen; beide Dateien müssen zueinander passen |

Das Willkommensfenster lässt sich ohne Änderung der Einstellungen erneut zeigen:
`open -a "/Applications/Claude Ring.app" --args -completedWelcomeVersion 0` (die App vorher beenden).
Genauso das Fenster nach einem Update, mit den Änderungen seit 1.2.3:
`open -a "/Applications/Claude Ring.app" --args -lastLaunchedVersion 1.2.3`.

## Releases

Vor dem Tag einen Abschnitt `## MAJOR.MINOR.PATCH` in `CHANGELOG.md` anlegen: Er wird der Text der
Release-Seite, auf die „Was ist neu?“ in der App führt, und das Fenster, das die App nach einem
Update zeigt. Fehlt er oder steht in der Überschrift mehr als die Version, etwa ein Datum, bricht der
Release-Job ab, denn die App würde einen solchen Abschnitt übergehen
(`scripts/release-notes.sh` zeigt vorab, was übernommen würde). Ein Release ist ein Git-Tag der Form
`vMAJOR.MINOR.PATCH`:

```
git tag v1.1.0
git push origin v1.1.0
```

Den Rest erledigt GitHub Actions (`.github/workflows/build.yml`): Tests, Universal-Build, DMG und
die Release-Seite mit dem Abschnitt aus `CHANGELOG.md`. Die Version kommt aus dem Tag, die
Build-Nummer aus der Laufnummer, im Projekt muss sich dafür nichts ändern. Installierte Apps finden
das neue Release spätestens nach einem Tag; die Updatefunktion braucht dafür die Datei
`ClaudeRing.dmg` im Release, das Tag-Format `vMAJOR.MINOR.PATCH` und eine höhere Versionsnummer. Jeder Push auf `main` und
jeder Pull Request lässt die Tests laufen. Jeder Commit wird nur einmal getestet: Hat der Lauf von
`main` den getaggten Commit schon getestet (ein kleiner Linux-Job prüft das und wartet notfalls auf
ihn), baut der Lauf des Tags nur noch DMG und Release-Seite.

## Lizenz

Copyright © 2026 Anton Siekmann

Claude Ring ist freie Software unter der [GNU General Public License v3.0](LICENSE). Du darfst sie
nutzen, verändern und weitergeben. Wer eine veränderte Version weitergibt, muss deren Quellcode
ebenfalls unter der GPL-3.0 offenlegen.

## Projektstruktur

```
ClaudeRing/
├── App/            Einstieg (AppKit), Status-Item, Popover, Einstellungs-, Willkommens- und Was-ist-neu-Fenster, Hauptmenü, Login-Item
├── Model/          API-Modelle, Snapshot, Einstellungen
├── Usage/          Token (CredentialProvider), API-Client, Abrufplanung, Ruhezustand/Sperre
├── ClaudeCode/     Hook-Skript, settings.json-Editor, Installer, Sitzungen und ihre Zustände
├── Notifications/  Schwellen-Logik und Mitteilungen
├── Update/         Release-Abfrage bei GitHub, Download, Prüfung und Austausch der App, CHANGELOG-Leser
├── Views/          Menüleisten-Renderer, Popover, Einstellungs-Tabs
└── AppIcon.icon    App-Icon im Icon-Composer-Format (Liquid Glass)
ClaudeRingTests/            Swift-Testing-Tests und Snapshot-Tests
scripts/                    install.sh, make-dmg.sh und die Gestaltung des DMG
.github/workflows/          Tests und Releases auf GitHub
```
