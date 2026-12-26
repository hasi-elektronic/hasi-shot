import Foundation

/// Ergebnis der Texterkennung mit Wortrahmen — Grundlage für „Text scannen“ wie im Snipping Tool:
/// Wörter im Bild markieren, auswählen, kopieren und sensible Stellen schnell schwärzen.
/// Koordinaten wie bei den Annotationen: Punkte, Ursprung oben links.
public struct OcrWord: Equatable {
    public var text: String
    public var box: CGRect
    public init(text: String, box: CGRect) { self.text = text; self.box = box }
}

public struct OcrLine: Equatable {
    public var words: [OcrWord]
    public init(words: [OcrWord]) { self.words = words }

    /// Wörter mit je einem Leerzeichen — so wie sie auch die Schwärzen-Suche sieht.
    public var text: String { words.map(\.text).joined(separator: " ") }

    public var box: CGRect { words.map(\.box).reduce(CGRect.null) { $0.union($1) } }
}

/// Position eines Worts: Zeile und Wort in der Zeile.
public struct WordRef: Hashable, Comparable {
    public var line: Int
    public var word: Int
    public init(line: Int, word: Int) { self.line = line; self.word = word }
    public static func < (a: WordRef, b: WordRef) -> Bool { (a.line, a.word) < (b.line, b.word) }
}

public enum RedactionKind: CaseIterable {
    case email, phone, iban

    public var title: String {
        switch self {
        case .email: return "E-Mail-Adressen"
        case .phone: return "Telefonnummern"
        case .iban: return "IBAN"
        }
    }
}

public struct OcrResult: Equatable {
    /// In Lesereihenfolge: oben nach unten, innerhalb einer Zeile links nach rechts.
    public private(set) var lines: [OcrLine]

    public init(lines: [OcrLine]) {
        self.lines = lines
            .filter { !$0.words.isEmpty }
            .map { OcrLine(words: $0.words.sorted { $0.box.minX < $1.box.minX }) }
            .sorted { a, b in
                // Gleiche Höhe (Mitten liegen innerhalb der halben Zeilenhöhe): links vor rechts.
                let ba = a.box, bb = b.box
                if abs(ba.midY - bb.midY) < min(ba.height, bb.height) / 2 { return ba.minX < bb.minX }
                return ba.midY < bb.midY
            }
    }

    public var isEmpty: Bool { lines.isEmpty }

    public var allWords: [WordRef] {
        lines.enumerated().flatMap { l, line in line.words.indices.map { WordRef(line: l, word: $0) } }
    }

    public func word(_ ref: WordRef) -> OcrWord? {
        guard lines.indices.contains(ref.line), lines[ref.line].words.indices.contains(ref.word) else { return nil }
        return lines[ref.line].words[ref.word]
    }

    /// Wort unter dem Punkt (mit kleiner Toleranz), sonst nil.
    public func word(at p: CGPoint, tolerance: CGFloat = 3) -> WordRef? {
        allWords.first { word($0)?.box.insetBy(dx: -tolerance, dy: -tolerance).contains(p) == true }
    }

    /// Wörter, die das gezogene Rechteck berühren.
    public func words(in rect: CGRect) -> Set<WordRef> {
        let r = rect.standardized
        return Set(allWords.filter { ref in word(ref).map { $0.box.intersects(r) } ?? false })
    }

    /// Alle Wörter der Zeile, in der `ref` liegt (Doppelklick).
    public func line(of ref: WordRef) -> Set<WordRef> {
        guard lines.indices.contains(ref.line) else { return [] }
        return Set(lines[ref.line].words.indices.map { WordRef(line: ref.line, word: $0) })
    }

    /// Text der Auswahl: Wörter einer Zeile mit Leerzeichen, Zeilen mit Zeilenumbruch.
    public func text(of selection: Set<WordRef>) -> String {
        let sorted = selection.sorted()
        var out: [String] = []
        var currentLine = -1
        var current: [String] = []
        for ref in sorted {
            guard let w = word(ref) else { continue }
            if ref.line != currentLine {
                if !current.isEmpty { out.append(current.joined(separator: " ")) }
                current = []
                currentLine = ref.line
            }
            current.append(w.text)
        }
        if !current.isEmpty { out.append(current.joined(separator: " ")) }
        return out.joined(separator: "\n")
    }

