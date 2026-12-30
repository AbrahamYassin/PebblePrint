import StudioCore
import BrandUI
import SwiftUI

extension RGBA {
    var swiftUI: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
    init(_ c: Color) {
        let n = NSColor(c).usingColorSpace(.sRGB) ?? .black
        self.init(n.redComponent, n.greenComponent, n.blueComponent, n.alphaComponent)
    }
}

/// Saisie du lien : le QR code est généré et placé automatiquement.
struct QRPopover: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @FocusState private var focused: Bool
    var body: some View {
        let link = QRLink.normalize(input)
        let matrix = link.flatMap { Renderer.qrMatrix($0) }
        VStack(alignment: .leading, spacing: 10) {
            Text("Votre lien").font(.headline)
            TextField("www.monsite.com", text: $input).textFieldStyle(.roundedBorder).focused($focused).onSubmit(generate)
            if !input.isEmpty && link == nil { Text("Ce lien n'est pas valide.").font(.caption).foregroundStyle(.orange) }
            else if link != nil && matrix == nil { Text("Ce lien est trop long.").font(.caption).foregroundStyle(.orange) }
            else { Text(link ?? "Le QR code est généré automatiquement.").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            Button("Générer le QR code", action: generate).glassButton(prominent: true).disabled(matrix == nil).frame(maxWidth: .infinity)
        }
        .padding(16).frame(width: 290)
        .onAppear { focused = true }
    }
    private func generate() {
        guard let l = QRLink.normalize(input), Renderer.qrMatrix(l) != nil else { return }
        app.addQR(link: l)
        dismiss()
    }
}

struct ToolsPanel: View {
    @EnvironmentObject var app: AppState
    @State private var askLink = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            BrandLogo().frame(width: 180).frame(maxWidth: .infinity).padding(.vertical, 6)
            Text("Ajouter").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                tool("Texte", "textformat") { app.addText() }
                tool("Image", "photo") { app.importImage(background: false) }
                tool("QR code", "qrcode") { askLink = true }
                    .popover(isPresented: $askLink, arrowEdge: .trailing) { QRPopover() }
                tool("Fond", "photo.on.rectangle") { app.importImage(background: true) }
                ForEach(ShapeKind.allCases, id: \.self) { k in tool(k == .waves ? "Ondes" : k.label, icon(k)) { app.addShape(k) } }
            }
            Divider().padding(.vertical, 4)
            Text("Calques").font(.headline)
            if app.side.elements.isEmpty {
                Text("Ajoutez un élément pour commencer.").font(.callout).foregroundStyle(.secondary)
                Spacer()
            } else {
                List(selection: $app.selection) {
                    // Le premier de la liste est au premier plan.
                    ForEach(app.side.elements.reversed()) { e in row(e).tag(e.id) }
                        .onMove { from, to in
                            app.editSide { s in var r = Array(s.elements.reversed()); r.move(fromOffsets: from, toOffset: to); s.elements = r.reversed() }
                        }
                }
                .listStyle(.plain).scrollContentBackground(.hidden).padding(.horizontal, -8)
            }
        }
        .padding(14)
        .safeAreaInset(edge: .bottom) { DonateButton().padding(.bottom, 14) }
    }
    private func row(_ e: CardElement) -> some View {
        HStack(spacing: 6) {
            Image(systemName: e.kind == .text ? "textformat" : e.kind == .image ? "photo" : e.kind == .qr ? "qrcode" : icon(e.shape)).frame(width: 18).foregroundStyle(.secondary)
            Text(e.name).lineLimit(1).opacity(e.hidden ? 0.5 : 1)
            Spacer()
            Button { toggle(e.id) { $0.locked.toggle() } } label: { Image(systemName: e.locked ? "lock.fill" : "lock.open").opacity(e.locked ? 1 : 0.35) }.help(e.locked ? "Déverrouiller" : "Verrouiller")
            Button { toggle(e.id) { $0.hidden.toggle() } } label: { Image(systemName: e.hidden ? "eye.slash" : "eye").opacity(e.hidden ? 1 : 0.35) }.help(e.hidden ? "Afficher" : "Masquer")
        }
        .buttonStyle(.plain)
    }
    private func toggle(_ id: UUID, _ f: (inout CardElement) -> Void) {
        app.editSide { s in if let i = s.elements.firstIndex(where: { $0.id == id }) { f(&s.elements[i]) } }
    }
    private func icon(_ k: ShapeKind) -> String {
        switch k {
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .triangle: "triangle"
        case .line: "line.diagonal"
        case .waves: "wave.3.right"
        }
    }
    private func tool(_ t: String, _ icon: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            VStack(spacing: 5) { Image(systemName: icon).font(.title3).frame(height: 20); Text(t).font(.caption) }
                .frame(maxWidth: .infinity).padding(.vertical, 8).contentShape(Rectangle())
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
        }.buttonStyle(.plain)
    }
}

