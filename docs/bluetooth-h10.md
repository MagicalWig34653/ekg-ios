# Bluetooth-Weg zum Polar H10, geprüft gegen die Polar-Doku (23.12.2026)

**Nicht am echten Gurt geprüft.** Der Simulator hat kein Bluetooth; belegt sind nur der Abgleich mit der Doku, die Tests des
Kerns und die Abläufe mit nachgespielten Paketen.

Quellen: [polar-ble-sdk](https://github.com/polarofficial/polar-ble-sdk) (`technical_documentation/online_measurement.pdf` 1.0 vom
August 2024, `documentation/KnownIssues.md`, iOS-Quelltext unter `sources/iOS/ios-communications`) und die CoreBluetooth-Header im Xcode-SDK.

| Punkt | Polar bzw. Apple | Stand vorher | Jetzt |
|---|---|---|---|
| Dienst und Kanäle | FB005C80 bis 82 | richtig | unverändert |
| Startbefehl | `02 00`, 130 Hz, 14 Bit | richtig | unverändert, Test im Kern |
| Paketformat | Typ, 8 Byte Zeit, Rahmentyp, je Wert 3 Byte in µV | richtig | unverändert |
| Antwort auf den Start | `F0 02 00 <Status>` auf dem Steuerkanal; 0 = gut, 6 = läuft schon | nicht gelesen: ein abgelehnter Start galt als „verbunden“, danach nie wieder ein Versuch | gelesen; bei Ablehnung neuer Versuch |
| Gurt beendet den Strom | `01 <Messarten>` | nicht erkannt | gilt als Abbruch, neu verbinden |
| EKG beenden | Die App muss den Strom beenden, sonst bleibt der H10 an, bis die Batterie leer ist | nie beendet, auch nicht beim Gurtwechsel | `03 00`, dann trennen: beim Gurtwechsel und im Hintergrund ohne Aufzeichnung |
| Erstes Koppeln | Verbindung offen halten und wiederholen | Abbruch nach 10 s oder beim ersten Fehler, das Koppeln-Fenster ging zu | bis 25 s offen, Wiederholung alle 2 s |
| Neu verbinden | Verbindungsversuche laufen bei iOS ohne Zeitlimit | alle 10 s abgebrochen und neu; beim Aufwachen aus dem Schlaf konnte die App die eben stehende Verbindung kappen | Versuch bleibt offen; nach einem Abriss sofort der nächste; solange eine Verbindung aufgebaut wird, hält die App sich wach |
| Verbunden, aber keine Werte | H10 sendet etwa alle 0,6 s | App wartete ohne Ende | nach 10 s Stille neu verbinden |
| Suche | Schon verbundene Gurte senden keine Werbung mehr | der eigene, verbundene Gurt fehlte in der Suche („Kein Gurt gefunden“) | verbundene Gurte stehen sofort in der Liste |
| Suche nach Bluetooth an | | Seite blieb auf „Bluetooth ist aus“, obwohl gesucht wurde | zeigt „Suche läuft …“ |
| Bildschirm aus | Hintergrundart `bluetooth-central` | gesetzt | unverändert; die App zeichnet dann nichts mehr und spart Strom |
| Puls (24.12.2026) | Standard-Herzfrequenzdienst 180D, Messwert 2A37, ohne Koppeln | nicht gelesen | gleich beim Verbinden abonniert; fehlt er oder schlägt das Abo fehl, läuft das EKG ohne Puls weiter |

## Am Gurt zu prüfen

1. Suche, Verbinden, eventuelles Koppeln-Fenster.
2. Aufnahme über 10 Minuten mit ausgeschaltetem Bildschirm, danach Lücken im Detail ansehen.
3. Während der Aufnahme weggehen, bis das Signal weg ist, und zurückkommen: Verbindet sich der Gurt bei ausgeschaltetem Bildschirm selbst?
4. Puls: kommt er an, passt er zum gefühlten Puls, und läuft er nach dem Wiederverbinden weiter?

## Bekannte Grenzen

- Bleibt der Gurt verbunden, schickt aber nichts mehr, merkt die App das nur, solange sie wach ist, also mit ausgeschaltetem
  Bildschirm unter Umständen erst beim Öffnen. Ein Abriss der Verbindung weckt sie dagegen immer.
- Beendet iOS die App im Hintergrund (Speichermangel) oder wischt man sie weg, endet die Aufnahme; das Aufgezeichnete wird beim nächsten Start gerettet.
- Die Zeitlage kommt aus der Uhr des iPhones, nicht aus dem Zeitstempel im Paket. Weicht der Takt des H10 von 130 Hz ab, kann bei sehr
  langen Aufnahmen eine kurze Lücke angezeigt werden, die keine ist. An einer langen echten Aufnahme prüfen.
- Die Karoo-App (Android) nutzt die neue Antwort-Auswertung und den Stopp-Befehl noch nicht.
