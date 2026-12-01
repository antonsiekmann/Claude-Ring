# Änderungen

Ein Abschnitt pro Version, die neueste oben. Beim Release übernimmt GitHub Actions den Abschnitt der
getaggten Version als Text der Release-Seite; „Was ist neu?“ in der App führt dorthin. Ohne Abschnitt
für die Version bricht der Release-Job ab. Die App trägt diese Datei mit und zeigt die Abschnitte nach
einem Update in einem Fenster; sie versteht `###`-Gruppen, `-`-Punkte und Markdown innerhalb der Zeile.
Die Überschrift enthält nur die Version (`## 1.2.5`), ohne Datum oder Zusatz; sonst bricht der
Release-Job ab.

## 1.3.1

### Neu

- Menüleiste: „Kosten der Sitzung“ zeigt, was Claude Code seit Beginn der laufenden 5-Stunden-Sitzung zu
  API-Listenpreisen gekostet hätte; „Reset der Woche in“ zählt bis zum Reset des Wochenlimits herunter
  (unter einem Tag als 5:03, sonst etwa „3d 4h“).
- Statistik: Die Karte „Was wäre, wenn …“ zeigt, was dieselben Tokens mit Fable 5.2, Opus 5.5, Sonnet 5.5
  oder Haiku 5.5 gekostet hätten, mit der Differenz zum tatsächlichen Betrag.
- Statistik: Im Verlauf der Limits setzt eine gestrichelte Linie Sitzung und Woche als Vorhersage fort.
- Statistik: „Monate als CSV exportieren …“ sichert Kosten und Tokens jedes Monats.
- Der Tooltip der Zeile „Heute“ im Token-Verbrauch nennt die drei teuersten Projekte des Tages.
- Statistik: Die Karte „Wochen“ zeigt Kosten und Tokens der letzten 8 Kalenderwochen.
- Kurzbefehle: „Claude-Status abfragen“ sagt, ob status.claude.com eine Störung bei Claude meldet, mit
  dem neuesten Vorfall.
- Einstellungen ▸ Allgemein: „Gesammelte Daten löschen …“ löscht nach einer Rückfrage den Verlauf der
  Limits und die Tagessummen; gesammelt wird danach ab dem nächsten Tag. Einstellungen und die
  Protokolle von Claude Code bleiben.
- Popover: Die Karte „Claude Code“ nennt das Modell jeder Sitzung, wenn Platz ist, sonst im Tooltip.
- Ein Rechtsklick auf eine Sitzung, im Popover und in der Statistik, zeigt ihr Protokoll im Finder.
- Kosten: „Wochenbudget überwachen“ meldet sich einmal pro Woche, wenn die Kosten seit dem
  Reset des Wochenlimits den Betrag übersteigen; die Token-Karte zeigt es wie das Tagesbudget.
- Statistik: Unter „Kosten pro Tag“ steht, von wann die eingebauten Listenpreise sind, mit einem Link zur
  Preisseite von Anthropic.
- Statistik: Die Karte „Arbeitszeit“ zeigt, wie lange Claude Code gearbeitet hat, und was eine
  Arbeitsstunde zu API-Listenpreisen gekostet hat.
- Kosten: „Teure Sitzungen melden“ meldet sich einmal pro laufender Sitzung, sobald sie
  samt Subagenten mehr als den eingestellten Betrag gekostet hat.
- Kosten: „Tagesrückblick am Abend“ fasst ab einer wählbaren Uhrzeit (standardmäßig
  20 Uhr) zusammen, was Claude Code heute gekostet hat, mit Tokens, Arbeitszeit und dem Anteil am
  Wochenlimit; ein Klick öffnet die Statistik.
- Token-Verbrauch: Der Tooltip der Zeile „Monat“ rechnet die Kosten ab dem dritten Tag beim bisherigen
  Tempo auf den ganzen Monat hoch; die Statistik zeigt die Hochrechnung unter dem laufenden Monat.
- Statistik: „Wochenlimit pro Tag“ unter dem Verlauf der Limits zeigt, wie viel vom Wochenlimit jeder
  der letzten 7 Tage verbraucht hat.
- Statistik: Ein Menü neben dem Titel beschränkt das Fenster auf ein Projekt, ebenso ein Klick auf eine
  Zeile der Karte „Projekte“; Zusammenfassung und CSV-Export gelten dann für das Projekt.
- Statistik: Die Karte „Jahresübersicht“ zeigt die letzten 53 Wochen als Kalender, je kräftiger ein Tag,
  desto teurer; darüber die Tage mit Claude Code, die längste und die aktuelle Serie und der teuerste Tag.