    public var allText: String { lines.map(\.text).joined(separator: "\n") }

    // MARK: Schnell schwärzen

    /// Wörter, die zu einem Treffer der gewählten Arten gehören.
    public func sensitiveWords(_ kinds: Set<RedactionKind>) -> Set<WordRef> {
        var result = Set<WordRef>()
        for (l, line) in lines.enumerated() {
            // Zeichenbereich (UTF-16) jedes Worts in der zusammengesetzten Zeile.
            var ranges: [NSRange] = []
            var pos = 0
            for w in line.words {
                let len = (w.text as NSString).length
                ranges.append(NSRange(location: pos, length: len))
                pos += len + 1
            }
            for match in Self.matches(in: line.text, kinds: kinds) {
                for (i, r) in ranges.enumerated() where NSIntersectionRange(r, match).length > 0 {
                    result.insert(WordRef(line: l, word: i))
                }
            }
        }
        return result
    }

    /// Rechtecke zum Abdecken: benachbarte Wörter einer Zeile werden zu einem Balken zusammengefasst.
    public func redactionBoxes(for selection: Set<WordRef>, padding: CGFloat = 2) -> [CGRect] {
        var boxes: [CGRect] = []
        for (l, line) in lines.enumerated() {
            var run: CGRect?
            for i in line.words.indices {
                if selection.contains(WordRef(line: l, word: i)) {
                    run = (run ?? .null).union(line.words[i].box)
                } else if let r = run {
                    boxes.append(r.insetBy(dx: -padding, dy: -padding)); run = nil
                }
            }
            if let r = run { boxes.append(r.insetBy(dx: -padding, dy: -padding)) }
        }
        return boxes
    }

    // MARK: Muster

    static let emailPattern = try! NSRegularExpression(pattern: "[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}")
    /// Deutsche und internationale Schreibweisen: +49 7042 16391, 07042/16391, 0171-3920000, (07042) 16391.
    static let phonePattern = try! NSRegularExpression(pattern: "(?<![\\w+])(?:\\+|00|0|\\(0)[0-9][0-9 /().\\-]{4,}[0-9]")
    static let datePattern = try! NSRegularExpression(pattern: "^\\(?0?[0-9]{1,2}\\.[0-9]{1,2}\\.[0-9]{2,4}\\)?$")
    static let ibanPattern = try! NSRegularExpression(pattern: "\\b[A-Z]{2}[0-9]{2}(?: ?[A-Z0-9]){11,30}\\b")

    /// Trefferbereiche (UTF-16) in einer Zeile.
    public static func matches(in text: String, kinds: Set<RedactionKind>) -> [NSRange] {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        let emails = emailPattern.matches(in: text, range: all).map(\.range)
        let ibans = ibanPattern.matches(in: text, range: all).map(\.range).filter { r in
            let compact = ns.substring(with: r).replacingOccurrences(of: " ", with: "")
            return (15...34).contains(compact.count)
        }
        // Ziffern in einer IBAN oder E-Mail sind keine Telefonnummer — auch wenn nur Telefon gewählt ist.
        let taken = emails + ibans
        let phones = phonePattern.matches(in: text, range: all).map(\.range).filter { r in
            let candidate = ns.substring(with: r)
            let digits = candidate.filter(\.isNumber).count
            guard (7...15).contains(digits) else { return false }
            let trimmed = candidate.trimmingCharacters(in: .whitespaces)
            if datePattern.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)) != nil { return false }
            return !taken.contains { NSIntersectionRange($0, r).length > 0 }
        }
        var found: [NSRange] = []
        if kinds.contains(.email) { found += emails }
        if kinds.contains(.iban) { found += ibans }
        if kinds.contains(.phone) { found += phones }
        return found
    }
}
