import BrandUI
import StudioCore
import SwiftUI

// MARK: Dons

/// Logo PayPal monochrome (tracé Simple Icons, CC0). PayPal est une marque de PayPal, Inc.
struct PayPalLogo: View {
    private static let image: NSImage = {
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="24" height="24"><path d="M15.607 4.653H8.941L6.645 19.251H1.82L4.862 0h7.995c3.754 0 6.375 2.294 6.473 5.513-.648-.478-2.105-.86-3.722-.86m6.57 5.546c0 3.41-3.01 6.853-6.958 6.853h-2.493L11.595 24H6.74l1.845-11.538h3.592c4.208 0 7.346-3.634 7.153-6.949a5.24 5.24 0 0 1 2.848 4.686M9.653 5.546h6.408c.907 0 1.942.222 2.363.541-.195 2.741-2.655 5.483-6.441 5.483H8.714Z"/></svg>"#
        let i = NSImage(data: Data(svg.utf8)) ?? NSImage()
        i.isTemplate = true
        return i
    }()
    var body: some View {
        Image(nsImage: Self.image).resizable().scaledToFit().accessibilityLabel("PayPal")
    }
}

struct DonateButton: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Button { openURL(AppConfig.donationURL) } label: {
            HStack(spacing: 8) {
                Text(AppConfig.donationTitle)
                PayPalLogo().frame(width: 14, height: 14)
                    .foregroundStyle(scheme == .dark ? Color.white : Color(red: 0, green: 0.19, blue: 0.53))
            }.padding(.horizontal, 4)
        }
        .glassButton().tint(nil)
        .help("Ouvrir PayPal dans le navigateur. Don facultatif, montant libre.")
    }
}

struct AboutView: View {
    @AppStorage("theme") private var theme = "system"
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            BrandLogo(slogan: true).frame(width: 260)
            Text("Version \(version)").foregroundStyle(.secondary)
            VStack(spacing: 12) {
                Text(AppConfig.donationMessage).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                DonateButton()
                Text("Don facultatif : toutes les fonctionnalités restent gratuites.").font(.caption).foregroundStyle(.secondary)
            }.padding(18).glassPanel()
            Text(AppConfig.copyright).font(.callout)
        }
        .padding(28).frame(width: 400).tint(.brand)
        .background { Backdrop() }
        .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
    }
}
