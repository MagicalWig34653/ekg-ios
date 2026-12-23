# EKG für iPhone

iPhone-App (SwiftUI) zum Aufzeichnen mit dem Polar H10. Privat, nichts veröffentlicht. Kein Medizinprodukt.

## Was wo gepflegt wird

Dateiformat (Journal, Export, H10-Pakete), Ablauf und Testdaten (MIT-BIH) gibt es **nur** in
[`ekg-karoo`](https://github.com/MagicalWig34653/ekg-karoo) unter `core/`. Dieses Repo bindet es als Submodul
`karoo/` auf einen festen Commit ein. Entscheidungen dazu: `karoo/docs/entscheidungen.md`.

Neuen Kern übernehmen: `git -C karoo fetch && git -C karoo checkout <commit>`, testen, committen.

## Bauen und testen

```
git clone --recurse-submodules https://github.com/MagicalWig34653/ekg-ios.git
. tools/java-home.sh && ~/Development/orchestrator/tools/sparsam karoo/gradlew -p . :core:test
python3 -I ~/Development/orchestrator/tools/sim-sperre.py -- ~/Development/orchestrator/tools/sparsam tools/ios-e2e.sh
```

In Xcode: `cd ios && xcodegen generate`, dann `EKG.xcodeproj` öffnen. Inventar der Ansichten: `docs/inventar-iphone.md`.

CI braucht Lesezugriff auf `ekg-karoo` (nur lesender Deploy-Key, Secret `KAROO_DEPLOY_KEY`). **Noch nicht eingerichtet**,
bis dahin werden die CI-Jobs übersprungen. Lino hat den Zugang am 20.12.2026 freigegeben (Frage EF865508); am
21.12.2026 hat der Auto-Modus das Anlegen durch einen Agenten blockiert. Einrichten (selbst im Terminal ausführen):

```
ssh-keygen -q -t ed25519 -N '' -C ekg-ios-ci -f /tmp/ekg-ci
gh repo deploy-key add /tmp/ekg-ci.pub -R MagicalWig34653/ekg-karoo -t 'ekg-ios CI (read-only)'
gh secret set KAROO_DEPLOY_KEY -R MagicalWig34653/ekg-ios < /tmp/ekg-ci
rm /tmp/ekg-ci /tmp/ekg-ci.pub
gh variable set KAROO_KEY_SET -R MagicalWig34653/ekg-ios -b true
gh workflow run CI -R MagicalWig34653/ekg-ios
```

## TestFlight (nur intern)

```
~/Development/orchestrator/tools/sparsam tools/testflight.sh archive <Build-Nummer>
tools/testflight.sh upload
```

`upload` geht nur mit Freigabe des Upload-Tors für genau dieses Archiv. App-Eintrag in App Store Connect: „LAB EKG“ (6851349400), Gruppe „intern“.
Text für „Was testen“: `docs/testflight/was-testen-de.txt`. Entscheidungen: `docs/entscheidungen.md`.

## Offen

- Nichts auf einem echten iPhone und nichts am H10 geprüft. Der Bluetooth-Weg ist gegen die Polar-Doku abgeglichen, was am Gurt
  zu prüfen bleibt, steht in `docs/bluetooth-h10.md`.
- Vorgetäuscht nur im Debug-Bau (`ios/EKG/DebugOptions.swift`): Bluetooth-Zustände, gefundener Gurt, Gurtverlust,
  gescheiterter und langsamer Export, hell/dunkel.
- Größte Schriftstufen und VoiceOver nicht geprüft.
