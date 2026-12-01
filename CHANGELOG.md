# Änderungen

Ein Abschnitt pro Version, die neueste oben. Beim Release übernimmt GitHub Actions den Abschnitt der
getaggten Version als Text der Release-Seite; „Was ist neu?“ in der App führt dorthin. Ohne Abschnitt
für die Version bricht der Release-Job ab. Die App trägt diese Datei mit und zeigt die Abschnitte nach
einem Update in einem Fenster; sie versteht `###`-Gruppen, `-`-Punkte und Markdown innerhalb der Zeile.
Die Überschrift enthält nur die Version (`## 1.2.5`), ohne Datum oder Zusatz; sonst bricht der
Release-Job ab.

## 1.3.2

### Neu

- Claude Codes Statuszeile kann Claude Rings Limits zeigen: „Limits in der Statuszeile zeigen“ unter
  Einstellungen ▸ Claude Code setzt Sitzung und Woche (übrig oder genutzt wie in der Menüleiste), den
  Reset der Sitzung und, wenn die App die Protokolle liest, die Kosten von heute unter die Eingabe, etwa
  „Sitzung 58 % (Reset in 1:23) · Woche 39 % · heute 12,40 $“.
- Ohne eigene Statuszeile trägt die App dafür ein kleines Skript in `~/.claude/settings.json` ein, mit
  derselben einen Sicherung wie bei den Hooks. Eine eigene Statuszeile bleibt unverändert, und „Befehl
  kopieren“ liefert zwei Zeilen, die Claude Rings Zeile darunter anhängen. Läuft die App nicht, bleibt
  die Zeile nach zehn Minuten leer; Ausschalten und „Vollständig entfernen“ nehmen nur den eigenen
  Eintrag heraus.
- Ein Klick auf eine Sitzung im Popover holt in iTerm2 und Terminal auch Fenster und Tab der Sitzung
  nach vorn, wie ein Klick auf ihre Mitteilung.
- Sitzungen in tmux führen zu ihrem Terminal: Ein Klick auf ihre Zeile im Popover oder auf ihre
  Mitteilung holt das Terminal nach vorn, das die Sitzung zeigt, in iTerm2 und Terminal mit Fenster und
  Tab, und tmux schaltet dort auf Fenster und Pane der Sitzung um. Der Tooltip nennt das Terminal; zeigen
  mehrere Terminals die Sitzung, gewinnt das zuletzt benutzte.
- Zeigt kein Terminal die Sitzung (`tmux detach`), bleibt ihre Zeile wie bisher nicht anklickbar, und ihre
  Mitteilung öffnet das Popover. Ist der Pane nach der Mitteilung geschlossen worden, führt ihr Klick zum
  Tab des Terminals, das ihn zeigte.
- Sitzungen in Orca führen zu Orca: Ein Klick auf ihre Zeile im Popover oder auf ihre Mitteilung holt
  Orca nach vorn, und Orca schaltet auf den Terminal-Tab der Sitzung um; der Tooltip sagt „In Orca
  zeigen“. Für einen Chat öffnet Orca den Worktree, in dem er läuft, denn Orcas CLI kann einen Chat nicht
  selbst zeigen. Läuft tmux in einem Terminal von Orca, schaltet Orca auf dieses Terminal und tmux auf die
  Sitzung um.
- Ist eine Sitzung in Orca nach ihrer Mitteilung zu Ende gegangen, führt deren Klick noch zu ihrem Tab,
  solange er offen ist, auch nach einem Neustart von Orca. Wie bei anderen Terminals kommt die
  Fertig-Mitteilung einer Sitzung in Orca nicht, solange Orca die aktive App ist.

### Behoben

- Beim Einrichten und Entfernen der Hooks behält `~/.claude/settings.json` ihr Format: Einrückung mit
  Leerzeichen oder Tabs, CRLF-Zeilenenden und einzeilige Dateien werden nicht mehr umformatiert.

## 1.3.1

### Statistik

- Ein Umschalter „7 Tage | 30 Tage“ und ein Projektfilter (Menü neben dem Titel oder Klick auf eine
  Projektzeile) gelten für alle Karten aus den Protokollen; Zusammenfassung, Bild, CSV-Exporte und
  PDF-Bericht folgen beiden.
- Das Menü „Karten“ springt zu einer Karte und blendet Karten aus, auch über einen Neustart hinweg.
- „Kosten pro Tag“ teilt die Balken nach Modell, Projekt oder Art der Tokens auf; darunter stehen das
  Datum der eingebauten Listenpreise, „Eingebaute Preise“ mit allen Preisen und ein Link zu Anthropic.
