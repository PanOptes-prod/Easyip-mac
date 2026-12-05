import Foundation

// Protocole « Easy IP » des caméras PTZ Panasonic AW-HE / AW-UE.
// UDP : le PC écoute sur 10669, les caméras sur 10670, en broadcast 255.255.255.255.
// Format déduit d'une capture d'EasyIP Setup Tool Plus et vérifié sur une AW-HE40.
//
//   00 01 | longueur(2) | type(2) | MAC dest(6) | MAC source(6) | IP source(4) | séquence(2)
//   bloc fixe (24) | [en-tête SET/annonce (10)] | TLV tag(2) longueur(2) valeur… | FF FF | checksum(2)
//
// Types : 0x0001 annonce, 0x0002 SET, 0x0003 accusé SET, 0x0004 APPLY, 0x000D GET, 0x000E réponse GET.

public struct Packet {
    public var type: UInt16
    public var dst: [UInt8]
    public var src: [UInt8]
    public var tags: [UInt16: [UInt8]]
}

public struct Camera: Identifiable, Equatable {
    public var id: String { mac }
    public var mac: String
    public var ip: String
    public var mask: String
    public var gw: String
    public var model: String
    public var title: String
    public var tags: [UInt16: [UInt8]]
    public var iface: String
    public var lastSeen: Date

    public init(mac: String, ip: String, mask: String, gw: String, model: String, title: String,
                tags: [UInt16: [UInt8]], iface: String, lastSeen: Date) {
        self.mac = mac; self.ip = ip; self.mask = mask; self.gw = gw
        self.model = model; self.title = title; self.tags = tags; self.iface = iface; self.lastSeen = lastSeen
    }

    /// Valeur numérique de l'IP, pour trier correctement (10 après 9).
    public var ipValue: UInt32 { ipToUInt(ip) ?? 0 }
    /// Nom à afficher : modèle, sinon titre.
    public var displayName: String { model.isEmpty ? title : model }
}

public enum Proto {
    public static let portPC: UInt16 = 10669
    public static let portCam: UInt16 = 10670
    static let blockStd = hexBytes("20111e11231f1e1913000002000000000000000000000000")
    static let blockGet = hexBytes("20111e11231f1e1913000000010000000000000000000000")
    static let getTags: [UInt16] = [0x20, 0x21, 0x22, 0x23, 0x25, 0x28, 0x40, 0x41, 0x42, 0x44,
                                    0xA5, 0xA6, 0xA7, 0xA8, 0xAD, 0xB3, 0xB4, 0xB7, 0xB8]
    static let setTags: [UInt16] = [0x20, 0x21, 0x22, 0x23, 0x25, 0x40, 0x41, 0x42, 0x44,
                                    0xA0, 0xA1, 0xA2, 0xA3, 0xA6]

    public static let typeAnnounce: UInt16 = 0x0001
    public static let typeSetAck: UInt16 = 0x0003
    public static let typeGetReply: UInt16 = 0x000E

    static func be16(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xFF)] }

    static func checksum(_ b: [UInt8]) -> UInt16 {
        let sum = b.reduce(0) { $0 + Int($1) }
        return UInt16(truncatingIfNeeded: sum + 1)
    }

    static func tlv(_ tag: UInt16, _ v: [UInt8]) -> [UInt8] {
        var r = be16(tag)
        r += be16(UInt16(v.count))
        r += v
        return r
    }

    static func build(type: UInt16, dst: [UInt8], src: [UInt8], srcIP: [UInt8], seq: UInt16,
                      body: [UInt8] = [], block: [UInt8]? = nil, length: Int? = nil) -> [UInt8] {
        var p: [UInt8] = [0x00, 0x01]
        p += be16(UInt16(length ?? body.count))
        p += be16(type)
        p += dst
        p += src
        p += srcIP
        p += be16(seq)
        p += (block ?? blockStd)
        p += body
        p += [0xFF, 0xFF]
        p += be16(checksum(p))
        return p
    }

    /// Recherche : demande à toutes les caméras de renvoyer leur configuration.
    public static func buildGet(pcMac: [UInt8], pcIP: [UInt8]) -> [UInt8] {
        var list: [UInt8] = []
        for t in getTags { list += be16(t) }
        return build(type: 0x000D, dst: [UInt8](repeating: 0, count: 6), src: pcMac, srcIP: pcIP,
                     seq: 0, body: tlv(0xFFF0, list), block: blockGet)
    }

    /// Nouvelle configuration IP, adressée à la MAC de la caméra.
    public static func buildSet(cam: Camera, pcMac: [UInt8], pcIP: [UInt8],
                                newIP: [UInt8], mask: [UInt8], gw: [UInt8]) -> [UInt8] {
        var t = cam.tags
        t[0x20] = newIP; t[0xA0] = newIP
        t[0x21] = mask;  t[0xA1] = mask
        t[0x22] = gw;    t[0xA2] = gw
        let defaults: [UInt16: [UInt8]] = [
            0x23: [UInt8](repeating: 0, count: 8), 0xA3: [UInt8](repeating: 0, count: 8),
            0x25: [0x00, 0x50], 0x44: [0x00, 0x50],
            0x40: [UInt8](repeating: 0, count: 16), 0x41: [UInt8](repeating: 0, count: 16),
            0x42: [UInt8](repeating: 0, count: 32), 0xA6: [0x92]]
        for (k, v) in defaults where t[k] == nil { t[k] = v }
        var body: [UInt8] = [0, 0, 0, 1, 3, 0, 1, 0, 1, 0]
        for k in setTags { body += tlv(k, t[k] ?? []) }
        return build(type: 0x0002, dst: macBytes(cam.mac), src: pcMac, srcIP: pcIP, seq: 1, body: body)
    }

    /// Validation : la caméra applique la configuration reçue et redémarre son réseau.
    public static func buildApply(mac: String, pcMac: [UInt8], pcIP: [UInt8]) -> [UInt8] {
        build(type: 0x0004, dst: macBytes(mac), src: pcMac, srcIP: pcIP, seq: 2, length: 0x30)
    }

    public static func parse(_ p: [UInt8]) -> Packet? {
        let n = p.count
        guard n >= 52, p[0] == 0, p[1] == 1, p[n - 4] == 0xFF, p[n - 3] == 0xFF else { return nil }
        let ck = (UInt16(p[n - 2]) << 8) | UInt16(p[n - 1])
        guard ck == checksum(Array(p[0..<(n - 2)])) else { return nil }
        let type = (UInt16(p[4]) << 8) | UInt16(p[5])
        var off = (type == 1 || type == 2 || type == 0x0E) ? 58 : 48
        let end = n - 4
        var tags: [UInt16: [UInt8]] = [:]
        while off + 4 <= end {
            let tag = (UInt16(p[off]) << 8) | UInt16(p[off + 1])
            let ln = (Int(p[off + 2]) << 8) | Int(p[off + 3])
            if off + 4 + ln > end { break }
            tags[tag] = Array(p[(off + 4)..<(off + 4 + ln)])
            off += 4 + ln
        }
        return Packet(type: type, dst: Array(p[6..<12]), src: Array(p[12..<18]), tags: tags)
    }

    public static func camera(from p: Packet, iface: String, now: Date = Date()) -> Camera? {
        guard let ip = p.tags[0x20], ip.count == 4 else { return nil }
        return Camera(mac: macString(p.dst), ip: ipString(ip), mask: ipString(p.tags[0x21]),
                      gw: ipString(p.tags[0x22]), model: tagString(p.tags[0xA7]),
                      title: tagString(p.tags[0xA8]), tags: p.tags, iface: iface, lastSeen: now)
    }
}

