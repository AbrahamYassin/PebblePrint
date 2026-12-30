import AppKit
import BrandUI
import StudioCore
import SwiftUI

// Installeur unique : 1. pilote d'impression, 2. application. Aucune carte n'est imprimée.

enum StepState: Equatable { case waiting, running, done(String), failed(String) }
struct Failure: LocalizedError { let text: String; init(_ t: String) { text = t }; var errorDescription: String? { text } }

/// Lance une commande et renvoie (code, sortie).
func sh(_ path: String, _ args: [String]) -> (Int32, String) {
    let p = Process(), o = Pipe()
    p.executableURL = URL(fileURLWithPath: path); p.arguments = args
    p.standardOutput = o; p.standardError = o
    p.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    do { try p.run() } catch { return (-1, error.localizedDescription) }
    let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return (p.terminationStatus, String(decoding: d, as: UTF8.self))
}

enum Driver {
    static let receipt = "org.evolis-pebble.driver"
    static let files = ["/usr/libexec/cups/filter/rastertopebble", "/Library/Printers/PPDs/Contents/Resources/Evolis-Pebble-Monochrome.ppd"]
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "PebbleDriverVersion") as? String ?? "" }
    static var hasQueue: Bool { sh("/usr/bin/lpstat", ["-v", "EVOLIS_Pebble"]).0 == 0 }
    static var isInstalled: Bool {
        files.allSatisfy { FileManager.default.fileExists(atPath: $0) }
            && sh("/usr/sbin/pkgutil", ["--pkg-info", receipt]).1.contains("version: \(version)\n")
    }

    /// macOS demande lui-même le mot de passe administrateur ; l'installeur ne le voit jamais.
    static func install() throws {
        guard let src = Bundle.main.url(forResource: "PebbleDriver", withExtension: "pkg") else { throw Failure("Le pilote est absent de l'installeur. Téléchargez-le à nouveau.") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let pkg = dir.appendingPathComponent("PebbleDriver.pkg")
        try FileManager.default.copyItem(at: src, to: pkg)
        let r = sh("/usr/bin/osascript", ["-e", "on run argv", "-e",
            "do shell script \"/usr/sbin/installer -pkg \" & quoted form of (item 1 of argv) & \" -target / 2>&1\" with prompt \"PebblePrint va installer le pilote de l'imprimante Evolis Pebble.\" with administrator privileges",
            "-e", "end run", pkg.path])
        if r.1.contains("-128") { throw Failure("Installation annulée. Le mot de passe administrateur est nécessaire pour ajouter le pilote.") }
        guard r.0 == 0 else { throw Failure("macOS n'a pas pu installer le pilote : \(r.1.trimmingCharacters(in: .whitespacesAndNewlines))") }
        guard isInstalled else { throw Failure("Le pilote n'a pas été trouvé après l'installation.") }
    }
}

enum AppCopy {
    static let bundleID = "local.nfccardstudio"
    /// Copie à côté, vérifie, puis remplace : une version existante reste intacte en cas d'échec.
    static func install(into folder: URL) throws {
        guard let src = Bundle.main.url(forResource: "PebblePrint", withExtension: "app") else { throw Failure("L'application est absente de l'installeur. Téléchargez-le à nouveau.") }
        let fm = FileManager.default
        guard fm.isWritableFile(atPath: folder.path) else { throw Failure("Ce compte ne peut pas écrire dans le dossier Applications. Relancez l'installeur depuis un compte administrateur.") }
        let dest = folder.appendingPathComponent("PebblePrint.app"), tmp = folder.appendingPathComponent(".PebblePrint-\(UUID().uuidString).app")
        defer { try? fm.removeItem(at: tmp) }
        try fm.copyItem(at: src, to: tmp)
        guard sh("/usr/bin/codesign", ["--verify", "--strict", tmp.path]).0 == 0 else { throw Failure("L'application copiée est endommagée. Téléchargez l'installeur à nouveau.") }
        if fm.fileExists(atPath: dest.path) {
            // Lecture directe : Bundle(url:) garde l'ancienne identité en mémoire.
            let id = NSDictionary(contentsOf: dest.appendingPathComponent("Contents/Info.plist"))?["CFBundleIdentifier"] as? String
            guard id == bundleID else { throw Failure("Une autre application nommée PebblePrint existe déjà dans Applications. Déplacez-la, puis réessayez.") }
            _ = try fm.replaceItemAt(dest, withItemAt: tmp)
        } else { try fm.moveItem(at: tmp, to: dest) }
    }
}

@MainActor
final class Installer: ObservableObject {
    @Published var driver = StepState.waiting
    @Published var app = StepState.waiting
    @Published var noPrinter = false
    @Published var mustQuit = false
    var folder = URL(fileURLWithPath: "/Applications")
    var driverInstalled = { Driver.isInstalled }
    var hasQueue = { Driver.hasQueue }
    var installDriver = { try Driver.install() }
    var running: Bool { driver == .running || app == .running }
    var finished: Bool { if case .done = app { return true }; return false }

    private func work<T: Sendable>(_ f: @escaping () throws -> T) async throws -> T {
        nonisolated(unsafe) let f = f
        return try await Task.detached { try f() }.value
    }

