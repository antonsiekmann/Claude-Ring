# Änderungen

Ein Abschnitt pro Version, die neueste oben. Beim Release übernimmt GitHub Actions den Abschnitt der
getaggten Version als Text der Release-Seite; „Was ist neu?“ in der App führt dorthin. Ohne Abschnitt
für die Version bricht der Release-Job ab. Die App trägt diese Datei mit und zeigt die Abschnitte nach
einem Update in einem Fenster; sie versteht `###`-Gruppen, `-`-Punkte und Markdown innerhalb der Zeile.
Die Überschrift enthält nur die Version (`## 1.2.5`), ohne Datum oder Zusatz; sonst bricht der
Release-Job ab.

## 1.2.6

### Popover

- Vorhersage: wann Sitzung und Woche beim bisherigen Tempo aufgebraucht wären, oder dass sie bis zum
  Reset reichen.
- Tempo-Marke an Ring und Wochenbalken: wie viel bei gleichmäßigem Verbrauch noch übrig wäre.
- Die Claude-Code-Sitzungen zeigen ihre Kosten und wie voll ihr Kontext ist; ein Klick holt ihr
  Terminal oder ihren Editor nach vorn.
- Der Token-Verbrauch zeigt die Kosten der letzten Stunde und, falls eingestellt, das Tagesbudget.
- Ein ruhiger Hinweis, wenn status.claude.com eine Störung meldet.
- Ein Knopf für die Statistik in der Fußleiste; ⌘R aktualisiert, ⌘, öffnet die Einstellungen.

### Statistik

- Ein neues Fenster mit den letzten 30 Tagen von Claude Code zu API-Listenpreisen: Kosten pro Tag nach
  Modell, Projekte, Modelle, die teuersten Sitzungen, der Prompt-Cache und wann Claude Code arbeitet.
- Der Wert im Vergleich zum Abo („das 9-Fache deines Abos“) und der Verlauf der Limits mit den
  aufgebrauchten Sitzungen.
- Export als CSV, für die Tokens und für den Verlauf der Limits, und eine Zusammenfassung zum Kopieren.

### Mitteilungen

- „Claude Code ist fertig“ mit Projekt, Arbeitszeit und den Kosten der Antwort; nicht, solange ihr
  Terminal vorn ist. Bei eingeschalteten Mitteilungen standardmäßig an.
- „Kontext fast voll“, wenn eine Sitzung 90 % ihres Kontextfensters belegt.
- Auf Wunsch: Vorwarnung vor dem Sitzungs- und dem Wochenlimit, ein Tagesbudget, ein Wochenrückblick
  sowie Störungen bei Claude und ihr Ende.
- Rechtsklick ▸ Mitteilungen pausieren: für 1 Stunde, 4 Stunden oder bis morgen früh.

### Menüleiste und System

- Neben dem Ring kann die Menüleiste „Kosten heute“ oder „Reset in“ zeigen (Einstellungen ▸
  Menüleiste ▸ Wert).
- Ein Tastenkürzel öffnet und schließt das Popover aus jeder App heraus (Einstellungen ▸ Allgemein).
- Kurzbefehle für Spotlight, Siri und die App Kurzbefehle: Nutzung abfragen, API-Kosten, Statistik
  öffnen, Mitteilungen pausieren.

### Geändert

- Ein 403 von einem VPN, Proxy oder einer Firewall heißt jetzt „Die Abfrage wurde abgewiesen“ statt
  „Anthropic drosselt die Abfragen“.
- „Wert“ unter Einstellungen ▸ Menüleiste ist ein Aufklappmenü wie Stil und Limit.
- Einstellungen und Popover passen auf kleine Bildschirme; was nicht passt, scrollt.

### Behoben

- „Bei der Anmeldung öffnen“ bleibt nach einem Update eingeschaltet. Wer von 1.2.5 oder älter kommt,
  wird einmal im Popover gefragt, weil diese Versionen sich die Einstellung noch nicht merken.
- Ein Kontowechsel in Claude Code fällt auch auf, wenn Claude Ring dabei nicht lief; dann verschwinden
  die Werte und der Verlauf des alten Kontos.

## 1.2.5`), ohne Datum oder Zusatz; sonst bricht der
Release-Job ab.

## 1.2.6

### Neu

