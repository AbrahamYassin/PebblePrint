import Foundation

/// Compteur de consommables. Une face imprimée = une impression de ruban ; un recto = une carte.
public struct Supplies: Codable, Equatable {
    public var enabled = false
    public var ribbonCapacity = 100
    public var ribbonLeft = 100
    public var cardsLeft = 0
    public var ribbonPrice = 0.0
    public var cardPrice = 0.0
    public var currency = Locale.current.currency?.identifier ?? "EUR"
    public var alertAt = 10
    public var totalCards = 0
    public var totalSides = 0
    public init() {}

    /// À appeler une seule fois par travail terminé.
    public mutating func consume(back: Bool) {
        totalSides += 1
        if !back { totalCards += 1 }
        guard enabled else { return }
        ribbonLeft = max(0, ribbonLeft - 1)
        if !back { cardsLeft = max(0, cardsLeft - 1) }
    }
    public mutating func newRibbon() { ribbonLeft = ribbonCapacity }

    public func cost(cards: Int, sides: Int) -> Double {
        Double(cards) * cardPrice + (ribbonCapacity > 0 ? Double(sides) * ribbonPrice / Double(ribbonCapacity) : 0)
    }
    public var ribbonLow: Bool { enabled && ribbonLeft <= alertAt }
    public var cardsLow: Bool { enabled && cardsLeft <= alertAt }

    /// Avertissement si le tirage dépasse ce qui reste, déduction faite des travaux en attente.
    public func shortage(cards: Int, sides: Int, pendingCards: Int = 0, pendingSides: Int = 0) -> String? {
        guard enabled else { return nil }
        let r = max(0, ribbonLeft - pendingSides), c = max(0, cardsLeft - pendingCards)
        var m: [String] = []
        if sides > r { m.append("ruban : \(sides) nécessaire\(sides > 1 ? "s" : ""), \(r) disponible\(r > 1 ? "s" : "")") }
        if cards > c { m.append("cartes : \(cards) nécessaire\(cards > 1 ? "s" : ""), \(c) disponible\(c > 1 ? "s" : "")") }
        return m.isEmpty ? nil : "Stock insuffisant – " + m.joined(separator: " ; ")
    }
}
