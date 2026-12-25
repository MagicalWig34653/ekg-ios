# Entscheidungen iPhone-App

Entscheidungen zu Dateiformat, Ablauf und Kern stehen in `karoo/docs/entscheidungen.md`. Hier nur, was allein die iPhone-App betrifft.

| Datum | Entscheidung | Grund |
|---|---|---|
| 23.12.2026 | Nur internes TestFlight (`testFlightInternalTestingOnly` in `ios/ExportOptions.plist`), Version 0.1, Build-Nummer als Argument von `tools/testflight.sh` | Testphase; eine öffentliche Fassung ist nicht geplant |
| 23.12.2026 | Das Team für die Signatur steht nur in `ios/Signing.xcconfig`, nicht im Repo | wer die App selbst baut, trägt sein eigenes ein |
| 23.12.2026 | Datenschutz-Manifest: kein Tracking, keine erhobenen Daten; Gründe CA92.1 (eigene Einstellungen), E174.1 und 85F4.1 (freier Speicher prüfen und anzeigen), C617.1 (Zeitstempel eigener Dateien) | abgeglichen mit den Symbolen im Release-Programm; die App hat keinen Netzverkehr |
| 23.12.2026 | Exportkonformität: `ITSAppUsesNonExemptEncryption = false` | nur SHA-256 als Prüfsumme, keine Verschlüsselung |
| 23.12.2026 | H10-Protokoll (Antwort auf den Start, Stopp-Befehl, Fristen) im Kern, in Swift nur CoreBluetooth | keine zweite Fassung in Swift; Android bekommt es mit |
| 23.12.2026 | Neu verbinden: iOS hält den Verbindungsversuch ohne Zeitlimit offen, die App bricht ihn nie ab | mit ausgeschaltetem Bildschirm schläft die App, nur ein offener Versuch weckt sie wieder |
| 23.12.2026 | Ohne laufende Aufzeichnung gibt die App den Gurt im Hintergrund frei (EKG stoppen, trennen) und verbindet beim Öffnen neu | sonst bleibt der H10 an, bis die Batterie leer ist (Polar, Known Issues) |
| 24.12.2026 | Review-Bilder: ein von Hand gestarteter CI-Lauf (`workflow_dispatch`) macht nur den Job `pictures` (zwei Abläufe, hell und dunkel, Artefakt 3 Tage) statt der langen iPhone-Tests; die Kern-Tests laufen mit. Das Ereignis gehört zur Nebenläufigkeitsgruppe | Bilder ohne Simulator am Mac, nach dem Muster von todo-apple; ein Lauf von Hand darf den Lauf zum Push nicht abbrechen |
| 25.12.2026 | Die App liest nie eine Zahl oder Art aus einem Anzeigetext des Kerns: Dauer, Restzeiten, Sekunden seit dem Sichern, Lückenzahl und Art der Speicherwarnung kommen getypt aus `Field`. Ganze Sätze des Kerns zeigt sie weiter unverändert an | ein geänderter Satz im Karoo-Repo hätte auf dem iPhone still Falsches gezeigt (Karte 0DB312F9) |
| 25.12.2026 | Der Kern für das iPhone ist die Linie `brain/testflight-c0be3723` in ekg-karoo, nicht `main` (dort ist `core` umgebaut und hat keine iOS-Ziele) | Änderungen am Kern fürs iPhone setzen auf dieser Linie auf |

## Oberfläche „Fusion“ (ab Build 2)

Helles Gerätegehäuse mit erhabenen Tasten, schwarze Punktanzeige, laufendes Schreibpapier; Aufzeichnungen liegen als abgerissene Streifen im Fach. Farben, Maße und Anordnung stehen in `ios/EKG/Theme.swift` und `ios/EKG/Paper.swift`.

