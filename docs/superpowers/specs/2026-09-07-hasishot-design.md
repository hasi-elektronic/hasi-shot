# HasiShot — Design Spec

**Datum:** 2026-09-07
**Status:** Entwurf, freigegeben
**Ziel:** Mini-Screenshot-App für macOS im Stil von Lightshot. Ein Klick in der Menüleiste, Bereich auswählen, markieren, kopieren oder speichern.

## 1. Anforderungen

### Muss
- Menüleisten-App ohne Dock-Icon (`LSUIElement = true`).
- Linksklick auf das Menüleisten-Icon startet die Aufnahme. Rechtsklick öffnet ein Menü: Aufnehmen, Beenden.
- Bereichsauswahl per Maus über alle angeschlossenen Bildschirme. Esc bricht ab.
- Editor mit Werkzeugen: Pfeil, Rechteck, Linie, Freihand, Text, Unschärfe (Pixelate), nummerierte Marker (1, 2, 3 …).
- Farbauswahl: Rot, Gelb, Grün, Blau, Weiß, Schwarz. Strichstärke: dünn, mittel, dick.
- Undo / Redo (⌘Z / ⌘⇧Z).
- Zwei Ausgabewege: **Kopieren** (Zwischenablage, ⌘C) und **Speichern** (NSSavePanel, ⌘S). Abbrechen mit Esc.
- Export in Originalauflösung (Retina 2x bleibt 2x), PNG.

### Nicht in Version 1
- Globales Tastenkürzel.
- Einstellungsfenster.
- Autostart beim Login.
- Fenster- oder Vollbildaufnahme.
- Code-Signing, Notarisierung, App Store. Die Architektur muss das aber nicht verbauen: kein Private API, ScreenCaptureKit statt CGWindowListCreateImage, alles sandbox-fähig.

## 2. Technische Entscheidung

**Native Swift + AppKit + ScreenCaptureKit.** Verworfen: Electron/Tauri (zu schwer, Native-Bridge nötig), Python/PyObjC (Packaging und Weiterentwicklung schwierig).

- Sprache: Swift 5.9+, macOS 14+ Deployment Target.
- Build: Swift Package (`Package.swift`), keine `.xcodeproj`. `scripts/build-app.sh` erzeugt das `.app`-Bundle und kopiert es nach `/Applications`.
- Keine externen Abhängigkeiten.

## 3. Architektur

Fünf Einheiten mit je einer Aufgabe. Kommunikation nur über die genannten Schnittstellen.

| Einheit | Aufgabe | Schnittstelle | Abhängigkeit |
|---|---|---|---|
| `StatusBarController` | Icon in der Menüleiste, Klick-Handling, Menü | `onCapture: () -> Void` | AppKit |
| `ScreenCapturer` | Screenshot aller Displays, Berechtigungsanfrage | `capture() async throws -> [DisplayCapture]` mit `DisplayCapture { display: NSScreen, image: CGImage }` | ScreenCaptureKit |
| `SelectionOverlay` | Vollbild-Overlay pro Display, Rechteckauswahl, Größenanzeige | `present(captures:, completion: (CGImage?) -> Void)` — liefert das zugeschnittene Bild oder `nil` bei Abbruch | AppKit |
| `AnnotationEditor` | Fenster mit Canvas + Toolbar, hält `AnnotationStore` | `present(image:, completion: (EditorResult) -> Void)` mit `EditorResult = .copy(NSImage) \| .save(NSImage) \| .cancel` | AppKit, Core Graphics, Core Image |
| `Exporter` | Flatten, Zwischenablage, Speichern-Dialog | `copy(_ image: NSImage)`, `save(_ image: NSImage) -> Bool` | AppKit |

### Datenfluss

1. Klick auf Icon → `ScreenCapturer.capture()`.
2. Ergebnis → `SelectionOverlay.present`. Overlay zeigt das eingefrorene Bild jedes Displays halbtransparent abgedunkelt; die Auswahl wird hell dargestellt. Grund: Menüs und Tooltips bleiben sichtbar, das Overlay fotografiert sich nicht selbst.
3. Zugeschnittenes `CGImage` → `AnnotationEditor.present`.
4. `EditorResult` → `Exporter`. Danach schließen alle Fenster, die App wartet in der Menüleiste.

### Einschränkungen im Ablauf
- Auswahl kleiner als 3×3 Punkte wird ignoriert, Overlay bleibt offen.
- Während Overlay oder Editor offen sind, ist ein neuer Klick auf das Icon wirkungslos.

## 4. Datenmodell

```swift
enum Annotation {
  case arrow(from: CGPoint, to: CGPoint, style: Style)
  case rect(CGRect, style: Style)
  case line(from: CGPoint, to: CGPoint, style: Style)
  case freehand(points: [CGPoint], style: Style)
  case text(origin: CGPoint, string: String, color: NSColor, fontSize: CGFloat)
  case blur(CGRect)
  case counter(center: CGPoint, number: Int, color: NSColor)
}

struct Style { var color: NSColor; var lineWidth: CGFloat }
```

Alle Koordinaten sind in **Bildpunkten** (Punkte des zugeschnittenen Bildes, nicht Pixel). Der Renderer skaliert beim Export mit dem `backingScaleFactor`.

`AnnotationStore`:
- `annotations: [Annotation]`, `undoStack`, `redoStack`.
- `add(_:)` leert den Redo-Stack.
- `undo()`, `redo()`, `canUndo`, `canRedo`.
- `nextCounter: Int` — startet bei 1, erhöht sich bei jedem `counter`-Add; Undo eines Counters verringert ihn wieder.

