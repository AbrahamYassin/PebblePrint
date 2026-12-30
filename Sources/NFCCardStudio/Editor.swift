import StudioCore
import BrandUI
import SwiftUI

struct EditorView: View {
    @EnvironmentObject var app: AppState
    @State private var zoom = 1.0
    @AppStorage("guides") private var guides = true

    var body: some View {
        VStack(spacing: 12) {
            FacesBar()
            GeometryReader { g in
                let s = app.doc.size
                let scale = max(1, min((g.size.width - 70) / s.width, (g.size.height - 70) / s.height)) * zoom
                ScrollView([.horizontal, .vertical]) {
                    CardCanvas(scale: scale, guides: guides)
                        .frame(width: s.width * scale + 60, height: s.height * scale + 60)
                        .frame(minWidth: g.size.width, minHeight: g.size.height)
                }.scrollIndicators(zoom > 1 ? .automatic : .never)
            }
            .dropDestination(for: URL.self) { urls, _ in urls.forEach { app.addImage($0) }; return !urls.isEmpty }
            HStack(spacing: 14) {
                Picker("", selection: Binding(get: { app.doc.portrait }, set: { app.setPortrait($0) })) {
                    Label("Horizontale", systemImage: "rectangle").tag(false)
                    Label("Verticale", systemImage: "rectangle.portrait").tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize().help("Orientation")
                Toggle("Repères", isOn: $guides).toggleStyle(.checkbox)
                Spacer()
                Image(systemName: "minus.magnifyingglass")
                Slider(value: $zoom, in: 0.5...4).frame(width: 110)
                Button("\(Int(zoom * 100)) %") { zoom = 1 }.buttonStyle(.plain).monospacedDigit().frame(width: 48).help("Ajuster à la fenêtre")
            }
            .padding(.horizontal, 16).frame(height: 46).glassPanel(23)
        }
    }
}

/// Choix recto seul / recto verso, et face en cours de conception.
struct FacesBar: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        HStack(spacing: 16) {
            Picker("", selection: Binding(get: { app.doc.hasBack }, set: { app.setTwoSided($0) })) {
                Text("Recto seul").tag(false); Text("Recto verso").tag(true)
            }.pickerStyle(.segmented).labelsHidden().fixedSize().help("Faces de la carte")
            Spacer()
            face("Recto", back: false)
            if app.doc.hasBack { face("Verso", back: true) }
            else {
                Button { app.setTwoSided(true); app.showBack = true } label: { Label("Ajouter un verso", systemImage: "plus") }.glassButton()
            }
            if app.doc.hasBack {
                Menu {
                    Button("Copier le recto sur le verso") { app.copyFrontToBack() }
                    Button("Échanger recto et verso") { app.swapFaces() }
                } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Actions sur les faces")
            }
        }
        .padding(.horizontal, 16).frame(height: 66).glassPanel(22)
    }
    private func face(_ name: String, back: Bool) -> some View {
        let on = app.isBack == back
        return Button { app.showBack = back } label: {
            HStack(spacing: 8) {
                Image(decorative: Renderer.cardImage(app.doc, back: back, dpi: 60), scale: 2).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 3)).frame(height: 38)
                Text(name).fontWeight(on ? .semibold : .regular)
            }
            .padding(.horizontal, 8).padding(.vertical, 5).contentShape(Rectangle())
            .background(on ? Color.brand.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color.brand : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain).help("Concevoir le \(name.lowercased())")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Carte éditable : dessin par le moteur d'impression, poignées et gestes par-dessus.
struct CardCanvas: View {
    @EnvironmentObject var app: AppState
    var scale: CGFloat
    var guides: Bool
    @State private var drag: Drag?
    @State private var snapX = false
    @State private var snapY = false
    @FocusState private var focused: Bool

    enum Mode { case move, rotate, resize(CGFloat, CGFloat), none }
    struct Drag { var mode: Mode; var origin: CardElement?; var start: CGPoint }

    private let pad: CGFloat = 30
    private static let handles: [(CGFloat, CGFloat)] = [(-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0)]
    private var size: CGSize { app.doc.size }

