import StudioCore
import BrandUI
import SwiftUI

@MainActor
final class PrintCenter: ObservableObject {
    @Published var printers: [CardPrinter] = []
    @Published var printerName = UserDefaults.standard.string(forKey: "printer") ?? "" { didSet { UserDefaults.standard.set(printerName, forKey: "printer") } }
    @Published var records: [PrintRecord] = []
    @Published var busy = false
    @Published var error: String?
    /// Cartes dont le recto est envoyé et dont le verso reste à imprimer.
    @Published var pendingBack: (doc: CardDocument, count: Int, ids: [UUID])?
    @Published var supplies = Supplies() {
        didSet {
            guard supplies != oldValue else { return }
            do { try store?.save(supplies) } catch { self.error = error.localizedDescription }
        }
    }
    var store: Store? {
        didSet {
            records = (try? store?.records()) ?? []
            if let s = (try? store?.supplies()) ?? nil { supplies = s }
        }
    }

    var printer: CardPrinter? { printers.first { $0.name == printerName } }

    func refresh() async {
        let watched = Set(records.filter { $0.state < 7 }.map(\.printer))
        let (found, states) = await Task.detached {
            (Printing.printers(), Dictionary(uniqueKeysWithValues: watched.map { ($0, Printing.jobStates(printer: $0)) }))
        }.value
        if found != printers { printers = found }
        if printer == nil { printerName = (found.first { $0.isCardPrinter } ?? found.first)?.name ?? "" }
        apply(states)
    }

    /// Met à jour les travaux non terminés ; chaque passage à « terminé » décompte une seule fois.
    func apply(_ states: [String: [Int: Int]]) {
        for i in records.indices where records[i].state < 7 {
            guard let all = states[records[i].printer] else { continue }
            let s = all[records[i].jobID] ?? 0
            if s != records[i].state {
                records[i].state = s
                try? store?.save(records[i])
                if s == 9 { supplies.consume(back: records[i].back) }
            }
        }
    }

    func send(_ doc: CardDocument, back: Bool, count: Int, ink: InkMode, sharp: Bool, offset: CGPoint, flip: Bool) -> [UUID] {
        guard !busy, let p = printer, p.canPrint, let page = p.page else { return [] }
        busy = true
        defer { busy = false }
        var ids: [UUID] = []
        do {
            let image = Renderer.pageImage(doc, back: back, page: page, ink: ink, sharp: sharp, offset: offset, flip: back && flip)
            let pdf = Renderer.pagePDF(image, page: page, title: doc.name)
            // Un travail par carte : on peut annuler les suivantes à tout moment.
            for n in 1...count {
                let title = "\(doc.name) – \(back ? "verso" : "recto")" + (count > 1 ? " \(n)/\(count)" : "")
                let job = try Printing.submit(pdf, title: title, to: p, ink: ink)
                let r = PrintRecord(jobID: job, printer: p.name, title: title, detail: ink.label, back: back)
                records.insert(r, at: 0); ids.append(r.id)
                try store?.save(r)
            }
        } catch { self.error = error.localizedDescription }
        return ids
    }

    func cancel(_ r: PrintRecord) {
        if !Printing.cancel(printer: r.printer, job: r.jobID) { error = "CUPS n'a pas pu annuler le travail n° \(r.jobID)." }
        Task { await refresh() }
    }
}

extension InkMode {
    var label: String { self == .color ? "Couleur" : self == .gray ? "Niveaux de gris" : "Noir seul (ruban noir)" }
}