| Datum | Entscheidung | Grund |
|---|---|---|
| 23.12.2026 | Schriften B612 (Papier) und Doto Black (Ziffern) liegen in der App, dazu beide OFL-Texte in `ios/EKG/Fonts/` | gehören zur Gestaltung; die Lizenz verlangt den Text dabei |
| 24.12.2026 | Die Tab-Leiste ist die des Systems (ersetzt die nachgebaute vom 23.12.): Beschriftung in Textfarbe, nur das aktive Symbol orange, sonst nichts Eigenes; der Platz darunter kommt aus der Safe Area, in einer geöffneten Aufzeichnung ist sie ausgeblendet | Linos Wunsch; Glas, Auswahl und Bedienungshilfen macht das System |
| 23.12.2026 | Das Papier läuft gleichmäßig, rund 0,85 s hinter dem Signal (`LivePaper`) | der H10 schickt Werte in Paketen; ohne Vorrat würde die Kurve ruckeln. Gespeichert wird weiter jedes Paket sofort |
| 23.12.2026 | Ausfälle bleiben auf dem Papier so lang, wie sie waren, gestrichelt und beschriftet | eine zusammengeschobene Kurve sähe wie ein lückenloses EKG aus |
| 23.12.2026 | Bei „Start“ und „Weiter aufzeichnen“ kommt frisches Papier | alles auf dem laufenden Streifen gehört zu dieser Aufzeichnung |
| 23.12.2026 | Ein Marker sitzt auf dem Papier dort, wo er gespeichert wird, nicht unter dem Stift | der Stift hinkt dem Signal um 0,85 s hinterher; Anzeige und Export müssen übereinstimmen |
| 23.12.2026 | Stopp-Rückfrage: „Weiter aufzeichnen“ nimmt sie sofort zurück, das nächste „Stopp“ fragt wieder | der Kern kennt nur „nach 5 s verfällt die Rückfrage“; gelöst in `AppModel.keepGoing`, der Kern bleibt unverändert |
| 23.12.2026 | „Fertig“ wechselt in die Aufzeichnungen, der neue Streifen heißt dort „Gerade eben“ | man sieht sofort, dass die Aufzeichnung da ist |
| 23.12.2026 | Löschen liegt in der Aufzeichnung im Menü „…“, mit Rückfrage | selten gebraucht und nicht umkehrbar, soll nicht neben Export liegen |
| 23.12.2026 | Die Gurt-Taste öffnet immer das Gurt-Blatt; während einer Aufzeichnung zeigt es Verbindung, Kontakt und Akku statt der Auswahl | ein Gurtwechsel mitten in der Aufzeichnung ist nicht möglich, die Werte braucht man aber gerade dann |
| 23.12.2026 | „Kein Medizinprodukt“ steht auch während der Aufzeichnung; ein Warnhinweis nimmt vorübergehend denselben Platz ein | der Hinweis muss bleiben; das Papier springt nicht |
| 23.12.2026 | Das Papier füllt die Höhe, die das iPhone übrig hat | auf größeren iPhones bliebe sonst eine leere Fläche |
| 23.12.2026 | Laufende Werte liegen getrennt (`LiveValues`), nur Aufnahme und Gurt-Blatt beobachten sie | sie ändern sich fünfmal je Sekunde; Liste und Aufzeichnung zeichneten sich sonst ständig neu, ein offenes Menü kam nie zur Ruhe und verlor Tipper |
| 23.12.2026 | „Start“ geht auch ohne verbundenen Gurt; der Hinweis davor sagt, dass das EKG erst mit dem Gurt beginnt | der Gurt verbindet sich von selbst nach, eine gesperrte Taste hielte unterwegs auf; der Kern meldet die Zeit ohne Signal deutlich und schreibt sie als Lücke |
| 23.12.2026 | Bei sehr großer Schrift stehen Zeilen mit zwei Enden untereinander (`Ends`), die feste Exportleiste wächst nur bis Stufe „Bedienungshilfen 1“ | sonst wurde der Stempel „Beispieldaten“ abgeschnitten und die Leiste verdeckte das EKG |
| 24.12.2026 | Mit Beispieldaten heißt die Gurt-Taste „Gurt wählen“; „Beispieldaten“ steht dann in der Anzeige und als Stempel auf dem Papier. Während der Aufzeichnung trägt die Taste wieder den Namen der Quelle | auf der Taste „Beispieldaten“ war nicht zu erkennen, dass es dort zum eigenen Gurt geht |
| 24.12.2026 | Mit Beispieldaten zeigt die App weder Gurt-Akku noch „verbunden“, sondern „kein Gurt gewählt“ | über „Kein Gurt gefunden.“ stand sonst ein verbundener Gurt mit 87 % |
| 24.12.2026 | Bei Beschwerden „aufhören und zum Arzt“ statt „Fahrt abbrechen“ | das iPhone zeichnet nicht nur beim Radfahren auf |
| 24.12.2026 | Ein Testlauf ist entweder hell oder dunkel (Startargument `-look`), zwei getrennte Jobs auf GitHub | die ganzen Abläufe laufen wirklich in beiden Ansichten, und beide Jobs gleichzeitig |
| 24.12.2026 | App-Icon „Punktmatrix“ in drei Fassungen (Standard, dunkel, getönt). In der App liegen die von Lino gewählten Vorlagen mit mehr Rand unverändert; `ios/icon.swift` zeichnet sie nach. `tools/ios-e2e.sh` prüft am gebauten Paket, dass alle drei darin sind | Linos Wahl; ersetzt das blaue Übergangsbild |

