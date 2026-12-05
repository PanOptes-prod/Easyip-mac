import XCTest
@testable import EasyIPCore

final class ProtocolTests: XCTestCase {
    let v = CaptureVectors.self

    func camera() throws -> Camera {
        let p = try XCTUnwrap(Proto.parse(v.announce))
        return try XCTUnwrap(Proto.camera(from: p, iface: "en0"))
    }

    func testParseAnnouncement() throws {
        let c = try camera()
        XCTAssertEqual(c.mac, "A8:13:74:BF:84:2C")
        XCTAssertEqual(c.ip, "192.168.0.224")
        XCTAssertEqual(c.mask, "255.255.255.0")
        XCTAssertEqual(c.gw, "192.168.0.254")
        XCTAssertEqual(c.model, "AW-HE40-4")
        XCTAssertEqual(c.title, "CAM:HE40")
    }

    func testFramesMatchCapture() throws {
        let c = try camera()
        XCTAssertEqual(Proto.buildGet(pcMac: v.pcMac, pcIP: v.pcIP), v.get)
        XCTAssertEqual(Proto.buildSet(cam: c, pcMac: v.pcMac, pcIP: v.pcIP, newIP: [192, 168, 0, 222],
                                      mask: [255, 255, 255, 0], gw: [192, 168, 0, 254]), v.set222)
        XCTAssertEqual(Proto.buildApply(mac: c.mac, pcMac: v.pcMac, pcIP: v.pcIP), v.apply)
    }

    func testRejectsCorruptedPacket() {
        var bad = v.announce
        bad[30] ^= 0xFF
        XCTAssertNil(Proto.parse(bad))
        XCTAssertNil(Proto.parse(Array(v.announce.prefix(40))))
    }

    func testSelfTestPasses() { XCTAssertEqual(SelfTest.run(), 0) }
}

final class AddressTests: XCTestCase {
    func testIPParsing() {
        XCTAssertEqual(ipToUInt("192.168.0.10"), 0xC0A8_000A)
        XCTAssertNil(ipToUInt("192.168.0"))
        XCTAssertNil(ipToUInt("192.168.0.256"))
        XCTAssertNil(ipToUInt("192.168..1"))
        XCTAssertNil(ipToUInt("a.b.c.d"))
        XCTAssertEqual(uintToIP(0x0A00_0001), "10.0.0.1")
    }

    func testMasks() {
        XCTAssertTrue(isValidMask(0xFFFF_FF00))
        XCTAssertTrue(isValidMask(0xFFFF_FFFF))
        XCTAssertFalse(isValidMask(0xFF00_FF00))
        XCTAssertFalse(isValidMask(0))
    }

    func testCheckAddress() {
        XCTAssertEqual(checkAddress(ip: "192.168.0.10", mask: "255.255.255.0", gateway: "192.168.0.1"), [])
        XCTAssertEqual(checkAddress(ip: "192.168.0.10", mask: "255.255.255.0", gateway: "0.0.0.0"), [])
        XCTAssertTrue(checkAddress(ip: "192.168.0.255", mask: "255.255.255.0", gateway: "192.168.0.1").contains(.networkOrBroadcast))
        XCTAssertTrue(checkAddress(ip: "192.168.0.10", mask: "255.0.255.0", gateway: "192.168.0.1").contains(.invalidMask))
        XCTAssertTrue(checkAddress(ip: "192.168.0.10", mask: "255.255.255.0", gateway: "10.0.0.1").contains(.gatewayOutsideSubnet))
        XCTAssertEqual(checkAddress(ip: "192.168.0.10", mask: "255.255.255.0", gateway: "192.168.0.1",
                                    otherCameras: [("AA:BB", "192.168.0.10")]), [.usedByOtherCamera("AA:BB")])
        let warn = checkAddress(ip: "192.168.0.10", mask: "255.255.255.0", gateway: "192.168.0.1",
                                macIP: 0x0A00_0005, macMask: 0xFF00_0000)
        XCTAssertEqual(warn, [.outsideMacNetwork])
        XCTAssertFalse(warn[0].isBlocking)
    }

    func testNextFreeIP() {
        let iface = NetIface(name: "en0", displayName: "Ethernet", isWiFi: false, index: 1,
                             mac: [0, 0, 0, 0, 0, 0], ip: 0xC0A8_0005, mask: 0xFFFF_FF00)
        let used: Set<UInt32> = [0xC0A8_00C9] // .201
        let ip = nextFreeIP(iface: iface, used: used, isAlive: { $0 == 0xC0A8_00CA }) // .202 répond au ping
        XCTAssertEqual(ip.map(uintToIP), "192.168.0.203")
    }
}

final class SocketTests: XCTestCase {
    /// Message de contrôle IP_RECVIF : cmsghdr (len 20, IPPROTO_IP, type 20) + sockaddr_dl (index 28).
    func testArrivalIndex() {
        var c: [UInt8] = []
        func u32(_ v: UInt32) { withUnsafeBytes(of: v) { c += $0 } }
        u32(20); u32(UInt32(IPPROTO_IP)); u32(20)
        c += [8, UInt8(AF_LINK)]; withUnsafeBytes(of: UInt16(28)) { c += $0 }; c += [0, 0, 0, 0]
        XCTAssertEqual(IfaceSocket.arrivalIndex(c, length: c.count), 28)
        XCTAssertNil(IfaceSocket.arrivalIndex(c, length: 0))
        XCTAssertNil(IfaceSocket.arrivalIndex(Array(c.prefix(10)), length: 10))
    }

    func testAcceptsOnlyOwnInterface() {
        XCTAssertTrue(IfaceSocket.accepts(arrival: 14, socketIndex: 14))
        XCTAssertFalse(IfaceSocket.accepts(arrival: 28, socketIndex: 14))
    }

    func testSlash32Interface() {
        let i = NetIface(name: "en8", displayName: "USB LAN", isWiFi: false, index: 28,
                         mac: [0, 0, 0, 0, 0, 0], ip: 0xC0A8_00EE, mask: 0xFFFF_FFFF)
        XCTAssertEqual(i.prefix, 32)
        XCTAssertNil(nextFreeIP(iface: i, used: [], isAlive: { _ in false }))
    }
}
