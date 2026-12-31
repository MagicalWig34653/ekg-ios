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
| 25.12.2026 | Beendet iOS die App während der Aufzeichnung, wird nicht fortgesetzt: beim nächsten Start sagt eine Meldung einmal, bis wann gespeichert wurde, und die Liste zeigt „abgebrochen“. Keine Wiederherstellung der Bluetooth-Verbindung durch iOS | Karte FA8767C8 lässt beides zu; das Fortsetzen braucht einen Umbau und lässt sich nur am Gerät prüfen |
| 25.12.2026 | In einer geöffneten Aufzeichnung springt je Lücke eine Taste an die Stelle, wie bei den Markern | in zehn Stunden mit Fenstern von 6 s war eine Lücke nicht zu finden |
| 25.12.2026 | Der Langlauf über eine ganze Nacht läuft in virtueller Zeit (`-night <Stunden>`, `ios/EKG/DebugNight.swift`, Test `testTenHourNight` nur mit `NIGHT=1`) | derselbe Weg durch Kern und Datei wie in echt, in Minuten statt Stunden; der einzige Simulator bleibt frei |
| 25.12.2026 | Ist ein H10 gewählt und Bluetooth aus oder nicht erlaubt, nennt die Aufnahme den Grund mit den Worten der Gurtwahl (einmal hinterlegt, `ScanState.reason`), auch während der Aufzeichnung; bei „nicht erlaubt“ mit „Einstellungen öffnen“. Das Display sagt es kurz („Bluetooth ist aus“, „Bluetooth nicht erlaubt“), das Gurt-Blatt „nicht verbunden“. Der Grund ersetzt nur den Rat zum Gurt: während der Aufzeichnung bleibt davor, dass gerade EKG verloren geht, vor dem Start, dass das EKG erst mit dem Gurt beginnt | „Gurt wird gesucht“ und „Gurt anfeuchten“ schickten den Fehler an die falsche Stelle |
| 25.12.2026 | Die App liest nie eine Zahl oder Art aus einem Anzeigetext des Kerns: Dauer, Restzeiten, Sekunden seit dem Sichern, Lückenzahl und Art der Speicherwarnung kommen getypt aus `Field`. Ganze Sätze des Kerns zeigt sie weiter unverändert an | ein geänderter Satz im Karoo-Repo hätte auf dem iPhone still Falsches gezeigt (Karte 0DB312F9) |
| 25.12.2026 | Der Kern für das iPhone ist die Linie `brain/testflight-c0be3723` in ekg-karoo, nicht `main` (dort ist `core` umgebaut und hat keine iOS-Ziele) | Änderungen am Kern fürs iPhone setzen auf dieser Linie auf |