## PDF-Bericht

| Datum | Entscheidung | Grund |
|---|---|---|
| 25.12.2026 | Das PDF ist die fünfte Datei des bestehenden Exports, ohne eigene Taste; antippen öffnet es in der Vorschau des Systems, dort lässt es sich auch einzeln teilen. Alles oder nichts wie bisher | jede Funktion genau einmal; an die Praxis schickt man das PDF, nicht die Messwerte |
| 25.12.2026 | Gezeichnet wird in `ios/EKG/Report.swift` ohne den Kern, damit ein Test es ohne App prüft. A4 quer, 25 mm/s und 10 mm/mV, ungefiltert; Streifen an eigenen Markern und Stellen der App (siehe unten) | die App bewertet nichts |
| 25.12.2026 | Schlechtes Signal bestimmt der `ContactMonitor` des Kerns, Sekunde für Sekunde; Beginn und Ende werden um seine drei Fenster zurückdatiert. Lücken sind getrennt (grau), schlechtes Signal schraffiert | dieselbe Regel wie während der Aufnahme, keine zweite Fassung; auch schwarz-weiß unterscheidbar |
| 25.12.2026 | Puls je 10 s aus dem mittleren Abstand der Spitzen (Median); Abschnitte mit Lücke oder schlechtem Signal bleiben leer | der Gurt-Puls steht nicht in der Aufzeichnung; lieber eine Lücke als eine geratene Zahl |
| 25.12.2026 | Unter den Streifen stehen die Abstände der Schläge in ms, nicht über Lücken oder schlechtes Signal. Die Stelle (3 s vor und nach dem Marker) ist farbig hinterlegt und geklammert; die Fußzeile sagt, dass Stellen ohne Markierung nicht als unauffällig bewertet sind | wie in der Vorlage; der Marker ist der Moment des Antippens, die Stelle liegt darum herum |
| 25.12.2026 | Die exportierten Dateien stehen nach dem Export direkt unter dem Kopf der Aufzeichnung | das PDF allein ist ohne Scrollen zu öffnen und zu teilen |

## Stellen zum Nachschauen (Karte CFAC8407)