- „Arbeitszeit“ zeigt, wie lange Claude Code gearbeitet hat, was eine Arbeitsstunde zu API-Preisen
  gekostet hat, die Arbeitszeit pro Projekt und den Tagesverlauf; „Arbeitszeit als CSV exportieren …“
  schreibt Stunden und Kosten pro Tag und Projekt, etwa für eine Abrechnung.
- Neue Karten: „Was wäre, wenn …“ (dieselben Tokens mit anderen Modellen), „Branches“ (Kosten pro
  Git-Branch), „Teuerste Antworten“ und „Störungen bei Claude“ (Vorfälle der letzten 30 Tage).
- Ein Klick auf eine Sitzung zeigt ihren Verlauf mit Kosten pro Antwort, Subagenten, dem wachsenden
  Kontext und Komprimierungen; ein Rechtsklick zeigt ihr Protokoll im Finder.
- „Monate“ und „Wochen“ zeigen die Veränderung zur Vorperiode, der laufende Monat seine Hochrechnung;
  „Monate als CSV exportieren …“ sichert alle Monate. Die „Jahresübersicht“ zeigt 53 Wochen als
  Kalender mit Serien, dem teuersten Tag und der Gesamtsumme seit Beginn der Aufzeichnung.
- Limits: Eine gestrichelte Linie setzt Sitzung und Woche als Vorhersage fort; „Wochenlimit pro Tag“
  und „Wochenlimit pro Woche“ zeigen den Verbrauch, ab 4 Wochen mit einem groben Hinweis, ob ein
  anderer Plan besser passen würde.
- Die Zusammenfassung lässt sich auch als Bild teilen oder kopieren; „Bericht als PDF sichern …“ legt
  einen Bericht für eine Spesenabrechnung oder einen Kunden ab.

### Popover und Menüleiste

- Neben dem Ring kann „Kosten der Sitzung“, „Reset der Woche in“ oder „Arbeitszeit heute“ stehen.
- Die Tooltips des Token-Verbrauchs nennen die teuersten Projekte von heute und der Woche, die
  Arbeitszeit heute, den Vergleich mit der Vorwoche bis zu diesem Zeitpunkt und die Hochrechnung des
  Monats.
- Die Wochenkarte nennt den Tagesanteil des Wochenlimits („Gleichmäßig verteilt: heute noch etwa 4 %“)
  und zeigt ein Wochenbudget wie das Tagesbudget.
- Die Karte „Claude Code“ nennt das Modell jeder Sitzung; ein Rechtsklick zeigt ihr Protokoll im Finder.

### Mitteilungen und Kosten

- Der neue Einstellungs-Tab „Kosten“ sammelt Budgets, teure Sitzungen und Rückblicke, die bisher unter
  Mitteilungen standen.
- Neu sind ein Wochenbudget, Budgets pro Projekt und Monat, „Teure Sitzungen melden“ für eine laufende
  Sitzung über einem Betrag und der „Tagesrückblick am Abend“ mit Kosten, Tokens, Arbeitszeit und dem
  Anteil am Wochenlimit.
- „Ruhezeiten“ halten Mitteilungen jeden Tag zu einer festen Zeit zurück, standardmäßig von 22 bis 7 Uhr;
  Budgets und Rückblicke kommen danach, wie nach einer Pause.
- Ein Klick auf eine Mitteilung einer Claude-Code-Sitzung holt in iTerm2 und Terminal auch Fenster und
  Tab der Sitzung nach vorn, auch wenn Claude Code dort inzwischen beendet und der Tab noch offen ist.
  Dafür fragt macOS beim ersten Klick, ob Claude Ring iTerm2 bzw. Terminal steuern darf, und weil die App
  nur ad hoc signiert ist, nach jedem Update erneut; ohne Erlaubnis kommt nur die App nach vorn.

### Kurzbefehle und Einstellungen

- Kurzbefehle: „Claude-Status abfragen“, „Arbeitszeit von Claude Code“ und „Tagesrückblick von Claude
  Code“ sind neu; „API-Kosten von Claude Code“ lässt sich auf ein Projekt beschränken.
- Einstellungen ▸ Claude Code: „Weitere Protokollordner“ liest auch die Protokolle weiterer Profile, etwa
  eines zweiten Konfigurationsordners mit `CLAUDE_CONFIG_DIR`.
- Einstellungen ▸ Allgemein: „Gesammelte Daten löschen …“ löscht nach einer Rückfrage den Verlauf der
  Limits, die Tagessummen und die Wochenhöchststände; Einstellungen und die Protokolle von Claude Code
  bleiben.

### Behoben

- Ein geschlossenes Statistikfenster rechnet nicht mehr bei jedem Einlesen der Protokolle und jedem Abruf
  der Limits alle Zahlen neu, was das Popover kurz stocken ließ.
