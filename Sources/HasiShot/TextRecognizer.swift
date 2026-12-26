import AppKit
import HasiShotCore
@preconcurrency import Vision

/// Texterkennung mit Vision (Deutsch/Englisch/Türkisch, genau) — mit Rahmen je Wort für „Text scannen“.
enum TextRecognizer {
    /// `pointSize`: Größe des Bildes in Punkten; die Wortrahmen kommen in diesem System (oben links) zurück.
    static func recognize(in image: CGImage, pointSize: CGSize) async -> OcrResult {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                let lines = observations.compactMap { observation -> OcrLine? in
                    guard let candidate = observation.topCandidates(1).first else { return nil }
                    let words = Self.words(of: candidate, lineBox: observation.boundingBox, size: pointSize)
                    return words.isEmpty ? nil : OcrLine(words: words)
                }
                continuation.resume(returning: OcrResult(lines: lines))
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["de-DE", "en-US", "tr-TR"]
            DispatchQueue.global(qos: .userInitiated).async {
                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                do { try handler.perform([request]) } catch { continuation.resume(returning: OcrResult(lines: [])) }
            }
        }
    }

    /// Zeile an Leerzeichen trennen; Vision liefert für jeden Teilbereich einen eigenen Rahmen.
    private static func words(of candidate: VNRecognizedText, lineBox: CGRect, size: CGSize) -> [OcrWord] {
        let string = candidate.string
        var result: [OcrWord] = []
        var index = string.startIndex
        while index < string.endIndex {
            guard let start = string[index...].firstIndex(where: { !$0.isWhitespace }) else { break }
            let end = string[start...].firstIndex(where: { $0.isWhitespace }) ?? string.endIndex
            let range = start..<end
            let normalized = (try? candidate.boundingBox(for: range))?.boundingBox ?? lineBox
            result.append(OcrWord(text: String(string[range]), box: convert(normalized, size: size)))
            index = end
        }
        return result
    }

    /// Vision: normiert, Ursprung unten links → Punkte, Ursprung oben links.
    private static func convert(_ r: CGRect, size: CGSize) -> CGRect {
        CGRect(x: r.minX * size.width, y: (1 - r.maxY) * size.height, width: r.width * size.width, height: r.height * size.height)
    }
}