| Datum | Entscheidung | Grund |
|---|---|---|
| 25.12.2026 | Die App markiert selbst: Schlag früher als erwartet (Abstand mehr als 20 % kürzer als der Schnitt der bis zu 8 davor), lange Pause (über 2 s), Takt unregelmäßig (30 s, mindestens 70 % der Abstände wechseln um mehr als 10 %), plötzlicher Pulssprung (mehr als 30 je Minute in 12 s). Regeln in `karoo/core` (`ReviewSpots`), Namen beschreiben nur die Kurve | Linos Antwort BF840932: offen mit in der öffentlichen iPhone-App, mit „Kein Medizinprodukt“; nicht in der Karoo-App |
| 25.12.2026 | Nicht gesucht wird in Lücken, in schlechtem Signal nach der `ContactMonitor`-Regel und in Stücken, die die Signalprüfung 3 s oder länger gestört nennt oder die flach, übersteuert oder verrauscht sind. Kürzere Ausschläge beurteilt nur der Rhythmus; eine ruhige lange Pause gilt nicht als Störung | die strenge Signalprüfung auf alles angewandt ließ auf MIT-BIH keine Pause und kaum einen frühen Schlag übrig. Restrisiko: eine Störung unter 3 s, die wie ein Schlag aussieht, kann eine Stelle auslösen |
| 25.12.2026 | Eigene Marker und Stellen der App stehen in **einer** nach Zeit nummerierten Liste (blau, braun); sie ersetzt die Reihe der Marker-Tasten. Liste, Kurve und PDF teilen sich eine Auswertung je Aufzeichnung | jede Funktion genau einmal; Vorlage aus dem Konzept |
| 25.12.2026 | PDF: jeder Marker hat eine eigene Seite, eine Stelle der App nur, wenn sie noch auf keiner zu sehen ist, höchstens 40; alle stehen in der Tabelle | eine unruhige Aufzeichnung soll kein Buch werden |
| 25.12.2026 | Trefferquote, gemessen an 22 zurückgehaltenen Aufnahmen der MIT-BIH Arrhythmia Database (Klinik-Langzeit-EKG, kein Brustgurt; Schwellen an 22 anderen eingestellt): frühe Schläge 60 % gefunden, 73 % der Meldungen richtig; lange Pausen 119 von 119, 5 Fehlalarme; im Schnitt 36 gemeldete Stellen je Stunde (diese Aufnahmen stammen von Herzpatienten); Pulssprünge 68 % / 79 % (Maßstab ist dieselbe Regel auf den ärztlich markierten Schlägen); „unregelmäßig“ findet 65 % der Zeit mit Vorhofflimmern/-flattern, die Hälfte der gemeldeten Zeit liegt außerhalb (andere Unregelmäßigkeit zählt mit). Mit dem Brustgurt in Bewegung ist nichts geprüft | ehrlich sagen, was die Suche kann; nachrechnen mit `MitBihEvaluation` (Daten nicht im Repo) |
| 25.12.2026 | Ein früher Schlag ist von dem Schlag davor bis zum frühen Schlag markiert; jede Stelle ist auf Kurve und Streifen getönt, geklammert und nummeriert, mindestens eine halbe Sekunde breit | ein einzelner Zeitpunkt ließ sich nicht hinterlegen |
| 25.12.2026 | Lücke (grau bzw. leeres Papier) und gestörtes Signal (schraffiert, mit Worten) sind im Pulsverlauf und auf der Kurve getrennt gezeigt | „nicht gemessen“ und „nicht durchsucht“ sind zweierlei |
| 25.12.2026 | Abweichungen vom Beispiel-PDF des Konzepts: keine Spalte „Warum“ (die Regel steht in ganzen Worten auf der Seite der Stelle); „Zeit in der Aufzeichnung“ statt „Fahrtzeit“; „Puls an der Stelle“ und zusätzlich „Signal an der Stelle“ statt „Puls davor“; „Deine Marker“ und „Von der App“ als zwei Kacheln statt „Markierte Stellen“; gestörte Zeiten als eigene Zeile unter der Übersicht | das iPhone zeichnet nicht nur Fahrten auf; die Tabelle soll auf eine Seitenbreite passen |

## Haptik (ab Build 4)

| Datum | Entscheidung | Grund |
|---|---|---|
| 24.12.2026 | Haptik an einer Stelle (`ios/EKG/Haptics.swift`): Start kräftig, Marker kurz und fest, gestoppt und gespeichert als Erfolg, Gurt verbunden leicht; Gurt weg, schlechter Kontakt, Fehler und Löschen als Warnung; alle anderen erhabenen Tasten leicht beim Niederdrücken | Linos Wunsch zu Build 3; nie im Takt des Herzschlags |
| 24.12.2026 | Gespielt wird nur mit den Rückmeldungen des Systems (`SystemHaptics.swift`) | sie beachten die Einstellung „Systemhaptik“ und schweigen im Hintergrund; ein verlorener Gurt bei ausgeschaltetem Bildschirm ist deshalb erst beim Öffnen zu spüren |
| 24.12.2026 | „Beenden/Gespeichert“ ist das zweite Tippen auf „Stopp“; „Fertig“ ist eine gewöhnliche Taste | dann steht „gespeichert“ in der Anzeige |
| 24.12.2026 | Jedes Ereignis einmal: Gurt weg erst nach 1 s, schlechter Kontakt erst wieder nach gutem, Speicherwarnung je Art einmal. Beispieldaten melden keinen Gurt, außer nach ihrem Aussetzer; das Freigeben des Gurts im Hintergrund ist kein Verlust | keine Dauer-Warnung, und ohne Gurt wird keiner behauptet |
| 24.12.2026 | Streifen (Liste, Gurtwahl) und die Tab-Leiste bleiben ohne Haptik | nur die erhabenen Tasten haben einen Tastenhub |
