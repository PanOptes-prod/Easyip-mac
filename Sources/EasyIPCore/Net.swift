import Foundation

// Conversions d'adresses IPv4 / MAC et petits utilitaires d'octets.

public func hexBytes(_ s: String) -> [UInt8] {
    var out: [UInt8] = []
    var i = s.startIndex
    while i < s.endIndex {
        let j = s.index(i, offsetBy: 2)
        out.append(UInt8(s[i..<j], radix: 16) ?? 0)
        i = j
    }
    return out
}

public func ipToUInt(_ s: String) -> UInt32? {
    let parts = s.trimmingCharacters(in: .whitespaces).split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return nil }
    var v: UInt32 = 0
    for p in parts {
        guard !p.isEmpty, p.count <= 3, let n = UInt32(p), n < 256 else { return nil }
        v = (v << 8) | n
    }
    return v
}

public func uintToIP(_ v: UInt32) -> String { "\(v >> 24).\((v >> 16) & 255).\((v >> 8) & 255).\(v & 255)" }

public func ipBytes(_ s: String) -> [UInt8]? {
    guard let v = ipToUInt(s) else { return nil }
    return [UInt8(v >> 24), UInt8((v >> 16) & 255), UInt8((v >> 8) & 255), UInt8(v & 255)]
}

public func ipString(_ b: [UInt8]?) -> String {
    guard let b = b, b.count == 4 else { return "" }
    return "\(b[0]).\(b[1]).\(b[2]).\(b[3])"
}

public func macString(_ b: [UInt8]) -> String { b.map { String(format: "%02X", $0) }.joined(separator: ":") }
public func macBytes(_ s: String) -> [UInt8] { s.split(separator: ":").compactMap { UInt8($0, radix: 16) } }

public func tagString(_ b: [UInt8]?) -> String {
    guard let b = b else { return "" }
    let z = b.firstIndex(of: 0) ?? b.count
    return String(decoding: b[0..<z], as: UTF8.self)
}

/// Masque de sous-réseau valide : une suite de 1 puis de 0 (ex. 255.255.255.0).
public func isValidMask(_ m: UInt32) -> Bool {
    guard m != 0 else { return false }
    return (~m &+ 1) & ~m == 0
}

/// Problèmes possibles sur une configuration IP saisie pour une caméra.
public enum AddressIssue: Equatable {
    case invalidIP, invalidMask, invalidGateway
    case networkOrBroadcast        // l'IP est l'adresse réseau ou de broadcast
    case gatewayOutsideSubnet      // la passerelle n'est pas dans le sous-réseau
    case sameAsGateway
    case usedByOtherCamera(String) // MAC de l'autre caméra
    case sameAsMac                 // l'IP de l'interface du Mac
    case outsideMacNetwork         // valide mais hors du réseau du Mac (avertissement)
}

public extension AddressIssue {
    /// Bloquant : empêche l'envoi à la caméra. Les autres ne sont que des avertissements.
    var isBlocking: Bool {
        switch self {
        case .outsideMacNetwork: return false
        default: return true
        }
    }
}

/// Vérifie une configuration IP. `macIP`/`macMask` : interface du Mac choisie (facultatif).
public func checkAddress(ip: String, mask: String, gateway: String,
                         otherCameras: [(mac: String, ip: String)] = [],
                         macIP: UInt32? = nil, macMask: UInt32? = nil) -> [AddressIssue] {
    var issues: [AddressIssue] = []
    let i = ipToUInt(ip), m = ipToUInt(mask), g = ipToUInt(gateway)
    if i == nil { issues.append(.invalidIP) }
    if m == nil || !isValidMask(m!) { issues.append(.invalidMask) }
    if g == nil { issues.append(.invalidGateway) }
    guard let ip4 = i, let m4 = m, isValidMask(m4) else { return issues }
    let net = ip4 & m4, bc = net | ~m4
    if m4 != 0xFFFF_FFFF && m4 != 0xFFFF_FFFE && (ip4 == net || ip4 == bc) { issues.append(.networkOrBroadcast) }
    if let g4 = g {
        // Passerelle 0.0.0.0 acceptée (pas de passerelle).
        if g4 != 0 && (g4 & m4) != net { issues.append(.gatewayOutsideSubnet) }
        if g4 == ip4 { issues.append(.sameAsGateway) }
    }
    if let other = otherCameras.first(where: { ipToUInt($0.ip) == ip4 }) { issues.append(.usedByOtherCamera(other.mac)) }
    if let mi = macIP {
        if mi == ip4 { issues.append(.sameAsMac) }
        if let mm = macMask, (ip4 & mm) != (mi & mm) { issues.append(.outsideMacNetwork) }
    }
    return issues
}
