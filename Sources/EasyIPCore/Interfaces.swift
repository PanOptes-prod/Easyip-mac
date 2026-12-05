import Foundation
import Darwin
import SystemConfiguration

public struct NetIface: Identifiable, Equatable {
    public var id: String { name }
    public let name: String          // en0, en7…
    public let displayName: String   // « Ethernet USB », « Wi-Fi »… (nom système)
    public let isWiFi: Bool
    public let index: UInt32
    public let mac: [UInt8]
    public let ip: UInt32
    public let mask: UInt32

    public init(name: String, displayName: String, isWiFi: Bool, index: UInt32, mac: [UInt8], ip: UInt32, mask: UInt32) {
        self.name = name; self.displayName = displayName; self.isWiFi = isWiFi
        self.index = index; self.mac = mac; self.ip = ip; self.mask = mask
    }

    public var network: UInt32 { ip & mask }
    public var prefix: Int { mask.nonzeroBitCount }
    public var ipText: String { uintToIP(ip) }
    public var cidrText: String { "\(uintToIP(network))/\(prefix)" }
    public var isLinkLocal: Bool { (ip >> 16) == 0xA9FE }
    public func contains(_ ip: String) -> Bool {
        guard let v = ipToUInt(ip) else { return false }
        return (v & mask) == network
    }
}

/// Noms lisibles et type de chaque interface (via SystemConfiguration).
private func systemInterfaceInfo() -> [String: (name: String, wifi: Bool)] {
    var out: [String: (String, Bool)] = [:]
    guard let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return [:] }
    for i in all {
        guard let bsd = SCNetworkInterfaceGetBSDName(i) as String? else { continue }
        let name = (SCNetworkInterfaceGetLocalizedDisplayName(i) as String?) ?? bsd
        let type = SCNetworkInterfaceGetInterfaceType(i) as String?
        out[bsd] = (name, type == (kSCNetworkInterfaceTypeIEEE80211 as String))
    }
    return out
}

/// Interfaces « en* » actives avec une adresse IPv4.
public func listInterfaces() -> [NetIface] {
    var head: UnsafeMutablePointer<ifaddrs>? = nil
    guard getifaddrs(&head) == 0, let first = head else { return [] }
    defer { freeifaddrs(head) }
    var macs: [String: [UInt8]] = [:]
    var v4: [String: (UInt32, UInt32)] = [:]
    var ptr: UnsafeMutablePointer<ifaddrs>? = first
    while let p = ptr {
        let ifa = p.pointee
        let name = String(cString: ifa.ifa_name)
        if let sa = ifa.ifa_addr, name.hasPrefix("en") {
            let fam = Int32(sa.pointee.sa_family)
            if fam == AF_LINK {
                sa.withMemoryRebound(to: sockaddr_dl.self, capacity: 1) { dl in
                    let nlen = Int(dl.pointee.sdl_nlen)
                    let alen = Int(dl.pointee.sdl_alen)
                    if alen == 6 {
                        let raw = UnsafeRawPointer(dl).advanced(by: 8 + nlen)
                        macs[name] = (0..<6).map { raw.load(fromByteOffset: $0, as: UInt8.self) }
                    }
                }
            } else if fam == AF_INET, let nm = ifa.ifa_netmask {
                let up = (ifa.ifa_flags & UInt32(IFF_UP)) != 0
                let lo = (ifa.ifa_flags & UInt32(IFF_LOOPBACK)) != 0
                if up && !lo && v4[name] == nil {
                    let ipv = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                        UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
                    let mkv = nm.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                        UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
                    v4[name] = (ipv, mkv)
                }
            }
        }
        ptr = ifa.ifa_next
    }
    let info = systemInterfaceInfo()
    var result: [NetIface] = []
    for (name, addr) in v4 {
        let i = info[name]
        result.append(NetIface(name: name, displayName: i?.name ?? name, isWiFi: i?.wifi ?? false,
                               index: if_nametoindex(name),
                               mac: macs[name] ?? [UInt8](repeating: 0, count: 6),
                               ip: addr.0, mask: addr.1))
    }
    // Ethernet d'abord, puis Wi-Fi ; adresses auto-attribuées (169.254) en dernier.
    return result.sorted {
        ($0.isLinkLocal ? 1 : 0, $0.isWiFi ? 1 : 0, $0.name) < ($1.isLinkLocal ? 1 : 0, $1.isWiFi ? 1 : 0, $1.name)
    }
}

/// Lance un outil système et renvoie (code retour, sortie standard).
public func runTool(_ path: String, _ args: [String]) -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return (-1, "") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

public func pingAlive(_ ip: UInt32) -> Bool {
    runTool("/sbin/ping", ["-c", "1", "-t", "1", uintToIP(ip)]).0 == 0
}

/// Passerelle par défaut du Mac si elle est dans le réseau de l'interface, sinon la première adresse du réseau.
public func defaultGateway(in iface: NetIface) -> String {
    let out = runTool("/sbin/route", ["-n", "get", "default"]).1
    for line in out.split(separator: "\n") {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("gateway:") {
            let g = t.dropFirst("gateway:".count).trimmingCharacters(in: .whitespaces)
            if let v = ipToUInt(g), (v & iface.mask) == iface.network { return g }
        }
    }
    return uintToIP(iface.network + 1)
}

/// Première adresse libre (non utilisée et ne répondant pas au ping), à partir de .201.
public func nextFreeIP(iface: NetIface, used: Set<UInt32>, isAlive: (UInt32) -> Bool = pingAlive) -> UInt32? {
    let net = iface.network
    let bc = net | ~iface.mask
    guard bc > net + 2 else { return nil }
    let first = net + 1, last = bc - 1
    var cand = (net + 201 <= last) ? net + 201 : first
    let total = Int(last - first + 1)
    var tries = 0
    while tries < total && tries < 60 {
        if !used.contains(cand) && cand != iface.ip && !isAlive(cand) { return cand }
        cand = cand >= last ? first : cand + 1
        tries += 1
    }
    return nil
}