    var body: some View {
        Canvas { ctx, _ in
            ctx.translateBy(x: pad, y: pad)
            let rect = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
            let card = Path(roundedRect: rect, cornerRadius: CR80.cornerRadius * scale)
            ctx.drawLayer { l in
                l.addFilter(.shadow(color: .black.opacity(0.3), radius: 10, y: 4))
                l.fill(card, with: .color(.white))
            }
            ctx.drawLayer { l in
                l.clip(to: card)
                l.withCGContext { c in
                    c.scaleBy(x: scale, y: scale)
                    Renderer.draw(app.side, size: size, bleed: 1, in: c)
                }
            }
            if guides {
                let m = CR80.safeMargin * scale
                ctx.stroke(Path(rect.insetBy(dx: m, dy: m)), with: .color(.cyan.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            var axes = Path()
            if snapX { axes.move(to: CGPoint(x: rect.midX, y: 0)); axes.addLine(to: CGPoint(x: rect.midX, y: rect.maxY)) }
            if snapY { axes.move(to: CGPoint(x: 0, y: rect.midY)); axes.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
            ctx.stroke(axes, with: .color(.pink), lineWidth: 1)
            if let e = app.selected, !e.hidden { selection(e, ctx) }
        }
        .contentShape(Rectangle())
        .gesture(gesture)
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { k in
            guard app.selection != nil else { return .ignored }
            let d: CGFloat = k.modifiers.contains(.shift) ? 2 : 0.25
            switch k.key {
            case .leftArrow: app.nudge(-d, 0)
            case .rightArrow: app.nudge(d, 0)
            case .upArrow: app.nudge(0, -d)
            default: app.nudge(0, d)
            }
            return .handled
        }
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in app.deleteSelected(); return .handled }
        .onKeyPress(.escape) { app.selection = nil; return .handled }
        .accessibilityLabel("Carte en cours d'édition")
        #if SELFTEST
        .background(GeometryReader { g in
            let _ = (SelfTest.canvas = g.frame(in: .global), SelfTest.scale = scale)
            Color.clear
        })
        #endif
    }

    private func selection(_ e: CardElement, _ ctx: GraphicsContext) {
        var c = ctx
        c.translateBy(x: e.center.x * scale, y: e.center.y * scale)
        c.rotate(by: .degrees(e.rotation))
        let r = CGRect(x: -e.w * scale / 2, y: -e.h * scale / 2, width: e.w * scale, height: e.h * scale)
        c.stroke(Path(r), with: .color(.brand), lineWidth: 1.5)
        guard !e.locked else { return }
        var stem = Path()
        stem.move(to: CGPoint(x: 0, y: r.minY)); stem.addLine(to: CGPoint(x: 0, y: r.minY - 20))
        c.stroke(stem, with: .color(.brand), lineWidth: 1)
        let dots = Self.handles.map { CGPoint(x: $0.0 * r.width / 2, y: $0.1 * r.height / 2) } + [CGPoint(x: 0, y: r.minY - 20)]
        for p in dots {
            let d = Path(ellipseIn: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9))
            c.fill(d, with: .color(.white)); c.stroke(d, with: .color(.brand), lineWidth: 1.5)
        }
    }

    private func mm(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - pad) / scale, y: (p.y - pad) / scale) }

    /// Choisit l'action selon le point cliqué : poignée, élément, ou rien.
    private func begin(_ p: CGPoint) -> Drag {
        if let e = app.selected, !e.locked, !e.hidden {
            let q = e.local(p), t = 8 / scale
            if hypot(q.x, q.y + e.h / 2 + 20 / scale) < t { return Drag(mode: .rotate, origin: e, start: p) }
            // Les coins d'abord : ils priment sur les côtés quand l'élément est petit.
            for (sx, sy) in Self.handles.sorted(by: { abs($0.0 * $0.1) > abs($1.0 * $1.1) })
            where hypot(q.x - sx * e.w / 2, q.y - sy * e.h / 2) < t { return Drag(mode: .resize(sx, sy), origin: e, start: p) }
        }
        let hit = app.side.elements.last { !$0.hidden && !$0.locked && $0.contains(p, tolerance: 2 / scale) }
        app.selection = hit?.id
        return Drag(mode: hit == nil ? .none : .move, origin: hit, start: p)
    }

    private var gesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if drag == nil { focused = true; app.endGesture(); drag = begin(mm(v.startLocation)) }
                guard let d = drag, let o = d.origin, hypot(v.translation.width, v.translation.height) > 1.5 else { return }
                let delta = CGPoint(x: v.translation.width / scale, y: v.translation.height / scale)
                switch d.mode {
                case .none: break
                case .move:
                    var c = CGPoint(x: o.center.x + delta.x, y: o.center.y + delta.y)
                    let t = 5 / scale
                    snapX = abs(c.x - size.width / 2) < t; snapY = abs(c.y - size.height / 2) < t
                    if snapX { c.x = size.width / 2 }
                    if snapY { c.y = size.height / 2 }
                    app.editSelected("drag") { $0.center = c }
                case .rotate:
                    let p = mm(v.location)
                    var a = atan2(p.y - o.center.y, p.x - o.center.x) * 180 / .pi + 90
                    let n = (a / 45).rounded() * 45
                    if abs(a - n) < 4 { a = n }
                    a = a > 180 ? a - 360 : a
                    app.editSelected("drag") { $0.rotation = a }
                case let .resize(sx, sy):
                    app.editSelected("drag") { $0 = o.resized(sx: sx, sy: sy, by: delta) }
                }
            }
            .onEnded { _ in drag = nil; snapX = false; snapY = false; app.endGesture() }
    }
}
