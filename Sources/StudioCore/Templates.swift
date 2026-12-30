import Foundation

public enum Templates {
    static func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ size: Double, _ c: RGBA, bold: Bool = false, _ a: TextAlign = .left) -> CardElement {
        var e = CardElement(.text, name: s.components(separatedBy: "\n")[0], x: x, y: y, w: w, h: 5)
        e.text = s; e.fontSize = size; e.color = c; e.bold = bold; e.align = a
        e.h = Renderer.textHeight(e)
        return e
    }
    static func shape(_ k: ShapeKind, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: RGBA, radius: Double = 0) -> CardElement {
        var e = CardElement(.shape, name: k.label, x: x, y: y, w: w, h: h)
        e.shape = k; e.color = c; e.cornerRadius = radius
        return e
    }
    static func qr(_ s: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ c: RGBA) -> CardElement {
        var e = CardElement(.qr, name: "QR code", x: x, y: y, w: w, h: w)
        e.text = s; e.color = c
        return e
    }

    public static var all: [CardDocument] { [business, corporate, badge, loyalty, blank] }

    static var business: CardDocument {
        var d = CardDocument(name: "Carte de visite NFC")
        let ink = RGBA(hex: 0x14213D), accent = RGBA(hex: 0xE76F51)
        d.front = CardSide(background: .white, elements: [
            shape(.rectangle, -2, -2, 7, 57.98, accent),
            text("Prénom Nom", 11, 9, 50, 17, ink, bold: true),
            text("Fonction", 11, 17, 50, 10, accent),
            text("+000 00 00 00 00\nadresse@exemple.com\nwww.exemple.com", 11, 33, 45, 8, ink),
            qr("https://www.exemple.com", 62, 30, 17, ink),
            shape(.waves, 70, 7, 9, 9, accent),
        ])
        d.hasBack = true
        d.back = CardSide(background: ink, elements: [
            shape(.waves, 36.8, 13, 12, 12, accent),
            text("Approchez votre téléphone", 10, 31, 65.6, 12, .white, bold: true, .center),
        ])
        return d
    }
    static var corporate: CardDocument {
        var d = CardDocument(name: "Carte professionnelle")
        let navy = RGBA(hex: 0x0B3C49), light = RGBA(hex: 0xD9E8E3)
        d.front = CardSide(background: navy, elements: [
            text("ENTREPRISE", 8, 8, 55, 15, .white, bold: true),
            shape(.line, 8, 17, 18, 0.6, light),
            text("Prénom Nom", 8, 32, 60, 13, .white, bold: true),
            text("Service · Fonction", 8, 39, 60, 9, light),
            shape(.waves, 69, 38, 8, 8, light),
        ])
        return d
    }
    static var badge: CardDocument {
        var d = CardDocument(name: "Badge employé")
        d.portrait = true
        let blue = RGBA(hex: 0x1D4E89), grey = RGBA(hex: 0x55606E)
        d.front = CardSide(background: .white, elements: [
            shape(.rectangle, -2, -2, 57.98, 21, blue),
            text("ENTREPRISE", 5, 7, 43.98, 13, .white, bold: true, .center),
            shape(.rectangle, 14.5, 23, 25, 30, RGBA(hex: 0xDDE3EA), radius: 2),
            text("Photo", 14.5, 36, 25, 9, grey, .center),
            text("Prénom Nom", 4, 57, 45.98, 14, blue, bold: true, .center),
            text("Fonction", 4, 64, 45.98, 9, grey, .center),
            text("Matricule 0001", 4, 75, 45.98, 8, grey, .center),
        ])
        return d
    }
    static var loyalty: CardDocument {
        var d = CardDocument(name: "Carte de fidélité")
        let bg = RGBA(hex: 0x5B2333), cream = RGBA(hex: 0xF7F4F3)
        var els = [text("Votre commerce", 7, 7, 60, 15, cream, bold: true), text("10 passages = 1 cadeau", 7, 15, 60, 9, cream)]
        for i in 0..<10 {
            var c = shape(.ellipse, 8 + CGFloat(i % 5) * 14.5, 25 + CGFloat(i / 5) * 12, 9.5, 9.5, i == 9 ? cream : .clear)
            c.strokeColor = cream; c.strokeWidth = 0.4; c.name = "Case \(i + 1)"
            els.append(c)
        }
        d.front = CardSide(background: bg, elements: els)
        return d
    }
    static var blank: CardDocument { CardDocument(name: "Carte personnalisée") }

    /// Carte de test : cadre à 3 mm, axes, règle graduée et aplats, pour régler le positionnement.
    public static var test: CardDocument {
        var d = CardDocument(name: "Carte de test")
        let k = RGBA.black
        var frame = shape(.rectangle, 3, 3, CR80.long - 6, CR80.short - 6, .clear)
        frame.strokeColor = k; frame.strokeWidth = 0.25
        var els = [frame,
                   shape(.line, CR80.long / 2 - 0.1, 3, 0.2, CR80.short - 6, RGBA(hex: 0x999999)),
                   shape(.line, 3, CR80.short / 2 - 0.1, CR80.long - 6, 0.2, RGBA(hex: 0x999999)),
                   text("HAUT ▲  Carte de test CR80", 6, 5, 60, 9, k, bold: true),
                   text("Le cadre doit être à 3 mm de chaque bord.", 6, 10, 60, 7, k)]
        for (i, h) in [0x00FFFF, 0xFF00FF, 0xFFFF00, 0xFF0000, 0x00FF00, 0x0000FF, 0x000000, 0x808080].enumerated() {
            els.append(shape(.rectangle, 6 + CGFloat(i) * 9, 16, 8, 8, RGBA(hex: UInt32(h))))
        }
        for i in 0...50 { els.append(shape(.line, 6 + CGFloat(i) - 0.05, 32, 0.12, i % 10 == 0 ? 4 : 2, k)) }
        els.append(text("0 – 50 mm", 6, 37, 30, 7, k))
        els.append(qr(AppConfig.name, 64, 31, 14, k))
        d.front = CardSide(background: .white, elements: els)
        return d
    }
}