- Vorhersage im Popover: Unter dem Sitzungsring steht, wann das Limit beim bisherigen Tempo
  voraussichtlich erreicht ist („Limit voraussichtlich um 16:40“) oder dass es bis zum Reset reicht;
  die Wochenkarte zeigt dasselbe für die Woche. Auf Wunsch kommt etwa 30 Minuten vorher eine
  Mitteilung (Einstellungen ▸ Mitteilungen ▸ Vorhersage, standardmäßig aus).
- Statistik: ein eigenes Fenster (Rechtsklick ▸ Statistik …) mit den letzten 30 Tagen von Claude Code:
  Kosten pro Tag zu API-Listenpreisen als Balken nach Modell, Projekte und Modelle mit ihrem Anteil,
  was der Prompt-Cache gespart hat, der Verlauf von Sitzungs- und Wochenlimit und der Wert im
  Vergleich zu deinem Abo („das 9-Fache deines Abos“). „Als CSV exportieren …“ sichert eine Zeile pro
  Tag und Modell.
- Die Claude-Code-Sitzungen im Popover zeigen, was jede bisher gekostet hätte, Subagenten
  eingeschlossen, und wie voll ihr Kontext ist; ab 80 % in Orange, dann komprimiert Claude Code bald.
  Ein Klick auf eine Sitzung holt ihr Terminal oder ihren Editor nach vorn.
- Neue Mitteilung „Claude Code ist fertig“, wenn eine Sitzung nach mindestens einer Minute Arbeit
  fertig ist (einstellbar von 30 Sekunden bis 5 Minuten), mit Projektordner und Arbeitszeit; nicht,
  solange ihr Terminal vorn ist. Beendet das Nutzungslimit oder ein API-Fehler die Arbeit, sagt die
  Mitteilung das. Bei eingeschalteten Mitteilungen ist sie standardmäßig an.
- Claude-Status: Meldet die Statusseite von Anthropic eine Störung, zeigt das Popover einen ruhigen
  Hinweis mit dem neuesten Vorfall und einem Link; auf Wunsch kommt eine Mitteilung pro neuer
  Störung. Abschaltbar unter Einstellungen ▸ Mitteilungen ▸ Claude-Status.
- Die Menüleiste kann neben dem Ring auch „Kosten heute“ (etwa `12 $`) oder „Reset in“ (etwa `1:23`)
  zeigen. Einstellbar unter Einstellungen ▸ Menüleiste ▸ Wert.
- Tastenkürzel zum Öffnen: Auf Wunsch öffnet und schließt ⌃⌥⌘C, ⌃⌥⌘U oder ⌃⌥⌘ Leertaste das Popover
  aus jeder App heraus, ohne Freigabe unter Bedienungshilfen (Einstellungen ▸ Allgemein).
- Kurzbefehle: „Claude-Nutzung abfragen“ und „API-Kosten von Claude Code“ stehen in der App
  Kurzbefehle, in Spotlight und für Siri bereit, auf Deutsch und Englisch.
- Im Popover aktualisiert ⌘R, ⌘, öffnet die Einstellungen; die Tooltips der Knöpfe nennen die Kürzel.
- Mitteilung „Kontext fast voll“, sobald eine Claude-Code-Sitzung 90 % ihres Kontextfensters belegt,
  bevor Claude Code die Unterhaltung von selbst komprimiert.
- Auf Wunsch ein Tagesbudget: eine Mitteilung, wenn Claude Code an einem Tag mehr als den eingestellten
  Betrag zu API-Preisen verbraucht hat, und ein Wochenrückblick nach dem Reset des Wochenlimits mit
  Höchststand, Tokens und Kosten (Einstellungen ▸ Mitteilungen ▸ Kosten).
- Die Karte „Token-Verbrauch“ zeigt das Tempo: was die letzte Stunde gekostet hat.
- Statistik: eine Heatmap „Wann Claude Code arbeitet“ nach Wochentag und Stunde, ein Knopf
  „Zusammenfassung kopieren“ und unter dem Verlauf der Limits, wie oft das Sitzungslimit in den letzten
  7 Tagen aufgebraucht war.
- Rechtsklick ▸ Mitteilungen pausieren: für 1 Stunde, 4 Stunden oder bis morgen früh.
- Vorwarnung fürs Wochenlimit: bis zu einen Tag vorher „Wochenlimit voraussichtlich morgen um 14:00
  erreicht“, wenn die Woche beim bisherigen Tempo nicht bis zum Reset reicht (Einstellungen ▸
  Mitteilungen ▸ Vorhersage, standardmäßig aus).
