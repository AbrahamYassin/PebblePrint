import StudioCore
import SwiftUI

// MARK: Marque PebblePrint

extension Color {
    /// Bleu électrique #1F5BFF ; #4C7DFF sur fond sombre (charte).
    public static let brand = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 76 / 255, green: 125 / 255, blue: 1, alpha: 1)
            : NSColor(srgbRed: 31 / 255, green: 91 / 255, blue: 1, alpha: 1)
    })
}

public struct BrandLogo: View {
    var slogan: Bool
    public init(slogan: Bool = false) { self.slogan = slogan }
    @Environment(\.colorScheme) private var scheme
    public var body: some View {
        let name = "logo-" + (slogan ? "slogan-" : "") + (scheme == .dark ? "sombre" : "clair")
        if let u = Bundle.main.url(forResource: name, withExtension: "svg"), let i = NSImage(contentsOf: u) {
            Image(nsImage: i).resizable().scaledToFit().accessibilityLabel(AppConfig.name)
        } else { Text(AppConfig.name).font(.title2.bold()) }
    }
}

// MARK: Liquid Glass

extension View {
    /// Verre natif de macOS 26 ; matériau translucide sur les versions antérieures.
    @ViewBuilder public func glassPanel(_ radius: CGFloat = 20) -> some View {
        if #available(macOS 26, *) {
            // Derrière le contenu : textes et icônes gardent leurs couleurs et leur contraste.
            background { Color.clear.glassEffect(.regular, in: .rect(cornerRadius: radius)) }
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius))
                .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(0.15)))
        }
    }
    @ViewBuilder public func glassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }
}

/// Fond coloré discret, qui donne au verre quelque chose à réfracter.
public struct Backdrop: View {
    public init() {}
    @Environment(\.colorScheme) private var scheme
    public var body: some View {
        let dark = scheme == .dark
        ZStack {
            dark ? Color(red: 0.086, green: 0.094, blue: 0.114) : Color(red: 0.95, green: 0.957, blue: 0.973)
            RadialGradient(colors: [Color.brand.opacity(dark ? 0.32 : 0.26), .clear], center: .topLeading, startRadius: 0, endRadius: 750)
            RadialGradient(colors: [Color.brand.opacity(dark ? 0.20 : 0.18), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 700)
        }.ignoresSafeArea()
    }
}

