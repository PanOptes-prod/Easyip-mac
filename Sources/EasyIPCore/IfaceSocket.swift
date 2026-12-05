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
        Thread.detachNewThread { [weak self] in
            var buf = [UInt8](repeating: 0, count: 2048)
            while let s = self, s.running {
                var pfd = pollfd(fd: f, events: Int16(POLLIN), revents: 0)
                let r = poll(&pfd, 1, 200)
                if r > 0 {
                    let n = recv(f, &buf, buf.count, 0)
                    if n > 0 { s.onPacket?(Array(buf[0..<n]), s.iface) }
                }
            }
        }
    }

    public func stop() { running = false; close(fd) }

    public func sendBroadcast(_ bytes: [UInt8]) {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = Proto.portCam.bigEndian
        addr.sin_addr.s_addr = 0xFFFF_FFFF
        _ = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, bytes, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
    }
}