- Statistik: eine Karte „Sitzungen“ mit ihrer Anzahl, den Kosten im Schnitt, dem Anteil der Subagenten
  und den fünf teuersten Sitzungen.
- Tempo-Marke: Ein Strich an Ring und Wochenbalken zeigt, wie viel bei gleichmäßigem Verbrauch noch
  übrig wäre (abschaltbar unter Einstellungen ▸ Popover).
- Neue Kurzbefehle „Statistik von Claude Ring öffnen“ und „Mitteilungen von Claude Ring pausieren“.
- Die Fußleiste des Popovers hat einen Knopf für die Statistik.
- Claude-Status: Wer Mitteilungen zu Störungen bekommt, erfährt auch, wann eine behoben oder eine
  Wartung beendet ist.
- Statistik: „Verlauf als CSV exportieren …“ sichert jeden Abruf der Limits mit ihren Resets.
- „Claude Code ist fertig“ nennt auch, was die Antwort samt Subagenten zu API-Preisen gekostet hat.
- Mit einem Tagesbudget zeigt die Karte „Token-Verbrauch“, wie viel davon heute verbraucht ist.

### Geändert

- Ein 403 von einem VPN, Proxy oder einer Firewall heißt jetzt so („Die Abfrage wurde abgewiesen“)
  statt „Anthropic drosselt die Abfragen“; die App wartet weiter wie bei einer Drosselung.
- „Wert“ unter Einstellungen ▸ Menüleiste ist ein Aufklappmenü wie Stil und Limit.
- Einstellungen und Popover passen auf kleine Bildschirme: Was nicht passt, scrollt; Kopf und Knöpfe
  des Popovers bleiben stehen.

### Behoben

- „Bei der Anmeldung öffnen“ bleibt nach einem Update eingeschaltet. macOS bindet die Einstellung an
  die Signatur der App, und jede Version wird neu signiert; deshalb war sie nach Updates aus. Jetzt
  merkt sich Claude Ring die Einstellung selbst und meldet sich nach einem Update wieder an. Wer von
  1.2.5 oder älter kommt, wird einmal im Popover gefragt, weil diese Versionen sie sich noch nicht
  gemerkt haben.
- Ein Kontowechsel in Claude Code fällt auch auf, wenn er geschah, während Claude Ring nicht lief,
  oder nach Ab- und Anmelden: Dann verschwinden die zuletzt gespeicherten Werte und der Verlauf des
  alten Kontos. Claude Ring merkt sich dafür nur einen Hash des Kontos, nicht seine Kennungen.

## 1.2.5

### Neu

- Token-Verbrauch im Popover: wie viele Tokens Claude Code auf diesem Mac verbraucht hat und was sie
  zu API-Listenpreisen gekostet hätten, für die laufende Sitzung, heute, die Woche und die letzten
  30 Tage. Der Tooltip einer Zeile zeigt Eingabe, Ausgabe und Cache sowie die Kosten pro Modell. Die
  App liest dafür nur die Zähler aus den Protokollen von Claude Code, nie Inhalte. Abschaltbar unter
  Einstellungen ▸ Popover.
- Die Wochenlimits einzelner Modelle melden sich jetzt auch an der Warn- und der kritischen Schwelle,
  mit dem Namen des Limits wie im Popover, etwa „Woche (Fable)“. Sie folgen dem Schalter „Auch für die
  Wochenlimits“ unter Einstellungen ▸ Mitteilungen.

### Geändert

- Serverfehler bei Anthropic (HTTP 5xx) zeigen kein „!“ mehr. Die App behält den letzten Stand mit
  einem ruhigen Hinweis, fragt seltener nach und warnt erst, wenn die Daten veraltet sind.
- Die Claude-Code-Sitzungen im Popover zeigen Zustand und Dauer vollständig, heißen nach dem Ordner,
  in dem sie gestartet wurden, und nennen zusätzlich den Ordner, in dem Claude gerade arbeitet. Bei
  vielen Sitzungen stehen höchstens fünf da und darunter „und N weitere“.
- Das Hook-Skript speichert die Ausgabe fehlgeschlagener Befehle nicht mehr mit. Bestehende
  Installationen bekommen das neue Skript beim nächsten Start von selbst.
