import AppKit
import StudioCore
import SwiftUI
import UniformTypeIdentifiers

enum Sheet: String, Identifiable { case library, print, history, supplies; var id: String { rawValue } }

@MainActor
final class AppState: ObservableObject {
    @Published private(set) var doc: CardDocument
    @Published var showBack = false { didSet { if oldValue != showBack { selection = nil } } }
    @Published var selection: UUID?
    @Published var sheet: Sheet?
    @Published var error: String?
    @Published var notice: String?
    @Published var library: [SavedCard] = []
    @Published private(set) var dirty = false
    @Published private(set) var isTemplate = false
    @Published private var undoStack: [CardDocument] = []
    @Published private var redoStack: [CardDocument] = []
    let store: Store?
    private var lastKey: String?
    private var lastEdit = Date.distantPast
    private var draftTimer: Timer?

    init() {
        let start = Templates.all[0].copy(named: "Ma carte")
        var opened: Store?
        var draft: CardDocument?
        var message: String?
        do {
            opened = try Store()
            draft = try opened?.draft()
        } catch { message = error.localizedDescription }
        store = opened
        doc = draft ?? start
        error = message
        reload()
    }

    // MARK: Édition

    var side: CardSide { showBack && doc.hasBack ? doc.back : doc.front }
    var isBack: Bool { showBack && doc.hasBack }
    var selected: CardElement? { side.elements.first { $0.id == selection } }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Modifie le document. Les changements rapprochés de même `key` forment une seule étape d'annulation.
    func edit(_ key: String? = nil, _ change: (inout CardDocument) -> Void) {
        var d = doc
        change(&d)
        guard d != doc else { return }
        if key == nil || key != lastKey || Date().timeIntervalSince(lastEdit) > 1 {
            undoStack.append(doc)
            if undoStack.count > 100 { undoStack.removeFirst() }
        }
        redoStack.removeAll()
        lastKey = key; lastEdit = Date()
        doc = d
        changed()
    }
    func editSide(_ key: String? = nil, _ change: (inout CardSide) -> Void) {
        let back = isBack
        edit(key) { if back { change(&$0.back) } else { change(&$0.front) } }
    }
    func editSelected(_ key: String? = nil, _ change: (inout CardElement) -> Void) {
        guard let id = selection else { return }
        editSide(key.map { "\(id)-\($0)" }) { s in
            if let i = s.elements.firstIndex(where: { $0.id == id }) { change(&s.elements[i]) }
        }
    }
    /// Clôt le geste en cours : la modification suivante sera une nouvelle étape.
    func endGesture() { lastKey = nil }

