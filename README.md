# EKG für iPhone

iPhone-App (SwiftUI), die das EKG eines Brustgurts Polar H10 aufzeichnet, anzeigt und als PDF, EDF+ und CSV exportiert.
Das PDF zeigt den Pulsverlauf und je selbst gesetztem Marker 30 Sekunden Kurve; die App sucht selbst keine Stellen.
Ohne Gurt läuft sie mit deutlich gestempelten Beispieldaten.

**Kein Medizinprodukt.** Die App stellt keine Diagnose und ersetzt keine ärztliche Untersuchung. Bei Beschwerden zum Arzt, im Notfall 112.

| Aufnahme | dunkel | Aufzeichnungen | Ansehen und exportieren |
|---|---|---|---|
| ![Aufnahme, hell](docs/screenshots/recording-light.jpg) | ![Aufnahme, dunkel](docs/screenshots/recording-dark.jpg) | ![Liste](docs/screenshots/list-light.jpg) | ![Eine Aufzeichnung](docs/screenshots/detail-light.jpg) |

Stand: Version 0.1 in der Testphase. Geprüft mit nachgespielten H10-Paketen, noch nicht mit einem echten Gurt.
Die Daten bleiben auf dem iPhone, ins Internet geht die App nie. Nur wenn du Aufzeichnungen vom Karoo holst, spricht sie im WLAN
direkt mit ihm.

## Aufzeichnungen vom Karoo

Was [EKG für den Karoo](https://github.com/MagicalWig34653/ekg-karoo) auf der Fahrt aufgezeichnet hat, holt die App ohne Kabel:

- **Alle, von selbst:** einmal koppeln. Danach kommen neue Aufzeichnungen, sobald beide Apps offen und im selben WLAN sind.
- **Nur eine:** am Karoo die Aufzeichnung öffnen, auf „Ans iPhone übertragen“ tippen und den QR-Code scannen.

Beides beginnt unter „Aufzeichnungen“ oben links mit „Karoo“. Die Verbindung ist verschlüsselt (TLS 1.3), das iPhone prüft den Karoo
am Fingerabdruck aus dem QR-Code. Bricht sie ab, geht es danach an derselben Stelle weiter. Während einer Aufzeichnung ruht das Holen,
im Hintergrund auch. Unterwegs reicht der Persönliche Hotspot des iPhones.

## Aufbau

- `ios/`: die App und ihre Oberflächentests.
- `karoo/`: Submodul [`ekg-karoo`](https://github.com/MagicalWig34653/ekg-karoo). Dateiformat, Ablauf, H10-Protokoll und Testdaten
  gibt es nur dort unter `core/` (Kotlin Multiplatform). Neuen Stand übernehmen: `git -C karoo fetch && git -C karoo checkout <commit>`, testen, committen.
- `docs/entscheidungen.md`: warum etwas so ist. `docs/bluetooth-h10.md`: Abgleich des Funkwegs mit der Polar-Dokumentation.

## Bauen und testen

Gebraucht werden Xcode 27, `xcodegen` und ein JDK 25.

```
git clone --recurse-submodules https://github.com/MagicalWig34653/ekg-ios.git
cd ekg-ios
(cd ios && xcodegen generate && open EKG.xcodeproj)        # in Xcode ansehen
(. tools/java-home.sh && karoo/gradlew -p . :core:test)    # Tests des Kerns
EKG_LOOK=dark tools/ios-e2e.sh                             # Abläufe im Simulator, ohne EKG_LOOK hell
EKG_NIGHT=1 tools/ios-e2e.sh -only-testing:EKGUITests/E2ETests/testTenHourNight   # Langlauf über 10 Stunden
tools/transfer-test.sh                                     # Übertragen gegen den echten Server der Karoo-App
tools/cross-e2e.sh ../ekg-karoo                            # beide Apps zusammen: Karoo im Emulator, iPhone im Simulator
```

Die Bilder der Abläufe liegen danach in `ios/build/shots/`. Auf GitHub richtet sich der Umfang nach den geänderten Dateien (`tools/test_level.py`):

| Stufe | Wann | Was läuft |
|---|---|---|
| Doku | nur `docs/` und `*.md` | Links und Geheimnisse |
| Klein | eine einzelne Ansicht oder Hilfe der App | ihre Tests, nur hell |
| Voll | alles andere, nachts und auf Wunsch (Label `full-tests`) | Kern-Tests und alle Abläufe, hell und dunkel |

Am Ende steht immer der Job `test-scope (docs|small|full)`. Ein Release braucht einen grünen vollen Lauf.

Nur die Bilder der wichtigsten Ansichten, hell und dunkel, ohne Simulator auf dem eigenen Mac:

```
gh workflow run ci.yml                       # Job „Review pictures“, --ref <Zweig> für einen anderen Stand
gh run list -w ci.yml -e workflow_dispatch   # Nummer des Laufs
gh run download <Nummer> -D bilder           # review-pictures-light und -dark, 3 Tage lang
```

Für ein echtes iPhone oder TestFlight kommt das eigene Team in `ios/Signing.xcconfig` (nicht eingecheckt):

```
DEVELOPMENT_TEAM = <Team-ID>
```

`tools/testflight.sh` baut damit das signierte Archiv. Text für „Was testen“: `docs/testflight/was-testen-de.txt`.

## Offen

- Verbinden, Wiederverbinden und lange Aufnahmen am echten H10 (Liste in `docs/bluetooth-h10.md`).
- QR-Code mit der Kamera scannen, echtes WLAN und Persönlicher Hotspot (der Simulator hat keine Kamera und kein eigenes Netz).
- Bedienung mit VoiceOver ist vorbereitet, aber nicht geprüft.
- Vorgetäuscht nur im Debug-Bau (`ios/EKG/DebugOptions.swift`): Bluetooth-Zustände, gefundener Gurt, Gurtverlust, schlechter Kontakt,
  knapper Speicher, unlesbare Datei, gescheiterter und langsamer Export; der QR-Code vor der Kamera und Gründe, warum vom Karoo nichts kommt.

## Lizenz

[AGPL-3.0](LICENSE). Mitgeliefert, mit eigener Lizenz:

- Schriften [B612](https://github.com/polarsys/b612) und [Doto](https://github.com/oliverlalan/Doto): SIL Open Font License 1.1, Texte in `ios/EKG/Fonts/`.
- Beispiel-EKG: Aufnahme 100 der MIT-BIH Arrhythmia Database (PhysioNet), ODC-By 1.0.

„Polar“ und „H10“ sind Marken ihrer Inhaber; dieses Projekt gehört nicht zu Polar.
