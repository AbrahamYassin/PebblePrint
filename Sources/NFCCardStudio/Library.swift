import StudioCore
import BrandUI
import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var app: AppState
    @State private var toDelete: SavedCard?
    private let columns = [GridItem(.adaptive(minimum: 170), spacing: 16)]

    var body: some View {
        VStack(spacing: 0) {
            HStack { Text("Modèles et cartes").font(.title2.bold()); Spacer(); Button("Fermer") { app.sheet = nil }.keyboardShortcut(.cancelAction) }.padding()
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Modèles fournis").font(.headline)
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(Templates.all) { t in
                            Button { app.open(t.copy(named: t.name), saved: false) } label: { Thumb(doc: t, name: t.name, detail: "Modèle fourni") }.buttonStyle(.plain)
                        }
                    }
                    section("Mes modèles", app.library.filter(\.isTemplate), "Utilisez « Enregistrer comme modèle » pour en créer un.")
                    section("Mes cartes", app.library.filter { !$0.isTemplate }, "Les cartes enregistrées apparaîtront ici.")
                }.padding()
            }
        }
        .frame(width: 780, height: 580)
        .onAppear { app.reload() }
        .confirmationDialog("Supprimer « \(toDelete?.name ?? "") » ?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), presenting: toDelete) { i in
            Button("Supprimer", role: .destructive) { app.deleteItem(i) }
            Button("Annuler", role: .cancel) {}
        } message: { _ in Text("Cette action est définitive.") }
    }

    @ViewBuilder private func section(_ title: String, _ items: [SavedCard], _ empty: String) -> some View {
        Text(title).font(.headline).padding(.top, 8)
        if items.isEmpty { Text(empty).foregroundStyle(.secondary) }
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(items) { i in
                Button { app.openItem(i, edit: false) } label: {
                    Thumb(doc: (try? app.store?.load(i.id)) ?? nil, name: i.name, detail: i.updated.formatted(date: .abbreviated, time: .shortened))
                }
                .buttonStyle(.plain)
                .overlay(alignment: .topTrailing) {
                    Menu {
                        Button(i.isTemplate ? "Créer une carte" : "Ouvrir") { app.openItem(i, edit: false) }
                        if i.isTemplate { Button("Modifier le modèle") { app.openItem(i, edit: true) } }
                        Button("Dupliquer") { app.duplicateItem(i) }
                        Divider()
                        Button("Supprimer…", role: .destructive) { toDelete = i }
                    } label: { Image(systemName: "ellipsis.circle.fill") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().padding(6)
                }
            }
        }
    }
}

struct Thumb: View {
    var doc: CardDocument?
    var name: String
    var detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5))
                if let doc {
                    Image(decorative: Renderer.cardImage(doc, back: false, dpi: 110), scale: 2).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 5)).shadow(radius: 2).padding(10)
                }
            }.frame(height: 125)
            Text(name).lineLimit(1)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }.contentShape(Rectangle())
    }
}