    private func changed() {
        dirty = true
        draftTimer?.invalidate()
        draftTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveDraft() }
        }
    }
    func saveDraft() { attempt { try store?.saveDraft(doc) } }

    func undo() { swapHistory(&undoStack, &redoStack) }
    func redo() { swapHistory(&redoStack, &undoStack) }
    private func swapHistory(_ from: inout [CardDocument], _ to: inout [CardDocument]) {
        guard let d = from.popLast() else { return }
        to.append(doc)
        lastKey = nil
        doc = d
        if selected == nil { selection = nil }
        changed()
    }

    func add(_ e: CardElement) {
        var e = e
        e.center = CGPoint(x: doc.size.width / 2, y: doc.size.height / 2)
        editSide { $0.elements.append(e) }
        selection = e.id
    }
    func addText() {
        var e = CardElement(.text, name: "Texte", x: 0, y: 0, w: 40, h: 6)
        e.text = "Votre texte"; e.fontSize = 14; e.align = .center
        e.h = Renderer.textHeight(e)
        add(e)
    }
    func addShape(_ k: ShapeKind) {
        var e = CardElement(.shape, name: k.label, x: 0, y: 0, w: k == .line ? 30 : k == .waves ? 10 : 20, h: k == .line ? 0.5 : k == .waves ? 10 : 14)
        e.shape = k; e.color = RGBA(hex: 0x1D4E89)
        add(e)
    }
    /// Génère le QR code du lien. Le QR d'exemple d'un modèle est remplacé sur place.
    func addQR(link: String) {
        if let old = side.elements.first(where: { $0.kind == .qr && !$0.locked && $0.text == QRLink.placeholder }) {
            selection = old.id
            editSelected { $0.text = link; $0.hidden = false }
            return
        }
        var e = CardElement(.qr, name: "QR code", x: 0, y: 0, w: 20, h: 20)
        e.text = link
        add(e)
    }
    func deleteSelected() {
        guard let id = selection, selected?.locked == false else { return }
        editSide { $0.elements.removeAll { $0.id == id } }
        selection = nil
    }
    func duplicateSelected() {
        guard var e = selected else { return }
        e.id = UUID(); e.x += 2; e.y += 2; e.locked = false; e.name += " copie"
        editSide { $0.elements.append(e) }
        selection = e.id
    }
    func nudge(_ dx: CGFloat, _ dy: CGFloat) {
        guard selected?.locked == false else { return }
        editSelected("nudge") { $0.x += dx; $0.y += dy }
    }

    /// Le dessin du verso est conservé quand on repasse en recto seul.
    func setTwoSided(_ v: Bool) {
        if !v { showBack = false }
        edit { $0.hasBack = v }
    }
    func copyFrontToBack() {
        selection = nil
        edit { d in
            d.back = d.front
            for i in d.back.elements.indices { d.back.elements[i].id = UUID() }
        }
    }
    func swapFaces() { selection = nil; edit { swap(&$0.front, &$0.back) } }

    func setPortrait(_ p: Bool) {
        // Les éléments gardent leur taille et leur position relative au centre.
        edit { d in
            guard d.portrait != p else { return }
            let old = d.size
            d.portrait = p
            let dx = (d.size.width - old.width) / 2, dy = (d.size.height - old.height) / 2
            for i in d.front.elements.indices { d.front.elements[i].x += dx; d.front.elements[i].y += dy }
            for i in d.back.elements.indices { d.back.elements[i].x += dx; d.back.elements[i].y += dy }
        }
    }

    // MARK: Fichiers

    func importImage(background: Bool) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.png, .jpeg, .svg]
        p.message = background ? "Choisissez une image d'arrière-plan" : "Choisissez un logo ou une image"
        guard p.runModal() == .OK, let u = p.url else { return }
        addImage(u, background: background)
    }
    func addImage(_ url: URL, background: Bool = false) {
        attempt {
            guard let a = Renderer.importAsset(try Data(contentsOf: url)), let i = Renderer.nsImage(a) else {
                throw StoreError(errorDescription: "Ce fichier n'est pas une image lisible.")
            }
            if background { editSide { $0.backgroundImage = a }; return }
            let s = min(doc.size.width * 0.5 / i.size.width, doc.size.height * 0.5 / i.size.height)
            var e = CardElement(.image, name: url.deletingPathExtension().lastPathComponent, x: 0, y: 0, w: i.size.width * s, h: i.size.height * s)
            e.image = a
            add(e)
        }
    }

    func exportPDF() {
        write(Renderer.exportPDF(doc), type: .pdf, name: doc.name)
    }
    func exportPNG(dpi: CGFloat) {
        write(Renderer.png(Renderer.cardImage(doc, back: isBack, dpi: dpi), dpi: dpi), type: .png, name: doc.name + (doc.hasBack ? (isBack ? " - verso" : " - recto") : ""))
    }
    private func write(_ data: Data, type: UTType, name: String) {
        let p = NSSavePanel()
        p.allowedContentTypes = [type]
        p.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-")
        guard p.runModal() == .OK, let u = p.url else { return }
        attempt { try data.write(to: u); notice = "Exporté : \(u.lastPathComponent)" }
    }

    // MARK: Bibliothèque

    func attempt(_ f: () throws -> Void) { do { try f() } catch { self.error = error.localizedDescription } }
    func reload() { attempt { library = try store?.list() ?? [] } }

    func save() {
        attempt {
            guard let store else { throw StoreError(errorDescription: "Le stockage local est indisponible.") }
            try store.save(doc, template: isTemplate)
            try store.saveDraft(doc)
            dirty = false
            notice = "« \(doc.name) » enregistrée"
        }
        reload()
    }
    func saveAsTemplate() {
        attempt { try store?.save(doc.copy(named: doc.name), template: true); notice = "Modèle « \(doc.name) » créé" }
        reload()
    }
    /// Demande quoi faire des modifications non enregistrées. Faux = opération abandonnée.
    private func confirmDiscard() -> Bool {
        guard dirty else { return true }
        let a = NSAlert()
        a.messageText = "Enregistrer les modifications de « \(doc.name) » ?"
        a.informativeText = "Sans enregistrement, elles seront perdues."
        a.addButton(withTitle: "Enregistrer"); a.addButton(withTitle: "Annuler"); a.addButton(withTitle: "Ne pas enregistrer")
        switch a.runModal() {
        case .alertFirstButtonReturn: save(); return !dirty
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }
    func open(_ d: CardDocument, template: Bool = false, saved: Bool) {
        guard confirmDiscard() else { return }
        doc = d
        undoStack = []; redoStack = []; selection = nil; showBack = false; lastKey = nil
        isTemplate = template
        dirty = !saved
        saveDraft()
        sheet = nil
    }
    func newDocument() { sheet = nil; open(CardDocument(name: "Nouvelle carte"), saved: true) }
    func openItem(_ i: SavedCard, edit: Bool) {
        attempt {
            guard let d = try store?.load(i.id) else { throw StoreError(errorDescription: "Carte introuvable.") }
            if i.isTemplate && !edit { open(d.copy(named: d.name), saved: false) } else { open(d, template: i.isTemplate, saved: true) }
        }
    }
    func duplicateItem(_ i: SavedCard) {
        attempt { if let d = try store?.load(i.id) { try store?.save(d.copy(named: d.name + " copie"), template: i.isTemplate) } }
        reload()
    }
    func deleteItem(_ i: SavedCard) { attempt { try store?.delete(i.id) }; reload() }
}
