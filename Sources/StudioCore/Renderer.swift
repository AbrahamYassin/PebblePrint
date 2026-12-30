import AppKit
import CoreImage
import UniformTypeIdentifiers

public enum InkMode: String, Codable, CaseIterable { case color, gray, black }

public struct PageSpec: Equatable {
    public var widthPt, heightPt: CGFloat
    public var dpi: Int
    public init(widthPt: CGFloat, heightPt: CGFloat, dpi: Int) { self.widthPt = widthPt; self.heightPt = heightPt; self.dpi = dpi }
    public var pixelWidth: Int { Int((widthPt * CGFloat(dpi) / 72).rounded()) }
    public var pixelHeight: Int { Int((heightPt * CGFloat(dpi) / 72).rounded()) }
    /// Page du pilote Evolis Pebble : 1016 × 648 px à 300 dpi.
    public static let pebble = PageSpec(widthPt: 243.84, heightPt: 155.52, dpi: 300)
}

/// Unique moteur de dessin : éditeur, aperçu, export et impression passent tous par lui.
public enum Renderer {
    private static let images = NSCache<NSUUID, NSImage>()
    private static var qrCache: [String: [[Bool]]] = [:]

    public static func nsImage(_ asset: ImageAsset) -> NSImage? {
        if let i = images.object(forKey: asset.id as NSUUID) { return i }
        guard let i = NSImage(data: asset.data), i.size.width > 0, i.size.height > 0 else { return nil }
        images.setObject(i, forKey: asset.id as NSUUID)
        return i
    }

    /// Matrice du QR code, sans marge. nil si le texte est vide ou trop long.
    public static func qrMatrix(_ text: String) -> [[Bool]]? {
        if text.isEmpty { return nil }
        if let m = qrCache[text] { return m }
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(Data(text.utf8), forKey: "inputMessage")
        f.setValue("M", forKey: "inputCorrectionLevel")
        guard let out = f.outputImage else { return nil }
        let n = Int(out.extent.width)
        var px = [UInt8](repeating: 255, count: n * n * 4)
        CIContext(options: [.workingColorSpace: NSNull()]).render(out, toBitmap: &px, rowBytes: n * 4, bounds: out.extent, format: .RGBA8, colorSpace: nil)
        var m = (0..<n).map { r in (0..<n).map { px[(r * n + $0) * 4] < 128 } }
        // CoreImage ajoute une marge d'un module : on la retire pour maîtriser la taille.
        while let f = m.first, !f.contains(true) { m.removeFirst() }
        while let l = m.last, !l.contains(true) { m.removeLast() }
        guard let lo = m.compactMap({ $0.firstIndex(of: true) }).min(), let hi = m.compactMap({ $0.lastIndex(of: true) }).max() else { return nil }
        m = m.map { Array($0[lo...hi]) }
        if qrCache.count > 200 { qrCache.removeAll() }
        qrCache[text] = m
        return m
    }

    public static func font(_ e: CardElement) -> NSFont {
        var t: NSFontTraitMask = []
        if e.bold { t.insert(.boldFontMask) }
        if e.italic { t.insert(.italicFontMask) }
        let m = NSFontManager.shared
        return m.font(withFamily: e.fontFamily, traits: t, weight: e.bold ? 9 : 5, size: e.fontSize)
            ?? m.font(withFamily: e.fontFamily, traits: [], weight: 5, size: e.fontSize)
            ?? NSFont.systemFont(ofSize: e.fontSize, weight: e.bold ? .bold : .regular)
    }