- Wird der Token-Verbrauch während des ersten Einlesens aus- und wieder eingeschaltet, fehlen die Kosten
  danach nicht mehr bis zum nächsten Einlesen.
- Ein Wochenrückblick, der in eine Pause fällt, kommt danach noch, statt verloren zu gehen; ebenso die
  Mitteilung über eine neue Version.
- Eine Meldung zum Tagesbudget, die in eine Pause fällt, kommt danach noch, statt verloren zu gehen.
- Statistik: Bei der Mindestbreite des Fensters schneidet „Kosten pro Tag“ seine Zahlen nicht mehr ab.
- Antworten von Haiku 5.5 mit mehreren Runden gehen auch in die Ersparnis durch den Prompt-Cache Runde
  für Runde ein, wie in die Kosten; vorher galt dort die Summe aller Runden als ein langer Prompt.
- Ein Klick auf eine Mitteilung zu einer Claude-Code-Sitzung (fertig, wartet, Kontext fast voll, teure
  Sitzung) landet im Terminal oder Editor der Sitzung. Bisher holte macOS Claude Ring nach dem Klick
  selbst nach vorn, nachdem es den Fokus schon ans Terminal abgegeben hatte, und öffnete dabei teils die
  Einstellungen.
- Eine Mitteilung, die nichts öffnet (Limits, Resets, Vorhersagen), lässt den Fokus bei der App, die
  vorher vorn war, statt ihn bei Claude Ring ohne Fenster zu lassen; nach einer Störungsmeldung bleibt
  der Browser mit der Statusseite vorn.
- Nach einem Neustart von iTerm2 findet Claude Ring Sitzungen wieder, die iTerm2 weiterführt.
- Das Popover hat beim Öffnen sofort die Tastatur, ob per Klick oder Tastenkürzel, statt inaktiv mit
  grauer Schrift zu erscheinen; Esc schließt es gleich. Ein Klick daneben schließt es zuverlässig: in eine
  andere App, auf den Schreibtisch, auf ein anderes Symbol der Menüleiste oder in ein anderes Fenster von
  Claude Ring. Einstellungen und Statistik kommen aus dem Popover verlässlich mit dem Fokus nach vorn.

## 1.3.0

### Popover

- Vorhersage: wann Sitzung und Woche beim bisherigen Tempo aufgebraucht wären, oder dass sie bis zum
  Reset reichen.
- Tempo-Marke an Ring und Wochenbalken: wie viel bei gleichmäßigem Verbrauch noch übrig wäre.
- Die Claude-Code-Sitzungen zeigen ihre Kosten und wie voll ihr Kontext ist; ein Klick holt ihr
  Terminal oder ihren Editor nach vorn.
- Der Token-Verbrauch zeigt auch den laufenden Monat mit dem Abo-Vergleich im Tooltip, die Kosten der
  letzten Stunde und, falls eingestellt, das Tagesbudget.
- Ein ruhiger Hinweis, wenn status.claude.com eine Störung meldet.
- Ein Knopf für die Statistik in der Fußleiste; ⌘R aktualisiert, ⌘, öffnet die Einstellungen.
- Von der Menüleiste weggezogen, bleibt das Popover als kleines Fenster über den anderen offen.

### Statistik

- Ein neues Fenster mit den letzten 30 Tagen von Claude Code zu API-Listenpreisen: Kosten pro Tag nach
  Modell oder Projekt, Projekte, Modelle, die teuersten Sitzungen, der Prompt-Cache und wann Claude Code
  arbeitet.
- Der Wert im Vergleich zum Abo („das 9-Fache deines Abos“) und der Verlauf der Limits mit den
  aufgebrauchten Sitzungen.
- Export als CSV, für die Tokens und für den Verlauf der Limits, und eine Zusammenfassung zum Kopieren
  und Teilen.
- Eine Übersicht der Monate: Claude Ring sammelt ab jetzt die Summen jedes Tages dauerhaft, auch wenn
  Claude Code seine Protokolle später löscht.

### Mitteilungen

- „Claude Code ist fertig“ mit Projekt, Arbeitszeit und den Kosten der Antwort; nicht, solange ihr
  Terminal vorn ist. Bei eingeschalteten Mitteilungen standardmäßig an.
- „Kontext fast voll“, kurz bevor Claude Code die Unterhaltung einer Sitzung komprimiert.
- Auf Wunsch: Vorwarnung vor dem Sitzungs- und dem Wochenlimit, ein Tagesbudget, ein Wochen- und ein
  Monatsrückblick sowie Störungen bei Claude und ihr Ende.
- Rechtsklick ▸ Mitteilungen pausieren: für 1 Stunde, 4 Stunden oder bis morgen früh; jede Mitteilung
  bietet außerdem „1 Stunde pausieren“.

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
