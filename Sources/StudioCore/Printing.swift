import CCups
import Foundation
import IOKit

public enum Link: Equatable { case connected, otherPort, absent, unknown }

public struct CardPrinter: Identifiable, Equatable {
    public var id: String { name }
    public var name: String
    public var model: String
    public var isDefault: Bool
    public var uri: String
    /// 3 = au repos, 4 = impression en cours, 5 = arrêtée.
    public var state: Int
    public var reasons: String
    public var accepting: Bool
    public var link: Link
    public var page: PageSpec?
    public var pageName: String?
    public var colorModels: [String]
    public var duplex: Bool

    /// Vrai si la page du pilote correspond à une carte CR80 (à 3 mm près).
    public var isCardPrinter: Bool {
        guard let p = page else { return false }
        let k = CR80.pointsPerMM, a = max(p.widthPt, p.heightPt) / k, b = min(p.widthPt, p.heightPt) / k
        return abs(a - CR80.long) < 3 && abs(b - CR80.short) < 3
    }
    public var canPrint: Bool { isCardPrinter && accepting && state != 5 && link != .absent && link != .otherPort }
    public var status: String {
        if !isCardPrinter { return "Ce n'est pas une imprimante de cartes CR80" }
        switch link {
        case .absent: return "Non détectée en USB : vérifiez l'alimentation et le hub"
        case .otherPort: return "Branchée sur un autre port USB que celui de la file"
        default: break
        }
        if !accepting { return "La file refuse les travaux" }
        switch state {
        case 4: return "Impression en cours"
        case 5: return "File en pause" + (reasons.isEmpty ? "" : " (\(reasons))")
        default: return "Prête" + (reasons.isEmpty ? "" : " (\(reasons))")
        }
    }
}

public enum Printing {
    // MARK: Détection

