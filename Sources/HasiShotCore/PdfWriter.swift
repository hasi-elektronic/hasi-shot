import Foundation

/// Minimaler PDF-Writer für die Schritt-für-Schritt-Anleitung: A4, Helvetica, JPEG-Bilder. Keine Abhängigkeiten.
public enum PdfWriter {
    public struct Image {
        public var jpeg: Data
        public var width: Int
        public var height: Int
        public init(jpeg: Data, width: Int, height: Int) { self.jpeg = jpeg; self.width = width; self.height = height }
    }

    public struct Step {
        public var caption: String
        public var image: Image
        public init(caption: String, image: Image) { self.caption = caption; self.image = image }
    }

    public struct Document {
        public var title: String
        public var subtitle: String
        public var footer: String
        public var logo: Image?
        public var steps: [Step]
        public init(title: String, subtitle: String, footer: String, logo: Image? = nil, steps: [Step]) {
            self.title = title; self.subtitle = subtitle; self.footer = footer; self.logo = logo; self.steps = steps
        }
    }

    static let pageWidth: Double = 595, pageHeight: Double = 842, margin: Double = 40
    static var contentWidth: Double { pageWidth - 2 * margin }
    static let maxImageHeight: Double = 420
    static let bottomLimit: Double = 60

    /// Erzeugt das fertige PDF.
    public static func render(_ doc: Document) -> Data {
        var objects: [Data] = []          // 1-basiert: Index+1 = Objektnummer
        func add(_ s: String) -> Int { objects.append(Data(s.utf8)); return objects.count }
        func add(_ d: Data) -> Int { objects.append(d); return objects.count }

        let catalogIndex = add("<< /Type /Catalog /Pages 2 0 R >>")
        _ = catalogIndex
        let pagesPlaceholder = add("")   // Objekt 2, wird am Ende ersetzt
        let fontRegular = add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
        let fontBold = add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>")

        func addImage(_ image: Image) -> Int {
            var d = Data("<< /Type /XObject /Subtype /Image /Width \(image.width) /Height \(image.height) /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length \(image.jpeg.count) >>\nstream\n".utf8)
            d.append(image.jpeg)
            d.append(Data("\nendstream".utf8))
            return add(d)
        }
        let logoObject = doc.logo.map(addImage)
        let stepObjects = doc.steps.map { addImage($0.image) }

        // Seiten layouten (Text/Bild-Befehle sammeln), Seitenzahlen erst danach bekannt
        struct Page { var content = ""; var images: [Int: Int] = [:] } // Name-Index → Objekt
        var pages: [Page] = [Page()]
        var y = pageHeight - margin
        var imageCounter = 0

        func text(_ s: String, x: Double, y: Double, size: Double, bold: Bool = false, gray: Bool = false) {
            let color = gray ? "0.45 0.45 0.45 rg " : "0 0 0 rg "
            pages[pages.count - 1].content += "BT \(color)/\(bold ? "F2" : "F1") \(fmt(size)) Tf \(fmt(x)) \(fmt(y)) Td (\(escape(s))) Tj ET\n"
        }
        func drawImage(object: Int, x: Double, y: Double, w: Double, h: Double) {
            imageCounter += 1
            pages[pages.count - 1].images[imageCounter] = object
            pages[pages.count - 1].content += "q \(fmt(w)) 0 0 \(fmt(h)) \(fmt(x)) \(fmt(y)) cm /Im\(imageCounter) Do Q\n"
        }
        func line(y: Double) { pages[pages.count - 1].content += "0.75 0.75 0.75 RG 0.5 w \(fmt(margin)) \(fmt(y)) m \(fmt(pageWidth - margin)) \(fmt(y)) l S\n" }
        func newPage() { pages.append(Page()); y = pageHeight - margin }

        // Kopf
        var titleX = margin
        if let logoObject, let logo = doc.logo {
            let side = 36.0
            let w = side, h = side * Double(logo.height) / Double(max(1, logo.width))
            drawImage(object: logoObject, x: margin, y: y - h, w: w, h: h)
            titleX = margin + side + 12
        }
        text(doc.title.isEmpty ? "Anleitung" : doc.title, x: titleX, y: y - 22, size: 20, bold: true)
        text(doc.subtitle, x: titleX, y: y - 38, size: 10, gray: true)
        y -= 52
        line(y: y)
        y -= 18

        // Schritte
        for (index, step) in doc.steps.enumerated() {
            let captionLines = wrap(step.caption, size: 11, width: contentWidth)
            var imageW = contentWidth
            var imageH = imageW * Double(step.image.height) / Double(max(1, step.image.width))
            if imageH > maxImageHeight { imageH = maxImageHeight; imageW = imageH * Double(step.image.width) / Double(max(1, step.image.height)) }
            let textHeight = 16 + Double(captionLines.count) * 14 + 8
            let available = y - textHeight - 22 - bottomLimit
            if y - (textHeight + imageH + 22) < bottomLimit {
                if available >= 220 {   // Bild verkleinern statt halbe Seite leer lassen
                    imageW = imageW * available / imageH
                    imageH = available
                } else if y < pageHeight - margin - 1 {
                    newPage()
                }
            }
            text("Schritt \(index + 1)", x: margin, y: y - 12, size: 12, bold: true)
            y -= 16
            for lineText in captionLines { text(lineText, x: margin, y: y - 11, size: 11); y -= 14 }
            y -= 8
            drawImage(object: stepObjects[index], x: margin, y: y - imageH, w: imageW, h: imageH)
            y -= imageH + 22
        }

        // Fußzeilen und Seitenobjekte
        let total = pages.count
        var pageObjects: [Int] = []
        for (i, var page) in pages.enumerated() {
            let trimmedFooter = doc.footer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedFooter.isEmpty {
                page.content += "BT 0.45 0.45 0.45 rg /F1 9 Tf \(fmt(margin)) 28 Td (\(escape(trimmedFooter))) Tj ET\n"
            }
            let label = "Seite \(i + 1)/\(total)"
            page.content += "BT 0.45 0.45 0.45 rg /F1 9 Tf \(fmt(pageWidth - margin - textWidth(label, size: 9))) 28 Td (\(escape(label))) Tj ET\n"
            let contentData = Data(page.content.utf8)
            var stream = Data("<< /Length \(contentData.count) >>\nstream\n".utf8)
            stream.append(contentData)
            stream.append(Data("\nendstream".utf8))
            let contentObject = add(stream)
            let xobjects = page.images.sorted { $0.key < $1.key }.map { "/Im\($0.key) \($0.value) 0 R" }.joined(separator: " ")
            let pageObject = add("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 \(fmt(pageWidth)) \(fmt(pageHeight))] /Resources << /Font << /F1 \(fontRegular) 0 R /F2 \(fontBold) 0 R >> /XObject << \(xobjects) >> >> /Contents \(contentObject) 0 R >>")
            pageObjects.append(pageObject)
        }
        objects[pagesPlaceholder - 1] = Data("<< /Type /Pages /Kids [\(pageObjects.map { "\($0) 0 R" }.joined(separator: " "))] /Count \(total) >>".utf8)

        return assemble(objects)
    }