    func start() async {
        guard !running else { return }
        if case .done = driver {} else {
            driver = .running
            do {
                let ready = try await work { [driverInstalled, hasQueue] in driverInstalled() && hasQueue() }
                if !ready { try await work(installDriver) }
                noPrinter = try await work { [hasQueue] in !hasQueue() }
                driver = .done(ready ? "Déjà installé et prêt" : noPrinter ? "Pilote installé, imprimante à brancher" : "Pilote installé, imprimante prête")
            } catch { driver = .failed(error.localizedDescription); return }
            try? await Task.sleep(for: .seconds(1.2)) // laisse voir la réussite avant l'étape suivante
        }
        await installApp()
    }

    /// Imprimante branchée après coup : le paquet crée alors la file d'impression.
    func configurePrinter() async {
        guard !running else { return }
        driver = .running
        do {
            try await work(installDriver)
            noPrinter = try await work { [hasQueue] in !hasQueue() }
            driver = .done(noPrinter ? "Imprimante toujours introuvable" : "Pilote installé, imprimante prête")
        } catch { driver = .done("Pilote installé, imprimante à brancher") }
    }

    func installApp() async {
        mustQuit = folder.path == "/Applications" && !NSRunningApplication.runningApplications(withBundleIdentifier: AppCopy.bundleID).isEmpty
        if mustQuit { app = .failed("PebblePrint est ouverte. Enregistrez votre carte, puis quittez-la pour continuer."); return }
        app = .running
        do {
            try await work { [folder] in try AppCopy.install(into: folder) }
            app = .done("Installée dans Applications")
        } catch { app = .failed(error.localizedDescription) }
    }
}

struct StepRow: View {
    let number: Int, title: String, detail: String, state: StepState
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                switch state {
                case .waiting: Circle().fill(.quaternary); Text("\(number)").font(.headline).foregroundStyle(.secondary)
                case .running: ProgressView().controlSize(.small)
                case .done: Image(systemName: "checkmark.circle.fill").resizable().foregroundStyle(.green)
                case .failed: Image(systemName: "exclamationmark.circle.fill").resizable().foregroundStyle(.orange)
                }
            }.frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                switch state {
                case .waiting: Text(detail).foregroundStyle(.secondary)
                case .running: Text("Installation en cours…").foregroundStyle(.secondary)
                case .done(let t): Text(t).foregroundStyle(.secondary)
                case .failed(let t): Text(t).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassPanel(16)
        .accessibilityElement(children: .combine)
    }
}

struct InstallerView: View {
    @ObservedObject var m: Installer
    private var failed: Bool { if case .failed = m.driver { return true }; if case .failed = m.app { return true }; return false }
    var body: some View {
        VStack(spacing: 16) {
            BrandLogo(slogan: true).frame(width: 260).padding(.top, 8)
            Text(m.finished ? "PebblePrint est prête" : "Installation de PebblePrint").font(.title2.bold())
            StepRow(number: 1, title: "Pilote Evolis Pebble", detail: "Permet au Mac d'imprimer. Mot de passe administrateur demandé par macOS.", state: m.driver)
            StepRow(number: 2, title: "Application PebblePrint", detail: "Copiée dans le dossier Applications.", state: m.app)
            if m.noPrinter && m.finished {
                HStack {
                    Text("Branchez et allumez l'Evolis Pebble, puis configurez-la.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Configurer l'imprimante") { Task { await m.configurePrinter() } }.glassButton().tint(nil).disabled(m.running)
                }
            }
            Spacer(minLength: 0)
            HStack {
                Text(AppConfig.copyright).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if m.finished {
                    Button("Fermer") { NSApp.terminate(nil) }.glassButton().tint(nil).disabled(m.running)
                    Button("Ouvrir PebblePrint") {
                        NSWorkspace.shared.openApplication(at: m.folder.appendingPathComponent("PebblePrint.app"), configuration: .init()) { _, e in
                            if e == nil { DispatchQueue.main.async { NSApp.terminate(nil) } }
                        }
                    }.glassButton(prominent: true).keyboardShortcut(.defaultAction).disabled(m.running)
                } else {
                    Button("Annuler") { NSApp.terminate(nil) }.glassButton().tint(nil).disabled(m.running)
                    Button(failed ? "Réessayer" : "Installer") { Task { await m.start() } }
                        .glassButton(prominent: true).keyboardShortcut(.defaultAction).disabled(m.running)
                }
            }.controlSize(.large)
        }
        .padding(24).frame(width: 560, height: 480).background { Backdrop() }.tint(.brand)
    }
}

@MainActor
final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = Installer()
    var window: NSWindow!
    func applicationDidFinishLaunching(_ n: Notification) {
        window = NSWindow(contentRect: .init(x: 0, y: 0, width: 560, height: 480), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Installer PebblePrint"; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false; window.delegate = self
        window.contentView = NSHostingView(rootView: InstallerView(m: model))
        window.center(); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        #if SELFTEST
        Task { await selfTest(model, window); NSApp.terminate(nil) }
        #endif
    }
    func windowShouldClose(_ w: NSWindow) -> Bool { !model.running }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply { model.running ? .terminateCancel : .terminateNow }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
}

MainActor.assumeIsolated {
    let delegate = Delegate()
    let nsapp = NSApplication.shared
    nsapp.delegate = delegate // référence faible : « delegate » vit jusqu'à la fin de run()
    nsapp.setActivationPolicy(.regular)
    let menu = NSMenu(), item = NSMenuItem(), sub = NSMenu()
    sub.addItem(withTitle: "Quitter l'installeur", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    item.submenu = sub; menu.addItem(item); nsapp.mainMenu = menu
    withExtendedLifetime(delegate) { nsapp.run() }
}