struct Inspector: View {
    @EnvironmentObject var app: AppState
    private static let families = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if let e = app.selected { element(e) } else { card }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).clipped()
            SuppliesCard()
        }
    }

    @ViewBuilder private var card: some View {
        Section("Carte") {
            TextField("Nom", text: Binding(get: { app.doc.name }, set: { v in app.edit("name") { $0.name = v } }))
            LabeledContent("Format", value: "CR80")
            LabeledContent("Dimensions", value: app.doc.portrait ? "53,98 × 85,60 mm" : "85,60 × 53,98 mm")
        }
        Section(app.isBack ? "Fond du verso" : "Fond du recto") {
            ColorPicker("Couleur", selection: Binding(get: { app.side.background.swiftUI }, set: { v in app.editSide("bg") { $0.background = RGBA(v) } }), supportsOpacity: false)
            HStack {
                Button("Choisir une image…") { app.importImage(background: true) }
                if app.side.backgroundImage != nil { Button("Retirer", role: .destructive) { app.editSide { $0.backgroundImage = nil } } }
            }
        }
        Text("Sélectionnez un élément pour modifier ses propriétés.").font(.callout).foregroundStyle(.secondary)
    }

    /// Liaison vers une propriété de l'élément sélectionné. `fit` recalcule la hauteur du texte.
    private func bind<T>(_ e: CardElement, _ k: WritableKeyPath<CardElement, T>, fit: Bool = false) -> Binding<T> {
        Binding(get: { (app.selected ?? e)[keyPath: k] }, set: { v in
            guard app.selection == e.id else { return }
            app.editSelected("\(k)") { $0[keyPath: k] = v; if fit && $0.kind == .text { $0.h = max(1, Renderer.textHeight($0)) } }
        })
    }
    private func color(_ t: String, _ e: CardElement, _ k: WritableKeyPath<CardElement, RGBA>) -> some View {
        let b = bind(e, k)
        return ColorPicker(t, selection: Binding(get: { b.wrappedValue.swiftUI }, set: { b.wrappedValue = RGBA($0) }))
    }
    private func number(_ t: String, _ b: Binding<Double>, _ unit: String, step: Double = 0.5, in r: ClosedRange<Double> = -200...200) -> some View {
        LabeledContent(t) {
            HStack(spacing: 4) {
                TextField("", value: Binding(get: { b.wrappedValue }, set: { b.wrappedValue = min(max($0, r.lowerBound), r.upperBound) }), format: .number.precision(.fractionLength(0...2)))
                    .labelsHidden().multilineTextAlignment(.trailing).frame(width: 60)
                Text(unit).foregroundStyle(.secondary).frame(width: 24, alignment: .leading)
                Stepper("", value: b, in: r, step: step).labelsHidden()
            }
        }
    }
    private func cg(_ b: Binding<CGFloat>) -> Binding<Double> { Binding(get: { Double(b.wrappedValue) }, set: { b.wrappedValue = CGFloat($0) }) }

    @ViewBuilder private func element(_ e: CardElement) -> some View {
        Section {
            TextField("Nom", text: bind(e, \.name))
            HStack {
                Button { app.duplicateSelected() } label: { Label("Dupliquer", systemImage: "plus.square.on.square") }
                Button(role: .destructive) { app.deleteSelected() } label: { Label("Supprimer", systemImage: "trash") }.disabled(e.locked)
            }
        }
        if e.kind == .text {
            Section("Texte") {
                TextField("Contenu", text: bind(e, \.text, fit: true), axis: .vertical).lineLimit(2...6).labelsHidden()
                Picker("Police", selection: bind(e, \.fontFamily, fit: true)) {
                    ForEach(Self.families, id: \.self) { Text($0).tag($0) }
                    if !Self.families.contains(e.fontFamily) { Text(e.fontFamily).tag(e.fontFamily) }
                }
                number("Taille", bind(e, \.fontSize, fit: true), "pt", step: 1, in: 3...150)
                HStack {
                    Toggle(isOn: bind(e, \.bold, fit: true)) { Image(systemName: "bold") }.toggleStyle(.button).help("Gras")
                    Toggle(isOn: bind(e, \.italic, fit: true)) { Image(systemName: "italic") }.toggleStyle(.button).help("Italique")
                    Spacer()
                    Picker("", selection: bind(e, \.align)) {
                        Image(systemName: "text.alignleft").tag(TextAlign.left)
                        Image(systemName: "text.aligncenter").tag(TextAlign.center)
                        Image(systemName: "text.alignright").tag(TextAlign.right)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 110)
                }
                color("Couleur", e, \.color)
            }
        }
        if e.kind == .qr {
            Section("QR code") {
                TextField("Lien", text: bind(e, \.text)).labelsHidden()
                    .onSubmit { if let l = QRLink.normalize(e.text) { app.editSelected { $0.text = l } } }
                Text("Modifiez le lien : le QR code se met à jour tout seul.").font(.caption).foregroundStyle(.secondary)
                if Renderer.qrMatrix(e.text) == nil { Label("Lien vide ou trop long", systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                if e.w < 12 { Label("Moins de 12 mm : lecture incertaine", systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                color("Couleur", e, \.color)
            }
        }
        if e.kind == .shape {
            Section("Forme") {
                color(e.shape == .waves || e.shape == .line ? "Couleur" : "Remplissage", e, \.color)
                if e.shape != .waves && e.shape != .line {
                    color("Contour", e, \.strokeColor)
                    number("Épaisseur", bind(e, \.strokeWidth), "mm", step: 0.1, in: 0...10)
                }
                if e.shape == .rectangle { number("Arrondi", bind(e, \.cornerRadius), "mm", in: 0...27) }
            }
        }
        if e.kind == .image { Section("Image") { number("Arrondi", bind(e, \.cornerRadius), "mm", in: 0...27) } }
        Section("Position et taille") {
            number("X", cg(bind(e, \.x)), "mm")
            number("Y", cg(bind(e, \.y)), "mm")
            number("Largeur", cg(e.kind == .qr ? square(e) : bind(e, \.w, fit: true)), "mm", in: 0.2...200)
            if e.kind != .qr { number("Hauteur", cg(bind(e, \.h)), "mm", in: 0.2...200) }
            number("Rotation", bind(e, \.rotation), "°", step: 1, in: -360...360)
            HStack {
                Button("Centrer ↔") { app.editSelected { $0.center.x = app.doc.size.width / 2 } }
                Button("Centrer ↕") { app.editSelected { $0.center.y = app.doc.size.height / 2 } }
            }
        }.disabled(e.locked)
        Section("Opacité") {
            HStack { Slider(value: bind(e, \.opacity), in: 0...1); Text("\(Int(e.opacity * 100)) %").monospacedDigit().frame(width: 44) }
        }
    }
    private func square(_ e: CardElement) -> Binding<CGFloat> {
        let b = bind(e, \.w)
        return Binding(get: { b.wrappedValue }, set: { v in app.editSelected("side") { $0.w = v; $0.h = v } })
    }
}