struct PrintView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var pc: PrintCenter
    @AppStorage("ink") private var ink = InkMode.color
    @AppStorage("sharp") private var sharp = false
    @AppStorage("offsetX") private var dx = 0.0
    @AppStorage("offsetY") private var dy = 0.0
    @AppStorage("flipBack") private var flip = false
    @State private var count = 1
    @State private var both = true
    @State private var previewBack = false
    @State private var test = false

    private var doc: CardDocument { test ? Templates.test : app.doc }
    private var back: Bool { doc.hasBack && previewBack }
    private var page: PageSpec { pc.printer?.isCardPrinter == true ? pc.printer!.page! : .pebble }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 12) {
                    Text("Aperçu exact de la page envoyée").font(.headline)
                    Image(decorative: Renderer.pageImage(doc, back: back, page: page, ink: ink, sharp: sharp, offset: CGPoint(x: dx, y: dy), flip: back && flip), scale: 1)
                        .resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12)).shadow(radius: 4)
                    Text(verbatim: "\(page.pixelWidth) × \(page.pixelHeight) px · \(page.dpi) dpi · échelle 100 %").font(.caption).foregroundStyle(.secondary)
                    if doc.hasBack {
                        Picker("", selection: $previewBack) { Text("Recto").tag(false); Text("Verso").tag(true) }.pickerStyle(.segmented).labelsHidden().frame(width: 160)
                    }
                    if doc.portrait { Text("Une carte verticale est tournée de 90° pour l'impression.").font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                }.padding(20).frame(width: 420)
                Divider()
                Form {
                    Section("Imprimante") {
                        Picker("Imprimante", selection: $pc.printerName) {
                            ForEach(pc.printers) { Text($0.name.replacingOccurrences(of: "_", with: " ")).tag($0.name) }
                        }
                        if let p = pc.printer {
                            Label(p.status, systemImage: p.canPrint ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(p.canPrint ? .green : .orange)
                        } else { Text("Aucune imprimante configurée").foregroundStyle(.secondary) }
                    }
                    if pc.supplies.enabled {
                        let sides = count * (doc.hasBack && both ? 2 : 1)
                        let waiting = pc.records.filter { (3...6).contains($0.state) }
                        Section("Consommables") {
                            LabeledContent("Ce tirage", value: "\(count) carte\(count > 1 ? "s" : ""), \(sides) impression\(sides > 1 ? "s" : "") de ruban")
                            if pc.supplies.ribbonPrice > 0 || pc.supplies.cardPrice > 0 {
                                LabeledContent("Coût estimé", value: money(pc.supplies.cost(cards: count, sides: sides), pc.supplies.currency))
                            }
                            if let w = pc.supplies.shortage(cards: count, sides: sides, pendingCards: waiting.filter { !$0.back }.count, pendingSides: waiting.count) {
                                Label(w, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            } else { LabeledContent("Reste", value: "Ruban \(pc.supplies.ribbonLeft) · Cartes \(pc.supplies.cardsLeft)") }
                        }
                    }
                    Section("Impression") {
                        Picker("Contenu", selection: $test) { Text("Ma carte").tag(false); Text("Carte de test").tag(true) }
                        Stepper("Nombre de cartes : \(count)", value: $count, in: 1...50)
                        Picker("Couleur", selection: $ink) { ForEach(InkMode.allCases, id: \.self) { Text($0.label).tag($0) } }
                        if ink == .black { Label("Exige un ruban noir. Avec un ruban couleur YMCKO, choisissez « Niveaux de gris ».", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
                        Picker("Rendu des contours", selection: $sharp) { Text("Lissé (photos)").tag(false); Text("Net (texte fin)").tag(true) }
                        if doc.hasBack {
                            Picker("Faces à imprimer", selection: $both) { Text("Recto seul").tag(false); Text("Recto verso").tag(true) }.pickerStyle(.segmented)
                            if both {
                                Toggle("Tourner le verso de 180°", isOn: $flip)
                                Text("Cette imprimante n'a pas de recto verso automatique : l'application vous demandera de remettre les cartes.").font(.caption).foregroundStyle(.secondary)
                            }
                        } else if !test {
                            LabeledContent("Faces à imprimer", value: "Recto seul")
                        }
                    }
                    Section("Décalage") {
                        offset("Horizontal", $dx); offset("Vertical", $dy)
                        if dx != 0 || dy != 0 { Button("Remettre à zéro") { dx = 0; dy = 0 } }
                    }
                }.formStyle(.grouped).scrollContentBackground(.hidden).frame(width: 380)
            }
            Divider()
            HStack {
                if let p = pc.pendingBack {
                    let waiting = pc.records.filter { p.ids.contains($0.id) }
                    let ready = waiting.allSatisfy { $0.state == 9 }
                    let failed = waiting.contains { [0, 7, 8].contains($0.state) }
                    Label(failed ? "Un recto n'a pas été imprimé." : ready ? "Rectos envoyés. Une fois les cartes sorties, remettez-les face à imprimer." : "Impression des rectos…", systemImage: "arrow.triangle.2.circlepath").lineLimit(2)
                    Spacer()
                    Button("Abandonner le verso") { pc.pendingBack = nil }
                    Button("Imprimer \(p.count) verso\(p.count > 1 ? "s" : "")") {
                        if pc.send(p.doc, back: true, count: p.count, ink: ink, sharp: sharp, offset: CGPoint(x: dx, y: dy), flip: flip).count == p.count { pc.pendingBack = nil }
                    }.glassButton(prominent: true).disabled(!ready || pc.printer?.canPrint != true)
                } else {
                    let active = pc.records.filter { (3...6).contains($0.state) }.count
                    if active > 0 { Label("\(active) travail\(active > 1 ? "x" : "") en attente ou en cours", systemImage: "hourglass").foregroundStyle(.secondary) }
                    Spacer()
                    Button("Fermer") { app.sheet = nil }.keyboardShortcut(.cancelAction)
                    Button(count > 1 ? "Imprimer \(count) cartes" : "Imprimer la carte") {
                        let ids = pc.send(doc, back: false, count: count, ink: ink, sharp: sharp, offset: CGPoint(x: dx, y: dy), flip: false)
                        if doc.hasBack && both && !ids.isEmpty { pc.pendingBack = (doc, ids.count, ids) }
                    }.glassButton(prominent: true).disabled(pc.printer?.canPrint != true || pc.busy)
                }
            }.padding(14)
        }
        .frame(width: 800, height: 600)
        .task { while !Task.isCancelled { await pc.refresh(); try? await Task.sleep(for: .seconds(2)) } }
        .alert("Impression impossible", isPresented: Binding(get: { pc.error != nil }, set: { if !$0 { pc.error = nil } })) { Button("OK") {} } message: { Text(pc.error ?? "") }
    }
    private func offset(_ t: String, _ v: Binding<Double>) -> some View {
        Stepper(value: v, in: -5...5, step: 0.1) { LabeledContent(t, value: String(format: "%+.1f mm", locale: Locale(identifier: "fr"), v.wrappedValue)) }
    }
}