- Das Fenster des Disk-Images zeigt die Schritte für den ersten Start auch auf Englisch.

### Behoben

- Das Plan-Etikett im Popover und in den Einstellungen zeigt den Plan, den dein Konto gerade hat, etwa
  „Ultra“. Bisher stammte es aus den Angaben, die Claude Code bei der Anmeldung gespeichert hat, und
  blieb nach einem Upgrade beim alten Plan stehen, etwa bei „Max 5x“. Jetzt liest Claude Ring das
  Kontoprofil, das Claude Code bei jedem Start abruft, auch während Anthropic die Abfragen drosselt.
- Wechselt Claude Code das Konto, zeigt Claude Ring sofort die Nutzung des neuen Kontos statt bis zum
  Ablauf des alten Tokens die des alten.
- Hat Anthropic das Token einmal abgelehnt, fragte Claude Ring bis zum nächsten Token-Wechsel nicht
  mehr nach, und auch „Jetzt aktualisieren“ half nicht. Jetzt versucht ein Klick es sofort erneut, und
  von selbst probiert die App es nach einer Stunde wieder.
- Eine Antwort mit HTTP 403, etwa von einem VPN oder einer Firewall, gilt nicht mehr als abgelaufene
  Anmeldung. Die App wartet dann wie bei einer Drosselung; nur ein widerrufenes Token zählt weiter als
  Anmeldeproblem.
- Ein neues oder unerwartetes Feld in der Antwort von Anthropic kostet nicht mehr alle Werte:
  Einträge, die die App nicht kennt, überspringt sie und zeigt den Rest.
- Das „!“ für veraltete Daten erscheint pünktlich nach 15 Minuten (oder drei Intervallen), auch
  während die App nach einer Drosselung länger wartet.
- Nach einer Abmeldung in Claude Code meldet die App „Keine Claude-Code-Anmeldung gefunden“ statt
  eines Lesefehlers, schickt das alte Token nicht mehr und erkennt die neue Anmeldung innerhalb von
  gut einer Minute (mit „Jetzt aktualisieren“ sofort), auch wenn zwischendurch ein anderer Fehler
  auftrat.
- Wer eine Berechtigung in Claude Code gleich genehmigt, bekommt keine falsche Mitteilung „Claude Code
  wartet auf dich“ mehr, und der Statuspunkt bleibt nicht gelb, solange das genehmigte Werkzeug läuft.
  Gelb wird er erst, wenn Claude Code die Frage nach 6 Sekunden als unbeantwortet meldet.
- Ein Klick auf eine alte Mitteilung „Claude Code wartet auf dich“, deren Sitzung längst beendet ist,
  holt keine fremde App mehr nach vorn, sondern öffnet das Popover.
- Sitzungen mit gleichem Zustand und Projekt tauschen im Popover nicht mehr ständig die Plätze.
- Die Meldung „Claude-Sitzung zurückgesetzt“ kommt nur noch direkt nach dem Reset, nicht mehr Stunden
  später beim Start der App oder nach dem Wiedereinschalten der Mitteilungen.
- Wird eine neue Version gefunden, während Mitteilungen aus oder noch nicht erlaubt sind, kommt die
  Update-Mitteilung, sobald sie eingeschaltet und erlaubt sind, nicht erst nach einem Neustart.
- Sind Mitteilungen eingeschaltet, aber noch nicht erlaubt, sagen die Einstellungen das und bieten
  „Erlauben …“ an.
- Ist `~/.claude/settings.json` ein Verweis auf eine fehlende Datei, etwa aus noch nicht
  synchronisierten Dotfiles, ersetzt das Einrichten ihn nicht mehr durch eine neue Datei, sondern nennt
  den Grund.
- Nach einem Update von 1.2.3 oder älter zeigt das Fenster mit den Änderungen auch die von 1.2.4,
  nicht nur die neueste Version.
- Gibst du das Anmeldeobjekt in den Systemeinstellungen frei oder schaltest es dort ab, zeigen
  Willkommensfenster und Einstellungen das, sobald du zur App zurückkehrst.
- Das App-Menü heißt „Claude Ring“ statt „ClaudeRing“, und auf englischen Systemen ist unter
  Einstellungen ▸ Claude Code auch die Quelle der Anmeldung übersetzt.

