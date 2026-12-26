import AppKit

public enum AnnotationRenderer {
    /// scale = Pixel pro Punkt (1 oder 2). Ergebnis: NSImage mit NSBitmapImageRep in Pixelgröße von `base`.
    public static func render(base: CGImage, annotations: [Annotation], scale: CGFloat, watermark: String? = nil) -> NSImage {
        let pixelW = base.width, pixelH = base.height
        let pointSize = CGSize(width: CGFloat(pixelW) / scale, height: CGFloat(pixelH) / scale)
        let fallback = NSImage(cgImage: base, size: pointSize)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pixelW, height: pixelH, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return fallback }
        ctx.translateBy(x: 0, y: CGFloat(pixelH))
        ctx.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        AnnotationDrawing.drawScene(base: base, pointSize: pointSize, annotations: annotations, watermark: watermark)
        NSGraphicsContext.restoreGraphicsState()
        guard let cg = ctx.makeImage() else { return fallback }
        let rep = NSBitmapImageRep(cgImage: cg)
        rep.size = pointSize
        let image = NSImage(size: pointSize)
        image.addRepresentation(rep)
        return image
    }
}
