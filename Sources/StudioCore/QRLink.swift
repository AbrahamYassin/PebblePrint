import Foundation

public enum QRLink {
    /// Lien d'exemple des modèles, remplacé par le premier vrai lien saisi.
    public static let placeholder = "https://www.exemple.com"

    /// Nettoie le lien saisi et ajoute « https:// » s'il manque. nil si ce n'est pas un lien.
    public static func normalize(_ input: String) -> String? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.contains(where: \.isWhitespace) else { return nil }
        let lower = s.lowercased()
        if ["mailto:", "tel:", "sms:"].contains(where: { lower.hasPrefix($0) && s.count > $0.count }) { return s }
        let full = s.contains("://") ? s : "https://" + s
        guard let c = URLComponents(string: full), let h = c.host, h.contains("."), !h.hasPrefix("."), !h.hasSuffix(".") else { return nil }
        return full
    }
}