## 1.2.4

### Neu

- Nach einem Update zeigt ein Fenster, was sich geändert hat. Hast du Versionen übersprungen, stehen
  deren Änderungen mit darin. Bei einer Neuinstallation bleibt es beim Willkommensfenster.

## 1.2.3

### Neu

- Mitteilung, wenn Claude Code auf dich wartet: Wartet eine Sitzung 10 Sekunden lang auf eine Antwort
  oder Freigabe, meldet Claude Ring das mit dem Projektordner. Die Mitteilung verschwindet, sobald die
  Sitzung weiterläuft, und ein Klick holt das Terminal oder den Editor der Sitzung nach vorn. An- und
  abschaltbar unter Einstellungen ▸ Mitteilungen ▸ Claude Code; braucht die Statusanzeige.

## 1.2.2

### Geändert

- Neue Farben für den Statuspunkt: Koralle, solange Claude Code arbeitet, Gelb, wenn es auf eine
  Antwort wartet, und weiterhin Grün, wenn es frei ist. Vorher waren es Violett und Hellblau.

## 1.2.1

### Geändert

- Updates öffnen das Disk-Image mit `diskutil image attach` statt mit `hdiutil`, das macOS 27 als
  veraltet meldet. Unter macOS 26 funktioniert das Update genauso wie bisher.

## 1.2.0

### Einfacher einrichten

- Willkommensfenster beim ersten Start: Es prüft die Anmeldung von Claude Code (und erkennt eine
  Anmeldung im Terminal von selbst), richtet Statuspunkt und Anmeldeobjekt mit einem Klick ein und
  zeigt, wo das Symbol in der Menüleiste sitzt. Wurde die App direkt im Disk-Image geöffnet, verschiebt
  es sie auf Wunsch nach „Programme“.
- Das Fenster des Disk-Images zeigt mit einem Pfeil, wohin die App gehört, und die Schritte für den
  ersten Start; die Textdatei entfällt.
- Claude Ring gibt es jetzt auch auf Englisch, passend zur Systemsprache.

### Behoben

- Einrichten und Entfernen des Statuspunkts legte jedes Mal eine neue Sicherung von
  `~/.claude/settings.json` an. Jetzt gibt es genau eine, angelegt vor der ersten Änderung.
- Das Einstellungsfenster passt seine Größe beim Wechsel der Tabs sofort und in einem Zug an.
- Nach der Anmeldung in Claude Code erscheinen die Werte sofort statt erst nach bis zu 15 Minuten.
- Läuft ein Zeitfenster ab, etwa die 5-Stunden-Sitzung, zeigt die Menüleiste es sofort als
  zurückgesetzt.
- Mitteilungen, die in den Systemeinstellungen nachträglich erlaubt wurden, kommen ohne Neustart an.
- Nach dem Aufwachen wartet der Abruf auf das Netz, statt einen Fehler zu zeigen.

### Geändert

- Drosselt Anthropic die Abfragen, zeigt das Popover einen ruhigen Hinweis statt einer Warnung. Das
  „!“ in der Menüleiste erscheint nur noch, wenn du etwas tun kannst oder die Daten veraltet sind.
- Der Statuspunkt unterscheidet die Zustände auch per Form: voll, wenn Claude Code arbeitet, halb,
  wenn es wartet, ein Ring, wenn es frei ist. „Arbeitet“ ist jetzt violett; Rot bleibt dem fast
  aufgebrauchten Limit vorbehalten.
- Ring und Balken färben sich an denselben Schwellen, an denen die Mitteilungen kommen
  (einstellbar unter Mitteilungen).
- Ist der Statuspunkt noch nicht eingerichtet, sagen das der Tab „Menüleiste“ und das Popover und
  bieten das Einrichten direkt an.

## 1.1.0

- Updates: Claude Ring fragt täglich bei GitHub nach einer neuen Version, lädt sie auf Klick, prüft
  sie und ersetzt sich selbst. Zurück bleibt dabei nichts.
- Der Statuspunkt für „Wartet auf Antwort“ ist hellblau.

## 1.0.0

- Erste Version: Ring mit dem verbleibenden Sitzungslimit in der Menüleiste, Popover mit Wochenlimits
  und Claude-Code-Sitzungen, Statuspunkt über Hooks, Mitteilungen an einstellbaren Schwellen.
