# Entscheidungen EKG iOS (vertraulich, nur Lino)

Entscheidungen zu Dateiformat, Ablauf und Kern stehen in `karoo/docs/entscheidungen.md`. Hier nur, was allein die iPhone-App betrifft.

| Datum | Entscheidung | Grund |
|---|---|---|
| 23.12.2026 | Nur internes TestFlight (`testFlightInternalTestingOnly` in `ios/ExportOptions.plist`), Version 0.1, Build-Nummer als Argument von `tools/testflight.sh` | Karte C0BE3723: extern nur auf Linos Wort |
| 23.12.2026 | Bundle-ID `de.linolaske.ekg` ist über Xcode registriert (Store-Profil im Team J2DU2P47XW) | Bundle-IDs nur per Xcode; der App-Eintrag geht nur von Hand. Er heißt „LAB EKG“ (6851349400), die interne Gruppe „intern“ bekommt jeden Build |
| 23.12.2026 | Datenschutz-Manifest: kein Tracking, keine erhobenen Daten; Gründe CA92.1 (eigene Einstellungen), E174.1 und 85F4.1 (freier Speicher prüfen und anzeigen), C617.1 (Zeitstempel eigener Dateien) | abgeglichen mit den Symbolen im Release-Programm; die App hat keinen Netzverkehr |
| 23.12.2026 | Exportkonformität: `ITSAppUsesNonExemptEncryption = false` | nur SHA-256 als Prüfsumme, keine Verschlüsselung |
| 23.12.2026 | H10-Protokoll (Antwort auf den Start, Stopp-Befehl, Fristen) im Kern, in Swift nur CoreBluetooth | Entscheidung vom 18.12.: keine zweite Fassung in Swift; Android bekommt es mit |
| 23.12.2026 | Neu verbinden: iOS hält den Verbindungsversuch ohne Zeitlimit offen, die App bricht ihn nie ab | mit ausgeschaltetem Bildschirm schläft die App, nur ein offener Versuch weckt sie wieder |
| 23.12.2026 | Ohne laufende Aufzeichnung gibt die App den Gurt im Hintergrund frei (EKG stoppen, trennen) und verbindet beim Öffnen neu | sonst bleibt der H10 an, bis die Batterie leer ist (Polar, Known Issues) |
