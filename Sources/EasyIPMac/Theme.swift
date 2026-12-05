import SwiftUI
import AppKit

// Couleurs Pan-Optes, relevées sur le logo (plumes du paon et mot « PAN-OPTES »).
enum Brand {
    static let blue   = Color(red: 0.424, green: 0.592, blue: 0.804) // #6C97CD
    static let red    = Color(red: 0.878, green: 0.227, blue: 0.247) // #E03A3F
    static let orange = Color(red: 0.933, green: 0.545, blue: 0.294) // #EE8B4B
    static let yellow = Color(red: 0.973, green: 0.796, blue: 0.333) // #F8CB55
    static let green  = Color(red: 0.541, green: 0.769, blue: 0.349) // #8AC459

    /// Dégradé du mot « PAN-OPTES » : bleu → rouge → orange → jaune → vert.
    static let gradient = LinearGradient(colors: [blue, red, orange, yellow, green],
                                         startPoint: .leading, endPoint: .trailing)

    // Rôles dans l'interface
    static let ok = green
    static let warning = orange
    static let error = red
    static let accent = blue
}

/// Logo Pan-Optes : version fond clair ou fond sombre selon l'apparence du Mac.
struct BrandLogo: View {
    @Environment(\.colorScheme) private var scheme
    var height: CGFloat = 44

    var body: some View {
        if let img = Self.image(dark: scheme == .dark) {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(height: height)
                .accessibilityLabel("Pan-Optes")
        } else {
            // Repli si les images ne sont pas dans l'app (ex. lancement via « swift run »).
            Text("PAN-OPTES")
                .font(.system(size: height * 0.45, weight: .semibold, design: .rounded))
                .foregroundColor(.clear)
                .overlay(Brand.gradient.mask(
                    Text("PAN-OPTES").font(.system(size: height * 0.45, weight: .semibold, design: .rounded))))
        }
    }

    private static var cache: [Bool: NSImage] = [:]
    static func image(dark: Bool) -> NSImage? {
        if let i = cache[dark] { return i }
        let name = dark ? "PanOptesLogo-dark" : "PanOptesLogo-light"
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let img = NSImage(contentsOf: url) else { return nil }
        cache[dark] = img
        return img
    }
}

/// Fine bande aux couleurs du logo, sous l'en-tête.
struct BrandStripe: View {
    var body: some View { Brand.gradient.frame(height: 3) }
}

/// Pastille d'état arrondie (« Dans le réseau », « Hors réseau »…).
struct StatusBadge: View {
    let text: String
    let systemImage: String
    let color: Color

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundColor(color)
            .background(Capsule().fill(color.opacity(0.15)))
    }
}

/// Encadré d'information coloré.
struct Callout: View {
    let systemImage: String
    let color: Color
    let text: String
    var iconColor: Color? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage).foregroundColor(iconColor ?? color)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.35), lineWidth: 1))
    }
}