| 26.12.2026 | CI in drei Stufen (`tools/test_level.py`, Sammel-Job `test-scope (…)`), nachts `nightly.yml`. „Klein“ sind nur `ListView`, `RecordView`, `StrapView`, `LivePaper`, `Haptics`, `SystemHaptics` und ihre zwei Testdateien; alles andere ist voll, auch `DetailView` (Löschen), `AppModel`, `Bluetooth` (Rechte), `Paper` und `Theme` (gemeinsam genutzt) | Linos Regel vom 25.12. (Karte DCDF05FC): Kleinkram nicht eine Stunde testen, im Zweifel voll |
| 26.12.2026 | Ein Lauf von Hand macht weiter die Review-Bilder; der volle Lauf von Hand ist `what=full` (so startet ihn auch `nightly.yml`) | ergänzt den Eintrag vom 24.12. |
| 26.12.2026 | `tools/ios-e2e.sh` startet den Simulator, während gebaut wird, und testet erst, wenn er fertig ist | der Start allein dauerte bei GitHub rund 2,5 Minuten; „Klein“ soll höchstens 10 dauern |
| 27.12.2026 | `tools/ios-e2e.sh` baut gegen das generische Simulator-Ziel und nutzt erst zum Testen die ID des gestarteten Geräts. Gezielte Tests von Aufnahme, LivePaper und Haptik starten den Karoo-Testserver nur bei einer Auswahl, die ihn benötigen kann | In PR #26 dauerte der Mac-Job 19:02 min, davon 14:49 min Build und nur 70 s in Testfällen. Die gewählten Tests und der volle Transferlauf bleiben gleich |
| 28.12.2026 | `tools/ios-e2e.sh` baut zuerst und startet den Simulator danach (ersetzt den gleichzeitigen Start vom 26.12.) | Der Mac bei GitHub hat 3 Kerne und 7 GB, ein neu angelegter Simulator belegt sie minutenlang. Gemessen auf demselben Runner-Typ: Pakete auflösen und bauen ohne Simulator 13 s + 45 s, mit gleichzeitig startendem Simulator 4:58 + 1:17 + 3:14 min (Lauf 52129742008) |
| 28.12.2026 | Die Tests starten aus dem gebauten Testpaket (`-xctestrun`), nicht noch einmal über das Projekt; bei GitHub wird der Simulator danach nicht mehr heruntergefahren und gelöscht | Der zweite Aufruf über das Projekt löste die Pakete erneut auf (3:24 min in Lauf 52129742008); der GitHub-Mac wird ohnehin verworfen (nach den Tests bis zu 3 min, Lauf 52199152839) |
| 28.12.2026 | Hintergrunddienste im frischen Testgerät werden nicht abgeschaltet | gemessen in Lauf 52296711059: 15:00 min statt 9:05 min, das Abschalten allein dauerte unter Last rund 8 min |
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
| 30.12.2026 | Stopp-Rückfrage: „Weiter aufzeichnen“ nimmt sie im Kern zurück (`disarmStop`), das nächste „Stopp“ fragt wieder volle 5 s (ersetzt `AppModel.keepGoing` vom 23.12.) | die zweite Rückfrage erbte die Restzeit der ersten, „Sicher?“ verschwand unter dem Finger und das Tippen ging verloren (Lauf 52307625217) |
| 31.12.2026 | E2E: ist die 5-s-Rückfrage weg, bevor sie gelesen werden konnte, tippt der Test erneut „Stopp“ (höchstens dreimal); der Wortlaut wird weiter geprüft, die 5 s der App bleiben | auf einem langsamen GitHub-Mac dauerte eine einzige Abfrage länger als die Rückfrage (Lauf 52673957693, hell) |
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
| 25.12.2026 | Gezeichnet wird in `ios/EKG/Report.swift` ohne den Kern, damit ein Test es ohne App prüft. A4 quer, 25 mm/s und 10 mm/mV, ungefiltert; Streifen nur an selbst gesetzten Markern | die App sucht und bewertet nichts |
| 25.12.2026 | Schlechtes Signal bestimmt der `ContactMonitor` des Kerns, Sekunde für Sekunde; Beginn und Ende werden um seine drei Fenster zurückdatiert. Lücken sind getrennt (grau), schlechtes Signal schraffiert | dieselbe Regel wie während der Aufnahme, keine zweite Fassung; auch schwarz-weiß unterscheidbar |
| 25.12.2026 | Puls je 10 s aus dem mittleren Abstand der Spitzen (Median); Abschnitte mit Lücke oder schlechtem Signal bleiben leer | der Gurt-Puls steht nicht in der Aufzeichnung; lieber eine Lücke als eine geratene Zahl |
| 25.12.2026 | Unter den Streifen stehen die Abstände der Schläge in ms, nicht über Lücken oder schlechtes Signal. Die Stelle (3 s vor und nach dem Marker) ist farbig hinterlegt und geklammert; die Fußzeile sagt, dass Stellen ohne Markierung nicht als unauffällig bewertet sind | wie in der Vorlage; der Marker ist der Moment des Antippens, die Stelle liegt darum herum |
| 27.12.2026 | Lücken stehen im Bericht mit denselben Zahlen wie in der App: Beginn und Dauer in ganzen, abgeschnittenen Sekunden, unter einer Sekunde „unter 1 s“; kein Aufrunden nach außen mehr | die App nannte „0:05“, das PDF „0:00:07“ für dieselbe Lücke |
| 27.12.2026 | Der Bericht stempelt wie die App auch „HERKUNFT UNBEKANNT“ auf jede Seite und nennt dann keinen Gurt | sonst sähe eine Aufzeichnung unsicherer Herkunft wie eine echte aus |
| 25.12.2026 | Die exportierten Dateien stehen nach dem Export direkt unter dem Kopf der Aufzeichnung | das PDF allein ist ohne Scrollen zu öffnen und zu teilen |

