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

| 26.12.2026 | CI in drei Stufen (`tools/test_level.py`, Sammel-Job `test-scope (…)`), nachts `nightly.yml`. „Klein“ sind nur `ListView`, `RecordView`, `StrapView`, `LivePaper`, `Haptics`, `SystemHaptics` und ihre zwei Testdateien; alles andere ist voll, auch `DetailView` (Löschen), `AppModel`, `Bluetooth` (Rechte), `Paper` und `Theme` (gemeinsam genutzt) | Linos Regel vom 25.12. (Karte DCDF05FC): Kleinkram nicht eine Stunde testen, im Zweifel voll |
| 26.12.2026 | Ein Lauf von Hand macht weiter die Review-Bilder; der volle Lauf von Hand ist `what=full` (so startet ihn auch `nightly.yml`) | ergänzt den Eintrag vom 24.12. |
| 26.12.2026 | `tools/ios-e2e.sh` startet den Simulator, während gebaut wird, und testet erst, wenn er fertig ist | der Start allein dauerte bei GitHub rund 2,5 Minuten; „Klein“ soll höchstens 10 dauern |
| 26.12.2026 | Die App baut keine Images, darum gibt es kein `:latest` zu schützen; ein TestFlight-Build kommt nur von einem Commit mit grünem `test-scope (full)` | Release-Regel aus dem Testumfang |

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

## Haptik (ab Build 4)

| Datum | Entscheidung | Grund |
|---|---|---|
| 24.12.2026 | Haptik an einer Stelle (`ios/EKG/Haptics.swift`): Start kräftig, Marker kurz und fest, gestoppt und gespeichert als Erfolg, Gurt verbunden leicht; Gurt weg, schlechter Kontakt, Fehler und Löschen als Warnung; alle anderen erhabenen Tasten leicht beim Niederdrücken | Linos Wunsch zu Build 3; nie im Takt des Herzschlags |
| 24.12.2026 | Gespielt wird nur mit den Rückmeldungen des Systems (`SystemHaptics.swift`) | sie beachten die Einstellung „Systemhaptik“ und schweigen im Hintergrund; ein verlorener Gurt bei ausgeschaltetem Bildschirm ist deshalb erst beim Öffnen zu spüren |
| 24.12.2026 | „Beenden/Gespeichert“ ist das zweite Tippen auf „Stopp“; „Fertig“ ist eine gewöhnliche Taste | dann steht „gespeichert“ in der Anzeige |
| 24.12.2026 | Jedes Ereignis einmal: Gurt weg erst nach 1 s, schlechter Kontakt erst wieder nach gutem, Speicherwarnung je Art einmal. Beispieldaten melden keinen Gurt, außer nach ihrem Aussetzer; das Freigeben des Gurts im Hintergrund ist kein Verlust | keine Dauer-Warnung, und ohne Gurt wird keiner behauptet |
| 24.12.2026 | Streifen (Liste, Gurtwahl) und die Tab-Leiste bleiben ohne Haptik | nur die erhabenen Tasten haben einen Tastenhub |

## Live Activity (Sperrbildschirm und Dynamic Island)

