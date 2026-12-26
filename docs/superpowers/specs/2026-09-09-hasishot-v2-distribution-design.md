# HasiShot v2 — Verteilung (DMG) und Windows-Version

**Datum:** 2026-09-09 · **Status:** freigegeben.

## Ziel
1. macOS: `HasiShot-<version>.dmg`, Developer-ID-signiert und notarisiert. Auf jedem Mac per Doppelklick installierbar, ohne Gatekeeper-Umwege.
2. Windows: eigenständige App mit gleicher Bedienung (Tray-Icon, F2 / Alt+A, Bereich wählen, markieren, Kopieren/Speichern) als `HasiShot-Setup-<version>.exe`.
3. Beides wird automatisch von GitHub Actions gebaut (`hasi-elektronic/hasi-shot`). Tag `v*` → GitHub Release mit beiden Dateien.

## macOS
- Signatur: „Developer ID Application: …“, Hardened Runtime, Timestamp. Lokal in `build-app.sh` bevorzugt vor „Apple Development“.
- DMG: `scripts/make-dmg.sh` — hdiutil, Inhalt `HasiShot.app` + Symlink `Applications`, DMG signiert, `notarytool submit --wait` mit ASC-API-Key (L7MQCJSNL9), `stapler staple`.
- CI: Zertifikat als base64-.p12 + Passwort, API-Key als base64-.p8 in GitHub Secrets. Temporärer Keychain im Runner.
- Hinweis: Wechsel der Signatur (Apple Development → Developer ID) ändert das Designated Requirement; macOS fragt die Bildschirmaufnahme-Berechtigung einmal erneut.

## Windows (C# / .NET 8 / WPF, `windows/`)
- `HasiShot.Core` (Klassenbibliothek, netstandard-frei, net8.0): `Annotation`-Modell, `AnnotationStore` (Undo/Redo, Counter). Getestet mit xunit.
- `HasiShot.App` (WPF, net8.0-windows): Tray-Icon (WinForms `NotifyIcon`), globale Hotkeys F2 und Alt+A (`RegisterHotKey`), Aufnahme aller Monitore (`Graphics.CopyFromScreen` über den virtuellen Bildschirm, Per-Monitor-V2-DPI), Auswahl-Overlay (randloses Topmost-Fenster, abgedunkelt, Größenlabel, Esc), Editor (Toolbar + Canvas, gleiche 7 Werkzeuge, 6 Farben, 3 Stärken, Strg+Z/Y, Strg+C, Strg+S, Esc), Export über gemeinsamen `DrawingContext`-Renderer in `RenderTargetBitmap` → PNG in Zwischenablage / Datei. Blur = Pixelate 12 px auf Bildkopie.
- Publish: self-contained win-x64, single file. Installer: Inno Setup (`windows/installer/HasiShot.iss`), Autostart-Option, Startmenü-Eintrag.
- Einschränkung: auf dem Mac nur kompilierbar (`EnableWindowsTargeting`), nicht ausführbar. Erster Funktionstest auf einem Windows-PC.

## GitHub Actions (`.github/workflows/release.yml`)
- Job `mac` (macos-latest): swift test, build-app, make-dmg (notarisiert), Artefakt.
- Job `windows` (windows-latest): dotnet test, dotnet publish, iscc, Artefakt.
- Bei Tag `v*`: Release mit beiden Dateien.

## Nicht enthalten
Auto-Update, Einstellungsfenster, Mac App Store, Code-Signing des Windows-Installers (kein Zertifikat; SmartScreen-Hinweis beim ersten Start ist akzeptiert).