## Haptik (ab Build 4)

| Datum | Entscheidung | Grund |
|---|---|---|
| 24.12.2026 | Haptik an einer Stelle (`ios/EKG/Haptics.swift`): Start kräftig, Marker kurz und fest, gestoppt und gespeichert als Erfolg, Gurt verbunden leicht; Gurt weg, schlechter Kontakt, Fehler und Löschen als Warnung; alle anderen erhabenen Tasten leicht beim Niederdrücken | Linos Wunsch zu Build 3; nie im Takt des Herzschlags |
| 24.12.2026 | Gespielt wird nur mit den Rückmeldungen des Systems (`SystemHaptics.swift`) | sie beachten die Einstellung „Systemhaptik“ und schweigen im Hintergrund; ein verlorener Gurt bei ausgeschaltetem Bildschirm ist deshalb erst beim Öffnen zu spüren |
| 24.12.2026 | „Beenden/Gespeichert“ ist das zweite Tippen auf „Stopp“; „Fertig“ ist eine gewöhnliche Taste | dann steht „gespeichert“ in der Anzeige |
| 24.12.2026 | Jedes Ereignis einmal: Gurt weg erst nach 1 s, schlechter Kontakt erst wieder nach gutem, Speicherwarnung je Art einmal. Beispieldaten melden keinen Gurt, außer nach ihrem Aussetzer; das Freigeben des Gurts im Hintergrund ist kein Verlust | keine Dauer-Warnung, und ohne Gurt wird keiner behauptet |
| 24.12.2026 | Streifen (Liste, Gurtwahl) und die Tab-Leiste bleiben ohne Haptik | nur die erhabenen Tasten haben einen Tastenhub |

## Lücken lesbar (Abnahme zur Nacht)

| Datum | Entscheidung | Grund |
|---|---|---|
| 26.12.2026 | Nach einem Abbruch nennen Meldung und Liste auch die Lücken davor; „alles gespeichert“ steht nur ohne Lücken da | die Meldung behauptete sonst Vollständigkeit, obwohl Stunden fehlen konnten |
| 26.12.2026 | Lücken- und Marker-Tasten nennen die Uhrzeit, unter „x – y von z“ steht die Uhrzeit des Ausschnitts | die Zeit seit Start wurde nachts als Uhrzeit gelesen |
| 26.12.2026 | Lücken-Tasten untereinander mit Anzahl und Summe; ab vier kurzen Lücken (unter 10 s) sind diese eingeklappt | bei vielen Lücken waren die langen nicht zu finden |

## Übertragen vom Karoo