| Datum | Entscheidung | Grund |
|---|---|---|
| 24.12.2026 | Widget-Erweiterung `ios/Widget` (Kennung `de.linolaske.ekg.widget`); Zustand und Tasten-Aktionen in `ios/Shared`, die App schreibt, die Erweiterung zeichnet nur. Ohne Mitteilungen an Server (kein Push) | Entwurf von Lino am 24.12. freigegeben („Ja, bitte so bauen“); die App läuft während der Aufzeichnung ohnehin |
| 24.12.2026 | „Marker setzen“ und „Stopp“ von außen gehen durch dieselbe Aufzeichnung; „Stopp“ fragt wie in der App „Sicher?“ (Regel des Kerns: zweites Tippen innerhalb von 5 s) | ein einzelnes Tippen in der Hosentasche darf nie beenden |
| 24.12.2026 | Geschrieben wird bei jedem Ereignis sofort, ein nur veränderter Puls höchstens alle 5 s, Unverändertes alle 30 s; die Zeit zählt iOS selbst (`ios/EKG/ActivityPacing.swift`) | Stromverbrauch |
| 24.12.2026 | Hört die App auf zu schreiben (beendet, abgestürzt), steht nach 1 min „Stand unbekannt“ (bei verlorenem Gurt nach 15 min); beim nächsten Start wird jede alte Anzeige beendet | nie eine falsche „läuft“-Anzeige; ohne Gurt hält iOS die App an, obwohl die Aufzeichnung weiterläuft |
| 24.12.2026 | Mitteilung „Gurt verloren“ wird beim Verlust mit 30 s Verzögerung an iOS übergeben und beim Wiederverbinden zurückgenommen; die Erlaubnis wird beim ersten Start einer Aufzeichnung erfragt | iOS liefert sie auch, wenn die App schläft; ohne Erlaubnis läuft alles andere unverändert |
| 24.12.2026 | Schalter „Puls auf dem Sperrbildschirm“ (an) im Blatt „Gurt“; aus gilt auch für die Dynamic Island. In der App steht der Puls immer | einziges Blatt mit Einstellungen, keine neue Seite |
| 24.12.2026 | Bei Beispieldaten steht „Beispiel“ neben dem Status; keine Kurve, keine Bewertung des Pulses | Beispieldaten überall als solche; keine Diagnose |
| 25.12.2026 | Passt „Aufzeichnung läuft“ nicht neben die Kamera der Dynamic Island, steht dort „Läuft“ (bei unbekanntem Stand „Unbekannt“); VoiceOver liest den ganzen Wortlaut | auf dem iPhone 17 stand nur „Aufz…“; eine eigene Zeile darunter passt nicht in die 160 pt |
| 25.12.2026 | Der Hinweis vor dem ersten Start nennt die Mitteilung bei verlorenem Gurt | iOS fragt bei der ersten Aufzeichnung nach der Erlaubnis und kann dabei keinen Grund nennen (HIG: Berechtigungen mit verständlichem Grund); ein eigener Schritt davor wäre ein Bildschirm mehr |
| 25.12.2026 | Fängt wieder eine Aufzeichnung an („Weiter aufzeichnen“ oder neu), verschwindet das „Gespeichert“ vom Sperrbildschirm sofort; sonst bleibt es eine Viertelstunde | es lag über der laufenden Aufzeichnung samt Marker und Stopp |
| 25.12.2026 | Eine gestoppte, noch fortsetzbare Aufzeichnung gilt in Liste und Detail als gespeichert. Export oder Löschen schließt sie ab; danach geht „Weiter aufzeichnen“ nicht mehr, das steht neben der Taste | die Liste sagte 5 Minuten lang „läuft gerade“, obwohl der Sperrbildschirm „Gespeichert“ meldet |
| 26.12.2026 | Den Gurtverlust auf dem Sperrbildschirm nimmt der UI-Test selbst weg und gibt ihn zurück (Startargument `-strapAwayWhile <Datei>`, nur im Debug-Build), nicht mehr über ein Zeitfenster ab Start | mit `-outage 10-150` war der Gurt auf einem langsamen Rechner schon wieder da, bevor der Test den Sperrbildschirm gesehen hatte (CI-Lauf 51802701207) |
| 26.12.2026 | Lehnt iOS die Mitteilung „Gurt verloren“ ab, versucht die App es alle 3 s erneut (höchstens 5-mal), solange derselbe Verlust dauert | der Simulator lehnt sie manchmal ab, obwohl die Erlaubnis gerade erteilt wurde; vorher überhörte die App den Fehler und warnte nie. Ob das am echten iPhone vorkommt, ist offen |