// MARK: - Trames de référence (capture réelle, AW-HE40) et auto-test « --selftest »

public enum CaptureVectors {
    public static let pcMac = macBytes("68:F7:28:D4:FC:22")
    public static let pcIP: [UInt8] = [192, 168, 0, 240]
    public static let announce = hexBytes("000101750001a81374bf842c00000000000000000000000020111e11231f1e19130000020000000000000000000000000000000102000100010000200004c0a800e000210004ffffff0000220004c0a800fe00230008000000000000000000250002005000400010fe80000000000000aa1374fffebf842c004100100000000000000000000000000000000000420020000000000000000000000000000000000000000000000000000000000000000000440002005000450002008000a00004c0a800e000a10004ffffff0000a20004c0a800fe00a30008000000000000000000a400047fffffff00a600019200a7001041572d484534302d340000000000000000a8001043414d3a48453430000000000000000000a900100100000000000000000000000000000000aa00100000000000000000000000000000000000b100280000000000000000000000000000000000000000000000000000000000000000000000000000000000b200280000000000000000000000000000000000000000000000000000000000000000000000000000000000b40002000000b500010000b6000192ffff323f")
    public static let set222 = hexBytes("000100af0002a81374bf842c68f728d4fc22c0a800f0000120111e11231f1e19130000020000000000000000000000000000000103000100010000200004c0a800de00210004ffffff0000220004c0a800fe00230008000000000000000000250002005000400010fe80000000000000aa1374fffebf842c004100100000000000000000000000000000000000420020000000000000000000000000000000000000000000000000000000000000000000440002005000a00004c0a800de00a10004ffffff0000a20004c0a800fe00a30008000000000000000000a6000192ffff27ff")
    public static let get = hexBytes("0001002a000d00000000000068f728d4fc22c0a800f0000020111e11231f1e1913000000010000000000000000000000fff00026002000210022002300250028004000410042004400a500a600a700a800ad00b300b400b700b8ffff1301")
    public static let apply = hexBytes("000100300004a81374bf842c68f728d4fc22c0a800f0000220111e11231f1e1913000002000000000000000000000000ffff0b93")
}

public enum SelfTest {
    public static func run() -> Int32 {
        var ok = true
        func check(_ name: String, _ c: Bool) { ok = ok && c; print(c ? "OK    " : "FAIL  ", name) }
        let v = CaptureVectors.self
        guard let p = Proto.parse(v.announce), let cam = Proto.camera(from: p, iface: "test") else {
            print("FAIL   announcement parsing"); return 1
        }
        check("announcement: MAC/IP/model", cam.mac == "A8:13:74:BF:84:2C" && cam.ip == "192.168.0.224" && cam.model == "AW-HE40-4")
        check("GET identical to capture", Proto.buildGet(pcMac: v.pcMac, pcIP: v.pcIP) == v.get)
        check("SET identical to capture", Proto.buildSet(cam: cam, pcMac: v.pcMac, pcIP: v.pcIP,
              newIP: [192, 168, 0, 222], mask: [255, 255, 255, 0], gw: [192, 168, 0, 254]) == v.set222)
        check("APPLY identical to capture", Proto.buildApply(mac: cam.mac, pcMac: v.pcMac, pcIP: v.pcIP) == v.apply)
        print(ok ? "ALL OK" : "SOME TESTS FAILED")
        return ok ? 0 : 1
    }
}