| Datum | Entscheidung | Grund |
|---|---|---|
| 24.12.2026 | Der Karoo bietet an, das iPhone holt; beide Seiten sprechen dasselbe Protokoll (`karoo/transfer`), auch im Test: die iPhone-Seite läuft gegen den echten Server des Karoo | ein nachgebauter Gegenspieler hätte dieselben Denkfehler wie der Code |
| 24.12.2026 | Übertragen wird das Journal, nicht der Export | das iPhone zeigt und exportiert es wie eine eigene Aufzeichnung; der Kern im iPhone liest deshalb jetzt auch Journal Version 2 |
| 24.12.2026 | Nur Bordmittel: Network.framework (TLS 1.3), CryptoKit, Schlüsselbund; keine Pakete von anderen | weniger Fremdes an der Stelle, die Gesundheitsdaten schützt |
| 24.12.2026 | Ein Karoo je iPhone; neu koppeln ersetzt die alte Kopplung, jeder QR-Code bringt neue Schlüssel | einfacher zu verstehen, und es bleibt nie ein alter Zugang übrig |
| 24.12.2026 | Geholt wird nur bei offener App und solange das iPhone selbst nichts aufzeichnet | Linos Wahl: beide Apps offen reicht; eine Aufnahme geht immer vor |
| 24.12.2026 | Erkannt wird eine Aufzeichnung an ihrer Prüfsumme; was auf dem iPhone gelöscht wurde, kommt nicht von selbst zurück | keine Doppelten, und Löschen bleibt Löschen |
| 24.12.2026 | Dem Karoo bestätigt das iPhone nur, was wirklich da ist, und nach neuem Koppeln alles noch einmal | nach „auf dem iPhone“ wird am Karoo vielleicht gelöscht |
| 24.12.2026 | Von außen kommt nur herein, was ein Karoo schreibt: vollständig, höchstens 32 MB und zwei Tage lang | alles andere kann keine Fahrt sein |
| 24.12.2026 | Beispieldaten vom Karoo bleiben auch auf dem iPhone als solche gestempelt | sie dürfen nie wie ein echtes EKG aussehen |
| 24.12.2026 | Alles zum Karoo liegt hinter einer Taste „Karoo“ über den Aufzeichnungen, der Punkt darin zeigt die Kopplung | wie die Gurt-Taste auf der Aufnahme; ein dritter Bereich in der Leiste wäre für einmal Koppeln zu viel |
| 24.12.2026 | Kommt etwas von selbst, zeigt es nur die Anzeige der Liste; keine Mitteilung, kein Dialog, keine Haptik | es ist der Normalfall und soll nicht stören; Haptik gibt es nur nach einem QR-Code, weil die Person dann wartet |
| 24.12.2026 | Nach einer einzelnen Aufzeichnung schließt sich das Blatt von selbst, nach dem Koppeln nicht | die eine liegt oben in der Liste; nach dem Koppeln soll man sehen, was ab jetzt gilt |
| 24.12.2026 | „Schließen“ während des ersten Holens nach dem Koppeln bricht nichts ab, „Abbrechen“ bei einer einzelnen schon; das Angekommene bleibt in beiden Fällen | gekoppelt läuft es ohnehin von selbst weiter |
| 24.12.2026 | Jeder Grund, warum nichts kommt, hat eigene Worte und genau eine Taste, die weiterhilft | „Fehler“ hilft niemandem |
| 24.12.2026 | Kommt die App aus den Einstellungen oder der Netzwerk-Frage von iOS zurück, versucht sie denselben QR-Code noch einmal | iOS sagt nicht, wann die Frage beantwortet ist; sonst bliebe „Netzwerk gesperrt“ stehen, obwohl es erlaubt wurde |
| 24.12.2026 | Die Kamera zeigt, wo das Objektiv in der Nähe unscharf ist, zweifach vergrößert | der QR-Code am Karoo ist nur 3 cm breit; so hält man das iPhone von selbst weiter weg |
| 24.12.2026 | Im Simulator steht der Text des QR-Codes in einer Datei (`-cameraFile`, nur im Debug-Build) | er hat keine Kamera; alles hinter der Kamera läuft im Test wie auf dem Gerät |
| 27.12.2026 | Gekoppelt und der Karoo antwortet nicht: das Display sagt „antwortet nicht“ oben rechts anstelle von „gekoppelt“, unten rechts steht dann nichts | angenommener Entwurf 09 der Übertragung (Karte C9E151C1); die anderen Gründe bleiben unten rechts, für sie ist nichts anderes gezeichnet |

## Prüfung bei GitHub

