# Plan: Umbenennung in Zipwerk (Version 2.0.0)

> **History, not kept up to date.** Der Plan der Umbenennung, umgesetzt mit Version 2.0.0.

Stand 2026-11-28. Noch nichts davon ist umgesetzt.

## Entscheidungen

| Was | Alt | Neu |
|---|---|---|
| Produktname | 7-Zip (Anzeige „7-Zip 26.06 for macOS 1.3.2“) | **Zipwerk** (Anzeige „Zipwerk 2.0.0“) |
| Untertitel | – | „Native Archive Manager for macOS, powered by 7-Zip“ (README, GitHub-Beschreibung, Release-Notizen) |
| Engine-Version | im Namen | nur im Über-Dialog („basiert auf 7-Zip 26.06 von Igor Pavlov“) und in den Release-Notizen |
| App | `7-Zip.app` | `Zipwerk.app` |
| Bundle-IDs | `com.yrambler2001.7zip[.…]` | `io.github.eggi36.zipwerk[.…]` |
| Erweiterungen | `….FinderSync`, `….QuickLook`, `….QuickActionExtract`, `….QuickActionCompress` | gleiche Namen unter dem neuen Präfix |
| URL-Schema | `sevenzip://` | `zipwerk://` |
| Log-Subsystem | `com.yrambler2001.7zip` | `io.github.eggi36.zipwerk` |
| Disk-Image | `7-Zip-26.06-macOS-1.3.2.dmg` | `Zipwerk-2.0.0.dmg` |
| Repo | `eggi36/7zip-macos` (als Fork geführt) | `eggi36/zipwerk`, vom Fork-Netz gelöst |

Version 2.0.0, weil der Wechsel der Bundle-IDs für Nutzer sichtbar bricht: Einstellungen,
Erweiterungen und Dateizuordnungen hängen an der ID.

## Was bleibt

- `C/`, `CPP/`, `Asm/`, `DOC/` unverändert. Die Engine heißt weiter 7-Zip, `UPSTREAM_VERSION` bleibt.
- Engine-Begriffe bleiben: das Format 7z, Temp-Dateien `7z*`, „7-Zip is free software“ im
  Über-Dialog (das meint die Engine), Copyright Igor Pavlov, LGPL/BSD/unRAR-Hinweise.
- Das App-Icon ist eigene Grafik (`make-mac-icons.swift`), kein 7-Zip-Logo; es kann bleiben.
- Die Parität mit 7zFM bleibt die Spezifikation. Nur der angezeigte Programmname weicht ab; das
  wird in `docs/parity.md` als bewusste Abweichung vermerkt.

## Schritte

Ein Branch `mac/zipwerk`, in Commits je Schritt. Nichts wird vor Schritt 8 veröffentlicht.

### 1. Eine Stelle für den Namen

- Neu `Mac/App/Support/Brand.swift`: `Brand.name = "Zipwerk"`, `Brand.bundlePrefix`,
  `Brand.urlScheme`, `Brand.logSubsystem`, `Brand.legacyBundleID = "com.yrambler2001.7zip"`.
  Wird mit den Erweiterungen geteilt (wie `ExtensionHandoff.swift` in `project.yml`).
- `PortVersion.displayName` → „Zipwerk 2.0.0“; die Engine-Version steht nicht im Namen.

### 2. Bundle-IDs, Produktname, Entitlements

- `Mac/project.yml`: `PRODUCT_NAME` 7-Zip → Zipwerk, alle `bundleId`/`PRODUCT_BUNDLE_IDENTIFIER`,
  die beiden `shared-preference.read-only`-Einträge (FinderSync, QuickAction).
- Alle 52 Dateien mit `com.yrambler2001…` (App/Integration 12, Tests 20, Core 4, Skripte 2, Doku 2, …)
  auf `Brand`/neues Präfix umstellen. Test-IDs (`-host`, `-p1`, `-p2`, `.tests…`) ebenso.
- `Info.plist`s: `CFBundleName`/`CFBundleDisplayName`, Services-Titel („Zipwerk: Hier entpacken“ …),
  Quick-Action-Namen („Mit Zipwerk komprimieren“), `CFBundleURLSchemes` → `zipwerk`.
- Core: `SZSettings.mm`, `SZError.mm` (Fehler-Domain), `Core/Platform`, `Core/include`.

### 3. Sichtbare Texte

- Literale „7-Zip“ in App und Erweiterungen (rund 85 Stellen): Fenster- und Meldungstitel,
  Fortschrittsfenster, Finder-Untermenü „7-Zip“ (`FinderMenuModel.swift:158`), Toolbar-Knopf,
  Optionen („Zipwerk in das Kontextmenü integrieren“), System-Seite („Zipwerk zuordnen mit:“).
  Jeweils über `Brand.name`.
- Übersetzte Texte aus `Lang/*.txt` und den .rc-Ressourcen enthalten „7-Zip“ in allen Sprachen.
  `SZLang` ersetzt im Programmnamen-Sinn „7-Zip“ durch `Brand.name`, mit einer kurzen
  Ausnahmeliste (Engine-Texte wie 2901 „7-Zip is free software“). Upstream-Dateien bleiben
  unberührt.
- Über-Dialog: „Zipwerk“ groß, darunter „basiert auf 7-Zip 26.06 von Igor Pavlov“, die
  Lizenzzeilen wie bisher, Link zum Repo `eggi36/zipwerk`.
- Erkennung „anderes 7-Zip“ in der System-Seite (`isOther7Zip`) erkennt künftig auch die alte
  `7-Zip.app` dieses Ports als fremd.

### 4. Umzug für bestehende Nutzer (wichtigster Schritt)