- Statistik: Die Karte „Wochen“ zeigt bei jeder Woche die Veränderung zur Vorwoche.
- Token-Verbrauch: Der Tooltip der Zeile „Woche“ vergleicht mit der Vorwoche bis zu diesem Zeitpunkt und
  nennt die drei teuersten Projekte der Woche; der von „Heute“ nennt die Arbeitszeit des Tages.
- Statistik: Die Karte „Teuerste Antworten“ zeigt die fünf teuersten einzelnen Antworten mit Zeitpunkt,
  Projekt, Modell und Kosten, dazu die Zahl der Antworten und den Schnitt pro Antwort; der Tooltip teilt
  eine Antwort in Eingabe, Cache-Lesen, Cache-Schreiben und Ausgabe auf.
- Statistik: Das Menü neben „Zusammenfassung kopieren“ teilt die Zahlen auch als Bild oder kopiert es.
- Kurzbefehle: „Arbeitszeit von Claude Code“ und „Tagesrückblick von Claude Code“ sind neu; „API-Kosten
  von Claude Code“ lässt sich auf ein Projekt der letzten 30 Tage beschränken.
- Statistik: Die Karte „Wochenlimit pro Woche“ zeigt für bis zu 12 Wochen, wie viel vom Wochenlimit jede
  genutzt hat; ab 4 Wochen schätzt ein Hinweis grob, ob ein kleinerer Plan gereicht hätte oder ein
  größerer mehr Spielraum gäbe.
- Statistik: Ein Klick auf eine Sitzung zeigt ihren Verlauf: Kosten pro Antwort, Subagenten, den
  wachsenden Kontext und wo Claude Code komprimiert hat.
- Statistik: Die Karte „Branches“ zeigt, was Claude Code auf jedem Git-Branch gekostet hat.
- Statistik: „Kosten pro Tag“ teilt die Balken auf Wunsch nach Art der Tokens auf: Eingabe, Cache
  schreiben, Cache lesen, Ausgabe und Aufpreise.
- Statistik: „Bericht als PDF sichern …“ legt einen Bericht der 30 Tage als PDF ab, etwa für eine
  Spesenabrechnung, auf Wunsch für ein Projekt.
- Statistik: Die Karte „Störungen bei Claude“ zeigt die Vorfälle der letzten 30 Tage laut Statusseite.
- Statistik: Die Karte „Arbeitszeit“ zeigt die Arbeitszeit pro Projekt und den Tagesverlauf; „Arbeitszeit
  als CSV exportieren …“ schreibt Stunden und Kosten pro Tag und Projekt, etwa für eine Abrechnung.
- Popover: Die Wochenkarte nennt den Tagesanteil des Wochenlimits („Gleichmäßig verteilt: heute noch etwa
  9 %“); die Menüleiste kann „Arbeitszeit heute“ zeigen.
- Kosten: „Projektbudgets“ melden sich einmal im Monat, wenn ein Projekt sein Budget
  überschreitet.
- Einstellungen: Der neue Tab „Kosten“ sammelt Budgets, teure Sitzungen und Rückblicke, die bisher unter
  Mitteilungen standen.
- Statistik: Das Menü „Karten“ springt zu einer Karte und blendet Karten aus.
- Statistik: „Eingebaute Preise“ zeigt die Listenpreise aller Modelle, mit denen die App rechnet.
- Statistik: Ein Umschalter „7 Tage | 30 Tage“ wählt den Zeitraum der Karten aus den Protokollen; die
  Exporte folgen ihm.
- Statistik: Die Karte „Monate“ zeigt die Veränderung zum Vormonat, die Jahresübersicht die Gesamtkosten
  seit Beginn der Aufzeichnung.
- Mitteilungen: „Ruhezeiten“ halten Mitteilungen jeden Tag zu einer festen Zeit zurück, standardmäßig von
  22 bis 7 Uhr.

### Behoben

- Eine Meldung zum Tagesbudget, die in eine Pause fällt, kommt danach noch, statt verloren zu gehen.
- Statistik: Bei der Mindestbreite des Fensters schneidet „Kosten pro Tag“ seine Zahlen nicht mehr ab.
- Antworten von Haiku 5.5 mit mehreren Runden gehen auch in die Ersparnis durch den Prompt-Cache Runde
  für Runde ein, wie in die Kosten; vorher galt dort die Summe aller Runden als ein langer Prompt.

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
