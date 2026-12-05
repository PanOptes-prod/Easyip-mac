import Foundation
import EasyIPCore

/// Test de bout en bout du modèle de l'app, sans interface, contre scripts/fake_camera.py :
///   python3 scripts/fake_camera.py &   puis   "EasyIP Mac.app/Contents/MacOS/EasyIPMac" --integration-test
/// Détecte les caméras, déplace celles qui sont hors réseau dans le réseau du Mac, vérifie le résultat.
enum IntegrationTest {
    static func run() -> Int32 {
        let m = Model()
        m.start()
        func wait(_ seconds: Double, until done: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if done() { return true }
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            }
            return done()
        }
        print("Interface :", m.target.map { "\($0.name) \($0.cidrText)" } ?? "aucune")
        guard wait(12, until: { m.cameras.count >= 2 && m.target != nil }) else {
            print("FAIL  caméras non détectées (\(m.cameras.count))"); return 1
        }
        for c in m.sortedCameras { print("      \(c.displayName) \(c.mac) \(c.ip) \(m.isCompatible(c) ? "dans le réseau" : "HORS RÉSEAU")") }
        let outside = m.cameras.filter { !m.isCompatible($0) }.map(\.mac)
        print("OK    \(m.cameras.count) caméras détectées, \(outside.count) hors réseau")
        guard !outside.isEmpty else { print("FAIL  aucune caméra hors réseau à déplacer"); return 1 }

        m.autoAssign()
        guard wait(40, until: { !m.busy }) else { print("FAIL  délai dépassé"); return 1 }
        _ = wait(6, until: { outside.allSatisfy { mac in m.cameras.first { $0.mac == mac }.map(m.isCompatible) ?? false } })
        var ok = true
        for mac in outside {
            let c = m.cameras.first { $0.mac == mac }
            let good = c.map(m.isCompatible) ?? false
            ok = ok && good
            print(good ? "OK   " : "FAIL ", "\(mac) → \(c?.ip ?? "?") / \(c?.mask ?? "?") gw \(c?.gw ?? "?")")
        }
        for e in m.log { print("      log:", e.line) }
        print(ok ? "INTEGRATION OK" : "INTEGRATION FAILED")
        return ok ? 0 : 1
    }
}
