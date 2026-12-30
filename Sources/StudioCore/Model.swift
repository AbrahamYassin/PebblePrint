import AppKit

/// Format CR80, en millimètres.
public enum CR80 {
    public static let long: CGFloat = 85.60
    public static let short: CGFloat = 53.98
    public static let cornerRadius: CGFloat = 3.18
    public static let safeMargin: CGFloat = 3
    public static let pointsPerMM: CGFloat = 72 / 25.4
}

public struct RGBA: Codable, Equatable {
    public var r, g, b, a: Double
    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
    public init(hex: UInt32) {
        self.init(Double(hex >> 16 & 255) / 255, Double(hex >> 8 & 255) / 255, Double(hex & 255) / 255)
    }
    public static let white = RGBA(1, 1, 1), black = RGBA(0, 0, 0), clear = RGBA(0, 0, 0, 0)
    public var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
}

public struct ImageAsset: Codable, Equatable {
    public var id = UUID()
    public var data: Data
    public init(data: Data) { self.data = data }
    // L'identifiant suffit : un contenu importé n'est jamais modifié.
    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

public enum ElementKind: String, Codable { case text, image, shape, qr }
public enum ShapeKind: String, Codable, CaseIterable {
    case rectangle, ellipse, triangle, line, waves
    public var label: String {
        switch self {
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .triangle: "Triangle"
        case .line: "Ligne"
        case .waves: "Ondes sans contact"
        }
    }
}
public enum TextAlign: String, Codable, CaseIterable { case left, center, right }

public struct CardElement: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var kind: ElementKind
    public var name: String
    /// Cadre avant rotation, en mm, origine en haut à gauche de la carte.
    public var x, y, w, h: CGFloat
    public var rotation: Double = 0
    public var opacity: Double = 1
    public var hidden = false
    public var locked = false
    // Texte (ou contenu du QR code)
    public var text = ""
    public var fontFamily = "Helvetica Neue"
    public var fontSize: Double = 12
    public var bold = false
    public var italic = false
    public var align = TextAlign.left
    /// Couleur du texte, du QR code ou du remplissage de la forme.
    public var color = RGBA.black
    public var shape = ShapeKind.rectangle
    public var strokeColor = RGBA.black
    public var strokeWidth: Double = 0
    public var cornerRadius: Double = 0
    public var image: ImageAsset?

    public init(_ kind: ElementKind, name: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) {
        self.kind = kind; self.name = name; self.x = x; self.y = y; self.w = w; self.h = h
    }
    public var center: CGPoint {
        get { CGPoint(x: x + w / 2, y: y + h / 2) }
        set { x = newValue.x - w / 2; y = newValue.y - h / 2 }
    }
    public var frame: CGRect { CGRect(x: x, y: y, width: w, height: h) }
    /// Point de la carte exprimé dans le repère (non tourné) centré sur l'élément.
    public func local(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x - center.x, y: p.y - center.y).rotated(-rotation)
    }
    public func contains(_ p: CGPoint, tolerance: CGFloat = 0) -> Bool {
        let q = local(p)
        return abs(q.x) <= w / 2 + tolerance && abs(q.y) <= h / 2 + tolerance
    }
    /// Redimensionne depuis une poignée (sx, sy ∈ {-1, 0, 1}) en gardant le côté opposé fixe.
    public func resized(sx: CGFloat, sy: CGFloat, by delta: CGPoint) -> CardElement {
        var e = self
        let d = delta.rotated(-rotation)
        var nw = max(1, w + sx * d.x), nh = max(kind == .shape && shape == .line ? 0.2 : 1, h + sy * d.y)
        if kind == .qr || (kind == .image && sx != 0 && sy != 0) {
            let f = sx == 0 ? nh / h : sy == 0 ? nw / w : max(nw / w, nh / h)
            let g = max(f, 1 / min(w, h)); nw = w * g; nh = h * g
        }
        let shift = CGPoint(x: sx * (nw - w) / 2, y: sy * (nh - h) / 2).rotated(rotation)
        let c = center
        e.w = nw; e.h = nh
        e.center = CGPoint(x: c.x + shift.x, y: c.y + shift.y)
        return e
    }
}

public extension CGPoint {
    func rotated(_ degrees: Double) -> CGPoint {
        let a = degrees * .pi / 180
        return CGPoint(x: x * cos(a) - y * sin(a), y: x * sin(a) + y * cos(a))
    }
}

public struct CardSide: Codable, Equatable {
    public var background = RGBA.white
    public var backgroundImage: ImageAsset?
    public var elements: [CardElement] = []
    public init(background: RGBA = .white, elements: [CardElement] = []) { self.background = background; self.elements = elements }
}

public struct CardDocument: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var name: String
    public var portrait = false
    public var hasBack = false
    public var front = CardSide()
    public var back = CardSide()
    public init(name: String) { self.name = name }
    public var size: CGSize {
        portrait ? CGSize(width: CR80.short, height: CR80.long) : CGSize(width: CR80.long, height: CR80.short)
    }
    public func copy(named: String) -> CardDocument { var d = self; d.id = UUID(); d.name = named; return d }
}
