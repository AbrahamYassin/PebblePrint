#if SELFTEST
import AppKit
import SwiftUI

/// Parcours complet avec un pilote simulé et un dossier Applications temporaire. Absent de l'installeur livré.
@MainActor
func selfTest(_ m: Installer, _ w: NSWindow) async {
    let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SELFTEST_DIR"]!)
    func check(_ n: String, _ ok: Bool) { print((ok ? "OK    " : "ÉCHEC ") + n) }
    func shot(_ n: String) async {
        try? await Task.sleep(for: .seconds(0.7))
        typealias F = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let f = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), to: F.self)
        guard let i = f(.null, 8, UInt32(w.windowNumber), 1)?.takeRetainedValue() else { print("ÉCHEC capture"); return }
        try! NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(n + ".png"))
    }
    let apps = dir.appendingPathComponent("Applications"), dest = apps.appendingPathComponent("PebblePrint.app")
    try! FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
    m.folder = apps
    NSApp.appearance = NSAppearance(named: .aqua); await shot("i1-accueil")
    m.driverInstalled = { false }; m.hasQueue = { false }
    m.installDriver = { throw Failure("Installation annulée. Le mot de passe administrateur est nécessaire pour ajouter le pilote.") }
    await m.start()
    check("Annulation : l'application n'est pas installée", m.app == .waiting && !FileManager.default.fileExists(atPath: dest.path))
    await shot("i2-annule")
    m.installDriver = { Thread.sleep(forTimeInterval: 1.2) }
    let t = Task { await m.start() }
    try? await Task.sleep(for: .seconds(0.3)); check("Fermeture bloquée pendant l'installation", m.running)
    try? await Task.sleep(for: .seconds(1.3)); check("Pilote réussi avant l'application", m.app == .waiting && m.driver != .running)
    await t.value
    check("Application copiée et signature valide", m.finished && sh("/usr/bin/codesign", ["--verify", "--strict", dest.path]).0 == 0)
    await shot("i3-sans-imprimante")
    m.hasQueue = { true }; await m.configurePrinter(); check("Imprimante branchée après coup", !m.noPrinter)
    NSApp.appearance = NSAppearance(named: .darkAqua); await shot("i4-fini-sombre")
    m.driver = .waiting; m.app = .waiting; m.driverInstalled = { true }; m.installDriver = { throw Failure("ne doit pas être appelé") }
    await m.start(); check("Pilote présent : pas de mot de passe ; mise à jour de l'application", m.finished)
    check("Aucun fichier temporaire", (try? FileManager.default.contentsOfDirectory(atPath: apps.path)) == ["PebblePrint.app"])
    try! FileManager.default.removeItem(at: dest)
    try! FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
    await m.installApp(); check("Autre application du même nom : non écrasée", !m.finished)
    try? FileManager.default.removeItem(at: apps)
    print("      ce Mac : pilote \(Driver.version) installé \(Driver.isInstalled), file \(Driver.hasQueue)")
}
#endif
