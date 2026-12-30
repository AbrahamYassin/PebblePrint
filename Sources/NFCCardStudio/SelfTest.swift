#if SELFTEST
import AppKit
import StudioCore
import SwiftUI

/// Test d'interface, absent de l'application livrée : gestes simulés et images des fenêtres.
@MainActor
enum SelfTest {
    static var canvas = CGRect.zero, scale: CGFloat = 1
    static func run(_ app: AppState, _ pc: PrintCenter) async {
        let dir = ProcessInfo.processInfo.environment["SELFTEST_DIR"]!
        func check(_ n: String, _ ok: Bool, _ i: String = "") { print((ok ? "OK    " : "ÉCHEC ") + n + " " + i) }
        func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func shot(_ n: String) {
            let win = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }!
            let w = win.attachedSheet ?? win
            save(w, n)
        }
        /// Image composée par macOS d'une fenêtre de ce processus (sa propre fenêtre : aucune autorisation requise).
        func save(_ w: NSWindow, _ n: String) {
            typealias F = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
            let f = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), to: F.self)
            guard let i = f(.null, 8, UInt32(w.windowNumber), 1)?.takeRetainedValue() else { print("ÉCHEC capture \(n)"); return }
            try! NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(n).png"))
        }
        NSApp.activate(ignoringOtherApps: true)
        await pause(1.5)
        if ProcessInfo.processInfo.environment["SELFTEST_CAPTURES"] != nil {
            // Captures du README : carte fictive, données isolées.
            let blue = RGBA(hex: 0x1F5BFF), orange = RGBA(hex: 0xE76F51)
            let texts = ["Prénom Nom": "Sofia Martin", "Fonction": "Directrice artistique",
                         "+000 00 00 00 00\nadresse@exemple.com\nwww.exemple.com": "+000 00 00 00 00\nsofia@exemple.com\nwww.exemple.com"]
            var d = Templates.all[0]; d.name = "Carte de Sofia"
            func brand(_ e: CardElement) -> CardElement {
                var e = e
                if e.color == orange { e.color = blue }
                if let t = texts[e.text] { e.text = t; e.name = t.components(separatedBy: "\n")[0] }
                return e
            }
            d.front.elements = d.front.elements.map(brand); d.back.elements = d.back.elements.map(brand)
            d.back.background = RGBA(hex: 0x16181D)
            app.open(d, saved: true)
            pc.supplies.enabled = true; pc.supplies.ribbonLeft = 72; pc.supplies.cardsLeft = 140
            pc.supplies.currency = "EUR"; pc.supplies.ribbonPrice = 50; pc.supplies.cardPrice = 0.2
            for t in ["light", "dark"] {
                UserDefaults.standard.set(t, forKey: "theme"); await pause(0.8); shot(t == "light" ? "editeur-clair" : "editeur-sombre")
            }
            UserDefaults.standard.set("light", forKey: "theme")
            app.selection = app.side.elements.first { $0.kind == .qr }?.id; await pause(0.6); shot("qr-code")
            app.showBack = true; await pause(0.6); shot("verso"); app.showBack = false
            for (s, n) in [(Sheet.library, "modeles"), (.print, "impression"), (.supplies, "consommables")] {
                app.sheet = s; await pause(2.5); shot(n); app.sheet = nil; await pause(0.8)
            }
            fflush(stdout); exit(0)
        }
        let win = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }!
        shot("1-editeur")
        let sc = scale, H = win.contentView!.bounds.height
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: canvas.minX + 30 + x * sc, y: H - (canvas.minY + 30 + y * sc)) }
        print("      carte \(canvas) échelle \(sc) active \(NSApp.isActive)")
        func drag(_ a: CGPoint, _ b: CGPoint) async {
            func send(_ t: NSEvent.EventType, _ p: CGPoint) {
                NSApp.sendEvent(NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            }
            send(.leftMouseDown, a); await pause(0.05)
            for i in 1...8 { send(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * CGFloat(i) / 8, y: a.y + (b.y - a.y) * CGFloat(i) / 8)); await pause(0.02) }
            send(.leftMouseUp, b); await pause(0.2)
        }
        let start = app.doc
        let q = start.front.elements.first { $0.kind == .qr }!
        await drag(pt(q.center.x, q.center.y), pt(q.center.x - 8, q.center.y - 4))
        let m = app.selected
        check("Glisser-déposer du QR code", m?.id == q.id && abs((m?.x ?? 0) - (q.x - 8)) < 0.6 && abs((m?.y ?? 0) - (q.y - 4)) < 0.6, "\(q.x),\(q.y) -> \(m?.x ?? 0),\(m?.y ?? 0)")
        if let m { await drag(pt(m.x + m.w, m.y + m.h), pt(m.x + m.w + 4, m.y + m.h + 4)) }
        check("Redimensionnement à la poignée", abs((app.selected?.w ?? 0) - q.w - 4) < 0.6 && app.selected?.w == app.selected?.h, "\(q.w) -> \(app.selected?.w ?? 0)")
        if let m = app.selected { await drag(CGPoint(x: pt(m.center.x, m.y).x, y: pt(0, m.y).y + 20), pt(m.center.x + 30, m.center.y)) }
        check("Rotation à la poignée", app.selected?.rotation == 90, "\(app.selected?.rotation ?? 0)")
        shot("2-selection")
        app.undo(); app.undo(); app.undo()
        check("Trois annulations reviennent au départ", app.doc == start && !app.canUndo)
        app.redo(); check("Rétablir", app.doc != start); app.undo()
        app.addText(); app.editSelected("text") { $0.text = "Bonjour"; $0.fontSize = 20; $0.color = RGBA(hex: 0xE76F51) }
        await pause(0.3); shot("3-texte")
        app.save(); check("Enregistrement", app.library.count == 1 && !app.dirty, app.error ?? "")
        app.saveAsTemplate(); check("Modèle créé", app.library.filter(\.isTemplate).count == 1)
        let saved = app.doc; app.newDocument(); app.openItem(app.library.first { !$0.isTemplate }!, edit: false)
        check("Réouverture", app.doc == saved)
        let before = app.doc
        app.addQR(link: "https://monsite.com/carte")
        check("Le lien remplace le QR d'exemple", app.side.elements.filter { $0.kind == .qr }.map(\.text) == ["https://monsite.com/carte"])
        await pause(0.4); shot("12-qr"); app.undo()
        app.selection = nil; check("Annulation du QR", app.doc == before)
        let pw = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false); pw.isReleasedWhenClosed = false
        pw.contentView = NSHostingView(rootView: QRPopover().environmentObject(app)); pw.setContentSize(pw.contentView!.fittingSize)
        pw.makeKeyAndOrderFront(nil); await pause(0.4)
        (pw.firstResponder as? NSTextView)?.insertText("monsite.com", replacementRange: NSRange(location: 0, length: 0)); await pause(0.3); save(pw, "13-lien")
        (pw.firstResponder as? NSTextView)?.insertNewline(nil); await pause(0.3)
        check("Saisie au clavier puis Entrée", app.selected?.text == "https://monsite.com", app.selected?.text ?? "")
        pw.close(); win.makeKeyAndOrderFront(nil); app.undo(); app.selection = nil
        app.showBack = true; await pause(0.4); shot("9-verso")
        let two = app.doc
        app.setTwoSided(false); check("Recto seul : retour au recto, verso conservé", !app.isBack && app.doc.back == two.back)
        await pause(0.4); shot("10-recto-seul")
        app.setTwoSided(true); app.swapFaces(); check("Échange des faces", app.doc.front == two.back && app.doc.back == two.front)
        app.copyFrontToBack(); check("Copie du recto", app.doc.back.elements.count == app.doc.front.elements.count && app.doc.back.elements.first?.id != app.doc.front.elements.first?.id)
        app.undo(); app.undo(); app.undo(); app.undo(); check("Annulation des changements de face", app.doc == two)
        app.setPortrait(true); await pause(0.3); shot("4-portrait"); app.undo()
        UserDefaults.standard.set("light", forKey: "theme"); await pause(0.6); shot("5-clair"); UserDefaults.standard.set("dark", forKey: "theme"); await pause(0.4)
        pc.supplies.enabled = true; pc.supplies.ribbonLeft = 12; pc.supplies.cardsLeft = 40; pc.supplies.ribbonPrice = 60; pc.supplies.cardPrice = 0.4
        pc.records.insert(PrintRecord(jobID: 999_001, printer: "essai", title: "r", detail: "Couleur"), at: 0)
        pc.records.insert(PrintRecord(jobID: 999_002, printer: "essai", title: "v", detail: "Couleur", back: true), at: 0)
        pc.records.insert(PrintRecord(jobID: 999_003, printer: "essai", title: "annulé", detail: "Couleur"), at: 0)
        pc.apply(["essai": [999_001: 5, 999_002: 3, 999_003: 7]])
        check("Rien n'est décompté avant la fin", pc.supplies.ribbonLeft == 12 && pc.supplies.cardsLeft == 40)
        for _ in 1...3 { pc.apply(["essai": [999_001: 9, 999_002: 9, 999_003: 7]]) }
        check("Décompte unique, annulation exclue", pc.supplies.ribbonLeft == 10 && pc.supplies.cardsLeft == 39)
        check("Compteur enregistré", (try? app.store?.supplies()) == pc.supplies)
        await pause(0.4); shot("14-jauge")
        app.sheet = .supplies; await pause(1); shot("15-consommables"); app.sheet = nil; await pause(0.8)
        for (s, n) in [(Sheet.library, "6-modeles"), (.print, "7-impression"), (.history, "8-historique")] {
            app.sheet = s; await pause(2); shot(n); app.sheet = nil; await pause(0.8)
        }
        check("Imprimante sélectionnée d'office", pc.printer?.isCardPrinter == true, pc.printer?.status ?? "")
        for t in ["light", "dark"] {
            UserDefaults.standard.set(t, forKey: "theme")
            let h = NSHostingView(rootView: AboutView().environment(\.colorScheme, t == "dark" ? .dark : .light)); h.frame.size = h.fittingSize
            let w = NSWindow(contentRect: h.frame, styleMask: [.titled], backing: .buffered, defer: false); w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: t == "dark" ? .darkAqua : .aqua); w.contentView = h; w.orderFront(nil); await pause(0.6)
            save(w, "11-about-\(t)"); w.close()
        }
        fflush(stdout); exit(0)
    }
}
#endif