| Datum | Entscheidung | Grund |
|---|---|---|
| 26.12.2026 | Ein iPhone-Lauf darf 90 statt 60 Minuten dauern | der ganze Testlauf braucht auf einem guten Rechner 35 bis 40 Minuten; der dunkle Lauf von PR 7 wurde nach 60 Minuten abgebrochen |
| 26.12.2026 | Die Übertragungstests auf dem Mac zählen beim vollen Lauf zum Urteil `test-scope` | sonst wäre ein Lauf grün, obwohl das Abholen vom Karoo rot ist |

## Koppeln absichern

| Datum | Entscheidung | Grund |
|---|---|---|
| 26.12.2026 | Ein QR-Code, der eine bestehende Kopplung ersetzen würde, fragt erst nach („Kopplung ersetzen?“) | ergänzt „neu koppeln ersetzt die alte“: niemand soll versehentlich den eigenen Karoo gegen einen fremden tauschen |
| 26.12.2026 | Sobald gekoppelt ist, sagt das Blatt das, noch vor der ersten Aufzeichnung | „Abbrechen“ sah sonst so aus, als wäre nichts passiert |
| 26.12.2026 | Kopplung aufheben wirkt zuerst auf dem iPhone, erst danach wird der Karoo benachrichtigt | auch wenn die App dabei beendet wird, ist die Kopplung weg |
| 26.12.2026 | Bei offener Kamera sperrt sich der Bildschirm wie gewohnt | ein vergessenes iPhone soll nicht offen liegen bleiben |

## Wischen auf der Kurve

| Datum | Entscheidung | Grund |
|---|---|---|
| 26.12.2026 | Das Blättern auf der aufgezeichneten Kurve ist ein UIKit-Wischer (`SidewaysSwipe`), der nur bei seitwärts gehendem Finger beginnt; kein SwiftUI-`DragGesture`, auch nicht als `simultaneousGesture` | beide hielten langsames und sehr schnelles Wischen nach oben vom Scrollen ab (gemessen am Simulator, iOS 27.3); so war main am 26.12. rot (Lauf 51993090101) |

## Macs gebündelt

| Datum | Entscheidung | Grund |
|---|---|---|
| 27.12.2026 | Macs only in started runs: push and pull request run the Linux check (`linux-check (…)`), Mac jobs run on `bundle/**` (started by the shared start queue, five Macs for all repos), at night, before a release or by hand. | Waits of up to 16 h at GitHub; nothing is merged without a green bundle run. |
| 28.12.2026 | A Mac run started by hand on `bundle/**` selects the level from everything the bundle adds to `main` (label `full-tests` on one of its open pull requests: full). Every other ref, the night and a release stay full. | Since 27.12. every Mac run was full, so a small change could not be checked in 10 min; the bundling rule already says a bundle runs the affected areas. |

## Nach dem Koppeln (27.12.2026)

| Datum | Entscheidung | Grund |
|---|---|---|
| 27.12.2026 | Ist der Karoo direkt nach dem Start des Abholens nicht da, versucht es das iPhone 8 s lang alle 0,5 s still weiter, erst dann sagt es etwas | Nach dem Koppeln war er kurz weg oder auf neuem Port, die Meldung stand sofort und der nächste Versuch kam erst nach 20 s |
| 28.12.2026 | Gekoppelt und nichts zu erreichen heißt weiter „antwortet nicht“, wie im angenommenen Entwurf; neu ist nur das stille Nachfragen davor (ersetzt „wartet“ vom 27.12.) | Lino am 28.12.: Der Wortlaut bleibt „antwortet nicht“ |
| 27.12.2026 | Kann das iPhone die Kopplung nicht speichern oder seinen Schlüssel nicht benutzen, sagt es genau das (statt „Die Verbindung ist weg“) und meldet dem Karoo beim Abmelden „not_saved“; im Log steht nur die Fehlerart | Beides kann nur am echten Gerät passieren und war nicht zu erkennen |
