import Foundation
import EasyIPCore

// Langue de l'interface : choisie dans l'app (mémorisée), sinon celle du Mac.
var appLang: String = {
    if let s = UserDefaults.standard.string(forKey: "lang") { return s }
    return (Locale.preferredLanguages.first ?? "en").hasPrefix("fr") ? "fr" : "en"
}()

func tr(_ fr: String, _ en: String) -> String { appLang == "fr" ? fr : en }

func plural(_ n: Int, _ frOne: String, _ frMany: String, _ enOne: String, _ enMany: String) -> String {
    "\(n) " + (n <= 1 ? tr(frOne, enOne) : tr(frMany, enMany))
}

extension AddressIssue {
    var message: String {
        switch self {
        case .invalidIP: return tr("Adresse IP invalide.", "Invalid IP address.")
        case .invalidMask: return tr("Masque invalide (ex. 255.255.255.0).", "Invalid subnet mask (e.g. 255.255.255.0).")
        case .invalidGateway: return tr("Passerelle invalide (0.0.0.0 si aucune).", "Invalid gateway (0.0.0.0 for none).")
        case .networkOrBroadcast: return tr("C'est l'adresse du réseau ou de broadcast.", "This is the network or broadcast address.")
        case .gatewayOutsideSubnet: return tr("La passerelle n'est pas dans ce sous-réseau.", "The gateway is outside this subnet.")
        case .sameAsGateway: return tr("L'adresse est identique à la passerelle.", "The address is the same as the gateway.")
        case .usedByOtherCamera(let mac): return tr("Déjà utilisée par la caméra \(mac).", "Already used by camera \(mac).")
        case .sameAsMac: return tr("C'est l'adresse de ce Mac.", "This is this Mac's address.")
        case .outsideMacNetwork: return tr("Hors du réseau du Mac : la caméra restera injoignable depuis ce Mac.", "Outside the Mac's network: the camera will not be reachable from this Mac.")
        }
    }
}

func relativeAge(_ d: Date, now: Date = Date()) -> String {
    let s = max(0, Int(now.timeIntervalSince(d)))
    if s < 2 { return tr("à l'instant", "just now") }
    return tr("il y a \(s) s", "\(s) s ago")
}
