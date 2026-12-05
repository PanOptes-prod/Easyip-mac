import Foundation
import Darwin

/// Socket UDP lié à une interface précise (IP_BOUND_IF), en écoute sur 10669.
/// Le broadcast part ainsi sur le bon câble, même si la caméra n'est pas dans le même sous-réseau.
public final class IfaceSocket {
    public let iface: NetIface
    private var fd: Int32 = -1
    private var running = false
    public var onPacket: (([UInt8], NetIface) -> Void)?

    public init?(iface: NetIface) {
        self.iface = iface
        fd = socket(AF_INET, SOCK_DGRAM, 0)
        if fd < 0 { return nil }
        var one: Int32 = 1
        let sz = socklen_t(MemoryLayout<Int32>.size)
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sz)
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &one, sz)
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &one, sz)
        var idx = iface.index
        setsockopt(fd, IPPROTO_IP, 25 /* IP_BOUND_IF */, &idx, socklen_t(MemoryLayout<UInt32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = Proto.portPC.bigEndian
        addr.sin_addr.s_addr = 0
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if r < 0 { close(fd); return nil }
    }

    public func start() {
        running = true
        let f = fd
        // Demande à macOS l'interface d'arrivée de chaque paquet : un broadcast reçu est remis aux sockets
        // de TOUTES les interfaces, il faut donc ne garder que ceux arrivés par la nôtre.
        var one: Int32 = 1
        setsockopt(f, IPPROTO_IP, 20 /* IP_RECVIF */, &one, socklen_t(MemoryLayout<Int32>.size))
        Thread.detachNewThread { [weak self] in
            var buf = [UInt8](repeating: 0, count: 2048)
            var ctrl = [UInt8](repeating: 0, count: 256)
            while let s = self, s.running {
                var pfd = pollfd(fd: f, events: Int16(POLLIN), revents: 0)
                let r = poll(&pfd, 1, 200)
                guard r > 0 else { continue }
                var n = 0, clen = 0
                buf.withUnsafeMutableBytes { b in
                    ctrl.withUnsafeMutableBytes { c in
                        var iov = iovec(iov_base: b.baseAddress, iov_len: b.count)
                        withUnsafeMutablePointer(to: &iov) { ip in
                            var msg = msghdr(msg_name: nil, msg_namelen: 0, msg_iov: ip, msg_iovlen: 1,
                                             msg_control: c.baseAddress, msg_controllen: socklen_t(c.count), msg_flags: 0)
                            n = recvmsg(f, &msg, 0)
                            clen = Int(msg.msg_controllen)
                        }
                    }
                }
                guard n > 0 else { continue }
                if IfaceSocket.debug {
                    FileHandle.standardError.write("[\(s.iface.name)#\(s.iface.index)] \(n) octets, arrivée #\(IfaceSocket.arrivalIndex(ctrl, length: clen).map(String.init) ?? "?")\n".data(using: .utf8)!)
                }
                if let arrival = IfaceSocket.arrivalIndex(ctrl, length: clen),
                   !IfaceSocket.accepts(arrival: arrival, socketIndex: s.iface.index) { continue }
                s.onPacket?(Array(buf[0..<n]), s.iface)
            }
        }
    }

    /// EASYIP_DEBUG=1 : affiche l'interface d'arrivée de chaque paquet.
    static let debug = ProcessInfo.processInfo.environment["EASYIP_DEBUG"] != nil

    /// Index d'interface contenu dans le message de contrôle IP_RECVIF (struct sockaddr_dl), s'il y en a un.
    static func arrivalIndex(_ ctrl: [UInt8], length: Int) -> UInt32? {
        var off = 0
        let hdr = 12 // cmsghdr : len (4), level (4), type (4) ; données alignées sur 4 octets
        while off + hdr <= length {
            let len = ctrl[off..<off + 4].withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
            let level = ctrl[off + 4..<off + 8].withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
            let type = ctrl[off + 8..<off + 12].withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
            guard len >= hdr, off + len <= length else { return nil }
            if level == IPPROTO_IP && type == 20 /* IP_RECVIF */ && len >= hdr + 4 {
                // sockaddr_dl : sdl_len (1), sdl_family (1), sdl_index (2)
                return UInt32(ctrl[off + hdr + 2..<off + hdr + 4].withUnsafeBytes { $0.loadUnaligned(as: UInt16.self) })
            }
            off += (len + 3) & ~3
        }
        return nil
    }

    /// Paquet à garder : arrivé par l'interface du socket, ou émis par ce Mac lui-même (boucle locale,
    /// utilisée par le simulateur de caméras).
    static func accepts(arrival: UInt32, socketIndex: UInt32) -> Bool {
        arrival == socketIndex || arrival == if_nametoindex("lo0")
    }

    public func stop() { running = false; close(fd) }

    /// Envoie en broadcast. Renvoie false si macOS refuse l'envoi (ex. masque 255.255.255.255 :
    /// « Network is unreachable »), le code d'erreur étant alors dans `lastError`.
    @discardableResult
    public func sendBroadcast(_ bytes: [UInt8]) -> Bool {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = Proto.portCam.bigEndian
        addr.sin_addr.s_addr = 0xFFFF_FFFF
        let n = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, bytes, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        lastError = n < 0 ? errno : 0
        return n >= 0
    }

    public private(set) var lastError: Int32 = 0
    public var lastErrorText: String { String(cString: strerror(lastError)) }
}