    /// (fabricant, emplacement) de chaque appareil USB vu par macOS.
    static func usbDevices() -> [(vendor: String, location: UInt32)] {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &it) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(it) }
        var out: [(String, UInt32)] = []
        while case let s = IOIteratorNext(it), s != 0 {
            func prop(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(s, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            if let v = prop("USB Vendor Name") as? String, let l = prop("locationID") as? NSNumber { out.append((v, l.uint32Value)) }
            IOObjectRelease(s)
        }
        return out
    }

    static func link(uri: String, devices: [(vendor: String, location: UInt32)]) -> Link {
        guard uri.hasPrefix("usb://"), let c = URLComponents(string: uri) else { return .unknown }
        let mine = devices.filter { $0.vendor.caseInsensitiveCompare(c.host ?? "") == .orderedSame }
        if mine.isEmpty { return .absent }
        guard let l = c.queryItems?.first(where: { $0.name == "location" })?.value, let loc = UInt32(l, radix: 16) else { return .connected }
        return mine.contains { $0.location == loc } ? .connected : .otherPort
    }

    public static func printers() -> [CardPrinter] {
        var dests: UnsafeMutablePointer<cups_dest_t>?
        let n = cupsGetDests2(nil, &dests)
        defer { cupsFreeDests(n, dests) }
        let usb = usbDevices()
        return (0..<Int(n)).compactMap { i in
            guard let d = dests?[i], d.instance == nil else { return nil }
            func opt(_ k: String) -> String { cupsGetOption(k, d.num_options, d.options).map { String(cString: $0) } ?? "" }
            let name = String(cString: d.name), uri = opt("device-uri"), reasons = opt("printer-state-reasons")
            var p = CardPrinter(name: name, model: opt("printer-make-and-model"), isDefault: d.is_default != 0, uri: uri, state: Int(opt("printer-state")) ?? 3, reasons: reasons == "none" ? "" : reasons, accepting: opt("printer-is-accepting-jobs") != "false", link: link(uri: uri, devices: usb), page: nil, pageName: nil, colorModels: [], duplex: false)
            readPPD(&p)
            return p
        }
    }

    /// Lit dans le PPD de la file le format, la résolution et les modes du pilote.
    /// (L'API ppd* de CUPS n'est plus accessible aux applications macOS.)
    private static func readPPD(_ p: inout CardPrinter) {
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: "/etc/cups/ppd/\(p.name).ppd")) else { return }
        var dims: [String: [Double]] = [:], size: String?, dpi = 300
        for line in String(decoding: d, as: UTF8.self).split(whereSeparator: \.isNewline) {
            guard line.hasPrefix("*"), let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].split(separator: " ", maxSplits: 1)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: CharacterSet(charactersIn: " \t\""))
            let choice = key.count > 1 ? String(key[1].split(separator: "/")[0]) : ""
            switch key[0] {
            case "*DefaultPageSize": size = value
            case "*PaperDimension": dims[choice] = value.split(separator: " ").compactMap { Double($0) }
            case "*DefaultResolution": dpi = Int(value.prefix { $0.isNumber }) ?? 300
            case "*ColorModel": p.colorModels.append(choice)
            case "*OpenUI" where choice == "*Duplex": p.duplex = true
            default: break
            }
        }
        if let n = size, let v = dims[n], v.count == 2 {
            p.page = PageSpec(widthPt: v[0], heightPt: v[1], dpi: dpi)
            p.pageName = n
        }
    }

    // MARK: Travaux

    public static func options(for p: CardPrinter, ink: InkMode) -> [String: String] {
        var o: [String: String] = [:]
        if let n = p.pageName { o["PageSize"] = n }
        // Les gris passent par le ruban couleur ; seul « noir » utilise le mode K du pilote.
        let wanted = ink == .black ? "K" : "YMCKO"
        if p.colorModels.contains(wanted) { o["ColorModel"] = wanted }
        return o
    }

    /// Envoie un PDF d'une page à CUPS et renvoie le numéro du travail.
    public static func submit(_ pdf: Data, title: String, to p: CardPrinter, ink: InkMode, extra: [String: String] = [:]) throws -> Int {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("carte-\(UUID().uuidString).pdf")
        try pdf.write(to: f)
        defer { try? FileManager.default.removeItem(at: f) } // CUPS a déjà copié le fichier dans sa file.
        var opts: UnsafeMutablePointer<cups_option_t>?
        var n: Int32 = 0
        for (k, v) in options(for: p, ink: ink).merging(extra, uniquingKeysWith: { $1 }) { n = cupsAddOption(k, v, n, &opts) }
        defer { cupsFreeOptions(n, opts) }
        let id = cupsPrintFile2(nil, p.name, f.path, title, n, opts)
        guard id > 0 else { throw StoreError(errorDescription: "CUPS : " + (cupsLastErrorString().map { String(cString: $0) } ?? "erreur inconnue")) }
        return Int(id)
    }

    /// États IPP par numéro de travail : 3 attente, 4 retenu, 5 en cours, 6 arrêté, 7 annulé, 8 échec, 9 terminé.
    public static func jobStates(printer: String) -> [Int: Int] {
        var jobs: UnsafeMutablePointer<cups_job_t>?
        let n = cupsGetJobs2(nil, &jobs, printer, 0, -1)
        defer { cupsFreeJobs(n, jobs) }
        var out: [Int: Int] = [:]
        for i in 0..<max(0, Int(n)) { if let j = jobs?[i] { out[Int(j.id)] = Int(j.state.rawValue) } }
        return out
    }

    @discardableResult
    public static func cancel(printer: String, job: Int) -> Bool {
        cupsCancelJob2(nil, printer, Int32(job), 0).rawValue < 0x0400
    }

    public static func stateLabel(_ s: Int) -> String {
        switch s {
        case 3: "En attente"
        case 4: "Retenue"
        case 5: "En cours"
        case 6: "Arrêtée"
        case 7: "Annulée"
        case 8: "Échec"
        case 9: "Terminée"
        default: "Inconnu"
        }
    }
}
