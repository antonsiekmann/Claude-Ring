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

  Statt des Anteils kann neben dem Ring auch stehen, was Claude Code heute zu API-Listenpreisen
  gekostet hätte (`◔ 12 $`, unter 10 $ mit Cent), die Zeit bis zum Reset der Sitzung (`◔ 1:23`) oder
  wie lange Claude Code heute gearbeitet hat (`◔ 1:19`). Der Ring zeigt dabei weiter, was übrig ist.
  Einstellbar unter Menüleiste ▸ Wert.
- **Mitteilung, wenn Claude Code wartet:** Wartet eine Sitzung 10 Sekunden lang auf eine Antwort oder
  Freigabe, kommt eine Mitteilung mit dem Projektordner. Eine offene Freigabe meldet Claude Code selbst
  erst nach 6 Sekunden, die Mitteilung kommt dann also etwa 16 Sekunden nach der Frage. Sie verschwindet
  aus der Mitteilungszentrale, sobald die Sitzung weiterläuft. Ein Klick holt das Terminal oder den
  Editor der Sitzung nach vorn, in iTerm2 und Terminal mit Fenster und Tab (siehe
  [Claude-Code-Status](#claude-code-status)); bei Hintergrundsitzungen öffnet sich das Popover.
  Abschaltbar unter Mitteilungen ▸ Claude Code.
- **Mitteilung, wenn Claude Code fertig ist:** Ist eine Sitzung fertig, nachdem sie mindestens eine
  Minute gearbeitet hat (einstellbar von 30 Sekunden bis 5 Minuten), kommt eine Mitteilung mit
  Projektordner und Arbeitszeit, etwa „claude-ring · nach 12 Min.“. Siehe [Claude-Code-Status](#claude-code-status).
- **Kontext fast voll:** Kurz bevor Claude Code die Unterhaltung einer Sitzung von selbst komprimiert,
  kommt einmal eine Mitteilung: bei einem Kontextfenster von 1 Mio. Tokens ab 90 %, bei 200.000 ab 72 %.
  Nach dem Komprimieren kann sie wieder kommen. Abschaltbar unter Mitteilungen ▸ Claude Code.
- **Budgets und Rückblicke:** Auf Wunsch meldet sich Claude Ring einmal am Tag, wenn Claude Code mehr
  als einen eingestellten Betrag zu API-Preisen verbraucht hat, und einmal pro Woche, wenn die Kosten
  seit dem letzten Reset des Wochenlimits ein eigenes Wochenbudget übersteigen; nach dem Reset des
  Wochenlimits mit einem Rückblick: Höchststand des Wochenlimits, Tokens und Kosten der Woche. Zu
  Monatsbeginn kommt auf Wunsch ein Monatsrückblick: der Vormonat zu API-Preisen im Vergleich zum Abo,
  wenn Claude Ring jeden seiner Tage kennt; während einer Pause wartet er bis zu einer Woche. Abends
  kommt auf Wunsch ein Tagesrückblick, standardmäßig ab 20 Uhr (einstellbar von 16 bis 23 Uhr): Kosten
  zu API-Preisen, Tokens und Arbeitszeit des Tages und, soweit der Verlauf der Limits es kennt, wie viel
  vom Wochenlimit heute genutzt wurde. Schläft der Mac zu dieser Uhrzeit, kommt er nach dem Aufwachen;
  hat Claude Code bis dahin nichts getan, kommt keiner. Halten eine Pause, die Ruhezeiten oder der
  schlafende Mac ihn über Mitternacht zurück, kommt am nächsten Morgen bis 12 Uhr „Dein gestriger Tag
  mit Claude Code“ mit dem ganzen Vortag; liegt die gewählte Uhrzeit in den Ruhezeiten, weisen die
  Einstellungen darauf hin. Fällt der Reset des Wochenlimits in eine Pause oder die Ruhezeiten, kommt
  der Wochenrückblick danach, bis zu einer Woche später. Unter Einstellungen ▸ Kosten, standardmäßig aus.
- **Projektbudgets:** Unter Einstellungen ▸ Kosten bekommt auf Wunsch jedes Projekt der letzten 30 Tage
  ein eigenes Budget pro Kalendermonat. Kostet es seit dem Monatsersten zu API-Preisen mehr, kommt
  einmal im Monat „Projektbudget überschritten“ mit Projekt, Kosten und Budget; nach einer Erhöhung kann
  sie im selben Monat wieder kommen. Ein Klick öffnet die Statistik mit dem Projekt; unter seinem Namen
  steht der Stand, etwa „Budget: 212 von 200 $ in diesem Monat“, wie im Tooltip seiner Projektzeile.
- **Teure Sitzungen:** Auf Wunsch kommt eine Mitteilung, sobald eine laufende Claude-Code-Sitzung samt
  Subagenten mehr als einen eingestellten Betrag zu API-Preisen gekostet hat, einmal pro Sitzung; ein
  Klick holt ihr Terminal nach vorn. Unter Einstellungen ▸ Kosten; braucht die Statusanzeige unter
  Claude Code, standardmäßig aus.
- **Claude-Status:** Meldet die Statusseite von Anthropic eine Störung, zeigt das Popover einen ruhigen
  Hinweis mit dem neuesten Vorfall und einem Link zur Statusseite; auf Wunsch kommt eine Mitteilung.
  Siehe [Claude-Status](#claude-status).
- **Popover (Linksklick):** großer Ring für die Sitzung mit Reset-Countdown, Karten für die Wochenlimits
  (alle Modelle und modellspezifisch), Wochennutzung nach Bereich, der Token-Verbrauch von Claude Code
  mit seinem Wert zu API-Preisen und die laufenden Claude-Code-Sitzungen mit Projektordner und Zustand.
  Sitzungen, die Claude Code im Hintergrund ausführt (Agentenübersicht, `claude --bg`), tragen den
  Hinweis „Hintergrund“. Neben jeder Sitzung steht, was sie bisher zu API-Preisen gekostet hätte, davor
  das Modell ihrer letzten Antwort, wenn der Projektname Platz dafür lässt, und wie voll ihr Kontext ist,
  in Orange, wenn er bald komprimiert wird. Ein Klick auf eine Sitzung holt ihr Terminal oder ihren
  Editor nach vorn, in iTerm2 und Terminal mit Fenster und Tab, ein Rechtsklick zeigt ihr Protokoll im
  Finder. Im Popover aktualisiert ⌘R, ⌘, öffnet die Einstellungen und Esc schließt es; die Tooltips der
  Knöpfe nennen die Kürzel. Beim Öffnen hat das Popover gleich die Tastatur, ohne Claude Ring nach vorn
  zu holen; ein Klick daneben schließt es, auch auf ein anderes Symbol der Menüleiste oder in ein anderes
  Fenster von Claude Ring. Der erste Knopf der Fußleiste öffnet die Statistik. Von der Menüleiste
  weggezogen, bleibt das Popover als kleines Fenster über den anderen offen; es schließt mit seinem
  Schließknopf, einem Klick aufs Symbol oder dem Tastenkürzel.
- **Vorhersage:** Unter dem Sitzungsring steht, wann das Limit beim bisherigen Tempo voraussichtlich
  erreicht ist („Limit voraussichtlich um 16:40“) oder dass es bis zum Reset reicht; die Wochenkarte
  zeigt dasselbe für die Woche („Aufgebraucht voraussichtlich Mi., 14:00“). Auf Wunsch kommt etwa
  30 Minuten vorher eine Mitteilung.
- **Tagesanteil der Woche:** Die Wochenkarte nennt, wie viel vom Wochenlimit gleichmäßig verteilt auf
  heute käme: Zu Tagesbeginn steht dem Tag zu, was übrig war, geteilt durch die Zeit bis zum Reset in
  Tagen (mindestens einen); abzüglich des heutigen Verbrauchs laut Verlauf heißt das etwa „Gleichmäßig
  verteilt: heute noch etwa 4 %“. Hat der Tag mehr verbraucht, steht dort „Heute schon 12 % genutzt,
  mehr als gleichmäßig verteilt“. Kennt der Verlauf den heutigen Verbrauch nicht, nennt die Zeile den
  Anteil pro Tag ab jetzt („Gleichmäßig verteilt: etwa 9 % pro Tag“). Als heutiger Verbrauch zählt nur,
  was nach Mitternacht dazukam; was zwischen dem letzten Abruf am Vorabend und dem ersten des Tages
  wuchs, etwa über Nacht bei gesperrtem Bildschirm, zählt nicht zum Tag.
- **Tastenkürzel:** Auf Wunsch öffnet und schließt ⌃⌥⌘C (oder ⌃⌥⌘U, ⌃⌥⌘ Leertaste) das Popover aus
  jeder App heraus, ohne Freigabe unter Bedienungshilfen.
- **Kurzbefehle:** Die Aktionen „Claude-Nutzung abfragen“, „API-Kosten von Claude Code“ (auf Wunsch für
  ein Projekt), „Arbeitszeit von Claude Code“, „Tagesrückblick von Claude Code“, „Claude-Status
  abfragen“, „Statistik von Claude Ring öffnen“ und „Mitteilungen von Claude Ring pausieren“ stehen in
  der App Kurzbefehle, in Spotlight und für Siri bereit, etwa um Mitteilungen während eines Termins zu
  pausieren.
- **Statistik (Rechtsklick ▸ Statistik …):** ein Fenster mit den letzten 7 oder 30 Tagen von Claude Code:
  Kosten pro Tag nach Modell, Projekt oder Art der Tokens, Projekte, Git-Branches und Modelle mit ihrem Anteil, die teuersten Sitzungen und
  Antworten samt Verlauf, das Wochenlimit pro Woche, was der
  Prompt-Cache gespart hat,
  wann Claude Code arbeitet, der Wert im Vergleich zum Abo, die Störungen bei Claude der letzten 30 Tage,
  eine Zusammenfassung zum Kopieren und Teilen, als Text oder Bild, ein Export als CSV und ein Bericht als
  PDF, für alle Projekte zusammen oder für ein einzelnes; ein Menü springt zu einer Karte und blendet
  Karten aus.
- **Tempo-Marke:** Ein feiner Strich an Ring und Wochenbalken zeigt, wie viel bei gleichmäßigem
  Verbrauch bis zum Reset noch übrig wäre. Endet der Balken davor, verbrauchst du schneller als
  gleichmäßig. Abschaltbar unter Einstellungen ▸ Popover.
- **Mitteilungen pausieren (Rechtsklick):** für 1 Stunde, 4 Stunden oder bis morgen 8 Uhr; jede
  Mitteilung bietet außerdem „1 Stunde pausieren“. Budgets, teure Sitzungen, die Rückblicke und die
  Mitteilung über eine neue Version kommen nach der Pause, wenn sie dann noch gelten; alles andere, was in der Pause
  anfällt, wird verworfen. Die Test-Mitteilung kommt trotzdem. Das Popover zeigt die Pause unter dem
  Titel, die Einstellungen zeigen sie mit einem Knopf zum Fortsetzen.
- **Ruhezeiten:** Unter Einstellungen ▸ Mitteilungen ▸ Ruhezeiten kommen auf Wunsch jeden Tag zu einer
  festen Zeit keine Mitteilungen, standardmäßig von 22 bis 7 Uhr, minutengenau einstellbar und auch über
  Mitternacht. Wie in einer Pause kommen Budgets, teure Sitzungen und Rückblicke danach, wenn sie dann
  noch gelten; ein Wochenbudget, das um 23 Uhr überschritten wird, meldet sich also um 7 Uhr, ein
  Tagesrückblick um 22 Uhr kommt am nächsten Morgen als Rückblick auf den Vortag. Das Popover und das
  Rechtsklick-Menü zeigen „Ruhezeit bis 7:00“. Standardmäßig aus.
- **Menü (Rechtsklick):** Einstellungen …, Statistik …, Jetzt aktualisieren, Nach Updates suchen …,
  Einrichtung …, Mitteilungen pausieren (bei eingeschalteten Mitteilungen), Beenden.

## Einstellungen

| Tab | Inhalt |
|---|---|
| Allgemein | Bei der Anmeldung öffnen, Willkommensfenster, Tastenkürzel zum Öffnen (aus, ⌃⌥⌘C, ⌃⌥⌘U oder ⌃⌥⌘ Leertaste), Abrufintervall (1 bis 10 Min., Standard 5 Min.), Updates, gesammelte Daten löschen, vollständig entfernen |
| Menüleiste | Stil (Ring und Zahl, zwei Balken, nur Zahlen), Limit, Wert (übrig, genutzt, Kosten heute, Kosten der Sitzung, Reset in, Reset der Woche in, Arbeitszeit heute), Farben, Statuspunkt, Live-Vorschau |
| Popover | Abschnitte ein- und ausblenden |
| Mitteilungen | Warn- und kritische Schwelle (färben auch Ring und Balken), Wochenlimit, Meldung nach Sitzungs-Reset, Vorwarnung vor dem Sitzungs- und dem Wochenlimit, wartendes Claude Code, fertiges Claude Code (ab 30 Sek. bis 5 Min. Arbeit), Kontext fast voll, Claude-Status (Hinweis im Popover, Mitteilung bei neuer Störung), neue Version, Ruhezeiten |
| Claude Code | Statusanzeige einrichten oder entfernen, Limits in der Statuszeile von Claude Code, weitere Protokollordner (etwa ein zweites Profil mit `CLAUDE_CONFIG_DIR`), Token-Status (Einrichten geht auch direkt im Tab Menüleiste und im Popover) |
| Kosten | Tages- und Wochenbudget, Projektbudgets pro Monat, teure Sitzungen, Tagesrückblick (mit Uhrzeit), Wochen- und Monatsrückblick; wirken nur mit eingeschalteten Mitteilungen |
| Statistik (eigenes Fenster) | Monatspreis deines Abos für den Vergleich mit den API-Preisen, ausgeblendete Karten (Menü „Karten“), Zeitraum (7 oder 30 Tage) |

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
heute, die laufende Woche (bis zum Wochen-Reset), den laufenden Kalendermonat und die letzten 30 Tage;
der Tooltip des Monats vergleicht ihn mit dem Abo und rechnet ihn ab dem dritten Tag beim bisherigen
Tempo auf den ganzen Monat hoch, etwa „Hochgerechnet auf den Monat: etwa 1.900 $, das 19-Fache deines
Abos“; der von „Heute“ nennt die drei teuersten Projekte und die Arbeitszeit des Tages, der der
Woche ihre drei teuersten Projekte und den Vergleich mit der Vorwoche bis zu diesem Zeitpunkt, etwa
„Vorwoche bis zu diesem Zeitpunkt: 412,00 $ (+23 %)“. Der Tooltip einer Zeile
nennt Eingabe, Ausgabe, Cache-Schreiben und Cache-Lesen sowie die Kosten pro Modell. Darunter steht
das Tempo: was die letzte Stunde gekostet hat. Mit einem Tages- oder Wochenbudget (Einstellungen ▸
Kosten) zeigt je ein Balken, wie viel davon heute bzw. seit dem letzten Reset des Wochenlimits
verbraucht ist (wie die Mitteilung), ab 80 % orange und ab 100 % rot.

**Pro Sitzung:** Die Karte „Claude Code“ zeigt bei jeder laufenden Sitzung, was sie bisher gekostet
hätte, Subagenten eingeschlossen, und darunter, wie voll ihr Kontext ist: die Tokens der letzten
Anfrage ihrer Hauptunterhaltung im Verhältnis zum Kontextfenster des Modells (200.000 oder 1 Million
Tokens). Subagenten zählen dabei nicht mit, sie haben einen eigenen Kontext. Claude Code hält etwa
45.000 Tokens für Antwort und Puffer frei und komprimiert deshalb bei etwa 95 % von 1 Mio. und 77 % von
200.000 Tokens; 10 Punkte davor steht der Wert in Orange. Der Tooltip nennt Tokens, Kontext und
Modell. Sitzung und Protokolle gehören über die Sitzungs-ID zusammen, die der Hook des Statuspunkts
mitschreibt. Solange von einer Sitzung noch nichts gelesen ist, etwa kurz nach ihrem Start, steht sie
ohne diese Angaben da.

- **Quelle:** die Protokolle, die Claude Code ohnehin schreibt (`~/.claude/projects/**/*.jsonl`,
  auch Subagenten und Workflows). Die App liest nur die Zähler aus `message.usage` sowie Modell, Git-Branch und
  Zeit einer Antwort, nie Eingaben oder Inhalte, und speichert nichts davon auf der Festplatte. Claude
  Code legt jede Antwort mehrfach ab; sie zählt einmal (`message.id` und `requestId`).
- **Weitere Profile:** Startest du Claude Code auch mit einem eigenen Konfigurationsordner
  (`CLAUDE_CONFIG_DIR=~/.claude-work`), füge ihn unter Einstellungen ▸ Claude Code ▸ Weitere
  Protokollordner hinzu; die App liest dann auch seinen Unterordner `projects`, und Popover, Statistik,
  Mitteilungen, Kurzbefehle und „Protokoll im Finder zeigen“ nutzen alle Ordner zusammen. Dasselbe
  Projekt in zwei Profilen zählt als eines, eine Antwort in zwei Ordnern einmal.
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
  hinzugekommen ist. Ist der Token-Verbrauch unter Einstellungen ▸ Popover aus und zeigt die
  Menüleiste nicht „Kosten heute“, liest sie die Protokolle nur, wenn du das Statistikfenster
  öffnest; die Sitzungen stehen dann ohne Kosten und Kontext da.
- **In der Menüleiste:** „Kosten heute“ unter Einstellungen ▸ Menüleiste ▸ Wert zeigt den Betrag von
  heute (ab Mitternacht) neben dem Ring, kompakt in ganzen Dollar, unter 10 $ mit Cent. Er folgt dem
  Einlesen alle zwei Minuten und beginnt um Mitternacht bei 0 $; solange die Protokolle zum ersten
  Mal gelesen werden, steht dort „…“. „Kosten der Sitzung“ zeigt ebenso den Betrag seit Beginn der
  laufenden 5-Stunden-Sitzung, über dieselbe Spanne wie die Zeile „Sitzung“ im Popover; ohne laufende
  Sitzung steht dort der Anteil. „Reset der Woche in“ zählt bis zum Reset des Wochenlimits herunter,
  unter einem Tag als `5:03`, sonst kompakt in Tagen und Stunden (`3d 4h`).

### Verlauf und Vorhersage

Bei jedem erfolgreichen Abruf merkt sich die App den Stand von Sitzung und Woche, nur Prozente und
Reset-Zeiten, in ihren Einstellungen. Ein unveränderter Stand verlängert nur die laufende Pause; ältere
Werte dünnt sie aus (nach sechs Stunden einer pro zehn Minuten, nach einem Tag einer pro Stunde), nach
acht Tagen fallen sie weg. Eine Woche belegt so rund 12 KB (bei Abruf alle 5 Minuten). Zusätzliche
Anfragen kostet das nicht. Nach einem Kontowechsel beginnt der Verlauf neu, ebenso nach „Gesammelte
Daten löschen …“.

- **Vorhersage:** Aus den Werten des laufenden Fensters (Reset minus 5 Stunden bzw. 7 Tage) schätzt die
  App das Tempo mit einer Ausgleichsgeraden und rechnet vom aktuellen Stand aus, wann 100 % erreicht
  wären. Pausen zählen mit ihrer Dauer, Werte aus der Zeit vor einem Reset gar nicht. Gezeigt wird sie
  ab zwei Werten, die mindestens zehn Minuten auseinanderliegen, und nur, solange die Nutzung steigt.
  Fürs Wochenlimit braucht sie einen Tag mit Nacht: Werte über 24 Stunden, sonst zählt der Verbrauch
  vor dem ersten Wert als gleichmäßig verteilt seit dem Reset. Am ersten Tag einer Woche gibt es keine
  Vorhersage; ein arbeitsreicher Morgen sagt nichts über sieben Tage.
- **Mitteilung:** Unter **Einstellungen ▸ Mitteilungen ▸ Vorhersage** (standardmäßig aus) kommt etwa
  30 Minuten vor dem erwarteten Zeitpunkt „Sitzungslimit voraussichtlich um 16:40 erreicht“, höchstens
  einmal pro Sitzung und nur, wenn das vor dem Reset liegt. Die App prüft bei jedem neuen Stand, die
  Mitteilung kann also bis zu einem Abrufintervall später kommen. Fürs Wochenlimit gibt es dort einen
  eigenen Schalter: „Wochenlimit voraussichtlich morgen um 14:00 erreicht“ kommt bis zu einen Tag
  vorher, einmal pro Woche und ebenfalls nur, wenn das vor dem Reset liegt.
- **Diagramm:** Der Verlauf erscheint auch als Diagramm, die Sitzung der letzten 24 Stunden und die
  Woche der letzten 7 Tage, Resets als gestrichelte Linien. Zeiten ohne Abruf (Mac im Ruhezustand,
  App beendet) überbrückt das Diagramm mit einer geraden Linie; nur ein Reset unterbricht sie. Gibt es
  eine Vorhersage, setzt eine schräge gestrichelte Linie Sitzung und Woche fort: bis 100 % zum
  erwarteten Zeitpunkt oder bis zum Reset mit dem dann erwarteten Stand. Es steht im Statistikfenster.
- **Wochenlimit pro Tag:** Darunter zeigt ein Balken pro Tag, wie viel vom Wochenlimit jeder der letzten
  7 Tage verbraucht hat, nach Kalendertagen in Ortszeit. Nach einem Reset zählt die neue Woche ab 0; ein
  Rückgang ohne Reset, etwa nach einem Planwechsel, zählt nicht als Verbrauch. Aufgezeichnet wird nur,
  solange die App läuft: Ein Tag ohne Abruf zeigt einen Strich, und was in der Zeit verbraucht wurde,
  zählt zum nächsten Tag mit Abruf. Ist der Stand vor und nach solchen Tagen gleich, zeigen sie 0 %.

### Statistik

**Rechtsklick ▸ Statistik …** (oder **Fenster ▸ Statistik …**, solange ein Fenster der App offen ist)
öffnet ein Fenster mit den letzten 30 oder 7 Tagen, heute eingeschlossen. Es rechnet mit denselben
Protokollen, Preisen und Grenzen wie die Karte „Token-Verbrauch“ und lässt sich größer ziehen.

- **Zeitraum:** Der Umschalter „7 Tage | 30 Tage“ neben der Projektauswahl wählt, wie weit die Karten
  aus den Protokollen zurückreichen; Untertitel, Zusammenfassung, Bild, beide CSV-Exporte und der
  PDF-Bericht folgen ihm und nennen den Zeitraum, die Dateien auch im Namen. Monate, Wochen,
  Jahresübersicht, Verlauf der Limits, Wochenlimit pro Woche und Störungen behalten ihre eigenen
  Zeiträume; „Wert deines Abos“ vergleicht immer die letzten 30 Tage mit dem Monatspreis und sagt das
  bei „7 Tage“ dazu. Die Wahl bleibt über einen Neustart erhalten.
- **Projekt:** Das Menü rechts neben dem Titel („Alle Projekte“, dann die Projekte der 30 Tage, die
  teuersten zuerst) beschränkt das Fenster auf ein Projekt; ein Klick auf eine Zeile der Karte
  „Projekte“ wählt es ebenso. Kosten pro Tag, Arbeitszeit, Branches, Modelle, „Was wäre, wenn …“, Sitzungen,
  teuerste Antworten, Prompt-Cache und die Heatmap zeigen dann nur dessen Antworten. „Projekte“, „Wert deines Abos“ und die
  Karten aus den Tagessummen sind so lange ausgeblendet, denn Abo und Tagessummen lassen sich nicht nach
  Projekt aufteilen; der Verlauf der Limits bleibt. Zusammenfassung, beide CSV-Exporte und PDF-Bericht gelten
  dann für das Projekt. Antworten ohne Projektordner zählen nur unter „Alle Projekte“. Die Wahl bleibt,
  solange Claude Ring läuft, auch bei geschlossenem Fenster; ein Klick auf „Projektbudget überschritten“
  wählt dessen Projekt, ein Klick auf eine Mitteilung zu Tages- oder Wochenbudget, einen Rückblick oder
  eine beendete teure Sitzung zeigt wieder alle Projekte.
- **Karten:** Das Menü mit dem Listensymbol neben der Projektauswahl führt unter „Springen zu“ die
  Karten auf, die das Fenster gerade zeigt; eine Wahl scrollt zu der Karte. Unter „Anzeigen“ blendet ein
  Häkchen jede Karte aus oder ein, auch über einen Neustart hinweg, „Alle Karten zeigen“ holt alle zurück.
- **Kosten pro Tag:** gestapelte Balken nach Modell, darüber die Summe der 30 Tage, heute und die
  Tokens. Die vier teuersten Modelle haben eine eigene Farbe, die übrigen stehen grau unter „Andere“.
  Der Zeiger auf einem Tag zeigt dessen Modelle mit ihren Beträgen. Der Umschalter „Modell | Projekt | Art“
  teilt die Balken stattdessen nach Projekt auf, mit den vier teuersten Projekten in Farbe, oder nach Art
  der Tokens: Eingabe, Cache schreiben, Cache lesen und Ausgabe zu den Listenpreisen des Modells, obenauf
  grau die Aufpreise für Fast-Modus, US-Inferenz und Websuchen. Mit einem gewählten Projekt bietet er
  „Modell | Art“. Darunter
  steht, von wann die eingebauten Listenpreise sind, etwa „Listenpreise vom 30. November 2026“;
  „Preise ansehen“ öffnet die aktuelle Preisseite von Anthropic. „Eingebaute Preise“ zeigt die Preise,
  mit denen die App rechnet, als Tabelle: jedes Modell mit Eingabe, Ausgabe, Cache schreiben (5 Minuten
  und 1 Stunde) und Cache lesen in US-Dollar pro Million Tokens, bei Haiku 5.5 eine zweite Zeile für
  Prompts über 100.000 Tokens, dazu Fast-Modus, US-Inferenz, Websuchen und wie die App unbekannte
  Modelle schätzt.
- **Arbeitszeit:** wie lange Claude Code gearbeitet hat, in den 30 Tagen, heute und im Schnitt pro
  Arbeitstag, dazu die Kosten pro Arbeitsstunde zu API-Listenpreisen und ein Balken pro Tag. Gezählt
  werden die Abstände zwischen aufeinanderfolgenden Antworten derselben Sitzung, Subagenten
  eingeschlossen; ein Abstand über 5 Minuten ist eine Pause, gleichzeitige Sitzungen zählen jede für sich.
  Darunter zeigt der Tagesverlauf für den Tag unter dem Zeiger, sonst für heute, wann Claude Code an
  welchem Projekt gearbeitet hat: eine Zeile pro Projekt mit Balken von 0 bis 24 Uhr. „Nach Projekt“
  nennt die Arbeitszeit jedes Projekts in den 30 Tagen mit ihrem Anteil; die Projekte ergeben zusammen
  die Arbeitszeit der 30 Tage.
- **Wert deines Abos:** etwa „30 Tage zu API-Preisen: 1.840 $ – das 9-Fache deines Abos“. Den
  Monatspreis in US-Dollar trägst du im Fenster ein. Ohne Eintrag gilt der Listenpreis von Pro (20 $),
  Max 5x (100 $) oder Max 20x (200 $); bei anderen Plänen erscheint der Vergleich erst mit einem Preis.
- **Wochen:** Kosten und Tokens der letzten bis zu 8 Kalenderwochen aus denselben Tagessummen, etwa
  „KW 48 · 23.–29. Nov.“, dazu klein die Veränderung zur Vorwoche („+23 %“, „−12 %“; der Tooltip nennt
  ihren Betrag). Die laufende Woche vergleicht mit ebenso vielen Tagen der Vorwoche; ohne Kosten in der
  Vorwoche oder solange eine der Wochen nicht ganz erfasst ist, fehlt der Vergleich. Eine Woche beginnt
  mit dem ersten Wochentag aus den Systemeinstellungen.
- **Monate:** Kosten und Tokens der letzten bis zu 12 Monate, dazu klein die Veränderung zum Vormonat
  („+23 %“, „−12 %“; der Tooltip nennt seinen Betrag). Der laufende Monat vergleicht mit dem Vormonat bis
  zum selben Tag und zur selben Uhrzeit; ohne Kosten im Vormonat oder solange einer der Monate nicht ganz
  erfasst ist, fehlt der Vergleich. Dafür sammelt Claude Ring die Summen
  jedes Tages dauerhaft in `~/Library/Application Support/ClaudeRing/daily-costs.json`, unabhängig
  davon, dass Claude Code seine Protokolle nach einiger Zeit löscht. Ein Tag behält seinen höchsten
  Wert; der laufende Monat heißt „bisher“ und zeigt ab seinem dritten Tag, was der ganze Monat beim
  bisherigen Tempo kosten würde („Hochgerechnet: etwa 1.900 $“), sofern alle seine Tage erfasst sind;
  ein erst teilweise erfasster Monat heißt „unvollständig“. „Monate als
  CSV exportieren …“ sichert alle erfassten Monate mit Kosten, Tokens und ob der Monat abgeschlossen
  und vollständig erfasst ist.
- **Jahresübersicht:** die letzten 53 Wochen aus denselben Tagessummen als Kalender, eine Spalte pro
  Woche und eine Zeile pro Wochentag. Je kräftiger ein Tag, desto mehr hat er gekostet; die vier Stufen
  teilen die Tage mit Claude Code in Viertel, sodass ein einzelner teurer Tag die übrigen nicht verblassen
  lässt. Tage ohne Claude Code sind hellgrau, nicht erfasste nur umrandet. Darüber stehen die Tage mit
  Claude Code, die längste und die aktuelle Serie aufeinanderfolgender Tage mit Kosten, der teuerste
  Tag und die Gesamtkosten aller erfassten Tage, etwa „9.876 $ · Insgesamt seit 2. Feb.“; ein nicht
  erfasster Tag beendet eine Serie. Der Zeiger auf einem Tag zeigt Datum und Kosten.
- **Projekte und Modelle:** Kosten, Tokens und Anteil, die teuersten zuerst. Ein Projekt heißt nach dem
  Ordner, in dem Claude Code gestartet wurde (der kürzeste Arbeitsordner in seinen Protokollen); der
  Tooltip nennt den Pfad und die Tokens nach Art, bei einem Projekt mit Budget auch den Stand des Monats.
- **Branches:** was Claude Code auf jedem Git-Branch gekostet hat, mit Tokens und Anteil, die
  teuersten zuerst; die sechs teuersten einzeln, die übrigen in einer Zeile. Jede Antwort zählt für den
  Branch, den Claude Code mit ihr ins Protokoll schreibt (`gitBranch`), eine Sitzung mit Branch-Wechsel
  also anteilig bei jedem. Unter „Alle Projekte“ steht das Projekt davor, etwa „claude-ring · main“; ist
  ein Projekt gewählt, stehen nur dessen Branches da. Antworten ohne Branch (außerhalb eines
  Git-Repositorys, bei losgelöstem HEAD und aus älteren Versionen von Claude Code) stehen zuletzt unter
  „Ohne Branch“.
- **Was wäre, wenn …:** was dieselben Tokens gekostet hätten, wenn jede Antwort Fable 5.2, Opus 5.5,
  Sonnet 5.5 oder Haiku 5.5 genutzt hätte, mit der Differenz zum tatsächlichen Betrag, etwa
  „−463,22 $“. Gerechnet wird zu den Listenpreisen des Modells, ohne die Aufpreise für Fast-Modus und
  US-Inferenz. Die Karte vergleicht Preise, keine Ergebnisse: Ein anderes Modell hätte anders geantwortet.
- **Prompt-Cache:** welcher Anteil der Prompt-Tokens aus dem Cache kam und was das gespart hat, also
  die gelesenen Tokens zum normalen Eingabepreis des Modells abzüglich ihres Cache-Preises. Darunter
  steht, was das Schreiben in den Cache mehr gekostet hat, und die Bilanz aus beidem.
- **Sitzungen:** wie viele es in den 30 Tagen gab, was eine im Schnitt gekostet hat, welcher Anteil
  der Kosten auf Subagenten fiel, und die fünf teuersten mit Projekt, Zeitraum, Modell, Tokens und
  Kosten. Subagenten zählen zu der Sitzung, die sie gestartet hat. Ein Klick auf eine Sitzung, oder
  „Verlauf zeigen“ im Kontextmenü, zeigt ihren Verlauf: einen Balken pro Antwort für ihre Kosten, die
  der Subagenten in einer zweiten Farbe, darunter den Kontext der Hauptunterhaltung als Linie, mit der
  Marke „komprimiert“, wo er von einer Antwort zur nächsten auf weniger als die Hälfte fiel, dazu
  Antworten, Dauer, Kosten, teuerste Antwort und größten Kontext. Ein Rechtsklick zeigt das Protokoll
  einer Sitzung im Finder (`~/.claude/projects/<Projekt>/<Sitzungs-ID>.jsonl`), ohne es zu öffnen.
- **Teuerste Antworten:** wie viele Antworten es in den 30 Tagen gab und was eine im Schnitt gekostet
  hat, darunter die fünf teuersten einzelnen Antworten mit Zeitpunkt, Projekt, Modell, Tokens und
  Kosten; geschätzte Preise sind markiert. Der Tooltip teilt eine Antwort in Eingabe, Cache-Lesen,
  Cache-Schreiben und Ausgabe auf, jeweils mit Tokens und Kosten zu Listenpreisen, dazu Aufpreise wie
  für den Fast-Modus. Ein Satz erklärt, warum Antworten teuer werden: Jede liest die ganze bisherige
  Unterhaltung noch einmal, meist aus dem Cache, bis „/compact“ oder eine neue Sitzung den Preis
  zurücksetzt. Ein Rechtsklick zeigt das Protokoll der Sitzung im Finder.
- **Wann Claude Code arbeitet:** eine Heatmap der Kosten nach Wochentag und Stunde in Ortszeit; je
  kräftiger die Zelle, desto mehr.
- **Verlauf der Limits:** das Diagramm aus dem Abschnitt „Verlauf und Vorhersage“ mit dem Wochenlimit
  pro Tag und darunter, wie oft
  das Sitzungslimit in den letzten 7 Tagen aufgebraucht war. „Verlauf als CSV exportieren …“ sichert
  jeden Abruf mit Sitzung, Woche und ihren Resets, in Ortszeit nach ISO 8601.
- **Wochenlimit pro Woche:** ein Balken pro Woche für die letzten bis zu 12 Wochen: wie viel vom
  Wochenlimit die Woche bis zu ihrem Reset genutzt hat, gefärbt wie der Wochenbalken im Popover; die
  laufende Woche heißt „bisher“. Dafür merkt sich Claude Ring bei jedem Reset den Höchststand der Woche
  und den Plan, ein Jahr lang in `~/Library/Application Support/ClaudeRing/weekly-peaks.json`. Ab 4
  abgeschlossenen Wochen im aktuellen Plan schätzt ein Hinweis grob, ob ein kleinerer Plan gereicht
  hätte (etwa „Max 5x hätte in diesen Wochen wohl gereicht: höchstens 18 % deines Wochenlimits“) oder
  ein größerer mehr Spielraum gäbe, mit Wochenlimits etwa im Verhältnis Pro 1, Max 5x 5 und Max 20x 20.
  Sitzungslimits zählen nicht mit, und die tatsächlichen Limits von Anthropic können abweichen. Wochen
  mit einem Planwechsel zählen nicht für den Hinweis. „≥“ vor einem Wert heißt, dass Claude Ring die
  letzten Stunden vor dem Reset nicht gesehen hat; einen kleineren Plan schlägt der Hinweis nur vor, wenn
  jede der Wochen bis zu ihrem Ende gesehen wurde.
- **Störungen bei Claude:** die Vorfälle, die status.claude.com in den letzten 30 Tagen gemeldet hat,
  die neuesten zuerst, mit Name, Auswirkung (Symbol und Farbe wie beim Hinweis im Popover), Beginn und
  Ende oder „läuft noch“, Dauer und den betroffenen Teilen wie claude.ai oder Claude Code; darüber die
  Zahl, die Dauer insgesamt (gleichzeitige Störungen einmal, nur die Zeit in den 30 Tagen) und die
  längste. Ein Klick öffnet eine Störung auf der Statusseite. Abgefragt wird
  `https://status.claude.com/api/v2/incidents.json`, ohne Daten über dich und nur, solange das Fenster
  offen ist; mit „Störungen bei Claude anzeigen“ ausgeschaltet fehlt die Karte.
- **Zusammenfassung kopieren und teilen:** „Zusammenfassung kopieren“ legt die wichtigsten Zahlen als
  Text in die Zwischenablage: Kosten und Tokens der 30 Tage, das teuerste Projekt und Modell mit ihrem
  Anteil, was der Prompt-Cache gespart hat, und den Plan. Das Menü daneben teilt diesen Text oder ein
  Bild, etwa per Nachrichten oder AirDrop, oder kopiert das Bild. Das Bild (1200 × 630 Punkt, als PNG)
  zeigt die Kosten der 30 Tage groß, einen Balken pro Tag, Tokens, Arbeitszeit sowie das teuerste
  Modell und Projekt mit ihrem Anteil; es ist immer hell. Ist ein Projekt gewählt, gilt alles für das
  Projekt.
- **Als CSV exportieren …:** eine Zeile pro Tag und Modell mit Datum (ISO 8601), Modell, Eingabe,
  Ausgabe, Cache-Schreiben, Cache-Lesen und Kosten in US-Dollar, mit Punkt als Dezimalzeichen.
- **Arbeitszeit als CSV exportieren …:** eine Zeile pro Tag und Projekt mit Datum (ISO 8601), Projekt,
  Arbeitszeit in Stunden mit zwei Nachkommastellen und den Kosten des Projekts an dem Tag zu
  API-Listenpreisen, etwa um einem Kunden die Zeit in Rechnung zu stellen.
- **Bericht als PDF sichern …:** ein Bericht der 30 Tage auf A4-Seiten, etwa für eine Spesenabrechnung
  oder um die Kosten einem Kunden in Rechnung zu stellen: Zeitraum, Projekt, Erstellungsdatum und Plan,
  Kosten zu API-Listenpreisen, Tokens, Arbeitszeit, Antworten und Sitzungen, die Kosten pro Tag nach
  Modell, Tabellen pro Modell und Projekt mit Summe, die teuersten Branches und Sitzungen. Ein Hinweis
  sagt, dass die Beträge API-Listenpreise sind und nicht, was ein Abo kostet. Der Bericht ist immer
  hell, sein Text bleibt durchsuchbar; ist ein Projekt gewählt, gilt er nur für dieses.

Ist die Karte im Popover ausgeblendet, liest die App die Protokolle nur beim Öffnen des Fensters und
wenn es wieder nach vorn kommt.

### Claude-Status

Alle 10 Minuten, solange der Bildschirm an und entsperrt ist, und beim Öffnen des Popovers (höchstens
einmal pro Minute) fragt die App die öffentliche Statusseite von Anthropic ab:

```
GET https://status.claude.com/api/v2/summary.json
```

Ohne Anmeldung und ohne Daten über dich, ohne Cache und Cookies. Meldet die Seite eine Störung oder
einen offenen Vorfall, zeigt das Popover einen ruhigen Hinweis, etwa „Claude: teilweise Störung“ mit
dem Namen des neuesten Vorfalls (auf Englisch, wie Anthropic ihn schreibt), seinem Stand und „Status
öffnen“. „Ausblenden“ legt den Hinweis weg, bis ein neuer Vorfall dazukommt oder es schlimmer wird;
so stört ein langer Vorfall bei einem anderen Produkt nicht dauerhaft. Ist die Seite nicht erreichbar,
zeigt die App nichts an und meldet nichts; eine Antwort, die älter als 30 Minuten ist, verschwindet.
Unter Mitteilungen ▸ Claude-Status gibt es auf Wunsch eine Mitteilung pro neuem Vorfall (nicht für die,
die beim Start schon laufen) und eine, sobald ein Vorfall behoben oder eine Wartung beendet ist; sie
ersetzt die frühere in der Mitteilungszentrale. Dort lässt sich die Abfrage auch ganz abschalten.

## Tastenkürzel und Kurzbefehle

**Tastenkürzel zum Öffnen** (Einstellungen ▸ Allgemein, standardmäßig aus): Eine der Kombinationen ⌃⌥⌘C,
⌃⌥⌘U oder ⌃⌥⌘ Leertaste öffnet und schließt das Popover, auch wenn eine andere App vorn ist. Zur Auswahl
stehen nur Kombinationen, die macOS und verbreitete Apps freilassen; ⌃⌥ mit einem Buchstaben nutzen
Fenstermanager wie Rectangle, ⌃⌥ Leertaste wechselt die Eingabequelle. Die App meldet das Kürzel über
Carbons `RegisterEventHotKey` an: macOS reicht ihr nur diese eine Kombination weiter, keine anderen
Tastendrücke, deshalb braucht es keine Freigabe unter Bedienungshilfen. Solange das Popover offen ist,
bemerkt die App Mausklicks in anderen Apps, um es bei einem Klick daneben zu schließen, aber keine
Tastendrücke; auch dafür braucht es keine Freigabe. Solange das Kürzel aktiv ist, erhalten andere Apps
die Kombination nicht. Hat eine andere App sie schon belegt oder nutzt macOS sie selbst, steht das unter
dem Schalter; beim nächsten Öffnen der Einstellungen versucht es die App erneut.

**Kurzbefehle:** Sieben Aktionen für die App Kurzbefehle, Spotlight und Siri, mit Sätzen auf Deutsch und
Englisch (etwa „Claude Ring Nutzung abfragen“, „Claude Ring Kosten heute“, „Claude Ring Arbeitszeit“
oder „Claude Ring Status abfragen“):

- **Claude-Nutzung abfragen** antwortet mit einem kurzen Text, etwa „Sitzung: 87 % übrig. Reset in
  2 Stunden und 14 Minuten. Woche: 36 % übrig. …“ (genutzt statt übrig, wenn die Menüleiste
  „Genutzt“ zeigt), und liefert die Werte einzeln: Sitzung und Woche genutzt und übrig in Prozent,
  beide Reset-Zeiten und den Stand.
- **API-Kosten von Claude Code** für heute, 7 Tage, diesen Monat oder 30 Tage liefert den Betrag in
  US-Dollar, die Tokens und einen Satz dazu. Unter den weiteren Optionen lässt sich die Aktion auf eines
  der Projekte der letzten 30 Tage beschränken; der Satz nennt dann das Projekt.
- **Arbeitszeit von Claude Code** für heute, 7 Tage, diesen Monat oder 30 Tage antwortet etwa „Claude
  Code hat heute 3 Std., 12 Min. gearbeitet.“, gemessen wie in der Statistik, und liefert Minuten und
  Stunden einzeln.
- **Tagesrückblick von Claude Code** antwortet zu jeder Tageszeit mit dem Text des Tagesrückblicks:
  Kosten zu API-Preisen, Tokens, Arbeitszeit und, soweit der Verlauf es kennt, der Anteil am
  Wochenlimit; hat Claude Code heute nichts getan, sagt sie das.
- **Claude-Status abfragen** antwortet wie der Hinweis im Popover, etwa „Bei Claude läuft alles
  normal“ oder mit der Störung und dem neuesten Vorfall, und liefert Zustand, Überschrift, Vorfälle
  und Stand einzeln. Ist die letzte Antwort der Statusseite älter als eine Minute, fragt die Aktion sie
  neu ab.
- **Statistik von Claude Ring öffnen** öffnet das Statistikfenster.
- **Mitteilungen von Claude Ring pausieren** für 1 Stunde, 4 Stunden, bis morgen früh, oder setzt sie
  fort; halten danach noch die Ruhezeiten die Mitteilungen zurück, sagt die Antwort das.

Sie laufen in der App selbst und antworten mit den Daten, die sie gerade hat: ohne zusätzliche Anfrage
bei Anthropic (bis auf die öffentliche Statusseite), und Kosten, Arbeitszeit und Tagesrückblick nur,
wenn die App den Token-Verbrauch ohnehin liest. Läuft Claude Ring nicht, startet macOS die App dafür.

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

Im Popover holt ein Klick auf eine Sitzung die App nach vorn, in der sie läuft, also ihr Terminal oder
ihren Editor, und schließt das Popover; der Tooltip nennt die App. In iTerm2 und Terminal kommen wie beim
Klick auf eine Mitteilung auch Fenster und Tab der Sitzung nach vorn, mit derselben Frage von macOS beim
ersten Mal. Wie bei der Mitteilung prüft Claude Ring vorher, ob die Prozess-ID noch zur Sitzung gehört,
denn macOS vergibt sie neu. Hintergrundsitzungen laufen in keiner solchen App, ihre Zeile lässt sich
nicht anklicken.

Sitzungen in tmux laufen unter dem tmux-Server statt im Terminal. Für sie fragt Claude Ring den Server
der Sitzung über dessen Socket, nie den Standard-Server, welches Terminal die Sitzung gerade zeigt.
Dieses kommt nach vorn, in iTerm2 und Terminal mit Fenster und Tab, und tmux schaltet dort auf Fenster
und Pane der Sitzung um. Zeigen mehrere Terminals die Sitzung, gewinnt das zuletzt benutzte; zeigt keins
sie, etwa nach `tmux detach`, lässt sich ihre Zeile nicht anklicken. Dass eine Sitzung in tmux läuft,
erkennt Claude Ring an den Variablen `TMUX` und `TMUX_PANE`, die tmux dem Prozess mitgibt. Claude Ring
fragt einen Server nur über einen Socket, der dir gehört und in einem Ordner liegt, in den sonst niemand
schreiben darf, und nur, solange der Prozess dahinter dein tmux ist. Es startet das `tmux`, mit dem der
Server läuft, sonst das aus `/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin` oder `/opt/local/bin`, und
das nur, wenn Programm und Ordner root oder dir gehören und niemand sonst sie ändern darf.

Sitzungen in Orca laufen in Orcas Hintergrundprozess „Orca Agents“ statt in der App. Solange Orca läuft,
holt ein Klick auf ihre Zeile Orca nach vorn; der Tooltip sagt „In Orca zeigen“. Für eine Sitzung in
einem Terminal von Orca schaltet Orca auf dessen Tab um (`orca terminal switch`); nach einem Neustart von
Orca, der neue Handles vergibt, findet Claude Ring den Tab über seinen Pane in `orca terminal list`.
Einen Chat kann Orcas CLI nicht selbst zeigen, also öffnet Orca den Worktree, in dem er läuft (`orca
agent show`, `orca worktree activate`). Läuft tmux in einem Terminal von Orca, schaltet Orca auf dieses
Terminal und tmux auf die Sitzung um. Läuft Orca nicht, lässt sich die Zeile nicht anklicken. Claude Ring
zählt eine Sitzung nur dann zu Orca, wenn Orcas Hintergrundprozess vor jeder anderen App unter ihren
Elternprozessen liegt, und liest erst dann `ORCA_TERMINAL_HANDLE`, `ORCA_PANE_KEY` und
`ORCA_AGENT_SESSION_ID`; ein Editor, den du aus einem Terminal von Orca startest, erbt diese Variablen,
zählt aber als eigene App. Außer diesen drei und den beiden von tmux wertet Claude Ring keine
Umgebungsvariablen aus; Tokens und Kopplungscodes, die Orca seinen Agenten mitgibt, liest es nie. Es
startet nur die `orca`-CLI aus dem Bundle des laufenden Orca, und nur, wenn Skript und Ordner bis zum
Bundle root oder dir gehören und niemand sonst sie ändern darf, mit einer Umgebung ohne Orcas Variablen.

**Fertig-Mitteilung:** Geht eine Sitzung vom Arbeiten zurück auf frei, nachdem sie mindestens die
eingestellte Zeit gearbeitet hat (Standard 1 Minute), kommt „Claude Code ist fertig“ mit Projektordner
und Arbeitszeit; liest die App den Token-Verbrauch, nennt sie auch, was die Antwort samt Subagenten zu
API-Preisen gekostet hat. Gezählt wird die ganze Antwort ohne die Zeit, in der Claude Code auf dich gewartet
hat; endet sie mit einer Frage, bleibt es bei der Warte-Mitteilung. Hat das Nutzungslimit oder ein
API-Fehler die Antwort beendet, heißt die Mitteilung „Claude Code hat das Nutzungslimit erreicht“
oder „Claude Code wurde unterbrochen“. Keine Mitteilung kommt nach einem Abbruch mit Esc (Claude Code
meldet ihn erst eine Minute später als frei), für Hintergrundsitzungen und für Arbeit, die schon vor
dem Start der App lief. Sie kommt 5 Sekunden nach dem Ende, damit eine Antwort, die gleich weitergeht
(etwa wegen eines Stop-Hooks), keine auslöst, und verschwindet, sobald die Sitzung weiterarbeitet oder
endet.

**Klick auf eine Mitteilung:** Bei „Claude Code wartet auf dich“, „Claude Code ist fertig“, „Kontext fast
voll“ und einer teuren Sitzung, die noch läuft, holt ein Klick das Terminal oder den Editor der Sitzung
nach vorn, auch wenn sie inzwischen geendet hat und ihr Tab noch offen ist; Claude Ring selbst bleibt im
Hintergrund. In iTerm2 und Terminal kommen auch Fenster und Tab der Sitzung nach vorn. Bei einer Sitzung
in tmux ist es das Terminal, das sie zeigt, und tmux schaltet auf ihr Fenster und ihren Pane um; ist der
Pane inzwischen zu, kommt der Tab des Terminals nach vorn, das ihn zeigte, als die Mitteilung kam. Zeigt
kein Terminal die Sitzung, öffnet der Klick das Popover. Dafür fragt macOS beim ersten Klick, ob Claude
Ring iTerm2 bzw. Terminal steuern darf (später unter Systemeinstellungen ▸ Datenschutz & Sicherheit ▸
Automation); Claude Ring wählt dort nur Fenster und Tab aus. Weil die App nur ad-hoc signiert ist,
erkennt macOS eine neue Version nicht als dieselbe App und fragt nach jedem Update erneut. Ohne Erlaubnis
kommt nur die App nach vorn. Bei einer Sitzung in Orca kommt Orca nach vorn und zeigt ihren Terminal-Tab,
bei einem Chat seinen Worktree, auch wenn die Sitzung inzwischen geendet hat und der Tab noch offen ist;
dafür fragt macOS nichts. Mitteilungen zu Limits, Resets und Vorhersagen öffnen nichts, der Fokus bleibt
bei der App, die vorher vorn war; eine Störungsmeldung öffnet die Statusseite im Browser.

Grenzen: Für das Genehmigen einer Berechtigung gibt es kein Ereignis. Deshalb wird der Punkt erst
gelb, wenn Claude Code die Berechtigung nach 6 Sekunden als unbeantwortet meldet, und bleibt nach
einer späteren Genehmigung gelb, bis das Werkzeug fertig ist. Nach einem Abbruch mit Esc wird er erst
nach etwa einer Minute wieder grün.

## Statuszeile von Claude Code

**Einstellungen ▸ Claude Code ▸ Limits in der Statuszeile zeigen** setzt Claude Rings Zeile unter die
Eingabe von Claude Code, etwa `Sitzung 58 % (Reset in 1:23) · Woche 39 % · heute 12,40 $`. Sie zeigt
Sitzung und Woche übrig oder genutzt wie in der Menüleiste, den Reset der Sitzung, solange die Zeile
höchstens 60 Zeichen lang bleibt, und die Kosten von heute, wenn die App den Token-Verbrauch ohnehin
liest. Sind die Nutzungsdaten veraltet, steht wie in der Menüleiste ein „!“ dahinter.

Eingeschaltet legt die App `~/Library/Application Support/ClaudeRing/claude-ring-statusline.sh` an und
schreibt die Zeile atomar nach `…/ClaudeRing/statusline.txt`: sobald sich Nutzung, Kosten oder die
Einstellung „Übrig/Genutzt“ ändern, jede Minute, solange der Reset darin steht, sonst alle fünf
Minuten, und gar nicht, solange der Schalter aus ist. Steht in `~/.claude/settings.json` noch keine
Statuszeile, trägt die App das Skript dort als `statusLine` ein. Das geschieht mit `refreshInterval`
60, damit der Reset auch im Leerlauf weiterzählt, und mit derselben einen Sicherung und denselben
Regeln wie bei den Hooks: Reihenfolge und Format der Datei bleiben (Einrückung, Zeilenenden, auch eine
einzeilige Datei), ungültiges JSON fasst die App nicht an. Das Skript braucht nur `/bin/sh`, `stat` und
`date` und liest nichts außer dieser Datei, auch nicht die Sitzungsdaten, die Claude Code übergibt. Es
gibt ihre erste Zeile aus, solange sie in den letzten zehn Minuten geschrieben wurde, und endet immer
erfolgreich. Läuft Claude Ring nicht, bleibt die Zeile leer.

**Eigene Statuszeile:** Steht in `~/.claude/settings.json` schon eine Statuszeile, ändert Claude Ring
sie nicht, auch dann nicht, wenn ihr Befehl das Skript der App schon aufruft, und zeigt „Eigene
Statuszeile vorhanden“. „Befehl kopieren“ kopiert zwei Zeilen für ein sh-, bash- oder zsh-Skript. Am
Ende des eigenen Skripts eingefügt, steht Claude Rings Zeile unter dessen Ausgabe:

```sh
claude_ring="$HOME/Library/Application Support/ClaudeRing/claude-ring-statusline.sh"
if [ -x "$claude_ring" ]; then printf '\n'; "$claude_ring"; fi
```

Der Zeilenumbruch davor trennt Claude Rings Zeile auch von einer letzten Zeile ohne Zeilenende, etwa
nach `printf '%s'`; die Leerzeile, die er nach `echo` ergibt, lässt Claude Code weg. Ist die App
entfernt, geben die beiden Zeilen nichts aus.

Ausschalten nimmt nur den eigenen Eintrag heraus, dazu Skript und Zeile; „Vollständig entfernen“ ebenso.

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

## Gesammelte Daten löschen

**Einstellungen ▸ Allgemein ▸ Gesammelte Daten löschen …** löscht nach einer Rückfrage, was Claude Ring
mit der Zeit sammelt: den Verlauf der Limits (für Vorhersage, Diagramm und Wochenrückblick) und die
Tagessummen für Wochen und Monate in `~/Library/Application Support/ClaudeRing/daily-costs.json`.
Gesammelt wird danach ab dem nächsten Tag, nicht noch einmal aus den Protokollen der letzten 30 Tage.
Einstellungen, Hooks, die Anmeldung und die Protokolle von Claude Code bleiben unverändert.

## Vollständig entfernen

**Einstellungen ▸ Allgemein ▸ Claude Ring vollständig entfernen** nimmt nach einer Rückfrage alles
wieder heraus, was die App angelegt hat, und beendet sie:

- die Hook-Einträge und die Statuszeile der App in `~/.claude/settings.json` (alles andere darin bleibt
  unverändert)
- `~/Library/Application Support/ClaudeRing` (Hook- und Statuszeilen-Skript, Sitzungsdaten, Sicherung)
- die Einstellungen samt Nutzungsverlauf (`~/Library/Preferences/eu.siekmann.ClaudeRing.plist`)
- das Anmeldeobjekt, zugestellte Mitteilungen
- Caches, HTTP-Speicher und gespeicherte Fensterzustände
- Reste eines abgebrochenen Updates (ein noch eingehängtes Disk-Image wird vorher ausgeworfen)
- die App selbst, wenn sie in „Programme“ liegt (in den Papierkorb)

Lassen sich Hooks und Statuszeile nicht entfernen, etwa weil `settings.json` gerade kein gültiges JSON
ist, löscht die App gar nichts und meldet den Grund. Claude Code und seine Anmeldung im Schlüsselbund bleiben in
jedem Fall unberührt.

Nicht entfernbar, weil macOS selbst sie verwaltet: der Eintrag unter Systemeinstellungen ▸ Mitteilungen,
die Erlaubnis unter Datenschutz & Sicherheit ▸ Automation und Einträge im System-Log (die verfallen von
selbst).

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
- Der Claude-Status ist eine kleine Anfrage (rund 8 KB) alle 10 Minuten, nur bei eingeschaltetem
  Bildschirm, und beim Öffnen des Popovers höchstens eine pro Minute.
- Die Menüleiste wird nur neu gezeichnet, wenn sich etwas Sichtbares ändert; mit „Reset in“ höchstens
  einmal pro Minute, mit „Kosten heute“ zusätzlich um Mitternacht.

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
Popover, Einstellungen, Willkommens- und Statistikfenster als PNG, jeweils hell und dunkel. `TEST_RUNNER_UPDATE_E2E=1` lädt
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
├── App/            Einstieg (AppKit), Status-Item, Popover, Einstellungs-, Willkommens-, Statistik- und Was-ist-neu-Fenster, Hauptmenü, Login-Item, globales Tastenkürzel
├── Model/          API-Modelle, Snapshot, Einstellungen
├── Usage/          Token (CredentialProvider), API-Client, Abrufplanung, Ruhezustand/Sperre, Verlauf und Vorhersage
├── ClaudeCode/     Hook- und Statuszeilen-Skript, settings.json-Editor, Installer, Sitzungen und ihre Zustände, Token-Verbrauch und seine Auswertung
├── Intents/        Aktionen für Kurzbefehle, Spotlight und Siri
├── Notifications/  Schwellen-Logik und Mitteilungen
├── Status/         Statusseite von Anthropic (Abfrage und Stand für das Popover)
├── Update/         Release-Abfrage bei GitHub, Download, Prüfung und Austausch der App, CHANGELOG-Leser
├── Views/          Menüleisten-Renderer, Popover, Einstellungs-Tabs, Statistik
└── AppIcon.icon    App-Icon im Icon-Composer-Format (Liquid Glass)
ClaudeRingTests/            Swift-Testing-Tests und Snapshot-Tests
scripts/                    install.sh, make-dmg.sh und die Gestaltung des DMG
.github/workflows/          Tests und Releases auf GitHub
```
