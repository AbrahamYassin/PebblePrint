import Foundation

/// Informations de l'application, centralisées ici.
public enum AppConfig {
    public static let name = "PebblePrint"
    public static let copyright = "Copyright © 2026 Yassin BRAHIM"
    /// Lien de don : ouvert dans le navigateur, montant libre. Aucun paiement dans l'application.
    public static let donationURL = URL(string: "https://paypal.me/abraham14s")!
    public static let donationTitle = "❤️ Support this project"
    public static let donationMessage = "This application is free and open source. Your support helps keep this project alive."
}