struct HistoryView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var pc: PrintCenter
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text("Historique d'impression").font(.title2.bold()); Spacer(); Button("Fermer") { app.sheet = nil }.keyboardShortcut(.cancelAction) }.padding()
            Divider()
            if pc.records.isEmpty { ContentUnavailableView("Aucune impression", systemImage: "printer", description: Text("Les cartes envoyées à l'imprimante apparaîtront ici.")) }
            else {
                List(pc.records) { r in
                    HStack {
                        Image(systemName: r.state == 9 ? "checkmark.circle.fill" : [0, 7, 8].contains(r.state) ? "xmark.circle.fill" : "hourglass")
                            .foregroundStyle(r.state == 9 ? .green : [0, 7, 8].contains(r.state) ? .red : .orange)
                        VStack(alignment: .leading) {
                            Text(r.title)
                            Text("n° \(r.jobID) · \(r.printer) · \(r.detail) · \(r.date.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Printing.stateLabel(r.state)).foregroundStyle(.secondary)
                        if (3...6).contains(r.state) { Button("Annuler") { pc.cancel(r) } }
                    }.padding(.vertical, 3)
                }
            }
            Text("« Terminée » signifie que toutes les données ont été transmises. Le pilote ne signale ni les cartes sorties, ni un ruban épuisé.").font(.caption).foregroundStyle(.secondary).padding(10)
        }
        .frame(width: 680, height: 460)
        .task { while !Task.isCancelled { await pc.refresh(); try? await Task.sleep(for: .seconds(2)) } }
    }
}
