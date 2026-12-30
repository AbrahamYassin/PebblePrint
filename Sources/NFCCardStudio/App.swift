import StudioCore
import BrandUI
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onQuit: (() -> Void)?
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { onQuit?() }
}

struct StudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var app = AppState()
    @StateObject private var printing = PrintCenter()
    @AppStorage("theme") private var theme = "system"

    var body: some Scene {
        Window(AppConfig.name, id: "main") {
            MainView()
                .environmentObject(app).environmentObject(printing)
                .tint(.brand)
                .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
                .environment(\.locale, Locale(identifier: "fr"))
                .onAppear { printing.store = app.store; delegate.onQuit = { app.saveDraft() } }
                #if SELFTEST
                .task { await SelfTest.run(app, printing) }
                #endif
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            AboutCommand()
            CommandGroup(replacing: .newItem) {
                Button("Nouvelle carte") { app.newDocument() }.keyboardShortcut("n")
                Button("Modèles et cartes…") { app.sheet = .library }.keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Enregistrer") { app.save() }.keyboardShortcut("s")
                Button("Enregistrer comme modèle") { app.saveAsTemplate() }.keyboardShortcut("s", modifiers: [.command, .shift])
                Divider()
                ExportButtons().environmentObject(app)
            }
            CommandGroup(replacing: .printItem) {
                Button("Imprimer la carte…") { app.sheet = .print }.keyboardShortcut("p")
                Button("Historique d'impression") { app.sheet = .history }
                Button("Consommables…") { app.sheet = .supplies }
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Annuler") { app.undo() }.keyboardShortcut("z").disabled(!app.canUndo)
                Button("Rétablir") { app.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!app.canRedo)
            }
            CommandGroup(after: .pasteboard) {
                Button("Dupliquer l'élément") { app.duplicateSelected() }.keyboardShortcut("d").disabled(app.selection == nil)
                Button("Supprimer l'élément") { app.deleteSelected() }.keyboardShortcut(.delete).disabled(app.selection == nil)
            }
            CommandGroup(before: .toolbar) {
                Picker("Apparence", selection: $theme) {
                    Text("Système").tag("system"); Text("Clair").tag("light"); Text("Sombre").tag("dark")
                }
            }
        }
        Window("À propos de \(AppConfig.name)", id: "about") { AboutView() }
            .windowResizability(.contentSize)
            .commandsRemoved()
    }
}

struct AboutCommand: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("À propos de \(AppConfig.name)") { openWindow(id: "about") }
        }
    }
}

struct ExportButtons: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        Button("Exporter en PDF…") { app.exportPDF() }
        Button("Exporter en PNG 300 dpi…") { app.exportPNG(dpi: 300) }
        Button("Exporter en PNG 600 dpi…") { app.exportPNG(dpi: 600) }
    }
}

struct MainView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var pc: PrintCenter
    @AppStorage("theme") private var theme = "system"
    var body: some View {
        HStack(spacing: 12) {
            ToolsPanel().frame(width: 230).glassPanel()
            EditorView().frame(minWidth: 540)
            Inspector().frame(width: 280).clipShape(RoundedRectangle(cornerRadius: 20)).glassPanel()
        }
        .padding([.horizontal, .top], 12).padding(.bottom, 30)
        .overlay(alignment: .bottom) { Text(AppConfig.copyright).font(.caption).foregroundStyle(.secondary).padding(.bottom, 8) }
        .frame(minWidth: 1100, minHeight: 700)
        .background { Backdrop() }
        .navigationTitle(app.doc.name)
        .navigationSubtitle((app.isTemplate ? "Modèle · " : "") + (app.dirty ? "Modifiée" : "CR80 · 85,60 × 53,98 mm"))
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { app.newDocument() } label: { Label("Nouveau", systemImage: "plus.rectangle") }.help("Nouvelle carte")
                Button { app.sheet = .library } label: { Label("Modèles", systemImage: "square.grid.2x2") }.help("Modèles et cartes")
            }
            ToolbarItemGroup {
                Button { app.undo() } label: { Label("Annuler", systemImage: "arrow.uturn.backward") }.disabled(!app.canUndo).help("Annuler")
                Button { app.redo() } label: { Label("Rétablir", systemImage: "arrow.uturn.forward") }.disabled(!app.canRedo).help("Rétablir")
                Menu {
                    Picker("Apparence", selection: $theme) { Text("Système").tag("system"); Text("Clair").tag("light"); Text("Sombre").tag("dark") }.pickerStyle(.inline)
                } label: { Label("Apparence", systemImage: "circle.lefthalf.filled") }.help("Mode clair ou sombre")
                Button { app.save() } label: { Label("Enregistrer", systemImage: "square.and.arrow.down") }.help("Enregistrer")
                Menu { ExportButtons() } label: { Label("Exporter", systemImage: "square.and.arrow.up") }.help("Exporter en PDF ou PNG")
                Button { app.sheet = .history } label: { Label("Historique", systemImage: "clock") }.help("Historique d'impression")
                Button { app.sheet = .print } label: { Label("Imprimer la carte", systemImage: "printer.fill").labelStyle(.titleAndIcon) }
                    .glassButton(prominent: true)
            }
        }
        .sheet(item: $app.sheet) { s in
            switch s {
            case .library: LibraryView()
            case .print: PrintView()
            case .history: HistoryView()
            case .supplies: SuppliesView()
            }
        }
        // Suit les travaux même quand la fenêtre d'impression est fermée.
        .task {
            await pc.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                if pc.records.contains(where: { $0.state < 7 }) && app.sheet == nil { await pc.refresh() }
            }
        }
        .alert("Une erreur est survenue", isPresented: Binding(get: { app.error != nil && app.sheet == nil }, set: { if !$0 { app.error = nil } })) {
            Button("OK") {}
        } message: { Text(app.error ?? "") }
        .overlay(alignment: .bottom) {
            if let n = app.notice {
                Text(n).padding(.horizontal, 14).padding(.vertical, 8).glassPanel(18).padding(.bottom, 94)
                    .task(id: n) { try? await Task.sleep(for: .seconds(2.5)); if !Task.isCancelled { app.notice = nil } }
            }
        }
    }
}