## 5. Editor-Verhalten

- **Layout:** Canvas oben (Bild in 1:1 Punkten, bei Überbreite skaliert auf max. 90 % des Bildschirms), Toolbar unten in einer Zeile.
- **Toolbar links:** 7 Werkzeug-Buttons (SF Symbols). **Mitte:** 6 Farbfelder, 3 Stärke-Buttons. **Rechts:** Undo, Redo, Abbrechen, Speichern, Kopieren.
- **Pfeil / Rechteck / Linie / Blur:** Drücken–Ziehen–Loslassen mit Live-Vorschau. Loslassen erzeugt die Annotation.
- **Freihand:** Jedes `mouseDragged` fügt einen Punkt hinzu.
- **Text:** Klick öffnet ein `NSTextField` an der Stelle; Enter bestätigt, Esc verwirft, leerer Text wird nicht gespeichert. Text bekommt einen weißen Umriss (Stroke), damit er auf jedem Hintergrund lesbar ist.
- **Counter:** Klick setzt einen Kreis (Durchmesser ≈ 24 pt) mit weißer Zahl.
- **Tastatur:** ⌘Z, ⌘⇧Z, ⌘C, ⌘S, Esc. Ziffern 1–7 wechseln das Werkzeug.
- Voreinstellung: Werkzeug Pfeil, Farbe Rot, Stärke mittel, Textgröße 18 pt (Strichstärke dünn/mittel/dick = 2/4/6 pt).

## 6. Rendering und Export

`AnnotationRenderer.render(base: CGImage, annotations: [Annotation], scale: CGFloat) -> NSImage`

Reihenfolge:
1. Basisbild zeichnen.
2. Alle `blur`-Annotationen anwenden (Core Image `CIPixellate`, Skalierung ≈ 12 px), damit darüberliegende Pfeile scharf bleiben.
3. Übrige Annotationen in Einfügereihenfolge zeichnen.

Pfeil: Linie plus gefülltes Dreieck am Endpunkt, Dreiecksgröße proportional zur Strichstärke.

`Exporter.copy` schreibt PNG + TIFF in `NSPasteboard.general`. `Exporter.save` öffnet `NSSavePanel` (Standardname `HasiShot 2026-09-07 14-32-05.png`, Standardordner `~/Desktop`) und schreibt PNG.

## 7. Fehlerbehandlung

| Situation | Verhalten |
|---|---|
| Bildschirmaufnahme nicht erlaubt | `NSAlert` mit Button „Systemeinstellungen öffnen“ (`x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture`). Kein Absturz. |
| `capture()` wirft anderen Fehler | `NSAlert` mit Fehlertext, App bleibt laufen. |
| Speichern abgebrochen | Editor bleibt offen. |
| Schreibfehler beim Speichern | `NSAlert`, Editor bleibt offen. |

## 8. Projektstruktur

```
hasishot/
  Package.swift
  Sources/HasiShot/
    App/        main.swift, AppDelegate.swift, StatusBarController.swift
    Capture/    ScreenCapturer.swift
    Selection/  SelectionOverlayWindow.swift, SelectionView.swift
    Editor/     EditorWindow.swift, CanvasView.swift, ToolbarView.swift, TextEntryField.swift
    Model/      Annotation.swift, AnnotationStore.swift
    Render/     AnnotationRenderer.swift, Exporter.swift
  Tests/HasiShotTests/
    AnnotationStoreTests.swift
    AnnotationRendererTests.swift
    ExporterTests.swift
  Resources/    Info.plist, AppIcon.icns
  scripts/      build-app.sh
  docs/superpowers/specs/
```

## 9. Teststrategie

**Automatisch (`swift test`):**
- `AnnotationStore`: add/undo/redo-Reihenfolge, Redo-Stack wird bei add geleert, Counter zählt hoch und bei Undo wieder runter.
- `AnnotationRenderer`: auf ein einfarbiges Testbild ein Rechteck zeichnen → Pixelproben an Rand und Innenfläche prüfen. Blur-Region unterscheidet sich vom Original, Bereich außerhalb bleibt identisch. Ausgabegröße bei `scale = 2` ist doppelt.
- `Exporter`: PNG-Daten sind gültig und haben die erwartete Pixelgröße. Pasteboard enthält nach `copy` einen PNG-Typ.

**Manuell (mit Screenshots):**
- Icon-Klick, Overlay auf zwei Displays, Esc, Auswahl, alle sieben Werkzeuge, Kopieren in Mail/WhatsApp einfügen, Speichern-Dialog, Berechtigungsdialog beim ersten Start.

## 10. Build und Installation

```bash
swift build -c release
scripts/build-app.sh   # baut .app aus dem Release-Binary, kopiert nach /Applications
```

`build-app.sh` legt `HasiShot.app/Contents/{MacOS,Resources}` an, kopiert Binary, `Info.plist`, Icon, und signiert ad-hoc (`codesign -s -`), damit die Bildschirmaufnahme-Berechtigung zwischen Rebuilds stabiler bleibt.

## 11. Spätere Erweiterung (nicht Teil dieses Specs)

- Globales Tastenkürzel (Carbon `RegisterEventHotKey` oder `NSEvent.addGlobalMonitor`).
- Developer-ID-Signierung + Notarisierung für Weitergabe an andere Nutzer.
- App-Store-Variante: Sandbox aktivieren, `ScreenCaptureKit` bleibt kompatibel.
