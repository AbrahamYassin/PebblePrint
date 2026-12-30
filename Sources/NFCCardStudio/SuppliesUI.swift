import StudioCore
import BrandUI
import SwiftUI

/// Jauge toujours visible, sous les propriétés.
struct SuppliesCard: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var pc: PrintCenter
    var body: some View {
        let s = pc.supplies
        Button { app.sheet = .supplies } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack { Text("Consommables").font(.headline); Spacer(); Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary) }
                if s.enabled {
                    HStack { Text("Ruban"); Spacer(); Text("\(s.ribbonLeft) / \(s.ribbonCapacity)").monospacedDigit().foregroundStyle(s.ribbonLow ? .orange : .secondary) }
                    ProgressView(value: Double(min(s.ribbonLeft, s.ribbonCapacity)), total: Double(max(1, s.ribbonCapacity))).tint(s.ribbonLow ? .orange : .brand)
                    HStack { Text("Cartes"); Spacer(); Text("\(s.cardsLeft)").monospacedDigit().foregroundStyle(s.cardsLow ? .orange : .secondary) }
                    if s.ribbonLow || s.cardsLow {
                        Label(s.ribbonLow && s.cardsLow ? "Ruban et cartes bientôt épuisés" : s.ribbonLow ? "Ruban bientôt épuisé" : "Cartes bientôt épuisées", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                    }
                } else { Text("Activer le compteur de ruban et de cartes").font(.callout).foregroundStyle(.secondary) }
            }
            .padding(12).contentShape(Rectangle())
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain).padding(14).help("Gérer les consommables")
    }
}

/// Champ numérique pris en compte à chaque frappe (virgule ou point).
struct NumberField: View {
    var title: String
    @Binding var value: Double
    var unit = ""
    var decimals = false
    @State private var text = ""
    init(_ t: String, _ v: Binding<Double>, unit: String = "", decimals: Bool = false) { title = t; _value = v; self.unit = unit; self.decimals = decimals }
    init(_ t: String, _ v: Binding<Int>, unit: String = "") {
        self.init(t, Binding(get: { Double(v.wrappedValue) }, set: { v.wrappedValue = Int($0) }), unit: unit)
    }
    private func parse(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")).flatMap { $0 >= 0 && $0 <= 1_000_000 ? $0 : nil } }
    private func show(_ v: Double) -> String { decimals ? v.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "fr"))) : String(Int(v)) }
    var body: some View {
        LabeledContent(title) {
            TextField("", text: $text).labelsHidden().multilineTextAlignment(.trailing).frame(width: 80)
            if !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
        }
        .onAppear { text = show(value) }
        .onChange(of: text) { _, t in if let v = parse(t) { value = decimals ? v : v.rounded(.down) } }
        .onChange(of: value) { _, v in if parse(text) != v { text = show(v) } }
    }
}

struct SuppliesView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var pc: PrintCenter
    var body: some View {
        let s = pc.supplies
        VStack(spacing: 0) {
            HStack { Text("Consommables").font(.title2.bold()); Spacer(); Button("Terminé") { app.sheet = nil }.keyboardShortcut(.defaultAction) }.padding()
            Divider()
            Form {
                Section { Toggle("Suivre le ruban et les cartes", isOn: $pc.supplies.enabled) }
                if s.enabled {
                    Section("Ruban") {
                        NumberField("Capacité du ruban", $pc.supplies.ribbonCapacity, unit: "impressions")
                        NumberField("Impressions restantes", $pc.supplies.ribbonLeft, unit: "impressions")
                        Button("J'ai installé un ruban neuf") { pc.supplies.newRibbon() }
                        Text("La capacité est indiquée sur la boîte. Une carte recto verso utilise deux impressions.").font(.caption).foregroundStyle(.secondary)
                    }
                    Section("Cartes") { NumberField("Cartes vierges en stock", $pc.supplies.cardsLeft, unit: "cartes") }
                    Section("Alerte") { NumberField("Prévenir quand il en reste", $pc.supplies.alertAt) }
                    Section("Coût (facultatif)") {
                        NumberField("Prix d'un ruban", $pc.supplies.ribbonPrice, unit: s.currency, decimals: true)
                        NumberField("Prix d'une carte vierge", $pc.supplies.cardPrice, unit: s.currency, decimals: true)
                        TextField("Devise", text: $pc.supplies.currency)
                        LabeledContent("Coût d'une carte recto", value: money(s.cost(cards: 1, sides: 1), s.currency))
                        LabeledContent("Coût d'une carte recto verso", value: money(s.cost(cards: 1, sides: 2), s.currency))
                    }
                }
                Section("Total imprimé depuis PebblePrint") {
                    LabeledContent("Cartes", value: "\(s.totalCards)")
                    LabeledContent("Faces", value: "\(s.totalSides)")
                }
                Text("Seules les impressions terminées depuis cette application sont comptées. C'est une estimation : après un bourrage, une carte ratée ou une impression lancée ailleurs, corrigez les quantités ici.").font(.caption).foregroundStyle(.secondary)
            }.formStyle(.grouped).scrollContentBackground(.hidden)
        }
        .frame(width: 500, height: 620)
    }
}

func money(_ v: Double, _ currency: String) -> String { String(format: "%.2f", locale: Locale(identifier: "fr"), v) + " " + currency }
