import AppKit
import CCups
import StudioCore

// Vérifications automatiques. Aucune ne consomme de carte ni de ruban.
// Option --file-reelle : dépose un travail RETENU dans la vraie file, puis l'annule.
var failures = 0
func check(_ name: String, _ ok: Bool, _ info: String = "") {
    print((ok ? "OK    " : "ÉCHEC ") + name + (info.isEmpty ? "" : "  [\(info)]")); if !ok { failures += 1 }
}
func pixels(_ i: CGImage) -> [UInt8] {
    var b = [UInt8](repeating: 0, count: i.width * i.height * 4)
    let c = CGContext(data: &b, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: i.colorSpace!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
    return b
}
func run(_ exe: String, _ args: [String], out: URL, env: [String: String] = [:]) -> Int32 {
    FileManager.default.createFile(atPath: out.path, contents: nil)
    let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
    p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
    p.standardOutput = try! FileHandle(forWritingTo: out); p.standardError = FileHandle.nullDevice
    try! p.run(); p.waitUntilExit(); return p.terminationStatus
}
func qrText(_ i: CGImage) -> [String] {
    let d = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])!
    return d.features(in: CIImage(cgImage: i)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
}
let args = CommandLine.arguments
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("studio-check-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }

// Éléments
var e = CardElement(.shape, name: "r", x: 10, y: 10, w: 20, h: 10); e.rotation = 30
let r = e.resized(sx: 1, sy: 1, by: CGPoint(x: 5, y: 3))
func corner(_ e: CardElement) -> CGPoint { let p = CGPoint(x: -e.w / 2, y: -e.h / 2).rotated(e.rotation); return CGPoint(x: e.center.x + p.x, y: e.center.y + p.y) }
check("Redimensionnement : le coin opposé reste fixe", hypot(corner(r).x - corner(e).x, corner(r).y - corner(e).y) < 1e-6 && r.w != e.w)

// Import PNG, JPEG, SVG
let bmp = NSBitmapImageRep(cgImage: Renderer.cardImage(Templates.all[1], back: false, dpi: 100))
let svg = Data("<svg xmlns='http://www.w3.org/2000/svg' width='40' height='20'><rect width='40' height='20' fill='#ff0000'/></svg>".utf8)
for (n, d) in [("PNG", bmp.representation(using: .png, properties: [:])!), ("JPEG", bmp.representation(using: .jpeg, properties: [:])!), ("SVG", svg)] {
    check("Import \(n)", Renderer.importAsset(d) != nil)
}
check("Import refusé si illisible", Renderer.importAsset(Data("abc".utf8)) == nil)
var logo = CardDocument(name: "Logo")
var li = CardElement(.image, name: "logo", x: 20, y: 20, w: 20, h: 10); li.image = Renderer.importAsset(svg)
logo.front.elements = [li]
let lp = pixels(Renderer.cardImage(logo, back: false, dpi: 254)) // 10 px par mm
func at(_ x: Int, _ y: Int) -> [UInt8] { let i = (y * 856 + x) * 4; return Array(lp[i..<i + 3]) }
check("Logo SVG placé et coloré correctement", at(300, 250)[0] > 200 && at(300, 250)[1] < 60 && at(100, 100) == [255, 255, 255], "\(at(300, 250))")

// Sauvegarde et réouverture
let url = dir.appendingPathComponent("t.sqlite")
var d = Templates.all[0].copy(named: "Essai d'été"); d.front.elements.append(li); d.front.elements[1].text = "Modifié"
do { let s = try Store(url: url); try s.save(d, template: false); try s.save(d.copy(named: "M"), template: true); try s.save(PrintRecord(jobID: 1, printer: "p", title: "t", detail: "d")) }
let s2 = try Store(url: url)
let back = try s2.load(d.id)
check("Sauvegarde puis réouverture identique", back == d && back?.front.elements.last?.image?.data == svg)
check("Modèles et historique persistants", try s2.list().filter(\.isTemplate).count == 1 && s2.records().count == 1)
try s2.delete(d.id); check("Suppression", try s2.load(d.id) == nil)

// Exports
let pdf = CGPDFDocument(CGDataProvider(data: Renderer.exportPDF(d) as CFData)!)!
let box = pdf.page(at: 1)!.getBoxRect(.mediaBox)
check("PDF au format CR80, 2 pages", abs(box.width / 72 * 25.4 - 85.60) < 0.01 && abs(box.height / 72 * 25.4 - 53.98) < 0.01 && pdf.numberOfPages == 2, String(format: "%.2f x %.2f mm", box.width / 72 * 25.4, box.height / 72 * 25.4))
let png = NSBitmapImageRep(data: Renderer.png(Renderer.cardImage(d, back: false, dpi: 600), dpi: 600))!
check("PNG 600 dpi", png.pixelsWide == 2022 && png.pixelsHigh == 1275 && abs(png.size.width / 72 * 25.4 - 85.6) < 0.1, "\(png.pixelsWide)x\(png.pixelsHigh)")
check("QR code lisible à 300 dpi", qrText(Renderer.cardImage(Templates.all[0], back: false, dpi: 300)) == ["https://www.exemple.com"])

let links: [(String, String?)] = [("monsite.com", "https://monsite.com"), (" https://a.fr/x?y=1 ", "https://a.fr/x?y=1"), ("http://a.fr", "http://a.fr"), ("mailto:a@b.fr", "mailto:a@b.fr"), ("bonjour", nil), ("deux mots.fr", nil), ("", nil), ("https://", nil)]
check("Liens : complétés ou refusés", links.allSatisfy { QRLink.normalize($0.0) == $0.1 })

// Consommables
var sup = Supplies(); sup.enabled = true; sup.ribbonLeft = 3; sup.cardsLeft = 2; sup.ribbonPrice = 50; sup.cardPrice = 0.5
check("Coût recto et recto verso", sup.cost(cards: 1, sides: 1) == 1 && sup.cost(cards: 1, sides: 2) == 1.5)
check("Stock insuffisant signalé", sup.shortage(cards: 2, sides: 3) == nil && sup.shortage(cards: 2, sides: 4) != nil && sup.shortage(cards: 2, sides: 2, pendingCards: 1, pendingSides: 1) != nil)
sup.consume(back: false); sup.consume(back: true)
check("Décompte : 1 carte et 2 faces", sup.ribbonLeft == 1 && sup.cardsLeft == 1 && sup.totalCards == 1 && sup.totalSides == 2)
sup.consume(back: true); sup.consume(back: true); check("Jamais négatif", sup.ribbonLeft == 0)
try s2.save(sup); try s2.save(PrintRecord(jobID: 2, printer: "p", title: "t", detail: "d", back: true))
check("Compteur et verso persistants", try s2.supplies() == sup && s2.records().contains { $0.jobID == 2 && $0.back })
let oldURL = dir.appendingPathComponent("ancienne.sqlite")
_ = run("/usr/bin/sqlite3", [oldURL.path, "CREATE TABLE jobs(id TEXT PRIMARY KEY, job INTEGER, printer TEXT, title TEXT, detail TEXT, date REAL, state INTEGER); INSERT INTO jobs VALUES('x',7,'p','t','d',1,9);"], out: dir.appendingPathComponent("o"))
let old = try Store(url: oldURL).records(); check("Ancienne base mise à niveau sans perte", old.count == 1 && old[0].jobID == 7 && !old[0].back)

// Détection
let printers = Printing.printers()
for p in printers { print("      \(p.name) : \(p.status)\(p.isCardPrinter ? " \(p.page!.pixelWidth)x\(p.page!.pixelHeight) \(p.colorModels) duplex=\(p.duplex)" : "")") }
guard let evolis = printers.first(where: \.isCardPrinter) else { check("Imprimante de cartes détectée", false); exit(1) }
check("Imprimante de cartes détectée", evolis.page == .pebble, evolis.name)

// Chaîne réelle du pilote, vers un fichier : PDF -> raster CUPS -> rastertopebble
let ppd = "/etc/cups/ppd/\(evolis.name).ppd", page = evolis.page!
for (label, doc, ink) in [("test couleur", Templates.test, InkMode.color), ("badge vertical", Templates.all[2], .color), ("test noir K", Templates.test, .black)] {
    let img = Renderer.pageImage(doc, back: false, page: page, ink: ink, sharp: false, offset: .zero)
    let src = dir.appendingPathComponent("p.pdf"), ras = dir.appendingPathComponent("p.ras"), prn = dir.appendingPathComponent("p.prn")
    try Renderer.pagePDF(img, page: page, title: label).write(to: src)
    let o = Printing.options(for: evolis, ink: ink).sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
    let a = run("/usr/sbin/cupsfilter", ["-p", ppd, "-m", "application/vnd.cups-raster"] + o.flatMap { ["-o", $0] } + [src.path], out: ras)
    let fd = open(ras.path, O_RDONLY)
    var h = cups_page_header2_t(), worst = 0, over = 0
    let rp = cupsRasterOpen(fd, CUPS_RASTER_READ)
    let ok = cupsRasterReadHeader2(rp, &h) != 0
    if ok, h.cupsWidth == 1016, h.cupsHeight == 648 {
        let want = pixels(img), nc = Int(h.cupsNumColors)
        var row = [UInt8](repeating: 0, count: Int(h.cupsBytesPerLine))
        for y in 0..<648 {
            _ = cupsRasterReadPixels(rp, &row, h.cupsBytesPerLine)
            for x in 0..<1016 { for c in 0..<3 {
                let df = abs(Int(row[x * nc + c]) - Int(want[(y * 1016 + x) * 4 + c])); worst = max(worst, df); if df > 8 { over += 1 }
            } }
        }
    } else { over = -1 }
    cupsRasterClose(rp); close(fd)
    check("Raster du pilote = aperçu, \(label)", a == 0 && over == 0, "écart max \(worst)/255, hors tolérance \(over), \(h.cupsWidth)x\(h.cupsHeight)")
    let b = run("/usr/libexec/cups/filter/rastertopebble", ["1", "test", "test", "1", o.joined(separator: " "), ras.path], out: prn, env: ["PPD": ppd])
    let bytes = try Data(contentsOf: prn)
    let cmds = String(decoding: bytes.prefix(48), as: UTF8.self).components(separatedBy: "\r").map { $0.filter { $0.isASCII && !$0.isWhitespace && $0 != "\u{1b}" && $0 != "\0" } }.prefix(5)
    check("Filtre Pebble, \(label)", b == 0 && bytes.suffix(4) == Data([0x1b, 0x53, 0x65, 0x0d]), "\(bytes.count) octets, \(cmds.joined(separator: " | "))")
    if let i = args.firstIndex(of: "--images"), args.count > i + 1 { try Renderer.png(img, dpi: 300).write(to: URL(fileURLWithPath: args[i + 1]).appendingPathComponent("\(label).png")) }
}

// Décalage : 1 mm = 11,8 px
func left(_ i: CGImage) -> Int { let p = pixels(i); return (0..<1016).first { p[(324 * 1016 + $0) * 4] < 128 } ?? -1 }
var bar = CardDocument(name: "b"); var be = CardElement(.shape, name: "b", x: 20, y: 0, w: 10, h: 53.98); be.color = .black; bar.front.elements = [be]
let l0 = left(Renderer.pageImage(bar, back: false, page: page, ink: .color, sharp: true, offset: .zero))
let l1 = left(Renderer.pageImage(bar, back: false, page: page, ink: .color, sharp: true, offset: CGPoint(x: 1, y: 0)))
check("Position absolue et décalage de 1 mm", abs(Double(l0) - (20 * 300 / 25.4 + 2.5)) < 1.5 && (11...13).contains(l1 - l0), "\(l0) puis \(l1) px")

if args.contains("--file-reelle") {
    let data = Renderer.pagePDF(Renderer.pageImage(Templates.test, back: false, page: page, ink: .color, sharp: false, offset: .zero), page: page, title: "Test retenu")
    let id = try Printing.submit(data, title: "Test retenu (non imprimé)", to: evolis, ink: .color, extra: ["job-hold-until": "indefinite"])
    let st = Printing.jobStates(printer: evolis.name)[id]
    check("Travail réel accepté par CUPS et retenu", st == 4, "n° \(id), \(Printing.stateLabel(st ?? 0))")
    check("Annulation", Printing.cancel(printer: evolis.name, job: id) && Printing.jobStates(printer: evolis.name)[id] == 7)
}
print(failures == 0 ? "Tout est vérifié." : "\(failures) échec(s)")
exit(failures == 0 ? 0 : 1)