    /// Objekte (1-basiert nummeriert, Objekt 1 = Katalog) zur fertigen PDF-Datei zusammensetzen.
    static func assemble(_ objects: [Data]) -> Data {
        var out = Data("%PDF-1.4\n%\u{E2}\u{E3}\u{CF}\u{D3}\n".utf8)
        var offsets: [Int] = []
        for (i, object) in objects.enumerated() {
            offsets.append(out.count)
            out.append(Data("\(i + 1) 0 obj\n".utf8))
            out.append(object)
            out.append(Data("\nendobj\n".utf8))
        }
        let xrefOffset = out.count
        var xref = "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets { xref += String(format: "%010d 00000 n \n", offset) }
        xref += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xrefOffset)\n%%EOF\n"
        out.append(Data(xref.utf8))
        return out
    }

    // MARK: Screenshot als A4-PDF

    /// Rand rundherum in PDF-Punkten (≈ 1 cm).
    public static let singlePageMargin: Double = 28

    public struct PageLayout: Equatable {
        public var landscape: Bool
        public var pageWidth: Double, pageHeight: Double
        /// Bildrechteck in PDF-Koordinaten (Ursprung unten links).
        public var x: Double, y: Double, width: Double, height: Double
    }

    /// Querformat, wenn das Bild breiter als hoch ist. Nur verkleinern, nie vergrößern; waagerecht mittig, oben bündig.
    public static func a4Layout(pointWidth: Double, pointHeight: Double, margin: Double = singlePageMargin) -> PageLayout {
        let w = max(1, pointWidth), h = max(1, pointHeight)
        let landscape = w > h
        let pageW = landscape ? pageHeight : pageWidth, pageH = landscape ? pageWidth : pageHeight
        let factor = min((pageW - 2 * margin) / w, (pageH - 2 * margin) / h, 1)
        let iw = w * factor, ih = h * factor
        return PageLayout(landscape: landscape, pageWidth: pageW, pageHeight: pageH, x: (pageW - iw) / 2, y: pageH - margin - ih, width: iw, height: ih)
    }

    /// Ein Bild auf einer A4-Seite, verlustfrei (RGB, Flate). `rgb` = 3 Byte je Pixel, zeilenweise von oben.
    /// `pointWidth/Height` = Größe des Bildes in Punkten (1/72 Zoll), daraus ergibt sich die Größe auf dem Blatt.
    public static func singleImagePage(rgb: Data, width: Int, height: Int, pointWidth: Double, pointHeight: Double) -> Data {
        let layout = a4Layout(pointWidth: pointWidth, pointHeight: pointHeight)
        let compressed = zlib(rgb)
        var objects: [Data] = []
        func add(_ s: String) -> Int { objects.append(Data(s.utf8)); return objects.count }
        _ = add("<< /Type /Catalog /Pages 2 0 R >>")
        _ = add("<< /Type /Pages /Kids [3 0 R] /Count 1 >>")
        _ = add("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 \(fmt(layout.pageWidth)) \(fmt(layout.pageHeight))] /Resources << /XObject << /Im1 5 0 R >> >> /Contents 4 0 R >>")
        let content = Data("q \(fmt(layout.width)) 0 0 \(fmt(layout.height)) \(fmt(layout.x)) \(fmt(layout.y)) cm /Im1 Do Q\n".utf8)
        var stream = Data("<< /Length \(content.count) >>\nstream\n".utf8)
        stream.append(content); stream.append(Data("\nendstream".utf8))
        objects.append(stream)
        var image = Data("<< /Type /XObject /Subtype /Image /Width \(width) /Height \(height) /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /Length \(compressed.count) >>\nstream\n".utf8)
        image.append(compressed); image.append(Data("\nendstream".utf8))
        objects.append(image)
        return assemble(objects)
    }

    /// zlib-Format (RFC 1950) für /FlateDecode: Kopf + rohes Deflate + Adler-32.
    static func zlib(_ data: Data) -> Data {
        let deflated = (try? (data as NSData).compressed(using: .zlib) as Data) ?? Data()
        var out = Data([0x78, 0x9C])
        out.append(deflated)
        var a: UInt32 = 1, b: UInt32 = 0
        var index = 0
        let bytes = [UInt8](data)
        while index < bytes.count {   // in Blöcken, damit die Summen nicht überlaufen
            let end = min(index + 5552, bytes.count)
            for i in index..<end { a += UInt32(bytes[i]); b += a }
            a %= 65521; b %= 65521
            index = end
        }
        let adler = (b << 16) | a
        out.append(contentsOf: [UInt8(adler >> 24), UInt8((adler >> 16) & 0xFF), UInt8((adler >> 8) & 0xFF), UInt8(adler & 0xFF)])
        return out
    }

    // MARK: Text-Hilfen

    static func fmt(_ v: Double) -> String { String(format: "%.2f", v) }

    /// WinAnsi-Bytes als PDF-String-Escapes; Zeichen außerhalb Latin-1 werden zu '?'.
    static func escape(_ s: String) -> String {
        var result = ""
        let substituted = s.replacingOccurrences(of: "→", with: "->").replacingOccurrences(of: "←", with: "<-").replacingOccurrences(of: "✓", with: "OK").replacingOccurrences(of: "–", with: "-")
        for scalar in substituted.unicodeScalars {
            let v = scalar.value
            let byte: UInt8
            if v < 128 { byte = UInt8(v) }
            else if let mapped = winAnsi[v] { byte = mapped }
            else if v <= 255 { byte = UInt8(v) }
            else { byte = 63 }
            switch byte {
            case 40: result += "\\("
            case 41: result += "\\)"
            case 92: result += "\\\\"
            case 32..<127: result += String(UnicodeScalar(byte))
            default: result += String(format: "\\%03o", byte)
            }
        }
        return result
    }

    private static let winAnsi: [UInt32: UInt8] = [0x20AC: 0x80, 0x201E: 0x84, 0x2026: 0x85, 0x2013: 0x96, 0x2014: 0x97, 0x201C: 0x93, 0x201D: 0x94, 0x2018: 0x91, 0x2019: 0x92, 0x2022: 0x95, 0x0160: 0x8A, 0x0161: 0x9A, 0x017D: 0x8E, 0x017E: 0x9E, 0x0152: 0x8C, 0x0153: 0x9C]

    /// Näherung der Helvetica-Breite (0,52 em pro Zeichen, schmale Zeichen 0,3).
    static func textWidth(_ s: String, size: Double) -> Double {
        var width = 0.0
        for ch in s {
            switch ch {
            case "i", "l", "j", "t", "f", "I", ".", ",", ":", ";", "'", "|", "!": width += 0.3
            case "m", "w", "M", "W": width += 0.85
            case " ": width += 0.28
            default: width += 0.55
            }
        }
        return width * size
    }

    static func wrap(_ text: String, size: Double, width: Double) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var lines: [String] = []
        var current = ""
        for word in trimmed.split(separator: " ").map(String.init) {
            let candidate = current.isEmpty ? word : current + " " + word
            if textWidth(candidate, size: size) <= width || current.isEmpty { current = candidate } else { lines.append(current); current = word }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }
}