Neu `Mac/App/Integration/LegacyMigration.swift`, läuft einmal beim ersten Start von Zipwerk:

1. **Einstellungen**: Ist die neue Domain leer und `com.yrambler2001.7zip` vorhanden, alle Werte
   kopieren (Panels, Verlauf, Optionen, Kontextmenü-Auswahl, Quick-Look-Einstellungen). Das
   URL-Geheimnis wird **nicht** kopiert, sondern neu erzeugt (neues Schema, neue Domain).
   Merker `Migration.FromLegacy = 1`. Die alte Domain bleibt unangetastet (Rückweg).
2. **Dateizuordnungen**: Für jede der 40 Endungen, deren Standard-App die alte ID ist, Zipwerk
   als Standard setzen (`NSWorkspace.setDefaultApplication`, wie die System-Seite es schon tut).
3. **Alte App**: Liegt `com.yrambler2001.7zip` noch irgendwo (Launch Services), einmal fragen:
   „Die alte 7-Zip-App ist noch installiert. Ihre Finder-Erweiterungen würden ein zweites Menü
   zeigen. In den Papierkorb legen?“ Ja → Papierkorb und `pluginkit -e ignore` für ihre vier
   Erweiterungen; Nein → nur deren Erweiterungen abschalten.
4. **Erweiterungen**: Die vorhandene `FirstLaunchIntegration` meldet die neuen vier an und
   aktiviert die Finder-Erweiterung, wenn die alte aktiv war.
5. Unit-Tests mit einer Test-Domain (kopiert, überschreibt nichts, läuft nur einmal, Geheimnis
   neu) und ein App-Host-Test für die Zuordnungen.

### 5. Skripte, CI, Release

- `package.sh`, `version.sh`, `release-notes.sh`, `bump-version.sh` (auch der Changelog-Link, der
  noch auf `yrambler2001` zeigt), `finderext-registration.sh`, `test.sh`, `showcase.sh`.
- `Mac/VERSION`: `PORT_VERSION = 2.0.0`; Anzeige-Name aus `Brand`.
- `.github/workflows/*.yml` und `check-hygiene.sh` (Namen, Pfade, Disk-Image-Name).
- `.github/ISSUE_TEMPLATE/config.yml`: Sicherheitsmeldungen an `eggi36/zipwerk`.

### 6. Doku und Bilder

- `README.md`: Titel „Zipwerk“, Untertitel „Native Archive Manager for macOS, powered by 7-Zip“, Herkunft (Fork von yrambler2001/7zip-macos, Engine 7-Zip),
  Abschnitt „Umstieg von 7-Zip for macOS 1.x“.
- `docs/*.md`, `CLAUDE.md`, `ai/README.md` und `ai/HANDOFF.md`: Name, Pfade, Befehle. Die
  übrigen `ai/`-Dokumente sind Projektgeschichte und bleiben, wie sie sind; ein Satz in `ai/README.md`
  erklärt die Umbenennung.
- `docs/images/*.avif` mit `showcase.sh` neu aufnehmen (Titelleisten und Menüs zeigen den neuen
  Namen), auf Benutzernamen prüfen.
- `CHANGELOG.md`: Abschnitt 2.0.0 mit „Umbenannt in Zipwerk“ und den Migrationshinweisen.

### 7. Prüfen

- `Mac/scripts/verify.sh`: alle Suiten inklusive UI-Tests.
- Von Hand auf diesem Mac: 1.3.2 installiert lassen, Zipwerk-Build starten. Erwartet: Einstellungen
  übernommen, Frage nach der alten App, genau ein Finder-Menü „Zipwerk“, auch auf einem Netzlaufwerk,
  Doppelklick auf .7z öffnet Zipwerk, Quick Look und beide Quick Actions gehen.
- `git grep yrambler2001` darf nur noch Herkunftsangaben, `ai/`-Geschichte und
  `Brand.legacyBundleID` finden.

### 8. GitHub und Veröffentlichung (erst nach deinem OK)

1. Repo umbenennen: `eggi36/7zip-macos` → `eggi36/zipwerk` (GitHub leitet alte Links weiter).
2. Vom Fork-Netz lösen: in den Repo-Einstellungen („Leave fork network“), falls angeboten,
   sonst über den GitHub-Support.
3. Lokale Remote-URL anpassen; der lokale Ordner kann bleiben oder umbenannt werden.
4. Tag `v2.0.0` → Release „Zipwerk 2.0.0“ mit `Zipwerk-2.0.0.dmg`.
5. Optional: ein letztes 1.3.3 ist nicht nötig; die 1.3.2-Release-Notiz bekommt den Hinweis
   „Weiter als Zipwerk“.

## Risiken

- **Zwei Menüs im Finder**, solange alte und neue App installiert sind. Deshalb Schritt 4.3.
- **Verlorene Einstellungen**, wenn jemand die alte Domain vorher löscht. Dann startet Zipwerk mit
  Standardwerten; kein Datenverlust an Archiven.
- **Auffindbarkeit**: Die Suche nach „7-Zip Mac“ trifft den neuen Namen schlechter. Untertitel,
  README-Einleitung und Repo-Beschreibung nennen 7-Zip deshalb ausdrücklich.
- **Marke**: Ob „Zipwerk“ eingetragen ist, ist ungeprüft (DPMA/TMview).

## Aufwand

Grob ein bis zwei Arbeitstage Agentenzeit, davon der größte Teil in Schritt 3 (Texte, Lang-Ersetzung)
und Schritt 4 (Umzug mit Tests); dazu ein Durchlauf der UI-Tests und die Bilder.