    static func attributed(_ e: CardElement) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.alignment = e.align == .left ? .left : e.align == .center ? .center : .right
        let c = NSColor(srgbRed: e.color.r, green: e.color.g, blue: e.color.b, alpha: e.color.a)
        return NSAttributedString(string: e.text, attributes: [.font: font(e), .foregroundColor: c, .paragraphStyle: p])
    }

    /// Hauteur en mm nécessaire pour afficher tout le texte dans la largeur actuelle.
    public static func textHeight(_ e: CardElement) -> CGFloat {
        let r = attributed(e).boundingRect(with: CGSize(width: e.w * CR80.pointsPerMM, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
        return ceil(r.height) / CR80.pointsPerMM
    }

    private static func drawImage(_ i: NSImage, in rect: CGRect, _ ctx: CGContext) {
        NSGraphicsContext.saveGraphicsState()
        let g = NSGraphicsContext(cgContext: ctx, flipped: true)
        g.imageInterpolation = .high
        NSGraphicsContext.current = g
        i.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Dessine une face. `ctx` est en mm, origine en haut à gauche, y vers le bas.
    /// Le fond déborde de `bleed` mm pour éviter tout liseré blanc au bord.
    public static func draw(_ side: CardSide, size: CGSize, bleed: CGFloat, sharp: Bool = false, in ctx: CGContext) {
        let full = CGRect(origin: .zero, size: size).insetBy(dx: -bleed, dy: -bleed)
        ctx.saveGState()
        ctx.clip(to: full)
        if sharp { ctx.setShouldAntialias(false) }
        ctx.setFillColor(side.background.cgColor)
        ctx.fill(full)
        if let a = side.backgroundImage, let i = nsImage(a) {
            let s = max(full.width / i.size.width, full.height / i.size.height)
            let w = i.size.width * s, h = i.size.height * s
            drawImage(i, in: CGRect(x: full.midX - w / 2, y: full.midY - h / 2, width: w, height: h), ctx)
        }
        for e in side.elements where !e.hidden { draw(e, in: ctx) }
        ctx.restoreGState()
    }

    private static func draw(_ e: CardElement, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: e.center.x, y: e.center.y)
        ctx.rotate(by: e.rotation * .pi / 180)
        ctx.setAlpha(e.opacity)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { ctx.endTransparencyLayer() }
        let r = CGRect(x: -e.w / 2, y: -e.h / 2, width: e.w, height: e.h)
        switch e.kind {
        case .text:
            // Mise en page en points, pour des métriques identiques à l'écran et à l'impression.
            let k = CR80.pointsPerMM
            ctx.scaleBy(x: 1 / k, y: 1 / k)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            attributed(e).draw(with: CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading])
            NSGraphicsContext.restoreGraphicsState()
        case .image:
            if let a = e.image, let i = nsImage(a) {
                if e.cornerRadius > 0 { ctx.addPath(rounded(r, e.cornerRadius)); ctx.clip() }
                drawImage(i, in: r, ctx)
            }
        case .qr:
            guard let m = qrMatrix(e.text) else { return }
            let s = r.width / CGFloat(m.count)
            ctx.setShouldAntialias(false)
            ctx.setFillColor(e.color.cgColor)
            for (y, row) in m.enumerated() {
                for (x, on) in row.enumerated() where on {
                    ctx.fill(CGRect(x: r.minX + CGFloat(x) * s, y: r.minY + CGFloat(y) * s, width: s, height: s))
                }
            }
        case .shape:
            shape(e, r, ctx)
        }
    }

    private static func rounded(_ r: CGRect, _ radius: Double) -> CGPath {
        let c = min(radius, r.width / 2, r.height / 2)
        return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil)
    }

    private static func shape(_ e: CardElement, _ r: CGRect, _ ctx: CGContext) {
        ctx.setFillColor(e.color.cgColor)
        let path: CGPath
        switch e.shape {
        case .rectangle: path = rounded(r, e.cornerRadius)
        case .ellipse: path = CGPath(ellipseIn: r, transform: nil)
        case .triangle:
            let p = CGMutablePath()
            p.addLines(between: [CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)])
            p.closeSubpath(); path = p
        case .line: ctx.fill(r); return
        case .waves:
            ctx.setStrokeColor(e.color.cgColor)
            ctx.setLineCap(.round)
            let u = min(r.width, r.height)
            ctx.setLineWidth(u * 0.09)
            for i in 1...4 {
                ctx.addArc(center: CGPoint(x: r.midX - u * 0.45, y: r.midY), radius: u * 0.2 * CGFloat(i), startAngle: -.pi / 5, endAngle: .pi / 5, clockwise: false)
                ctx.strokePath()
            }
            return
        }
        ctx.addPath(path); ctx.fillPath()
        if e.strokeWidth > 0 {
            ctx.addPath(path); ctx.setStrokeColor(e.strokeColor.cgColor); ctx.setLineWidth(e.strokeWidth); ctx.strokePath()
        }
    }

    // MARK: Images

    static func bitmap(_ w: Int, _ h: Int) -> CGContext {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.setAllowsFontSmoothing(false)
        return c
    }

    /// Image de la carte seule, au format CR80 exact.
    public static func cardImage(_ doc: CardDocument, back: Bool, dpi: CGFloat) -> CGImage {
        let s = dpi / 25.4, w = Int((doc.size.width * s).rounded()), h = Int((doc.size.height * s).rounded())
        let c = bitmap(w, h)
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: s, y: -s)
        draw(back ? doc.back : doc.front, size: doc.size, bleed: 1, in: c)
        return c.makeImage()!
    }

    /// Image exacte de la page envoyée au pilote : échelle 1:1, carte centrée, décalage en mm.
    public static func pageImage(_ doc: CardDocument, back: Bool, page: PageSpec, ink: InkMode, sharp: Bool, offset: CGPoint, flip: Bool = false) -> CGImage {
        let w = page.pixelWidth, h = page.pixelHeight, s = CGFloat(page.dpi) / 25.4
        let c = bitmap(w, h)
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: s, y: -s)
        c.translateBy(x: CGFloat(w) / s / 2 + offset.x, y: CGFloat(h) / s / 2 + offset.y)
        if doc.portrait != (h > w) { c.rotate(by: -.pi / 2) }
        if flip { c.rotate(by: .pi) }
        c.translateBy(x: -doc.size.width / 2, y: -doc.size.height / 2)
        draw(back ? doc.back : doc.front, size: doc.size, bleed: 6, sharp: sharp, in: c)
        if ink != .color {
            let p = c.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
            for i in stride(from: 0, to: w * h * 4, by: 4) {
                // Même formule et même seuil que le filtre rastertopebble.
                let l = (77 * Int(p[i]) + 150 * Int(p[i + 1]) + 29 * Int(p[i + 2])) >> 8
                let v = ink == .gray ? UInt8(l) : (l < 128 ? 0 : 255)
                p[i] = v; p[i + 1] = v; p[i + 2] = v
            }
        }
        return c.makeImage()!
    }

    /// PDF d'une page contenant l'image pixel pour pixel, aux dimensions de la page du pilote.
    public static func pagePDF(_ image: CGImage, page: PageSpec, title: String) -> Data {
        pdf(size: CGSize(width: page.widthPt, height: page.heightPt), pages: 1, title: title) { ctx, _ in
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: page.widthPt, height: page.heightPt))
        }
    }

    // MARK: Export

    static func pdf(size: CGSize, pages: Int, title: String, _ body: (CGContext, Int) -> Void) -> Data {
        let d = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        let c = CGContext(consumer: CGDataConsumer(data: d)!, mediaBox: &box, [kCGPDFContextTitle: title, kCGPDFContextCreator: AppConfig.name] as CFDictionary)!
        for i in 0..<pages { c.beginPDFPage(nil); body(c, i); c.endPDFPage() }
        c.closePDF()
        return d as Data
    }

    /// PDF vectoriel au format CR80 exact (une page par face).
    public static func exportPDF(_ doc: CardDocument) -> Data {
        let k = CR80.pointsPerMM
        return pdf(size: CGSize(width: doc.size.width * k, height: doc.size.height * k), pages: doc.hasBack ? 2 : 1, title: doc.name) { c, i in
            c.translateBy(x: 0, y: doc.size.height * k); c.scaleBy(x: k, y: -k)
            draw(i == 0 ? doc.front : doc.back, size: doc.size, bleed: 1, in: c)
        }
    }

    public static func png(_ image: CGImage, dpi: CGFloat) -> Data {
        let d = NSMutableData()
        let dst = CGImageDestinationCreateWithData(d, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dst, image, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        CGImageDestinationFinalize(dst)
        return d as Data
    }

    /// Valide un fichier importé et réduit les très grandes images (largement au-delà de 300 dpi).
    public static func importAsset(_ data: Data) -> ImageAsset? {
        guard let i = NSImage(data: data), i.size.width > 0, i.size.height > 0 else { return nil }
        if let src = CGImageSourceCreateWithData(data as CFData, nil),
           let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, max(w, h) > 3000,
           let t = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3000] as CFDictionary) {
            return ImageAsset(data: png(t, dpi: 300))
        }
        return ImageAsset(data: data)
    }
}
